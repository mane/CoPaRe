import CryptoKit
import Foundation
import LocalAuthentication
import OSLog

/// Keeps vault encryption real while allowing isolated storage and key material in tests.
nonisolated struct SnippetKeyOperations: Sendable {
    let read: @Sendable (String, Bool, LAContext?, KeychainKeyProvider.Location) throws -> SymmetricKey?
    let loadOrCreate: @Sendable (String, Bool, LAContext?) throws -> SymmetricKey
    let delete: @Sendable (String, Bool) throws -> Void

    static let keychain = SnippetKeyOperations(
        read: { service, protected, context, location in
            try KeychainKeyProvider(service: service, requiresUserPresence: protected)
                .readKey(at: location, authenticationContext: context)
        },
        loadOrCreate: { service, protected, context in
            try KeychainKeyProvider(service: service, requiresUserPresence: protected)
                .loadOrCreateKey(authenticationContext: context)
        },
        delete: { service, protected in
            try KeychainKeyProvider(service: service, requiresUserPresence: protected).deleteKey()
        }
    )
}

nonisolated struct SnippetPersistenceRecord: Codable, Equatable, Sendable {
    let id: UUID
    let preview: String
    let body: String
    let createdAt: Date
    let updatedAt: Date
    let pinnedAt: Date?
    let tags: [String]

    nonisolated var digest: String {
        let normalizedTags = ClipboardHistoryItem.normalizedTags(tags)
        let value = "snippet:\(preview)\n\(body)\n\(normalizedTags.joined(separator: ","))"
        let hash = SHA256.hash(data: Data(value.utf8))
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}

actor SnippetStore {
    private struct Envelope: Codable {
        let version: Int
        let keyService: String?
        let nonce: Data
        let ciphertext: Data
        let tag: Data
        let savedAt: Date
    }

    private struct PersistedSnippet: Codable {
        let id: UUID
        let preview: String
        let body: String
        let createdAt: Date
        let updatedAt: Date
        let pinnedAt: Date?
        let tags: [String]

        private enum CodingKeys: String, CodingKey {
            case id
            case preview
            case body
            case createdAt
            case updatedAt
            case pinnedAt
            case tags
        }

        init(
            id: UUID,
            preview: String,
            body: String,
            createdAt: Date,
            updatedAt: Date,
            pinnedAt: Date?,
            tags: [String]
        ) {
            self.id = id
            self.preview = preview
            self.body = body
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.pinnedAt = pinnedAt
            self.tags = ClipboardHistoryItem.normalizedTags(tags)
        }

        init(record: SnippetPersistenceRecord) {
            self.init(
                id: record.id,
                preview: record.preview,
                body: record.body,
                createdAt: record.createdAt,
                updatedAt: record.updatedAt,
                pinnedAt: record.pinnedAt,
                tags: record.tags
            )
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            preview = try container.decode(String.self, forKey: .preview)
            body = try container.decode(String.self, forKey: .body)
            createdAt = try container.decode(Date.self, forKey: .createdAt)
            updatedAt = try container.decode(Date.self, forKey: .updatedAt)
            pinnedAt = try container.decodeIfPresent(Date.self, forKey: .pinnedAt)
            tags = ClipboardHistoryItem.normalizedTags(try container.decodeIfPresent([String].self, forKey: .tags) ?? [])
        }

        var record: SnippetPersistenceRecord {
            SnippetPersistenceRecord(
                id: id,
                preview: preview,
                body: body,
                createdAt: createdAt,
                updatedAt: updatedAt,
                pinnedAt: pinnedAt,
                tags: tags
            )
        }
    }

    // Keep old services separate until the replacement archive has been
    // authenticated. Clearing a vault always attempts every generation.
    private enum KeyService: String, CaseIterable {
        case regularV1 = "io.copare.app.snippets"
        case protectedV1 = "io.copare.app.snippets.protected"
        case regularV2 = "io.copare.app.snippets.v2"
        case protectedV2 = "io.copare.app.snippets.protected.v2"
        case regular = "io.copare.app.snippets.v3"
        case protected = "io.copare.app.snippets.protected.v3"

        var requiresPresence: Bool {
            switch self {
            case .protectedV1, .protectedV2, .protected: true
            case .regularV1, .regularV2, .regular: false
            }
        }

        var version: Int {
            switch self {
            case .regularV1, .protectedV1: 1
            case .regularV2, .protectedV2: 2
            case .regular, .protected: LockKeyDerivation.currentVersion
            }
        }
    }

    private struct OpenVault {
        let records: [SnippetPersistenceRecord]
        let service: KeyService
        let key: SymmetricKey
    }

    private enum VaultError: Error { case invalidEnvelope, unavailableKey, verificationFailed }

    nonisolated static let maximumFileBytes = 64_000_000
    private(set) var requiresMigration = false

    private let fileManager: FileManager
    private let fileURL: URL
    private let keyOperations: SnippetKeyOperations
    private let migrationReadback: SnippetTransfer.StagedReader
    private let logger = Logger(subsystem: "io.copare.app", category: "snippets")
    private var operationGeneration = 0

    init(
        fileManager: FileManager = .default,
        fileURL: URL? = nil,
        keyOperations: SnippetKeyOperations = .keychain,
        migrationReadback: @escaping SnippetTransfer.StagedReader = { try SnippetTransfer.readData(from: $0, maximumBytes: $1) }
    ) {
        self.fileManager = fileManager
        self.keyOperations = keyOperations
        self.migrationReadback = migrationReadback

        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let directory = appSupport.appendingPathComponent("CoPaRe", isDirectory: true)
        self.fileURL = fileURL ?? directory.appendingPathComponent("snippets.json", isDirectory: false)
    }

    func hasSavedSnippets() -> Bool {
        fileManager.fileExists(atPath: fileURL.path)
    }

    // A preference reset must not bypass authentication for a destructive action.
    // The header alone is untrusted. Only an authenticated regular vault
    // permits deletion without an additional challenge.
    func requiresAuthenticationForDeletion() -> Bool {
        guard hasSavedSnippets() else { return false }
        do {
            let data = try SnippetTransfer.readData(from: fileURL, maximumBytes: Self.maximumFileBytes)
            _ = try decodeVault(data) { service, location in
                guard !service.requiresPresence else { throw VaultError.unavailableKey }
                return try keyOperations.read(service.rawValue, false, nil, location)
            }
            return false
        } catch {
            return true
        }
    }

    func loadSnippets(authenticationContext: LAContext? = nil) -> [ClipboardHistoryItem]? {
        guard let records = loadSnippetRecords(authenticationContext: authenticationContext) else {
            return nil
        }

        var items: [ClipboardHistoryItem] = []
        items.reserveCapacity(records.count)
        for record in records {
            guard let item = makeHistoryItem(from: record) else {
                logger.error("Failed to convert a persisted snippet into encrypted runtime state")
                return nil
            }
            items.append(item)
        }
        return items
    }

    func loadSnippetRecords(authenticationContext: LAContext? = nil) -> [SnippetPersistenceRecord]? {
        do {
            let vault = try openVault(authenticationContext: authenticationContext)
            requiresMigration = vault.map { $0.service.version < LockKeyDerivation.currentVersion } ?? false
            return vault?.records ?? []
        } catch {
            logger.error("Could not authenticate or decode the saved snippet vault")
            return nil
        }
    }

    private func openVault(authenticationContext: LAContext?) throws -> OpenVault? {
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
        let storedData = try SnippetTransfer.readData(from: fileURL, maximumBytes: Self.maximumFileBytes)
        return try decodeVault(storedData) { service, location in
            try keyOperations.read(service.rawValue, service.requiresPresence, authenticationContext, location)
        }
    }

    private func decodeVault(
        _ storedData: Data,
        readKey: (KeyService, KeychainKeyProvider.Location) throws -> SymmetricKey?
    ) throws -> OpenVault {
        let envelope = try JSONDecoder().decode(Envelope.self, from: storedData)
        let rawService = envelope.keyService ?? KeyService.regularV1.rawValue
        guard let service = KeyService(rawValue: rawService),
              service.version == envelope.version,
              envelope.nonce.count == 12, envelope.tag.count == 16 else {
            throw VaultError.invalidEnvelope
        }

        let box = try AES.GCM.SealedBox(
            nonce: AES.GCM.Nonce(data: envelope.nonce),
            ciphertext: envelope.ciphertext,
            tag: envelope.tag
        )
        // Old installs can have two different keys if preferences were reset.
        // Never mutate either store while trying to authenticate those files.
        let locations: [KeychainKeyProvider.Location] = service.version == 1 ? [.dataProtection, .legacy] : [.dataProtection]
        for location in locations {
            guard let root = try readKey(service, location) else { continue }
            let plaintext: Data
            if service.version == 1 {
                do {
                    plaintext = try AES.GCM.open(box, using: root)
                } catch CryptoKitError.authenticationFailure {
                    continue
                }
            } else {
                let metadata = Self.authenticatedMetadata(service: service, savedAt: envelope.savedAt)
                let key = service.version == 2
                    ? LockKeyDerivation.legacyV2Key(from: root, nonce: box.nonce, info: Data("CoPaRe saved snippets\n2".utf8))
                    : LockKeyDerivation.vaultKey(from: root, nonce: box.nonce)
                plaintext = try AES.GCM.open(box, using: key, authenticating: metadata)
            }
            let snippets = try JSONDecoder().decode([PersistedSnippet].self, from: plaintext)
            return OpenVault(records: snippets.map(\.record), service: service, key: root)
        }
        throw VaultError.unavailableKey
    }

    private static func authenticatedMetadata(service: KeyService, savedAt: Date) -> Data {
        // The reference date's IEEE 754 bit pattern is independent of locale,
        // time zone and the JSON encoder's numeric formatting choices.
        Data("CoPaRe snippet vault\n\(service.version)\nAES-256-GCM\n\(service.rawValue)\n\(savedAt.timeIntervalSinceReferenceDate.bitPattern)".utf8)
    }

    @discardableResult
    func saveSnippets(
        _ records: [SnippetPersistenceRecord],
        requireUserPresence: Bool,
        generation: Int,
        authenticationContext: LAContext? = nil,
        allowProtectionDowngrade: Bool = false
    ) -> Bool {
        guard generation > operationGeneration else { return false }
        operationGeneration = generation

        do {
            try ensureStorageDirectory()
            // Never replace an existing vault when Keychain is unavailable or
            // the stored bytes cannot be authenticated, even on an empty save.
            let previous = try openVault(authenticationContext: authenticationContext)
            // A reset of preferences must never silently remove protection
            // from an already-protected vault.
            guard previous?.service.requiresPresence != true || requireUserPresence || allowProtectionDowngrade else {
                return false
            }
            if records.isEmpty {
                try SnippetTransfer.removeFileIfPresent(at: fileURL)
                requiresMigration = false
                return deleteAllSnippetKeys()
            }

            let service: KeyService = requireUserPresence ? .protected : .regular
            let root: SymmetricKey
            if let previous, previous.service == service {
                root = previous.key
            } else {
                root = try keyOperations.loadOrCreate(service.rawValue, requireUserPresence, authenticationContext)
            }
            let snippets = records.map(PersistedSnippet.init(record:))
            let payload = try JSONEncoder().encode(snippets)
            guard payload.count <= Self.maximumFileBytes else { throw SnippetTransferError.fileTooLarge }
            let savedAt = Date()
            let metadata = Self.authenticatedMetadata(service: service, savedAt: savedAt)
            let nonce = AES.GCM.Nonce()
            let key = LockKeyDerivation.vaultKey(from: root, nonce: nonce)
            let sealed = try AES.GCM.seal(payload, using: key, nonce: nonce, authenticating: metadata)
            let envelope = Envelope(
                version: service.version,
                keyService: service.rawValue,
                nonce: nonce.withUnsafeBytes { Data($0) },
                ciphertext: sealed.ciphertext,
                tag: sealed.tag,
                savedAt: savedAt
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes]
            let data = try encoder.encode(envelope)
            guard data.count <= Self.maximumFileBytes else { throw SnippetTransferError.fileTooLarge }
            let migrating = previous.map { $0.service != service } ?? false
            if migrating {
                // The provider has already confirmed custody of the new root.
                // Authenticate and decode the replacement *before* committing it.
                // A second Keychain prompt after rename could leave the manager
                // reporting an aborted migration despite the changed file.
                let verified = try decodeVault(data) { _, _ in root }
                guard verified.service == service, verified.records == snippets.map(\.record) else {
                    throw VaultError.verificationFailed
                }
            }
            // Only commit a verified replacement. A failed readback leaves the
            // old protection class, keys and recovery checkpoint usable.
            try SnippetTransfer.writeData(data, to: fileURL, verifyingWith: migrating ? migrationReadback : nil)
            requiresMigration = false

            if migrating {
                // The verified inode is committed. Check the destination again
                // solely to avoid retiring keys if another writer replaced it.
                let committed = try? SnippetTransfer.readData(from: fileURL, maximumBytes: Self.maximumFileBytes)
                if committed != data || !deleteAllSnippetKeys(except: service) {
                    logger.error("Previous snippet key cleanup was incomplete after migration")
                }
            }
            return true
        } catch {
            logger.error("Could not safely save the encrypted snippet vault")
            return false
        }
    }

    @discardableResult
    func clearSnippetsFile(generation: Int) -> Bool {
        guard generation > operationGeneration else {
            return false
        }
        operationGeneration = generation

        var succeeded = true

        do {
            try SnippetTransfer.removeFileIfPresent(at: fileURL)
        } catch {
            logger.error("Failed to clear snippets file: \(error.localizedDescription, privacy: .private)")
            succeeded = false
        }

        let keysDeleted = deleteAllSnippetKeys()
        requiresMigration = false
        return succeeded && keysDeleted
    }

    private func makeHistoryItem(from snippet: SnippetPersistenceRecord) -> ClipboardHistoryItem? {
        let payload = ClipboardItemPayload(
            plainText: snippet.body,
            imagePNGData: nil,
            filePaths: nil
        )

        guard let runtimePayload = try? EncryptedClipboardPayload.seal(payload) else {
            return nil
        }

        let searchTerms = ([snippet.preview] + snippet.tags.map { "#\($0)" })
            .joined(separator: " ")
            .condensingWhitespace()

        return ClipboardHistoryItem(
            id: snippet.id,
            type: .text,
            createdAt: snippet.createdAt,
            updatedAt: snippet.updatedAt,
            pinnedAt: snippet.pinnedAt,
            expiresAt: nil,
            preview: snippet.preview,
            searchIndex: String(searchTerms.prefix(160)),
            thumbnailPNGData: nil,
            encryptedPayload: runtimePayload,
            digest: snippet.digest,
            byteSize: Data(snippet.body.utf8).count,
            origin: .snippet,
            captureCount: 1,
            sourceBundleIdentifier: nil,
            allowsWebSearch: ClipboardHistoryItem.allowsWebSearch(for: snippet.body),
            tags: snippet.tags
        )
    }

    private func ensureStorageDirectory() throws {
        let directory = fileURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
    }

    private func deleteAllSnippetKeys(except retained: KeyService? = nil) -> Bool {
        var succeeded = true
        for service in KeyService.allCases where service != retained {
            if !deleteSnippetKeyIfPresent(service: service) {
                succeeded = false
            }
        }
        return succeeded
    }

    private func deleteSnippetKeyIfPresent(service: KeyService) -> Bool {
        do {
            try keyOperations.delete(service.rawValue, service.requiresPresence)
            return true
        } catch {
            logger.error("Failed to delete snippet encryption key for \(service.rawValue, privacy: .private): \(error.localizedDescription, privacy: .private)")
            return false
        }
    }
}
