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
        #expect(try fixture.keys.read("io.copare.app.snippets.v2", at: .dataProtection) == nil)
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
        #expect(updated["version"] as? Int == 2)
        #expect(updated["keyService"] as? String == service + ".v2")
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
        #expect(try f.keys.read("io.copare.app.snippets.protected.v2", at: .dataProtection) == nil)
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
        f.keys.install(root, for: "io.copare.app.snippets.v2")
        f.keys.install(root, for: "io.copare.app.snippets.protected.v2")
        #expect(await f.store.saveSnippets([record()], requireUserPresence: false, generation: 1))
        let original = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: f.fileURL)) as? [String: Any])
        var modified = original
        modified["savedAt"] = 123.0
        try JSONSerialization.data(withJSONObject: modified).write(to: f.fileURL)
        #expect(await f.store.loadSnippetRecords() == nil)
        modified = original
        modified["keyService"] = "io.copare.app.snippets.protected.v2"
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
