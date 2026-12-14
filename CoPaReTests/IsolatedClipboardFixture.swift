import AppKit
import CryptoKit
import Foundation
import LocalAuthentication
import Testing
@testable import CoPaRe

/// Every test gets a private pasteboard, defaults domain, vault path, and key store.
@MainActor
final class IsolatedClipboardFixture {
    let directory: URL
    let fileURL: URL
    let defaults: UserDefaults
    let settings: SettingsStore
    let keys: InMemorySnippetKeys
    let store: SnippetStore
    let checkpointStore: SnippetCheckpointStore
    let pasteboard: NSPasteboard
    let captureService: ClipboardCaptureService
    let manager: ClipboardManager
    let snapshotKey: SymmetricKey
    private let suiteName: String

    init(persistHistory: Bool = false, lockProtection: Bool = false,
         snapshotKeyDeleter: @escaping () throws -> Void = {},
         authenticateForAction: @escaping (LAContext, String) async throws -> Bool = { _, _ in true },
         authenticateForUnlock: @escaping (LAContext) async throws -> Bool = { _ in true }) throws {
        let identifier = "io.copare.tests.\(UUID().uuidString)"
        suiteName = identifier
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(identifier, isDirectory: true)
        fileURL = directory.appendingPathComponent("snippets.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: identifier)!
        defaults.set(persistHistory, forKey: "persistHistory")
        defaults.set(lockProtection, forKey: "lockProtectionEnabled")
        defaults.set(false, forKey: "globalShortcutEnabled")
        settings = SettingsStore(defaults: defaults)
        keys = InMemorySnippetKeys()
        store = SnippetStore(fileURL: fileURL, keyOperations: keys.operations)
        checkpointStore = SnippetCheckpointStore(fileURL: directory.appendingPathComponent("snippets-pending.json"))
        pasteboard = NSPasteboard(name: .init(identifier))
        captureService = ClipboardCaptureService(
            pasteboard: pasteboard,
            settings: settings,
            sourceBundleIdentifierProvider: { "io.copare.test-source" }
        )
        snapshotKey = SymmetricKey(size: .bits256)
        let snapshotKey = self.snapshotKey
        manager = ClipboardManager(
            settings: settings,
            snippetStore: store,
            checkpointStore: checkpointStore,
            captureService: captureService,
            startsAutomatically: false,
            lockSnapshotKeyLoader: { _ in snapshotKey },
            lockSnapshotKeyDeleter: snapshotKeyDeleter,
            authenticateForAction: authenticateForAction,
            authenticateForUnlock: authenticateForUnlock,
            // Lock tests must not rotate another fixture's process-wide runtime key.
            // Snapshot AES-GCM encryption and authenticated restoration remain real.
            rotateSessionKey: {}
        )
    }

    // The writer syncs and atomically renames the vault on a separate actor.
    // Yielding the main actor a fixed number of times can finish before disk I/O.
    func waitForVaultSave() async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        while clock.now < deadline, checkpointStore.exists || !FileManager.default.fileExists(atPath: fileURL.path) {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(!checkpointStore.exists)
        try #require(FileManager.default.fileExists(atPath: fileURL.path))
    }

    isolated deinit {
        captureService.stop()
        pasteboard.clearContents()
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }
}

/// Only key custody is replaced: SnippetStore still encodes and authenticates real AES-GCM files.
final class InMemorySnippetKeys: @unchecked Sendable {
    enum Failure: Error { case injected }

    private let lock = NSLock()
    private nonisolated(unsafe) var keyData: [String: SymmetricKey] = [:]
    private nonisolated(unsafe) var legacyKeys: [String: SymmetricKey] = [:]
    private nonisolated(unsafe) var shouldFailDeletion = false
    private nonisolated(unsafe) var shouldFailLoading = false
    private nonisolated(unsafe) var accessedServices: [String] = []

    nonisolated init() {}

    nonisolated var operations: SnippetKeyOperations {
        SnippetKeyOperations(
            read: { [self] service, _, _, location in try read(service, at: location) },
            loadOrCreate: { [self] service, _, _ in try load(service) },
            delete: { [self] service, _ in try delete(service) }
        )
    }

    nonisolated var keyCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return keyData.count + legacyKeys.count
    }

    nonisolated var loadCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return accessedServices.count
    }

    nonisolated func failDeletion(_ value: Bool) {
        lock.lock()
        defer { lock.unlock() }
        shouldFailDeletion = value
    }

    nonisolated func failLoading(_ value: Bool) {
        lock.lock()
        defer { lock.unlock() }
        shouldFailLoading = value
    }

    nonisolated func install(_ key: SymmetricKey, for service: String, at location: KeychainKeyProvider.Location = .dataProtection) {
        lock.lock()
        defer { lock.unlock() }
        switch location {
        case .dataProtection: keyData[service] = key
        case .legacy: legacyKeys[service] = key
        }
    }

    nonisolated func read(_ service: String, at location: KeychainKeyProvider.Location) throws -> SymmetricKey? {
        lock.lock()
        defer { lock.unlock() }
        accessedServices.append(service)
        if shouldFailLoading { throw Failure.injected }
        return location == .dataProtection ? keyData[service] : legacyKeys[service]
    }

    private nonisolated func load(_ service: String) throws -> SymmetricKey {
        lock.lock()
        defer { lock.unlock() }
        accessedServices.append(service)
        if shouldFailLoading { throw Failure.injected }
        if let key = keyData[service] { return key }
        let key = SymmetricKey(size: .bits256)
        keyData[service] = key
        return key
    }

    private nonisolated func delete(_ service: String) throws {
        lock.lock()
        defer { lock.unlock() }
        if shouldFailDeletion { throw Failure.injected }
        keyData[service] = nil
        legacyKeys[service] = nil
    }
}
