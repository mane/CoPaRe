import Clibsodium
import CommonCrypto
import CryptoKit
import Foundation
import Security

nonisolated enum EncryptedSnippetBackupError: LocalizedError, Equatable {
    case passwordTooShort
    case passwordTooLong
    case invalidRecoveryKey
    case invalidBackup
    case unsupportedVersion(Int)
    case authenticationFailed
    case fileTooLarge
    case encryptionFailed
    case keyDerivationFailed
    case verificationFailed

    var errorDescription: String? {
        switch self {
        case .passwordTooShort:
            return "Use a backup password with at least 12 characters."
        case .passwordTooLong:
            return "The backup password is too long. Use 4,096 UTF-8 bytes or fewer."
        case .invalidRecoveryKey:
            return "Generate a separate recovery key for this backup."
        case .invalidBackup:
            return "This file is not a supported encrypted CoPaRe backup."
        case let .unsupportedVersion(version):
            return "Encrypted backup version \(version) is not supported by this version of CoPaRe."
        case .authenticationFailed:
            return "The password or recovery key is incorrect, or the backup has been modified or damaged."
        case .fileTooLarge:
            return "Encrypted backup files must be 14 MB or smaller, containing at most 10 MB of snippet data."
        case .keyDerivationFailed:
            return "The Mac could not allocate resources to protect this backup. Close other apps and try again."
        case .verificationFailed:
            return "The backup could not be verified. Keep your previous backup and try saving to a different location."
        case .encryptionFailed:
            return "The encrypted backup could not be created. Please try again."
        }
    }
}

/// A portable encrypted vault. Version 3 wraps a fresh file key under the password
/// and, only on request, a separately generated recovery secret. Neither credential
/// nor the unwrapped keys are saved in preferences, Keychain or the backup.
nonisolated enum EncryptedSnippetBackup {
    static let maximumFileBytes = 14_000_000
    static let minimumPasswordCharacters = 12
    static let maximumPasswordBytes = 4_096
    // Never tie the v1 read policy to the cost chosen for a new file.
    private static let legacyIterations = 600_000...2_000_000
    private static let legacyKDF = "PBKDF2-HMAC-SHA256"
    // Pin each format's profile before allocating any KDF resources.
    private static let version = 3
    private static let iterations = 3
    private static let v2MemoryKiB = 65_536
    private static let memoryKiB = 131_072
    private static let saltBytes = 16
    private static let keyBytes = 32
    private static let wrappedKeyBytes = 12 + keyBytes + 16
    private static let sodiumReady = sodium_init() >= 0
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789".utf8)
    private static let secretSymbols = 52

    private static let format = "CoPaRe encrypted snippets"
    private static let kdf = "Argon2id-v1.3"
    private static let cipher = "AES-256-GCM"
    private static let recoveryPurpose = "CoPaRe v3 recovery key HKDF-SHA-512"

    private struct Header: Decodable {
        let format: String
        let version: Int
    }

    fileprivate struct Envelope: Codable, Sendable {
        let format: String
        let version: Int
        let kdf: String
        let cipher: String
        let iterations: Int
        let memoryKiB: Int?
        let parallelism: Int?
        let normalization: String?
        let salt: Data
        var passwordSlot: Data?
        var recoverySlot: Data?
        var sealed: Data

        private var header: String {
            var fields = [format, String(version), kdf, cipher, String(iterations)]
            if let memoryKiB, let parallelism, let normalization {
                fields += [String(memoryKiB), String(parallelism), normalization]
            }
            fields.append(salt.base64EncodedString())
            return fields.joined(separator: "\n")
        }

        func slotMetadata(recovery: Bool) -> Data {
            Data((header + (recovery ? "\nrecovery-slot" : "\npassword-slot")).utf8)
        }

        var authenticatedMetadata: Data {
            // Legacy files authenticated the header alone. In v3 the ordered
            // wrapped keys, including the absence of an optional key, are bound
            // to the payload. Altering either slot invalidates BOTH entry paths.
            guard version == 3 else { return Data(header.utf8) }
            return Data([header, "payload", passwordSlot?.base64EncodedString() ?? "",
                         recoverySlot?.base64EncodedString() ?? ""].joined(separator: "\n").utf8)
        }
    }

    struct EncryptionContext: Sendable {
        fileprivate let key: SymmetricKey
        fileprivate let metadata: Envelope
    }

    struct DecryptionContext: Sendable {
        fileprivate let candidateKeys: [SymmetricKey]
        fileprivate let envelope: Envelope
    }

    static func encrypt(document: SnippetTransferDocument, password: String, recoveryKey: String? = nil) throws -> Data {
        try encrypt(document: document, using: prepareEncryption(password: password, recoveryKey: recoveryKey))
    }

    /// Thirteen groups of four uniformly random base32 symbols give 260 random bits.
    /// No clipboard, Keychain or preferences are involved.
    static func generatePassword() throws -> String {
        var bytes = try randomBytes(count: secretSymbols)
        defer { bytes.resetBytes(in: 0..<bytes.count) }
        var result = [UInt8]()
        result.reserveCapacity(secretSymbols + (secretSymbols - 1) / 4)
        defer { result.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) } }
        for (index, byte) in bytes.enumerated() {
            if index > 0 && index.isMultiple(of: 4) { result.append(45) }
            result.append(alphabet[Int(byte & 31)])
        }
        return String(decoding: result, as: UTF8.self)
    }

    private static func randomBytes(count: Int) throws -> Data {
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!)
        }
        guard status == errSecSuccess else { throw EncryptedSnippetBackupError.encryptionFailed }
        return bytes
    }

    /// Prepare keys in the background. Callers recheck lock/wipe state before
    /// exposing snippet plaintext to the short final step.
    static func prepareEncryption(password: String, recoveryKey: String? = nil) throws -> EncryptionContext {
        try validatePasswordSize(password)
        guard password.count >= minimumPasswordCharacters else {
            throw EncryptedSnippetBackupError.passwordTooShort
        }
        try Task.checkCancellation()
        let salt = try randomBytes(count: saltBytes)
        var metadata = Envelope(
            format: format, version: version, kdf: kdf, cipher: cipher,
            iterations: iterations, memoryKiB: memoryKiB, parallelism: 1, normalization: "NFC",
            salt: salt, sealed: Data()
        )
        let recoveryKEK = try recoveryKey.map { secret in
            guard let material = recoveryMaterial(secret), material != recoveryMaterial(password) else {
                throw EncryptedSnippetBackupError.invalidRecoveryKey
            }
            return recoveryWrappingKey(material, salt: salt)
        }
        let passwordKEK = try deriveArgonKey(password: password, salt: salt, memoryKiB: memoryKiB)
        try Task.checkCancellation()
        var fileKey = try randomBytes(count: keyBytes)
        defer { fileKey.resetBytes(in: 0..<fileKey.count) }
        metadata.passwordSlot = try wrap(fileKey, using: passwordKEK, metadata: metadata.slotMetadata(recovery: false))
        if let recoveryKEK {
            metadata.recoverySlot = try wrap(fileKey, using: recoveryKEK, metadata: metadata.slotMetadata(recovery: true))
        }
        return EncryptionContext(key: SymmetricKey(data: fileKey), metadata: metadata)
    }

    static func encrypt(document: SnippetTransferDocument, using context: EncryptionContext) throws -> Data {
        try Task.checkCancellation()
        let plaintext = try SnippetTransfer.encode(document)
        var envelope = context.metadata
        let box = try AES.GCM.seal(plaintext, using: context.key, authenticating: envelope.authenticatedMetadata)
        guard let sealed = box.combined else { throw EncryptedSnippetBackupError.encryptionFailed }
        envelope.sealed = sealed
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(envelope)
        guard data.count <= maximumFileBytes else { throw EncryptedSnippetBackupError.fileTooLarge }

        // Check the serialized file with the same reader and key before replacing
        // a user's existing backup. The KDF need not run again on the main actor.
        let saved = try decodeEnvelope(data)
        guard let verified = try? open(saved, key: context.key), verified == plaintext else {
            throw EncryptedSnippetBackupError.verificationFailed
        }
        try Task.checkCancellation()
        return data
    }

    static func decrypt(data: Data, password: String, usingRecoveryKey: Bool = false) throws -> SnippetTransferDocument {
        try decrypt(using: prepareDecryption(data: data, password: password, usingRecoveryKey: usingRecoveryKey))
    }

    /// The context retains only ciphertext and its derived key, never plaintext.
    static func prepareDecryption(data: Data, password: String, usingRecoveryKey: Bool = false) throws -> DecryptionContext {
        try validatePasswordSize(password)
        try Task.checkCancellation()
        let envelope = try decodeEnvelope(data)
        let keys: [SymmetricKey]
        if usingRecoveryKey {
            guard envelope.version == version, let slot = envelope.recoverySlot,
                  let material = recoveryMaterial(password) else {
                throw EncryptedSnippetBackupError.authenticationFailed
            }
            let key = recoveryWrappingKey(material, salt: envelope.salt)
            keys = [try unwrap(slot, using: key, metadata: envelope.slotMetadata(recovery: true))]
        } else if envelope.version == 1 {
            // 1.5.x used raw UTF-8 but compared confirmation by canonical
            // equivalence. Try the exact spelling first, then at most two
            // distinct canonical forms for the common composed-accent case.
            // Derive candidates off the main thread. Only open after the
            // caller has rechecked authentication and the vault generation.
            var spellings = [password]
            for candidate in [password.precomposedStringWithCanonicalMapping,
                              password.decomposedStringWithCanonicalMapping]
            where candidate.utf8.count <= maximumPasswordBytes
                && !spellings.contains(where: { $0.utf8.elementsEqual(candidate.utf8) }) {
                spellings.append(candidate)
            }
            keys = try spellings.map { candidate in
                try Task.checkCancellation()
                return try deriveLegacyKey(password: candidate, salt: envelope.salt, iterations: envelope.iterations)
            }
        } else if envelope.version == 2 {
            keys = [try deriveArgonKey(password: password, salt: envelope.salt, memoryKiB: v2MemoryKiB)]
        } else {
            guard let slot = envelope.passwordSlot else { throw EncryptedSnippetBackupError.invalidBackup }
            let key = try deriveArgonKey(password: password, salt: envelope.salt, memoryKiB: memoryKiB)
            keys = [try unwrap(slot, using: key, metadata: envelope.slotMetadata(recovery: false))]
        }
        try Task.checkCancellation()
        return DecryptionContext(candidateKeys: keys, envelope: envelope)
    }

    private static func decodeEnvelope(_ data: Data) throws -> Envelope {
        guard data.count <= maximumFileBytes else { throw EncryptedSnippetBackupError.fileTooLarge }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.format == format else {
            throw EncryptedSnippetBackupError.invalidBackup
        }
        guard header.version == 1 || header.version == 2 || header.version == version else {
            throw EncryptedSnippetBackupError.unsupportedVersion(header.version)
        }
        guard let envelope = try? decoder.decode(Envelope.self, from: data),
              envelope.version == header.version, envelope.format == header.format,
              envelope.cipher == cipher,
              (28...(SnippetTransfer.maximumFileBytes + 28)).contains(envelope.sealed.count) else {
            throw EncryptedSnippetBackupError.invalidBackup
        }
        if envelope.version == version {
            guard envelope.passwordSlot?.count == wrappedKeyBytes,
                  envelope.recoverySlot == nil || envelope.recoverySlot?.count == wrappedKeyBytes else {
                throw EncryptedSnippetBackupError.invalidBackup
            }
        } else if envelope.passwordSlot != nil || envelope.recoverySlot != nil {
            throw EncryptedSnippetBackupError.invalidBackup
        }
        if envelope.version == 1 {
            guard envelope.kdf == legacyKDF, legacyIterations.contains(envelope.iterations),
                  envelope.salt.count == 32, envelope.memoryKiB == nil,
                  envelope.parallelism == nil, envelope.normalization == nil else {
                throw EncryptedSnippetBackupError.invalidBackup
            }
        } else {
            guard envelope.kdf == kdf, envelope.iterations == iterations,
                  envelope.salt.count == saltBytes,
                  envelope.memoryKiB == (envelope.version == 2 ? v2MemoryKiB : memoryKiB),
                  envelope.parallelism == 1, envelope.normalization == "NFC" else {
                throw EncryptedSnippetBackupError.invalidBackup
            }
        }
        return envelope
    }

    private static func open(_ envelope: Envelope, key: SymmetricKey) throws -> Data {
        let box = try AES.GCM.SealedBox(combined: envelope.sealed)
        return try AES.GCM.open(box, using: key, authenticating: envelope.authenticatedMetadata)
    }

    static func decrypt(using context: DecryptionContext) throws -> SnippetTransferDocument {
        for key in context.candidateKeys {
            try Task.checkCancellation()
            if let plaintext = try? open(context.envelope, key: key) {
                return try SnippetTransfer.decode(plaintext)
            }
        }
        throw EncryptedSnippetBackupError.authenticationFailed
    }

    static func read(from url: URL) throws -> Data {
        do {
            return try SnippetTransfer.readData(from: url, maximumBytes: maximumFileBytes)
        } catch SnippetTransferError.fileTooLarge {
            throw EncryptedSnippetBackupError.fileTooLarge
        }
    }

    static func write(data: Data, to url: URL) throws {
        guard data.count <= maximumFileBytes else {
            throw EncryptedSnippetBackupError.fileTooLarge
        }
        try Task.checkCancellation()
        try SnippetTransfer.writeData(data, to: url)
        guard let bytes = try? read(from: url), bytes == data else {
            throw EncryptedSnippetBackupError.verificationFailed
        }
    }

    private static func validatePasswordSize(_ password: String) throws {
        guard password.utf8.count <= maximumPasswordBytes else {
            throw EncryptedSnippetBackupError.passwordTooLong
        }
    }

    // Recovery is exclusively for machine-generated secrets. Ignore separators
    // when transcribing a key, but never change a password's spelling or spaces.
    private static func recoveryMaterial(_ secret: String) -> SymmetricKey? {
        guard (secretSymbols...maximumPasswordBytes).contains(secret.utf8.count) else { return nil }
        var symbols = Data(capacity: secretSymbols)
        defer { symbols.resetBytes(in: 0..<symbols.count) }
        for symbol in secret.utf8 {
            if [9, 10, 13, 32, 45].contains(symbol) { continue }
            guard symbols.count < secretSymbols, alphabet.contains(symbol) else { return nil }
            symbols.append(symbol)
        }
        guard symbols.count == secretSymbols else { return nil }
        return SymmetricKey(data: symbols)
    }

    private static func recoveryWrappingKey(_ material: SymmetricKey, salt: Data) -> SymmetricKey {
        HKDF<SHA512>.deriveKey(inputKeyMaterial: material, salt: salt,
                               info: Data(recoveryPurpose.utf8), outputByteCount: keyBytes)
    }

    private static func wrap(_ fileKey: Data, using key: SymmetricKey, metadata: Data) throws -> Data {
        // CryptoKit generates a separate random nonce for every slot and the payload.
        let box = try AES.GCM.seal(fileKey, using: key, authenticating: metadata)
        guard let combined = box.combined,
              try unwrap(combined, using: key, metadata: metadata) == SymmetricKey(data: fileKey) else {
            throw EncryptedSnippetBackupError.verificationFailed
        }
        return combined
    }

    private static func unwrap(_ slot: Data, using key: SymmetricKey, metadata: Data) throws -> SymmetricKey {
        guard let box = try? AES.GCM.SealedBox(combined: slot),
              var bytes = try? AES.GCM.open(box, using: key, authenticating: metadata) else {
            throw EncryptedSnippetBackupError.authenticationFailed
        }
        defer { bytes.resetBytes(in: 0..<bytes.count) }
        return SymmetricKey(data: bytes)
    }

    private static func deriveArgonKey(password: String, salt: Data, memoryKiB: Int) throws -> SymmetricKey {
        guard sodiumReady, salt.count == crypto_pwhash_argon2id_saltbytes() else {
            throw EncryptedSnippetBackupError.keyDerivationFailed
        }
        let normalized = password.precomposedStringWithCanonicalMapping
        try validatePasswordSize(normalized)
        var input = normalized.utf8CString
        var output = [UInt8](repeating: 0, count: keyBytes)
        defer {
            input.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) }
            output.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) }
        }
        let status = input.withUnsafeBufferPointer { passwordBuffer in
            salt.withUnsafeBytes { saltBuffer in
                output.withUnsafeMutableBufferPointer { keyBuffer in
                    crypto_pwhash_argon2id(
                        keyBuffer.baseAddress!, UInt64(keyBuffer.count),
                        passwordBuffer.baseAddress!, UInt64(passwordBuffer.count - 1),
                        saltBuffer.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        UInt64(iterations), memoryKiB * 1024, crypto_pwhash_argon2id_alg_argon2id13()
                    )
                }
            }
        }
        guard status == 0 else { throw EncryptedSnippetBackupError.keyDerivationFailed }
        return SymmetricKey(data: output)
    }

    private static func deriveLegacyKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        var passwordBytes = Array(password.utf8)
        // A non-null buffer also accommodates an empty password during restore.
        let passwordLength = passwordBytes.count
        passwordBytes.append(0)
        var derivedBytes = [UInt8](repeating: 0, count: 32)
        defer {
            passwordBytes.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) }
            derivedBytes.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) }
        }
        let status = passwordBytes.withUnsafeBytes { passwordBuffer in
            salt.withUnsafeBytes { saltBuffer in
                derivedBytes.withUnsafeMutableBytes { derivedBuffer in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBuffer.baseAddress!.assumingMemoryBound(to: Int8.self),
                        passwordLength,
                        saltBuffer.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        saltBuffer.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        derivedBuffer.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        derivedBuffer.count
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw EncryptedSnippetBackupError.encryptionFailed
        }
        return SymmetricKey(data: derivedBytes)
    }
}
