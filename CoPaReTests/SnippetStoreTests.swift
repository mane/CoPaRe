import AppKit
import CryptoKit
import Foundation
import Testing
@testable import CoPaRe

@MainActor
struct SnippetStoreTests {
    private func record(body: String = "vault-only regression content") -> SnippetPersistenceRecord {
        SnippetPersistenceRecord(
            id: UUID(), preview: "Fixture", body: body,
            createdAt: Date(timeIntervalSince1970: 1_000),
            updatedAt: Date(timeIntervalSince1970: 2_000),
            pinnedAt: Date(timeIntervalSince1970: 1_500), tags: ["test", "vault"]
        )
    }

    @Test(arguments: [false, true])
    func encryptedVaultRoundTripsAcrossStoreInstances(requireUserPresence: Bool) async throws {
        let fixture = try IsolatedClipboardFixture()
        let original = record()
        #expect(await fixture.store.saveSnippets([original], requireUserPresence: requireUserPresence, generation: 1))

        let bytes = try Data(contentsOf: fixture.fileURL)
        #expect(!String(decoding: bytes, as: UTF8.self).contains(original.body))
        let permissions = try FileManager.default.attributesOfItem(atPath: fixture.fileURL.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)

        let reopened = SnippetStore(fileURL: fixture.fileURL, keyOperations: fixture.keys.operations)
        #expect(await reopened.loadSnippetRecords() == [original])
        let items = try #require(await reopened.loadSnippets())
        #expect(items.count == 1)
        #expect(items.first?.id == original.id)
        #expect(items.first?.decryptedPayload()?.plainText == original.body)
        #expect(items.first?.isSnippet == true)
        #expect(items.first?.isPinned == true)
        #expect(items.first?.tags == original.tags)
    }

    @Test(arguments: ["ciphertext", "tag"])
    func tamperingFailsAuthentication(field: String) async throws {
        let fixture = try IsolatedClipboardFixture()
        #expect(await fixture.store.saveSnippets([record()], requireUserPresence: false, generation: 1))
        var envelope = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: fixture.fileURL)) as? [String: Any])
        let encoded = try #require(envelope[field] as? String)
        var bytes = try #require(Data(base64Encoded: encoded))
        bytes[bytes.startIndex] ^= 1
        envelope[field] = bytes.base64EncodedString()
        try JSONSerialization.data(withJSONObject: envelope).write(to: fixture.fileURL)

        #expect(await fixture.store.loadSnippetRecords() == nil)
        #expect(await fixture.store.hasSavedSnippets())
    }

    @Test func rejectsUnknownVersionAndKeyServiceBeforeLookingUpKeys() async throws {
        let fixture = try IsolatedClipboardFixture()
        #expect(await fixture.store.saveSnippets([record()], requireUserPresence: false, generation: 1))
        let original = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: fixture.fileURL)) as? [String: Any])
        let priorLookups = fixture.keys.loadCount

        var unsupportedVersion = original
        unsupportedVersion["version"] = 99
        try JSONSerialization.data(withJSONObject: unsupportedVersion).write(to: fixture.fileURL)
        #expect(await fixture.store.loadSnippetRecords() == nil)
        #expect(fixture.keys.loadCount == priorLookups)

        var unknownService = original
        unknownService["keyService"] = "io.example.unrelated-key"
        try JSONSerialization.data(withJSONObject: unknownService).write(to: fixture.fileURL)
        #expect(await fixture.store.loadSnippetRecords() == nil)
        #expect(fixture.keys.loadCount == priorLookups)
    }

    @Test func staleOperationsCannotOverwriteOrResurrectDeletedVault() async throws {
        let fixture = try IsolatedClipboardFixture()
        let current = record(body: "current generation")
        let stale = record(body: "stale generation")
        #expect(await fixture.store.saveSnippets([current], requireUserPresence: false, generation: 3))
        #expect(await !fixture.store.saveSnippets([stale], requireUserPresence: false, generation: 2))
        #expect(await !fixture.store.clearSnippetsFile(generation: 3))
        #expect(await fixture.store.loadSnippetRecords() == [current])
        #expect(await fixture.store.clearSnippetsFile(generation: 4))
        #expect(await !fixture.store.saveSnippets([stale], requireUserPresence: false, generation: 3))
        #expect(await !fixture.store.hasSavedSnippets())
        #expect(fixture.keys.keyCount == 0)
    }

    @Test func changingProtectionRetiresOldKeysAndEmptySaveClearsTheRest() async throws {
        let fixture = try IsolatedClipboardFixture()
        let original = record()
        #expect(await fixture.store.saveSnippets([original], requireUserPresence: false, generation: 1))
        #expect(await fixture.store.saveSnippets([original], requireUserPresence: true, generation: 2))
        #expect(fixture.keys.keyCount == 1)
        #expect(try fixture.keys.read("io.copare.app.snippets.v3", at: .dataProtection) == nil)
        #expect(await fixture.store.loadSnippetRecords() == [original])

        #expect(await fixture.store.saveSnippets([], requireUserPresence: true, generation: 3))
        #expect(await !fixture.store.hasSavedSnippets())
        #expect(fixture.keys.keyCount == 0)
    }

    @Test func failedKeyAccessPreservesPreviouslyWrittenVault() async throws {
        let fixture = try IsolatedClipboardFixture()
        let original = record()
        #expect(await fixture.store.saveSnippets([original], requireUserPresence: false, generation: 1))
        let originalBytes = try Data(contentsOf: fixture.fileURL)
        fixture.keys.failLoading(true)

        #expect(await !fixture.store.saveSnippets([record(body: "replacement")], requireUserPresence: false, generation: 2))
        #expect(try Data(contentsOf: fixture.fileURL) == originalBytes)
        #expect(await fixture.store.loadSnippetRecords() == nil)
        fixture.keys.failLoading(false)
        #expect(await fixture.store.loadSnippetRecords() == [original])
    }

    @Test func cleanupNeverDeletesDirectoriesInPlaceOfStorageFiles() async throws {
        let fixture = try IsolatedClipboardFixture()
        let checkpointURL = fixture.directory.appendingPathComponent("pending.json")
        let checkpoint = SnippetCheckpointStore(fileURL: checkpointURL)
        for url in [fixture.fileURL, checkpointURL] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data([42]).write(to: url.appendingPathComponent("keep"))
        }
        #expect(await !fixture.store.clearSnippetsFile(generation: 1))
        #expect(throws: POSIXError.self) { try checkpoint.clear() }
        for url in [fixture.fileURL, checkpointURL] {
            #expect(try Data(contentsOf: url.appendingPathComponent("keep")) == Data([42]))
        }
    }

    @Test func cleanupReportsKeyFailureAndCanBeRetried() async throws {
        let fixture = try IsolatedClipboardFixture()
        #expect(await fixture.store.saveSnippets([record()], requireUserPresence: false, generation: 1))
        fixture.keys.failDeletion(true)
        #expect(await !fixture.store.clearSnippetsFile(generation: 2))
        #expect(await !fixture.store.hasSavedSnippets())
        #expect(fixture.keys.keyCount == 1)

        fixture.keys.failDeletion(false)
        #expect(await fixture.store.clearSnippetsFile(generation: 3))
        #expect(fixture.keys.keyCount == 0)
    }

    private func v1Archive(_ original: SnippetPersistenceRecord, key: SymmetricKey, service: String?) throws -> Data {
        // Old vault format: raw AES-GCM, no authenticated header, default
        // JSONEncoder dates, and no keyService for the earliest releases.
        let sealed = try AES.GCM.seal(JSONEncoder().encode([original]), using: key)
        var envelope: [String: Any] = [
            "version": 1, "savedAt": 1000.0,
            "nonce": sealed.nonce.withUnsafeBytes { Data($0) }.base64EncodedString(),
            "ciphertext": sealed.ciphertext.base64EncodedString(),
            "tag": sealed.tag.base64EncodedString()
        ]
        envelope["keyService"] = service
        return try JSONSerialization.data(withJSONObject: envelope)
    }

    // Independent encoder for the 1.6 vault. Preserve its exact purpose,
    // timestamp representation and HKDF-SHA-256 even as the writer evolves.
    private func v2Archive(_ original: SnippetPersistenceRecord, root: SymmetricKey, service: String) throws -> Data {
        let savedAt = 123456789.5
        let nonce = AES.GCM.Nonce()
        let salt = nonce.withUnsafeBytes { Data($0) }
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: root, salt: salt, info: Data("CoPaRe saved snippets\n2".utf8), outputByteCount: 32
        )
        let aad = Data("CoPaRe snippet vault\n2\nAES-256-GCM\n\(service)\n\(savedAt.bitPattern)".utf8)
        let sealed = try AES.GCM.seal(JSONEncoder().encode([original]), using: key, nonce: nonce, authenticating: aad)
        return try JSONSerialization.data(withJSONObject: [
            "version": 2, "keyService": service, "savedAt": savedAt,
            "nonce": salt.base64EncodedString(), "ciphertext": sealed.ciphertext.base64EncodedString(),
            "tag": sealed.tag.base64EncodedString()
        ])
    }

    @Test(arguments: [false, true])
    func v2VaultRotatesRootAndPreservesProtectionAndContents(protected: Bool) async throws {
        let f = try IsolatedClipboardFixture()
        let base = protected ? "io.copare.app.snippets.protected" : "io.copare.app.snippets"
        let oldRoot = SymmetricKey(size: .bits256)
        let original = record(body: "  Long-lived snippet 🗃️\nČé\n")
        let bytes = try v2Archive(original, root: oldRoot, service: base + ".v2")
        try bytes.write(to: f.fileURL)
        f.keys.install(oldRoot, for: base + ".v2")
        #expect(await f.store.requiresAuthenticationForDeletion() == protected)
        #expect(await f.store.loadSnippetRecords() == [original])
        #expect(await f.store.requiresMigration)
        if protected {
            #expect(await !f.store.saveSnippets([original], requireUserPresence: false, generation: 1))
        }
        #expect(try Data(contentsOf: f.fileURL) == bytes)
        #expect(f.keys.keyCount == 1)
        try #require(await f.store.saveSnippets([original], requireUserPresence: protected, generation: 2))
        #expect(try f.keys.read(base + ".v2", at: .dataProtection) == nil)
        let newRoot = try #require(try f.keys.read(base + ".v3", at: .dataProtection))
        #expect(newRoot != oldRoot)
        #expect(f.keys.keyCount == 1)
        let restarted = SnippetStore(fileURL: f.fileURL, keyOperations: f.keys.operations)
        #expect(await restarted.loadSnippetRecords() == [original])
        #expect(await !restarted.requiresMigration)
        #expect(await restarted.requiresAuthenticationForDeletion() == protected)

        struct Archive: Decodable {
            let version: Int
            let keyService: String
            let savedAt: Date
            let nonce, ciphertext, tag: Data
        }
        let archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: f.fileURL))
        #expect(archive.version == 3)
        #expect(archive.keyService == base + ".v3")
        let nonce = try AES.GCM.Nonce(data: archive.nonce)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: archive.ciphertext, tag: archive.tag)
        let aad = Data("CoPaRe snippet vault\n3\nAES-256-GCM\n\(base).v3\n\(archive.savedAt.timeIntervalSinceReferenceDate.bitPattern)".utf8)
        let derived = HKDF<SHA512>.deriveKey(
            inputKeyMaterial: newRoot, salt: archive.nonce, info: Data("CoPaRe saved snippets\n3".utf8), outputByteCount: 32
        )
        let plaintext = try AES.GCM.open(box, using: derived, authenticating: aad)
        #expect(try JSONDecoder().decode([SnippetPersistenceRecord].self, from: plaintext) == [original])
    }

    @Test func failedRotationPreservesTheOldVaultAndItsKeyForRetry() async throws {
        let f = try IsolatedClipboardFixture()
        let service = "io.copare.app.snippets.protected.v2"
        let oldRoot = SymmetricKey(size: .bits256)
        let original = record()
        let bytes = try v2Archive(original, root: oldRoot, service: service)
        try bytes.write(to: f.fileURL)
        f.keys.install(oldRoot, for: service)
        let ops = SnippetKeyOperations(
            read: f.keys.operations.read,
            loadOrCreate: { _, _, _ in throw InMemorySnippetKeys.Failure.injected },
            delete: f.keys.operations.delete
        )
        let store = SnippetStore(fileURL: f.fileURL, keyOperations: ops)
        #expect(await store.loadSnippetRecords() == [original])
        #expect(await !store.saveSnippets([original], requireUserPresence: true, generation: 1))
        #expect(try Data(contentsOf: f.fileURL) == bytes)
        #expect(try f.keys.read(service, at: .dataProtection) == oldRoot)
        #expect(await store.requiresMigration)
        #expect(await f.store.loadSnippetRecords() == [original])
        #expect(await f.store.saveSnippets([original], requireUserPresence: true, generation: 1))
        #expect(await !f.store.requiresMigration)
    }

    private func manager(
        _ f: IsolatedClipboardFixture, readback: @escaping SnippetTransfer.StagedReader
    ) -> ClipboardManager {
        let key = f.snapshotKey
        let store = SnippetStore(fileURL: f.fileURL, keyOperations: f.keys.operations, migrationReadback: readback)
        return ClipboardManager(
            settings: f.settings, snippetStore: store, checkpointStore: f.checkpointStore,
            captureService: f.captureService, startsAutomatically: false,
            lockSnapshotKeyLoader: { _ in key }, lockSnapshotKeyDeleter: {},
            authenticateForAction: { _, _ in true }, authenticateForUnlock: { _ in true }, rotateSessionKey: {}
        )
    }

    private func waitForSaveFailure(_ manager: ClipboardManager) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline, manager.lockFailureMessage == nil || manager.isVaultTransitioning {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(manager.lockFailureMessage != nil)
        try #require(!manager.isVaultTransitioning)
    }

    @Test func failedMigrationReadbackPreservesCheckpointAndTombstonesAcrossRestart() async throws {
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: true)
        let service = "io.copare.app.snippets.protected.v2"
        let root = SymmetricKey(size: .bits256)
        let removed = record()
        let pending = record(body: "pending change")
        let bytes = try v2Archive(removed, root: root, service: service)
        try bytes.write(to: f.fileURL)
        f.keys.install(root, for: service)
        try f.checkpointStore.save(records: [pending], deletedIDs: [removed.id], using: f.snapshotKey)
        let failing = manager(f) { _, _ in throw SnippetTransferError.readFailed }
        await failing.unlock()
        try await waitForSaveFailure(failing)
        #expect(try Data(contentsOf: f.fileURL) == bytes)
        #expect(try f.keys.read(service, at: .dataProtection) == root)
        let recovery = try #require(try f.checkpointStore.load(using: f.snapshotKey))
        #expect(recovery.records == [pending])
        #expect(recovery.deletedIDs == [removed.id])

        // The original fixture manager has never unlocked and reads only disk state.
        await f.manager.unlock()
        try await f.waitForVaultSave()
        #expect(await f.store.loadSnippetRecords() == [pending])
        #expect(try f.keys.read(service, at: .dataProtection) == nil)
    }

    @Test(arguments: [false, true])
    func mismatchedMigrationReadbackLeavesProtectionUnchanged(protected: Bool) async throws {
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: protected)
        let original = record()
        try #require(await f.store.saveSnippets([original], requireUserPresence: protected, generation: 1))
        let bytes = try Data(contentsOf: f.fileURL)
        let failing = manager(f) { handle, size in
            var data = try SnippetTransfer.readData(from: handle, maximumBytes: size)
            guard !data.isEmpty else { throw SnippetTransferError.readFailed }
            data[data.startIndex] ^= 1
            return data
        }
        if protected { await failing.unlock() }
        await failing.setLockProtection(!protected)
        try await waitForSaveFailure(failing)
        #expect(f.settings.lockProtectionEnabled == protected)
        #expect(!failing.isLocked)
        #expect(try Data(contentsOf: f.fileURL) == bytes)
        #expect(await f.store.requiresAuthenticationForDeletion() == protected)
        #expect(await f.store.loadSnippetRecords() == [original])
    }

    @Test func secureWipeRemovesEveryVaultKeyGenerationAndProtectionClass() async throws {
        let f = try IsolatedClipboardFixture()
        for service in ["io.copare.app.snippets", "io.copare.app.snippets.protected"] {
            for suffix in ["", ".v2", ".v3"] {
                for location in [KeychainKeyProvider.Location.legacy, .dataProtection] {
                    f.keys.install(SymmetricKey(size: .bits256), for: service + suffix, at: location)
                }
            }
        }
        #expect(f.keys.keyCount == 12)
        #expect(await f.store.clearSnippetsFile(generation: 1))
        #expect(f.keys.keyCount == 0)
    }

    @Test(arguments: [false, true])
    func legacyVaultWithConflictingKeysMigratesAfterAuthenticatedRead(protected: Bool) async throws {
        let f = try IsolatedClipboardFixture()
        let service = protected ? "io.copare.app.snippets.protected" : "io.copare.app.snippets"
        let legacy = SymmetricKey(size: .bits256)
        let modern = SymmetricKey(size: .bits256)
        let original = record()
        let bytes = try v1Archive(original, key: legacy, service: protected ? service : nil)
        try bytes.write(to: f.fileURL)
        f.keys.install(modern, for: service)
        f.keys.install(legacy, for: service, at: .legacy)

        #expect(await f.store.loadSnippetRecords() == [original])
        #expect(await f.store.requiresMigration)
        #expect(try f.keys.read(service, at: .dataProtection) == modern)
        #expect(try f.keys.read(service, at: .legacy) == legacy)
        #expect(try Data(contentsOf: f.fileURL) == bytes)
        #expect(await f.store.saveSnippets([original], requireUserPresence: protected, generation: 1))
        #expect(await !f.store.requiresMigration)
        #expect(f.keys.keyCount == 1)
        #expect(try f.keys.read(service, at: .legacy) == nil)
        let restarted = SnippetStore(fileURL: f.fileURL, keyOperations: f.keys.operations)
        #expect(await restarted.loadSnippetRecords() == [original])
        let updated = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: f.fileURL)) as? [String: Any])
        #expect(updated["version"] as? Int == 3)
        #expect(updated["keyService"] as? String == service + ".v3")
    }

    @Test func preferenceResetCannotDowngradeAnExistingProtectedVault() async throws {
        let f = try IsolatedClipboardFixture()
        let original = record()
        #expect(await f.store.saveSnippets([original], requireUserPresence: true, generation: 1))
        let bytes = try Data(contentsOf: f.fileURL)
        #expect(await !f.store.saveSnippets([original], requireUserPresence: false, generation: 2))
        #expect(try Data(contentsOf: f.fileURL) == bytes)
        #expect(await f.store.saveSnippets([original], requireUserPresence: false, generation: 3, allowProtectionDowngrade: true))
        #expect(await f.store.loadSnippetRecords() == [original])
        #expect(try f.keys.read("io.copare.app.snippets.protected.v3", at: .dataProtection) == nil)
    }

    @Test func unavailableOrWrongKeyNeverCreatesOrReplacesAnExistingVault() async throws {
        let f = try IsolatedClipboardFixture()
        let bytes = try v1Archive(record(), key: SymmetricKey(size: .bits256), service: nil)
        try bytes.write(to: f.fileURL)
        #expect(await f.store.loadSnippetRecords() == nil)
        #expect(await !f.store.saveSnippets([record()], requireUserPresence: false, generation: 1))
        #expect(f.keys.keyCount == 0)
        f.keys.install(SymmetricKey(size: .bits256), for: "io.copare.app.snippets")
        #expect(await !f.store.saveSnippets([], requireUserPresence: true, generation: 2))
        #expect(try Data(contentsOf: f.fileURL) == bytes)
        #expect(f.keys.keyCount == 1)
    }

    @Test func vaultBindsTimestampAndProtectionClassEvenForIdenticalRootKeys() async throws {
        let f = try IsolatedClipboardFixture()
        let root = SymmetricKey(size: .bits256)
        f.keys.install(root, for: "io.copare.app.snippets.v3")
        f.keys.install(root, for: "io.copare.app.snippets.protected.v3")
        #expect(await f.store.saveSnippets([record()], requireUserPresence: false, generation: 1))
        let original = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: f.fileURL)) as? [String: Any])
        var modified = original
        modified["savedAt"] = 123.0
        try JSONSerialization.data(withJSONObject: modified).write(to: f.fileURL)
        #expect(await f.store.loadSnippetRecords() == nil)
        #expect(await f.store.requiresAuthenticationForDeletion())
        modified = original
        modified["keyService"] = "io.copare.app.snippets.protected.v3"
        try JSONSerialization.data(withJSONObject: modified).write(to: f.fileURL)
        #expect(await f.store.loadSnippetRecords() == nil)
    }

    @Test func oversizedVaultFailsBeforeKeyLookupAndIsNotReplaced() async throws {
        let f = try IsolatedClipboardFixture()
        try Data().write(to: f.fileURL)
        let handle = try FileHandle(forWritingTo: f.fileURL)
        try handle.truncate(atOffset: UInt64(SnippetStore.maximumFileBytes + 1))
        try handle.close()
        #expect(await f.store.loadSnippetRecords() == nil)
        #expect(f.keys.loadCount == 0)
        #expect(await f.store.hasSavedSnippets())
    }

    @Test func isolatedCaptureDeduplicatesAndOneTimeCopyUsesPrivatePasteboard() throws {
        let fixture = try IsolatedClipboardFixture()
        fixture.settings.oneTimeCopyEnabled = true
        let text = "  fixture clipboard text\n"
        // A new clipboard write starts by taking ownership; setString alone
        // updates data without necessarily advancing the polling change count.
        fixture.pasteboard.clearContents()
        #expect(fixture.pasteboard.setString(text, forType: .string))
        fixture.captureService.pollPasteboard()
        let firstCapture = try #require(fixture.manager.items.first)
        #expect(firstCapture.captureCount == 1)
        fixture.pasteboard.clearContents()
        #expect(fixture.pasteboard.setString(text, forType: .string))
        fixture.captureService.pollPasteboard()

        let item = try #require(fixture.manager.items.first)
        #expect(fixture.manager.items.count == 1)
        #expect(item.id == firstCapture.id)
        #expect(item.captureCount == 2)
        fixture.manager.copyToClipboard(item)
        #expect(fixture.pasteboard.string(forType: .string) == text)
        #expect(fixture.manager.items.isEmpty)
        fixture.captureService.pollPasteboard()
        #expect(fixture.manager.items.isEmpty)
        #expect(fixture.keys.keyCount == 0)
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL.path))
    }

    @Test func resumingMonitoringSkipsContentCopiedWhilePaused() throws {
        let fixture = try IsolatedClipboardFixture()
        fixture.manager.isMonitoringEnabled = false
        #expect(fixture.pasteboard.setString("copied while paused", forType: .string))
        fixture.manager.isMonitoringEnabled = true
        fixture.captureService.pollPasteboard()
        #expect(fixture.manager.items.isEmpty)

        fixture.pasteboard.clearContents()
        #expect(fixture.pasteboard.setString("copied after resuming", forType: .string))
        fixture.captureService.pollPasteboard()
        #expect(fixture.manager.items.first?.decryptedPayload()?.plainText == "copied after resuming")
    }
}
