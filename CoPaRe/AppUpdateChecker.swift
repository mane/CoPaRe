import Combine
import Foundation
#if !APP_STORE
import CryptoKit
import OSLog
import Sparkle
#endif

#if APP_STORE
@MainActor
final class AppUpdateChecker: ObservableObject {
    init(startUpdater: Bool = false) {}

    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var automaticallyChecksForUpdates = false
    @Published private(set) var automaticallyDownloadsUpdates = false
    @Published private(set) var allowsAutomaticUpdates = false
    @Published private(set) var isSessionInProgress = false

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    var currentBuildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    var currentVersionDisplay: String {
        "\(currentVersion) (\(currentBuildNumber))"
    }

    var supportsInAppUpdates: Bool {
        false
    }

    var statusSummary: String {
        "Updates are delivered through the Mac App Store for this build."
    }

    func checkForUpdates() {}
    func setAutomaticallyChecks(_ enabled: Bool) {}
    func setAutomaticallyDownloads(_ enabled: Bool) {}
}
#else
@MainActor
final class AppUpdateChecker: NSObject, ObservableObject {
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var automaticallyChecksForUpdates = false
    @Published private(set) var automaticallyDownloadsUpdates = false
    @Published private(set) var allowsAutomaticUpdates = false
    @Published private(set) var isSessionInProgress = false

    private let logger = Logger(subsystem: "io.copare.app", category: "updates")
    private let updaterController: SPUStandardUpdaterController?
    private var cancellables = Set<AnyCancellable>()

    init(startUpdater: Bool = true) {
        // Only release packaging installs the additional verifier and its public key.
        // Never start the stock Sparkle installer in an unpackaged build.
        guard startUpdater, Self.hasVerifiedInstaller(in: .main) else {
            updaterController = nil
            super.init()
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.updaterController = controller
        super.init()

        bind(to: controller.updater)

        if controller.updater.automaticallyChecksForUpdates {
            controller.updater.checkForUpdatesInBackground()
        }
    }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    var currentBuildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    var currentVersionDisplay: String {
        "\(currentVersion) (\(currentBuildNumber))"
    }

    var supportsInAppUpdates: Bool {
        updaterController != nil
    }

    // Detect a missing packaging step. The signed app bundle protects these
    // resources, and the installer itself verifies every downloaded archive.
    private static func hasVerifiedInstaller(in bundle: Bundle) -> Bool {
        guard let pin = bundle.infoDictionary?["CoPaReMLDSA87Key"] as? String,
              let raw = Data(base64Encoded: pin),
              (try? MLDSA87.PublicKey(rawRepresentation: raw)) != nil,
              let helper = bundle.privateFrameworksURL?.appendingPathComponent("Sparkle.framework/Versions/B/Autoupdate"),
              let executable = try? Data(contentsOf: helper, options: .mappedIfSafe) else { return false }
        return executable.range(of: Data("CoPaReArchiveSeal".utf8)) != nil
    }

    var statusSummary: String {
        guard supportsInAppUpdates else {
            return "This build lacks the verified update installer. Get the signed release from GitHub to enable updates."
        }
        if isSessionInProgress {
            return "Sparkle is processing the current update session."
        }

        if automaticallyChecksForUpdates {
            return "Automatic checks are enabled. Updates require Ed25519 and ML-DSA-87 signatures, plus Apple code signing."
        }

        return "Automatic update checks are disabled. You can still run a manual, verified update check at any time."
    }

    func checkForUpdates() {
        updaterController?.checkForUpdates(nil)
    }

    func setAutomaticallyChecks(_ enabled: Bool) {
        guard let updaterController else { return }
        updaterController.updater.automaticallyChecksForUpdates = enabled
        if !enabled {
            updaterController.updater.automaticallyDownloadsUpdates = false
        }
    }

    func setAutomaticallyDownloads(_ enabled: Bool) {
        guard allowsAutomaticUpdates, let updaterController else {
            return
        }

        updaterController.updater.automaticallyDownloadsUpdates = enabled
    }

    private func bind(to updater: SPUUpdater) {
        updater.publisher(for: \.canCheckForUpdates, options: [.initial, .new])
            .sink { [weak self] value in
                self?.canCheckForUpdates = value
            }
            .store(in: &cancellables)

        updater.publisher(for: \.automaticallyChecksForUpdates, options: [.initial, .new])
            .sink { [weak self] value in
                self?.automaticallyChecksForUpdates = value
            }
            .store(in: &cancellables)

        updater.publisher(for: \.automaticallyDownloadsUpdates, options: [.initial, .new])
            .sink { [weak self] value in
                self?.automaticallyDownloadsUpdates = value
            }
            .store(in: &cancellables)

        updater.publisher(for: \.allowsAutomaticUpdates, options: [.initial, .new])
            .sink { [weak self] value in
                self?.allowsAutomaticUpdates = value
            }
            .store(in: &cancellables)

        updater.publisher(for: \.sessionInProgress, options: [.initial, .new])
            .sink { [weak self] value in
                self?.isSessionInProgress = value
            }
            .store(in: &cancellables)

        if updater.clearFeedURLFromUserDefaults() != nil {
            logger.info("Cleared legacy Sparkle feed URL override from user defaults")
        }
    }
}
#endif
