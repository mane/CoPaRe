import CryptoKit
import Foundation

/// A separate key for each record and purpose, even when one protected
/// Keychain root authorizes both the in-memory lock and the recovery journal.
/// The random 96-bit GCM nonce is also the public HKDF salt.
nonisolated enum LockKeyDerivation {
    static let currentVersion = 3
    static let snapshotMetadata = Data("CoPaRe locked session\n\(currentVersion)".utf8)
    static let checkpointMetadata = Data("CoPaRe pending user snippets\n\(currentVersion)".utf8)
    private static let vaultMetadata = Data("CoPaRe saved snippets\n\(currentVersion)".utf8)

    static func snapshotKey(from root: SymmetricKey, nonce: AES.GCM.Nonce) -> SymmetricKey {
        derive(root, nonce: nonce, info: snapshotMetadata)
    }

    static func checkpointKey(from root: SymmetricKey, nonce: AES.GCM.Nonce) -> SymmetricKey {
        derive(root, nonce: nonce, info: checkpointMetadata)
    }

    static func vaultKey(from root: SymmetricKey, nonce: AES.GCM.Nonce) -> SymmetricKey {
        derive(root, nonce: nonce, info: vaultMetadata)
    }

    private static func derive(_ root: SymmetricKey, nonce: AES.GCM.Nonce, info: Data) -> SymmetricKey {
        HKDF<SHA512>.deriveKey(
            inputKeyMaterial: root, salt: nonce.withUnsafeBytes { Data($0) },
            info: info, outputByteCount: 32
        )
    }

    /// Read-only compatibility with the two on-disk formats written by 1.6.
    static func legacyV2Key(from root: SymmetricKey, nonce: AES.GCM.Nonce, info: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: root, salt: nonce.withUnsafeBytes { Data($0) },
            info: info, outputByteCount: 32
        )
    }
}

nonisolated enum SnippetCheckpointError: LocalizedError, Equatable {
    case fileTooLarge
    case invalidCheckpoint
    case unsupportedVersion(Int)
    case authenticationFailed
    case readFailed
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .fileTooLarge:
            return "Pending snippet changes exceed the 64 MB recovery-file limit."
        case .invalidCheckpoint:
            return "The pending snippet recovery file is damaged."
        case let .unsupportedVersion(version):
            return "Pending snippet recovery version \(version) is not supported."
        case .authenticationFailed:
            return "Pending snippet changes could not be decrypted. The recovery file was kept."
        case .readFailed:
            return "Pending snippet changes could not be read."
        case .writeFailed:
            return "Pending snippet changes could not be saved safely."
        }
    }
}

/// Stores only pending user-authored snippets and deletion markers. The caller
/// supplies its authenticated lock key; captured clipboard history is excluded
/// by the record type and is never written to this recovery file.
nonisolated struct SnippetCheckpointStore: Sendable {
    struct Checkpoint: Codable, Equatable, Sendable {
        let records: [SnippetPersistenceRecord]
        let deletedIDs: Set<UUID>
    }

    private struct Header: Decodable {
        let version: Int
    }

    private struct Envelope: Codable {
        let version: Int
        let sealed: Data
    }

    static let maximumFileBytes = 64_000_000
    private static let legacyMetadata = Data("CoPaRe pending user snippets\n1".utf8)
    private static let v2Metadata = Data("CoPaRe pending user snippets\n2".utf8)
    let fileURL: URL

    init(fileURL: URL? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.fileURL = fileURL ?? appSupport
            .appendingPathComponent("CoPaRe", isDirectory: true)
            .appendingPathComponent("snippets-pending.json", isDirectory: false)
    }

    var exists: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

    func save(records: [SnippetPersistenceRecord], deletedIDs: Set<UUID>, using key: SymmetricKey) throws {
        do {
            let checkpoint = Checkpoint(records: records, deletedIDs: deletedIDs)
            let plaintext = try JSONEncoder().encode(checkpoint)
            guard plaintext.count <= Self.maximumFileBytes else {
                throw SnippetCheckpointError.fileTooLarge
            }
            let nonce = AES.GCM.Nonce()
            let checkpointKey = LockKeyDerivation.checkpointKey(from: key, nonce: nonce)
            let sealedBox = try AES.GCM.seal(
                plaintext, using: checkpointKey, nonce: nonce,
                authenticating: LockKeyDerivation.checkpointMetadata
            )
            guard let sealed = sealedBox.combined else {
                throw SnippetCheckpointError.writeFailed
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes]
            let data = try encoder.encode(Envelope(version: LockKeyDerivation.currentVersion, sealed: sealed))
            guard data.count <= Self.maximumFileBytes else {
                throw SnippetCheckpointError.fileTooLarge
            }
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try SnippetTransfer.writeData(data, to: fileURL)
        } catch let error as SnippetCheckpointError {
            throw error
        } catch {
            throw SnippetCheckpointError.writeFailed
        }
    }

    func load(using key: SymmetricKey) throws -> Checkpoint? {
        guard exists else { return nil }
        let data: Data
        do {
            data = try SnippetTransfer.readData(from: fileURL, maximumBytes: Self.maximumFileBytes)
        } catch SnippetTransferError.fileTooLarge {
            throw SnippetCheckpointError.fileTooLarge
        } catch {
            throw SnippetCheckpointError.readFailed
        }

        let envelope: Envelope
        do {
            let decoder = JSONDecoder()
            let header = try decoder.decode(Header.self, from: data)
            guard [1, 2, LockKeyDerivation.currentVersion].contains(header.version) else {
                throw SnippetCheckpointError.unsupportedVersion(header.version)
            }
            envelope = try decoder.decode(Envelope.self, from: data)
            guard envelope.sealed.count >= 28 else {
                throw SnippetCheckpointError.invalidCheckpoint
            }
        } catch let error as SnippetCheckpointError {
            throw error
        } catch {
            throw SnippetCheckpointError.invalidCheckpoint
        }

        let plaintext: Data
        do {
            let sealed = try AES.GCM.SealedBox(combined: envelope.sealed)
            if envelope.version == 1 {
                plaintext = try AES.GCM.open(sealed, using: key, authenticating: Self.legacyMetadata)
            } else if envelope.version == 2 {
                let checkpointKey = LockKeyDerivation.legacyV2Key(from: key, nonce: sealed.nonce, info: Self.v2Metadata)
                plaintext = try AES.GCM.open(sealed, using: checkpointKey, authenticating: Self.v2Metadata)
            } else {
                let checkpointKey = LockKeyDerivation.checkpointKey(from: key, nonce: sealed.nonce)
                plaintext = try AES.GCM.open(
                    sealed, using: checkpointKey, authenticating: LockKeyDerivation.checkpointMetadata
                )
            }
        } catch {
            throw SnippetCheckpointError.authenticationFailed
        }
        do {
            return try JSONDecoder().decode(Checkpoint.self, from: plaintext)
        } catch {
            throw SnippetCheckpointError.invalidCheckpoint
        }
    }

    func clear() throws {
        try SnippetTransfer.removeFileIfPresent(at: fileURL)
    }
}
