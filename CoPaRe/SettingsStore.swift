import Foundation
import OSLog
import ServiceManagement
import Combine

enum AutoLockInterval: String, CaseIterable, Identifiable {
    case never, oneMinute, fiveMinutes, fifteenMinutes
    var id: String { rawValue }
    var interval: TimeInterval? {
        switch self {
        case .never: nil
        case .oneMinute: 60
        case .fiveMinutes: 300
        case .fifteenMinutes: 900
        }
    }
    var label: String {
        switch self {
        case .never: "Never"
        case .oneMinute: "1 minute"
        case .fiveMinutes: "5 minutes"
        case .fifteenMinutes: "15 minutes"
        }
    }
}

enum ClipboardClearInterval: String, CaseIterable, Identifiable {
    case never, thirtySeconds, oneMinute, twoMinutes
    var id: String { rawValue }
    var interval: TimeInterval? {
        switch self {
        case .never: nil
        case .thirtySeconds: 30
        case .oneMinute: 60
        case .twoMinutes: 120
        }
    }
    var label: String {
        switch self {
        case .never: "Never"
        case .thirtySeconds: "30 seconds"
        case .oneMinute: "1 minute"
        case .twoMinutes: "2 minutes"
        }
    }
}

enum ClipboardItemTTL: String, CaseIterable, Identifiable {
    case never
    case thirtySeconds
    case fiveMinutes
    case fifteenMinutes
    case oneHour
    case oneDay

    var id: String { rawValue }

    var label: String {
        switch self {
        case .never:
            return "Never"
        case .thirtySeconds:
            return "30 seconds"
        case .fiveMinutes:
            return "5 minutes"
        case .fifteenMinutes:
            return "15 minutes"
        case .oneHour:
            return "1 hour"
        case .oneDay:
            return "1 day"
        }
    }

    var interval: TimeInterval? {
        switch self {
        case .never:
            return nil
        case .thirtySeconds:
            return 30
        case .fiveMinutes:
            return 5 * 60
        case .fifteenMinutes:
            return 15 * 60
        case .oneHour:
            return 60 * 60
        case .oneDay:
            return 24 * 60 * 60
        }
    }
}

enum SecurityPreset: String, CaseIterable, Identifiable {
    case balanced
    case strict

    var id: String { rawValue }

    var label: String {
        switch self {
        case .balanced:
            return "Balanced"
        case .strict:
            return "Strict"
        }
    }

    var summary: String {
        switch self {
        case .balanced:
            return "Keeps full clipboard features with sensitive-content filtering enabled."
        case .strict:
            return "Keeps CoPaRe copies on this Mac, disables web search and skips copies with uncertain origins."
        }
    }
}

struct AppCaptureRule: Equatable {
    let bundleIdentifier: String
    let ignoresCapture: Bool
    let textOnly: Bool
    let ttl: ClipboardItemTTL?
}

@MainActor
final class SettingsStore: ObservableObject {
    private enum Keys {
        static let historyLimit = "historyLimit"
        static let pollInterval = "pollInterval"
        static let persistHistory = "persistHistory"
        static let captureImages = "captureImages"
        static let captureFiles = "captureFiles"
        static let filterSensitiveContent = "filterSensitiveContent"
        static let launchAtLogin = "launchAtLogin"
        static let excludedAppsRawText = "excludedAppsRawText"
        static let itemTTL = "itemTTL"
        static let oneTimeCopyEnabled = "oneTimeCopyEnabled"
        static let lockProtectionEnabled = "lockProtectionEnabled"
        static let imageOCRIndexingEnabled = "imageOCRIndexingEnabled"
        static let globalShortcutEnabled = "globalShortcutEnabled"
        static let securityPreset = "securityPreset"
        static let onboardingCompleted = "onboardingCompleted"
        static let appCaptureRulesRawText = "appCaptureRulesRawText"
        static let perAppHistoryLimit = "perAppHistoryLimit"
        static let maskedContentTTL = "maskedContentTTL"
        static let lockOnSystemEvents = "lockOnSystemEvents"
        static let autoLockInterval = "autoLockInterval"
        static let clipboardClearInterval = "clipboardClearInterval"
    }

    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "io.copare.app", category: "settings")
    private var isApplyingPreset = false
    // Keying by source text also covers initialization and normalized observer assignments.
    private var excludedAppsCache: (text: String, identifiers: Set<String>)?
    private var captureRulesCache: (text: String, rules: [String: AppCaptureRule])?

    private static let defaultExcludedApps = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.apple.keychainaccess",
        "com.bitwarden.desktop",
        "com.bitwarden.desktop.helper",
        "org.keepassxc.keepassxc",
    ].joined(separator: "\n")

    var onChange: (() -> Void)?
    // Protect the model too. SwiftUI bindings and drafts can outlive a lock.
    var canEditSecurity: (() -> Bool)?
    var canReduceProtection: (() -> Bool)?
    private var allowsEditing: Bool { canEditSecurity?() ?? true }
    private var allowsReduction: Bool { canReduceProtection?() ?? true }

    // Check access before publishing a value. Reverting a rejected edit from
    // didSet would publish it briefly and could retrigger the same observer.
    private func setSecurityValue<Value: Equatable>(
        _ path: ReferenceWritableKeyPath<SettingsStore, Value>,
        _ value: Value, key: String, requiresAuthorization: Bool = false,
        encode: (Value) -> Any = { $0 }
    ) {
        guard allowsEditing, !requiresAuthorization || allowsReduction,
              self[keyPath: path] != value else { return }
        self[keyPath: path] = value
        defaults.set(encode(value), forKey: key)
        if !isApplyingPreset { onChange?() }
    }

    @Published private var storedHistoryLimit: Int
    var historyLimit: Int {
        get { storedHistoryLimit }
        set {
            setSecurityValue(\.storedHistoryLimit, newValue.clamped(to: 20...1_000), key: Keys.historyLimit)
        }
    }

    @Published private var storedPollInterval: Double
    var pollInterval: Double {
        get { storedPollInterval }
        set {
            setSecurityValue(\.storedPollInterval, newValue.isFinite ? newValue.clamped(to: 0.25...2.0) : 0.65, key: Keys.pollInterval)
        }
    }

    @Published private var storedPersistHistory: Bool
    var persistHistory: Bool {
        get { storedPersistHistory }
        set {
            setSecurityValue(\.storedPersistHistory, newValue, key: Keys.persistHistory, requiresAuthorization: !newValue)
        }
    }

    @Published private var storedCaptureImages: Bool
    var captureImages: Bool {
        get { storedCaptureImages }
        set {
            setSecurityValue(\.storedCaptureImages, newValue, key: Keys.captureImages)
        }
    }

    @Published private var storedCaptureFiles: Bool
    var captureFiles: Bool {
        get { storedCaptureFiles }
        set {
            setSecurityValue(\.storedCaptureFiles, newValue, key: Keys.captureFiles)
        }
    }

    @Published private var storedFilterSensitiveContent: Bool
    var filterSensitiveContent: Bool {
        get { storedFilterSensitiveContent }
        set {
            setSecurityValue(\.storedFilterSensitiveContent, newValue, key: Keys.filterSensitiveContent)
        }
    }

    @Published private var storedExcludedAppsRawText: String
    var excludedAppsRawText: String {
        get { storedExcludedAppsRawText }
        set {
            setSecurityValue(\.storedExcludedAppsRawText, Self.normalizeExcludedAppsText(newValue), key: Keys.excludedAppsRawText)
        }
    }

    @Published private var storedAppCaptureRulesRawText: String
    var appCaptureRulesRawText: String {
        get { storedAppCaptureRulesRawText }
        set {
            setSecurityValue(\.storedAppCaptureRulesRawText, Self.normalizeRulesText(newValue), key: Keys.appCaptureRulesRawText)
        }
    }

    @Published private var storedItemTTL: ClipboardItemTTL
    var itemTTL: ClipboardItemTTL {
        get { storedItemTTL }
        set {
            setSecurityValue(\.storedItemTTL, newValue, key: Keys.itemTTL, encode: { $0.rawValue })
        }
    }

    @Published private var storedMaskedContentTTL: ClipboardItemTTL
    var maskedContentTTL: ClipboardItemTTL {
        get { storedMaskedContentTTL }
        set {
            setSecurityValue(\.storedMaskedContentTTL, newValue, key: Keys.maskedContentTTL, encode: { $0.rawValue })
        }
    }

    @Published private var storedPerAppHistoryLimit: Int
    var perAppHistoryLimit: Int {
        get { storedPerAppHistoryLimit }
        set {
            setSecurityValue(\.storedPerAppHistoryLimit, newValue.clamped(to: 5...500), key: Keys.perAppHistoryLimit)
        }
    }

    @Published private var storedOneTimeCopyEnabled: Bool
    var oneTimeCopyEnabled: Bool {
        get { storedOneTimeCopyEnabled }
        set {
            setSecurityValue(\.storedOneTimeCopyEnabled, newValue, key: Keys.oneTimeCopyEnabled)
        }
    }

    @Published private var storedLockProtectionEnabled: Bool
    var lockProtectionEnabled: Bool {
        get { storedLockProtectionEnabled }
        set {
            setSecurityValue(\.storedLockProtectionEnabled, newValue, key: Keys.lockProtectionEnabled, requiresAuthorization: !newValue)
        }
    }

    @Published private var storedLockOnSystemEvents: Bool
    var lockOnSystemEvents: Bool {
        get { storedLockOnSystemEvents }
        set {
            setSecurityValue(\.storedLockOnSystemEvents, newValue, key: Keys.lockOnSystemEvents)
        }
    }

    @Published private var storedAutoLockInterval: AutoLockInterval
    var autoLockInterval: AutoLockInterval {
        get { storedAutoLockInterval }
        set {
            setSecurityValue(\.storedAutoLockInterval, newValue, key: Keys.autoLockInterval, encode: { $0.rawValue })
        }
    }

    @Published private var storedClipboardClearInterval: ClipboardClearInterval
    var clipboardClearInterval: ClipboardClearInterval {
        get { storedClipboardClearInterval }
        set {
            setSecurityValue(\.storedClipboardClearInterval, newValue, key: Keys.clipboardClearInterval, encode: { $0.rawValue })
        }
    }

    @Published private var storedImageOCRIndexingEnabled: Bool
    var imageOCRIndexingEnabled: Bool {
        get { storedImageOCRIndexingEnabled }
        set {
            setSecurityValue(\.storedImageOCRIndexingEnabled, newValue, key: Keys.imageOCRIndexingEnabled)
        }
    }

    @Published var globalShortcutEnabled: Bool {
        didSet {
            persist(globalShortcutEnabled, key: Keys.globalShortcutEnabled, oldValue: oldValue)
        }
    }

    @Published private var storedSecurityPreset: SecurityPreset
    var securityPreset: SecurityPreset {
        get { storedSecurityPreset }
        set {
            setSecurityValue(\.storedSecurityPreset, newValue, key: Keys.securityPreset, requiresAuthorization: newValue == .balanced && lockProtectionEnabled, encode: { $0.rawValue })
        }
    }

    @Published var onboardingCompleted: Bool {
        didSet {
            persist(onboardingCompleted, key: Keys.onboardingCompleted, oldValue: oldValue)
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            persist(launchAtLogin, key: Keys.launchAtLogin, oldValue: oldValue)
            updateLaunchAtLogin(launchAtLogin)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedHistoryLimit = defaults.object(forKey: Keys.historyLimit) as? Int ?? 250
        self.storedHistoryLimit = storedHistoryLimit.clamped(to: 20...1_000)

        let storedPollInterval = defaults.object(forKey: Keys.pollInterval) as? Double ?? 0.65
        self.storedPollInterval = storedPollInterval.isFinite
            ? storedPollInterval.clamped(to: 0.25...2.0)
            : 0.65
        self.storedPersistHistory = defaults.object(forKey: Keys.persistHistory) as? Bool ?? true
        self.storedCaptureImages = defaults.object(forKey: Keys.captureImages) as? Bool ?? true
        self.storedCaptureFiles = defaults.object(forKey: Keys.captureFiles) as? Bool ?? true
        self.storedFilterSensitiveContent = defaults.object(forKey: Keys.filterSensitiveContent) as? Bool ?? true
        self.storedExcludedAppsRawText = Self.normalizeExcludedAppsText(
            defaults.string(forKey: Keys.excludedAppsRawText) ?? Self.defaultExcludedApps
        )
        self.storedAppCaptureRulesRawText = Self.normalizeRulesText(defaults.string(forKey: Keys.appCaptureRulesRawText) ?? "")
        self.storedItemTTL = ClipboardItemTTL(rawValue: defaults.string(forKey: Keys.itemTTL) ?? "") ?? .never
        self.storedMaskedContentTTL = ClipboardItemTTL(rawValue: defaults.string(forKey: Keys.maskedContentTTL) ?? "") ?? .fiveMinutes
        let storedPerAppHistoryLimit = defaults.object(forKey: Keys.perAppHistoryLimit) as? Int ?? 80
        self.storedPerAppHistoryLimit = storedPerAppHistoryLimit.clamped(to: 5...500)
        self.storedOneTimeCopyEnabled = defaults.object(forKey: Keys.oneTimeCopyEnabled) as? Bool ?? false
        self.storedLockProtectionEnabled = defaults.object(forKey: Keys.lockProtectionEnabled) as? Bool ?? false
        self.storedLockOnSystemEvents = defaults.object(forKey: Keys.lockOnSystemEvents) as? Bool ?? true
        self.storedAutoLockInterval = AutoLockInterval(rawValue: defaults.string(forKey: Keys.autoLockInterval) ?? "") ?? .fiveMinutes
        self.storedClipboardClearInterval = ClipboardClearInterval(rawValue: defaults.string(forKey: Keys.clipboardClearInterval) ?? "") ?? .never
        self.storedImageOCRIndexingEnabled = defaults.object(forKey: Keys.imageOCRIndexingEnabled) as? Bool ?? false
        globalShortcutEnabled = defaults.object(forKey: Keys.globalShortcutEnabled) as? Bool ?? true
        self.storedSecurityPreset = SecurityPreset(rawValue: defaults.string(forKey: Keys.securityPreset) ?? "") ?? .balanced
        onboardingCompleted = defaults.object(forKey: Keys.onboardingCompleted) as? Bool ?? false

        if #available(macOS 13.0, *) {
            let status = SMAppService.mainApp.status
            if status == .enabled {
                launchAtLogin = true
            } else {
                launchAtLogin = defaults.object(forKey: Keys.launchAtLogin) as? Bool ?? false
            }
        } else {
            launchAtLogin = false
        }

        if storedHistoryLimit != historyLimit {
            defaults.set(historyLimit, forKey: Keys.historyLimit)
        }
        if !storedPollInterval.isFinite || storedPollInterval != pollInterval {
            defaults.set(pollInterval, forKey: Keys.pollInterval)
        }
        if storedPerAppHistoryLimit != perAppHistoryLimit {
            defaults.set(perAppHistoryLimit, forKey: Keys.perAppHistoryLimit)
        }
    }

    private func persist<T: Equatable>(_ value: T, key: String, oldValue: T) {
        guard value != oldValue else {
            return
        }

        defaults.set(value, forKey: key)
        if !isApplyingPreset {
            onChange?()
        }
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        guard #available(macOS 13.0, *) else {
            return
        }

        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            logger.error("Unable to update launch at login: \(error.localizedDescription, privacy: .private)")
        }
    }

    private static func normalizeExcludedAppsText(_ text: String) -> String {
        let normalizedLines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        var seen = Set<String>()
        let unique = normalizedLines.filter { seen.insert($0).inserted }
        return unique.joined(separator: "\n")
    }

    private static func normalizeRulesText(_ text: String) -> String {
        let normalizedLines = text
            .components(separatedBy: .newlines)
            .map { line in
                line
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                    .replacingOccurrences(of: " = ", with: " ")
                    .replacingOccurrences(of: "=", with: " ")
            }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        var seenBundles = Set<String>()
        return normalizedLines.compactMap { line in
            guard let bundle = Self.ruleTokens(in: line).first,
                  seenBundles.insert(bundle).inserted
            else {
                return nil
            }
            return line
        }
        .joined(separator: "\n")
    }

    var excludedBundleIdentifiers: Set<String> {
        if let cache = excludedAppsCache, cache.text == excludedAppsRawText {
            return cache.identifiers
        }

        let identifiers = Set(
            excludedAppsRawText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        excludedAppsCache = (excludedAppsRawText, identifiers)
        return identifiers
    }

    var appCaptureRules: [String: AppCaptureRule] {
        if let cache = captureRulesCache, cache.text == appCaptureRulesRawText {
            return cache.rules
        }

        var rules: [String: AppCaptureRule] = [:]

        for line in appCaptureRulesRawText.components(separatedBy: .newlines) {
            let tokens = Self.ruleTokens(in: line)

            guard let bundleIdentifier = tokens.first, !bundleIdentifier.isEmpty else {
                continue
            }

            var ignoresCapture = false
            var textOnly = false
            var ttl: ClipboardItemTTL?

            for token in tokens.dropFirst() {
                switch token {
                case "ignore", "block", "off", "skip":
                    ignoresCapture = true
                case "text-only", "textonly", "text":
                    textOnly = true
                case "never":
                    ttl = .never
                case "30s", "30sec", "30seconds":
                    ttl = .thirtySeconds
                case "5m", "5min", "5minutes":
                    ttl = .fiveMinutes
                case "15m", "15min", "15minutes":
                    ttl = .fifteenMinutes
                case "1h", "1hour":
                    ttl = .oneHour
                case "1d", "1day":
                    ttl = .oneDay
                default:
                    if token.hasPrefix("ttl:") || token.hasPrefix("ttl-") {
                        ttl = Self.ttl(fromRuleToken: String(token.dropFirst(4)))
                    } else if token.hasPrefix("ttl") {
                        ttl = Self.ttl(fromRuleToken: String(token.dropFirst(3)))
                    }
                }
            }

            rules[bundleIdentifier] = AppCaptureRule(
                bundleIdentifier: bundleIdentifier,
                ignoresCapture: ignoresCapture,
                textOnly: textOnly,
                ttl: ttl
            )
        }

        captureRulesCache = (appCaptureRulesRawText, rules)
        return rules
    }

    private static func ruleTokens(in line: String) -> [String] {
        line.split(whereSeparator: { $0.isWhitespace || $0 == "=" || $0 == "," || $0 == ";" })
            .map { $0.lowercased() }
    }

    func appCaptureRule(for bundleIdentifier: String?) -> AppCaptureRule? {
        guard let bundleIdentifier = bundleIdentifier?.lowercased() else {
            return nil
        }
        return appCaptureRules[bundleIdentifier]
    }

    private static func ttl(fromRuleToken rawToken: String) -> ClipboardItemTTL? {
        switch rawToken.trimmingCharacters(in: CharacterSet(charactersIn: ":=- ")) {
        case "never":
            return .never
        case "30s", "30sec", "30seconds":
            return .thirtySeconds
        case "5m", "5min", "5minutes":
            return .fiveMinutes
        case "15m", "15min", "15minutes":
            return .fifteenMinutes
        case "1h", "1hour":
            return .oneHour
        case "1d", "1day":
            return .oneDay
        default:
            return nil
        }
    }

    func applySecurityPreset(_ preset: SecurityPreset, markOnboardingCompleted: Bool = false) {
        guard allowsEditing, preset != .balanced || !lockProtectionEnabled || allowsReduction else { return }
        isApplyingPreset = true
        defer {
            isApplyingPreset = false
            onChange?()
        }

        securityPreset = preset
        switch preset {
        case .balanced:
            filterSensitiveContent = true
            persistHistory = true
            captureImages = true
            captureFiles = true
            imageOCRIndexingEnabled = true
            oneTimeCopyEnabled = false
            lockProtectionEnabled = false
            lockOnSystemEvents = true
            autoLockInterval = .fiveMinutes
            clipboardClearInterval = .never
            itemTTL = .never
            maskedContentTTL = .fiveMinutes
            perAppHistoryLimit = 80
        case .strict:
            filterSensitiveContent = true
            persistHistory = true
            captureImages = false
            captureFiles = false
            imageOCRIndexingEnabled = false
            oneTimeCopyEnabled = true
            lockProtectionEnabled = true
            lockOnSystemEvents = true
            autoLockInterval = .oneMinute
            clipboardClearInterval = .thirtySeconds
            itemTTL = .fiveMinutes
            maskedContentTTL = .thirtySeconds
            perAppHistoryLimit = 25
        }

        if markOnboardingCompleted {
            onboardingCompleted = true
        }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
