import AppKit
import CryptoKit
import Foundation
import Testing
@testable import CoPaRe

@MainActor
struct SecurityRegressionTests {
    private func waitForSave(_ f: IsolatedClipboardFixture) async throws {
        for _ in 0..<200 where f.checkpointStore.exists || !FileManager.default.fileExists(atPath: f.fileURL.path) {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(!f.checkpointStore.exists)
        try #require(FileManager.default.fileExists(atPath: f.fileURL.path))
    }

    @Test func automaticLockSurvivesFailureAndKeepsLatestLiveEdits() async throws {
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: true)
        await f.manager.unlock()
        let id = try #require(f.manager.addSnippet(title: "Example", body: "Version one"))
        let oldRecovery = try Data(contentsOf: f.checkpointStore.fileURL)
        try f.checkpointStore.clear()
        try FileManager.default.createDirectory(at: f.checkpointStore.fileURL, withIntermediateDirectories: false)
        try #require(f.manager.updateSnippet(itemID: id, title: "Latest", body: "Newer edit", tags: []))
        let item = try #require(f.manager.item(with: id))
        f.manager.searchText = "Latest"
        #expect(f.manager.lockAutomatically())
        #expect(f.manager.isLocked)
        #expect(f.manager.lockFailureMessage != nil)
        #expect(f.manager.items.isEmpty && f.manager.filteredItems.isEmpty && f.manager.menuItems.isEmpty)
        #expect(f.manager.searchText.isEmpty)
        #expect(f.manager.item(with: id) == nil)
        #expect(!f.captureService.isMonitoringEnabled)
        #expect(!f.manager.copyToClipboard(item))
        #expect(f.manager.qrCodeText(for: item) == nil)
        f.manager.requestWebSearch(for: item)
        #expect(f.manager.pendingWebSearch == nil)
        try FileManager.default.removeItem(at: f.checkpointStore.fileURL)
        try oldRecovery.write(to: f.checkpointStore.fileURL)
        await f.manager.unlock()
        #expect(f.manager.item(with: id)?.decryptedPayload()?.plainText == "Newer edit")
        try await waitForSave(f)
        #expect(await f.store.loadSnippetRecords()?.first?.body == "Newer edit")
    }

    @Test func lockedPreferencesAndCancelledWipePreserveRecoveryAcrossRestart() async throws {
        var prompts = 0
        var deletions = 0
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: true,
            snapshotKeyDeleter: { deletions += 1 }, authenticateForAction: { _, _ in prompts += 1; return false })
        await f.manager.unlock()
        let id = try #require(f.manager.addSnippet(title: "Example", body: "Synthetic only"))
        try await waitForSave(f)
        try #require(f.manager.lockAutomatically())
        let vault = try Data(contentsOf: f.fileURL)
        let recovery = try Data(contentsOf: f.checkpointStore.fileURL)
        let originalExclusions = f.settings.excludedAppsRawText
        let filter = f.settings.filterSensitiveContent
        f.settings.persistHistory = false
        f.settings.lockProtectionEnabled = false
        f.settings.filterSensitiveContent.toggle()
        f.settings.excludedAppsRawText = "org.example.mock"
        f.settings.applySecurityPreset(.balanced)
        await f.manager.disablePersistence()
        await f.manager.secureWipeEntireHistory()
        #expect(f.settings.filterSensitiveContent == filter)
        #expect(f.settings.excludedAppsRawText == originalExclusions)
        #expect(f.settings.persistHistory && f.settings.lockProtectionEnabled)
        #expect(prompts == 1 && deletions == 0)
        #expect(f.manager.securityCounters.secureWipes == 0)
        #expect(try Data(contentsOf: f.checkpointStore.fileURL) == recovery)
        #expect(try Data(contentsOf: f.fileURL) == vault)
        let reopened = SnippetStore(fileURL: f.fileURL, keyOperations: f.keys.operations)
        #expect(await reopened.loadSnippetRecords()?.first?.id == id)
        #expect(SettingsStore(defaults: f.defaults).persistHistory)
    }

    @Test func cancellationPreventsDowngradeExportAndDeletion() async throws {
        var prompts = 0
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: true,
            authenticateForAction: { _, _ in prompts += 1; return false })
        await f.manager.unlock()
        _ = f.manager.addSnippet(title: "Example", body: "Example snippet")
        try await waitForSave(f)
        let vault = try Data(contentsOf: f.fileURL)
        let json = f.directory.appendingPathComponent("private.json")
        f.settings.persistHistory = false
        f.settings.lockProtectionEnabled = false
        await f.manager.disablePersistence()
        await f.manager.setLockProtection(false)
        #expect(await !f.manager.selectPreset(.balanced))
        await #expect(throws: CancellationError.self) { try await f.manager.exportSnippets(to: json) }
        #expect(prompts == 4)
        #expect(f.settings.lockProtectionEnabled && f.settings.persistHistory)
        #expect(try Data(contentsOf: f.fileURL) == vault)
        #expect(!FileManager.default.fileExists(atPath: json.path))
    }

    @Test func authenticationCannotCompleteAcrossLock() async throws {
        var completion: CheckedContinuation<Bool, Never>?
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: true,
            authenticateForAction: { _, _ in await withCheckedContinuation { completion = $0 } })
        await f.manager.unlock()
        _ = f.manager.addSnippet(title: "Example", body: "Synthetic only")
        try await waitForSave(f)
        let operation = Task { await f.manager.disablePersistence() }
        for _ in 0..<200 where completion == nil { await Task.yield() }
        let answer = try #require(completion)
        #expect(f.manager.isAuthorizing)
        #expect(f.manager.lockAutomatically())
        answer.resume(returning: true)
        await operation.value
        #expect(f.manager.isLocked && f.settings.persistHistory)
        #expect(f.checkpointStore.exists)
        #expect(FileManager.default.fileExists(atPath: f.fileURL.path))
    }

    @Test func authorizedDisableClearsStorageButKeepsLoadedSession() async throws {
        var prompts = 0
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: true,
            authenticateForAction: { _, _ in prompts += 1; return true })
        await f.manager.unlock()
        let id = try #require(f.manager.addSnippet(title: "Example", body: "Example snippet"))
        try await waitForSave(f)
        await f.manager.disablePersistence()
        #expect(prompts == 1)
        #expect(!f.settings.persistHistory)
        #expect(f.manager.item(with: id)?.decryptedPayload()?.plainText == "Example snippet")
        #expect(f.keys.keyCount == 0)
        #expect(!f.checkpointStore.exists)
        #expect(!FileManager.default.fileExists(atPath: f.fileURL.path))
    }

    @Test func missingSnapshotKeyCannotExposeSessionOrReplaceVault() async throws {
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: true)
        var keyAvailable = true
        let manager = ClipboardManager(settings: f.settings, snippetStore: f.store, checkpointStore: f.checkpointStore,
            captureService: f.captureService, startsAutomatically: false,
            lockSnapshotKeyLoader: { _ in
                guard keyAvailable else { throw InMemorySnippetKeys.Failure.injected }
                return f.snapshotKey
            }, lockSnapshotKeyDeleter: {}, authenticateForUnlock: { _ in true }, rotateSessionKey: {})
        await manager.unlock()
        let id = try #require(manager.addSnippet(title: "Example", body: "Retain edits"))
        #expect(manager.lockAutomatically())
        let bytes = try Data(contentsOf: f.checkpointStore.fileURL)
        keyAvailable = false
        await manager.unlock()
        #expect(manager.isLocked && manager.items.isEmpty)
        #expect(!f.captureService.isMonitoringEnabled)
        #expect(try Data(contentsOf: f.checkpointStore.fileURL) == bytes)
        keyAvailable = true
        await manager.unlock()
        #expect(manager.item(with: id)?.decryptedPayload()?.plainText == "Retain edits")
    }

    @Test func failedStrictActivationPreservesPrivacyChoices() async throws {
        let f = try IsolatedClipboardFixture()
        let manager = ClipboardManager(settings: f.settings, snippetStore: f.store, checkpointStore: f.checkpointStore,
            captureService: f.captureService, startsAutomatically: false,
            lockSnapshotKeyLoader: { _ in throw InMemorySnippetKeys.Failure.injected },
            lockSnapshotKeyDeleter: {}, authenticateForUnlock: { _ in true }, rotateSessionKey: {})
        let id = try #require(manager.addSnippet(title: "", body: "Keep on activation failure"))
        await manager.selectPreset(.strict)
        for _ in 0..<200 where manager.lockFailureMessage == nil { await Task.yield() }
        #expect(manager.lockFailureMessage != nil)
        #expect(f.settings.securityPreset == .strict && f.settings.filterSensitiveContent)
        #expect(!f.settings.captureFiles && !f.settings.captureImages)
        #expect(f.settings.oneTimeCopyEnabled && f.settings.clipboardClearInterval == .thirtySeconds)
        #expect(!f.settings.lockProtectionEnabled)
        #expect(manager.item(with: id)?.decryptedPayload()?.plainText == "Keep on activation failure")
    }

    @Test func searchIsExplicitBoundedAndRejectsStaleOrSensitiveContent() async throws {
        let f = try IsolatedClipboardFixture(lockProtection: true)
        await f.manager.unlock()
        for body in ["password=synthetic", "123456", "file:///Users/example/data", "/Users/example/data", "~/data"] {
            let id = try #require(f.manager.addSnippet(title: "Harmless title", body: body))
            let item = try #require(f.manager.item(with: id))
            #expect(!f.manager.canSearchWeb(item))
            f.manager.requestWebSearch(for: item)
            #expect(f.manager.pendingWebSearch == nil)
        }
        let text = "C++ & Swift 🪴 " + String(repeating: "text ", count: 80)
        let id = try #require(f.manager.addSnippet(title: "", body: text))
        let item = try #require(f.manager.item(with: id))
        f.manager.requestWebSearch(for: item)
        let request = try #require(f.manager.pendingWebSearch)
        #expect(request.query.count == 300)
        let url = try #require(f.manager.confirmedWebSearchURL(for: request))
        #expect(url.host == "www.google.com")
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == request.query)
        #expect(f.manager.confirmedWebSearchURL(for: request) == nil)
        f.manager.requestWebSearch(for: item)
        _ = f.manager.updateSnippet(itemID: id, title: "", body: "Other", tags: [])
        #expect(f.manager.confirmedWebSearchURL(for: request) == nil)
        let newer = try #require(f.manager.item(with: id))
        f.manager.requestWebSearch(for: newer)
        #expect(f.manager.lockAutomatically())
        #expect(f.manager.pendingWebSearch == nil)
        await f.manager.unlock()
        f.settings.securityPreset = .strict
        #expect(!f.manager.canSearchWeb(newer))
    }

    @Test func preferenceResetCannotAuthorizeDeletingAProtectedVault() async throws {
        var prompts = 0
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: false,
            authenticateForAction: { _, _ in prompts += 1; return false })
        let record = SnippetPersistenceRecord(id: UUID(), preview: "Fixture", body: "Protected",
            createdAt: Date(), updatedAt: Date(), pinnedAt: nil, tags: [])
        let previous = SnippetStore(fileURL: f.fileURL, keyOperations: f.keys.operations)
        try #require(await previous.saveSnippets([record], requireUserPresence: true, generation: 1))
        let original = try Data(contentsOf: f.fileURL)
        await f.manager.disablePersistence()
        await f.manager.secureWipeEntireHistory()
        #expect(prompts == 2 && f.settings.persistHistory)
        #expect(try Data(contentsOf: f.fileURL) == original)
        #expect(await f.store.loadSnippetRecords() == [record])
    }

    @Test func firstSaveMergesExistingUnloadedSnippets() async throws {
        let f = try IsolatedClipboardFixture(persistHistory: true)
        let old = SnippetPersistenceRecord(id: UUID(), preview: "Earlier", body: "Earlier content",
            createdAt: Date(), updatedAt: Date(), pinnedAt: nil, tags: [])
        let previous = SnippetStore(fileURL: f.fileURL, keyOperations: f.keys.operations)
        try #require(await previous.saveSnippets([old], requireUserPresence: false, generation: 1))
        let id = try #require(f.manager.addSnippet(title: "New", body: "New content"))
        for _ in 0..<200 where !f.manager.hasSavedSnippetsAvailable { try await Task.sleep(for: .milliseconds(5)) }
        #expect(f.manager.item(with: old.id) == nil)
        #expect(!f.manager.savedSnippetsLoaded)
        await f.manager.loadSavedSnippets()
        #expect(f.manager.item(with: id)?.decryptedPayload()?.plainText == "New content")
        #expect(f.manager.item(with: old.id)?.decryptedPayload()?.plainText == "Earlier content")
        #expect(await f.store.loadSnippetRecords()?.count == 2)
    }

    @Test func protectedExportAndLockDowngradeUseSeparateChallenges() async throws {
        var prompts = 0
        let f = try IsolatedClipboardFixture(persistHistory: true, lockProtection: true,
            authenticateForAction: { _, _ in prompts += 1; return true })
        await f.manager.unlock()
        let id = try #require(f.manager.addSnippet(title: "Synthetic only", body: "Example text"))
        try await waitForSave(f)
        let path = f.directory.appendingPathComponent("plain.json")
        try await f.manager.exportSnippets(to: path)
        #expect(try SnippetTransfer.read(from: path).snippets.first?.body == "Example text")
        #expect(await f.store.requiresAuthenticationForDeletion())
        await f.manager.setLockProtection(false)
        for _ in 0..<200 {
            if await !f.store.requiresAuthenticationForDeletion(), !f.manager.isVaultTransitioning { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(prompts == 2 && !f.settings.lockProtectionEnabled)
        #expect(await !f.store.requiresAuthenticationForDeletion())
        #expect(await f.store.loadSnippetRecords()?.first?.id == id)
    }

    @Test func privateReplacementDoesNotFollowSymlinksOrPartiallyCommit() throws {
        let f = try IsolatedClipboardFixture()
        let target = f.directory.appendingPathComponent("old")
        let path = f.directory.appendingPathComponent("replacement.json")
        let keep = Data("original".utf8)
        try keep.write(to: target)
        try FileManager.default.createSymbolicLink(at: path, withDestinationURL: target)
        try SnippetTransfer.writeData(Data("private".utf8), to: path)
        #expect(try Data(contentsOf: target) == keep)
        #expect(try Data(contentsOf: path) == Data("private".utf8))
        let mode = try FileManager.default.attributesOfItem(atPath: path.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        #expect(throws: SnippetTransferError.writeFailed) {
            try SnippetTransfer.writeData(Data("fail".utf8), to: f.directory)
        }
        #expect(try Data(contentsOf: target) == keep)
    }
}
