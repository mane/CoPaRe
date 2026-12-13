import CryptoKit
import Foundation
import Testing
@testable import CoPaRe

struct SnippetCheckpointStoreTests {
    private func makeStore() throws -> SnippetCheckpointStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CoPaReCheckpointTests-\(UUID().uuidString)", isDirectory: true)
        return SnippetCheckpointStore(fileURL: directory.appendingPathComponent("snippets-pending.json"))
    }

    private func record() -> SnippetPersistenceRecord {
        let date = Date(timeIntervalSince1970: 1_750_000_000)
        return SnippetPersistenceRecord(id: UUID(), preview: "Private checkpoint title", body: "  pending snippet body\n", createdAt: date, updatedAt: date, pinnedAt: date, tags: ["work", "swift"])
    }

    @Test func checkpointSurvivesStoreRecreationWithCompleteMetadataAndTombstones() throws {
        let store = try makeStore()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }
        let key = SymmetricKey(size: .bits256)
        let snippet = record()
        let deletedID = UUID()
        #expect(!store.exists)
        #expect(try store.load(using: key) == nil)
        try store.save(records: [snippet], deletedIDs: [deletedID], using: key)

        let restarted = SnippetCheckpointStore(fileURL: store.fileURL)
        let restored = try #require(try restarted.load(using: key))
        #expect(restored.records == [snippet])
        #expect(restored.deletedIDs == [deletedID])
        let diskText = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(!diskText.contains(snippet.preview))
        #expect(!diskText.contains(snippet.body))
        #expect(!diskText.contains(deletedID.uuidString))
        let attributes = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        try restarted.clear()
        #expect(!store.exists)
        try restarted.clear()
    }

    @Test func deletionOnlyCheckpointIsRetained() throws {
        let store = try makeStore()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }
        let key = SymmetricKey(size: .bits256)
        let deletedID = UUID()
        try store.save(records: [], deletedIDs: [deletedID], using: key)
        let restored = try #require(try store.load(using: key))
        #expect(restored.records.isEmpty)
        #expect(restored.deletedIDs == [deletedID])
    }

    @Test func wrongKeyOrTamperingNeverDeletesRecoveryData() throws {
        let store = try makeStore()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }
        let key = SymmetricKey(size: .bits256)
        try store.save(records: [record()], deletedIDs: [], using: key)
        #expect(throws: SnippetCheckpointError.authenticationFailed) {
            try store.load(using: SymmetricKey(size: .bits256))
        }
        #expect(store.exists)
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [String: Any])
        let sealedString = try #require(json["sealed"] as? String)
        var sealed = try #require(Data(base64Encoded: sealedString))
        sealed[sealed.count - 1] ^= 1
        json["sealed"] = sealed.base64EncodedString()
        try JSONSerialization.data(withJSONObject: json).write(to: store.fileURL)
        #expect(throws: SnippetCheckpointError.authenticationFailed) { try store.load(using: key) }
        #expect(store.exists)
    }

    @Test func legacyCheckpointRemainsReadableAndIsReplacedBySeparatedKeys() throws {
        let store = try makeStore()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let root = SymmetricKey(size: .bits256)
        let original = SnippetCheckpointStore.Checkpoint(records: [record()], deletedIDs: [UUID()])
        let oldBox = try AES.GCM.seal(
            JSONEncoder().encode(original), using: root,
            authenticating: Data("CoPaRe pending user snippets\n1".utf8)
        )
        let legacy = try JSONSerialization.data(withJSONObject: [
            "version": 1, "sealed": try #require(oldBox.combined).base64EncodedString()
        ])
        try legacy.write(to: store.fileURL)
        #expect(try store.load(using: root) == original)
        #expect(try Data(contentsOf: store.fileURL) == legacy)
        try store.save(records: original.records, deletedIDs: original.deletedIDs, using: root)
        #expect(try store.load(using: root) == original)
        let data = try Data(contentsOf: store.fileURL)
        let envelope = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(envelope["version"] as? Int == 2)
        let encoded = try #require(envelope["sealed"] as? String)
        let box = try AES.GCM.SealedBox(combined: #require(Data(base64Encoded: encoded)))
        let snapshotKey = LockKeyDerivation.snapshotKey(from: root, nonce: box.nonce)
        #expect(throws: (any Error).self) {
            try AES.GCM.open(box, using: snapshotKey, authenticating: LockKeyDerivation.checkpointMetadata)
        }
        let checkpointKey = LockKeyDerivation.checkpointKey(from: root, nonce: box.nonce)
        #expect(checkpointKey != LockKeyDerivation.vaultKey(from: root, nonce: box.nonce))
        #expect(checkpointKey != LockKeyDerivation.checkpointKey(from: root, nonce: AES.GCM.Nonce()))
    }

    @Test func futureMalformedAndOversizedFilesRemainAvailableForRecovery() throws {
        let store = try makeStore()
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let key = SymmetricKey(size: .bits256)
        try Data(#"{"version":3}"#.utf8).write(to: store.fileURL)
        #expect(throws: SnippetCheckpointError.unsupportedVersion(3)) { try store.load(using: key) }
        try Data("not JSON".utf8).write(to: store.fileURL)
        #expect(throws: SnippetCheckpointError.invalidCheckpoint) { try store.load(using: key) }
        let handle = try FileHandle(forWritingTo: store.fileURL)
        try handle.truncate(atOffset: UInt64(SnippetCheckpointStore.maximumFileBytes + 1))
        try handle.close()
        #expect(throws: SnippetCheckpointError.fileTooLarge) { try store.load(using: key) }
        #expect(store.exists)
    }
}
