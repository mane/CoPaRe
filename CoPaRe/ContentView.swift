import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var manager: ClipboardManager
    @EnvironmentObject private var settings: SettingsStore
    @State private var selectedItemID: UUID?
    @State private var selectedPayload: ClipboardItemPayload?
    @State private var selectedPayloadItemID: UUID?
    @State private var selectedPayloadRefreshID = UUID()
    @State private var snippetDraft: SnippetEditorDraft?
    @State private var isShowingSecurityOnboarding = false
    @State private var qrCodeText: String?
    @StateObject private var imageTextExtraction = ImageTextExtractionController()
    @FocusState private var searchFieldFocused: Bool
    @AppStorage("onboardingTourVersion") private var onboardingTourVersion = 0

    private let selectedPayloadRetentionSeconds = 30.0
    private let currentOnboardingTourVersion = 4

    private var selectedItem: ClipboardHistoryItem? {
        manager.item(with: selectedItemID)
    }

    private var panelColor: Color {
        Color(nsColor: NSColor.controlBackgroundColor)
    }

    private var panelBorderColor: Color {
        Color(nsColor: NSColor.separatorColor).opacity(0.75)
    }

    var body: some View {
        Group {
            if manager.isVaultTransitioning {
                vaultTransitionView
            } else if manager.isLocked {
                lockedView
            } else {
                HStack(alignment: .top, spacing: 12) {
                    sidebar
                        .frame(minWidth: 360, idealWidth: 430, maxWidth: 520)

                    detailPane
                        .frame(minWidth: 520, maxWidth: .infinity)
                }
            }
        }
        .padding(14)
        .frame(minWidth: 1_040, minHeight: 700)
        .background(Color(nsColor: NSColor.windowBackgroundColor))
        .toolbar {
            ToolbarItemGroup {
                if settings.persistHistory,
                   manager.hasSavedSnippetsAvailable,
                   !manager.savedSnippetsLoaded
                {
                    Button("Load Saved Snippets") {
                        Task {
                            await manager.loadSavedSnippets()
                        }
                    }
                    .disabled(manager.isLocked || manager.isVaultTransitioning)
                }

                Button("New Snippet") {
                    snippetDraft = SnippetEditorDraft(mode: .create)
                }
                .accessibilityIdentifier("newSnippet")
                .disabled(manager.isLocked || manager.isVaultTransitioning)

                if settings.lockProtectionEnabled {
                    if manager.isLocked {
                        Button("Unlock") {
                            Task {
                                await manager.unlock()
                            }
                        }
                        .disabled(manager.isVaultTransitioning)
                    } else {
                        Button("Lock") {
                            Task {
                                await manager.lock()
                            }
                        }
                        .disabled(manager.isVaultTransitioning)
                    }
                }

                Menu {
                    Button("Pause 5 Minutes") {
                        manager.pauseCapture(for: 5 * 60)
                    }
                    Button("Pause 15 Minutes") {
                        manager.pauseCapture(for: 15 * 60)
                    }
                    Button("Pause 30 Minutes") {
                        manager.pauseCapture(for: 30 * 60)
                    }
                    if manager.isPrivacyPaused {
                        Divider()
                        Button("Resume Now") {
                            manager.resumeCapture()
                        }
                    }
                } label: {
                    Label(
                        manager.isPrivacyPaused ? "Privacy \(manager.privacyPauseStatus ?? "")" : "Privacy Pause",
                        systemImage: manager.isPrivacyPaused ? "pause.circle.fill" : "pause.circle"
                    )
                }
                .disabled(manager.isLocked || manager.isVaultTransitioning)

                Button(manager.isMonitoringEnabled ? "Pause" : "Resume") {
                    manager.toggleMonitoring()
                }
                .disabled(manager.isLocked || manager.isVaultTransitioning)

                Button("Clear Unpinned", role: .destructive) {
                    manager.clearUnpinnedHistory()
                }
                .disabled(manager.isLocked || manager.isVaultTransitioning)
            }

            ToolbarItem {
                Button {
                    searchFieldFocused = true
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .help("Focus search")
                .disabled(manager.isLocked || manager.isVaultTransitioning)
            }
        }
        .sheet(item: $snippetDraft) { draft in
            SnippetEditorView(
                draft: draft,
                persistsSnippets: settings.persistHistory,
                onSave: saveSnippet
            )
        }
        .sheet(
            isPresented: Binding(
                get: { qrCodeText != nil },
                set: { if !$0 { qrCodeText = nil } }
            )
        ) {
            qrCodeSheet
        }
        .sheet(item: $manager.pendingWebSearch) { request in
            VStack(alignment: .leading, spacing: 16) {
                Text("Search Google?").font(.title2.bold())
                Text("Your browser will send this text to Google.")
                ScrollView {
                    Text(verbatim: request.query)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(height: 140)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                HStack {
                    Spacer()
                    Button("Cancel") { manager.pendingWebSearch = nil }
                        .keyboardShortcut(.cancelAction)
                    Button("Search Google") {
                        if let url = manager.confirmedWebSearchURL(for: request) {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
            .frame(width: 440)
        }
        .sheet(isPresented: $isShowingSecurityOnboarding) {
            SecurityOnboardingView {
                onboardingTourVersion = currentOnboardingTourVersion
            }
                .environmentObject(settings)
                .environmentObject(manager)
        }
        .alert(
            "Vault Operation Incomplete",
            isPresented: Binding(
                get: { manager.lockFailureMessage != nil },
                set: { if !$0 { manager.dismissLockFailure() } }
            )
        ) {
            Button("OK") {
                manager.dismissLockFailure()
            }
        } message: {
            Text(manager.lockFailureMessage ?? "The secure vault operation did not complete.")
        }
        .onAppear {
            let shouldShowUpdatedTour = onboardingTourVersion < currentOnboardingTourVersion
            selectedItemID = manager.filteredItems.first?.id
            clearSelectedPayload()
            isShowingSecurityOnboarding = !settings.onboardingCompleted || shouldShowUpdatedTour
        }
        .onChange(of: manager.filteredItems.map(\.id)) { _, ids in
            guard !ids.isEmpty else {
                selectedItemID = nil
                clearSelectedPayload()
                return
            }

            guard let selectedItemID else {
                self.selectedItemID = ids[0]
                clearSelectedPayload()
                return
            }

            if !ids.contains(selectedItemID) {
                self.selectedItemID = ids[0]
                clearSelectedPayload()
            }
        }
        .onChange(of: selectedItemID) { _, _ in
            clearSelectedPayload()
        }
        .onChange(of: selectedItem?.encryptedPayload) { _, _ in
            clearSelectedPayload()
        }
        .onChange(of: manager.items.map(\.id)) { _, ids in
            if let sourceID = snippetDraft?.mode.sourceItemID, !ids.contains(sourceID) {
                resetSnippetComposer()
            }
        }
        .onChange(of: manager.isLocked) { _, isLocked in
            if isLocked {
                clearSelectedPayload()
                qrCodeText = nil
                resetSnippetComposer()
                return
            }
            selectedItemID = manager.filteredItems.first?.id ?? selectedItemID
        }
        .onChange(of: manager.isVaultTransitioning) { _, isTransitioning in
            if isTransitioning {
                clearSelectedPayload()
                qrCodeText = nil
                resetSnippetComposer()
            }
        }
        .onChange(of: settings.onboardingCompleted) { _, completed in
            if completed {
                isShowingSecurityOnboarding = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .copareFocusSearchRequested)) { _ in
            guard !manager.isLocked else {
                return
            }
            searchFieldFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .copareOpenOnboardingRequested)) { _ in
            isShowingSecurityOnboarding = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            clearSelectedPayload()
            manager.pendingWebSearch = nil
            qrCodeText = nil
        }
        .onDisappear {
            manager.pendingWebSearch = nil
            clearSelectedPayload()
            qrCodeText = nil
        }
        .task(id: selectedPayloadRefreshID) {
            guard selectedPayload != nil else {
                return
            }

            let delay = UInt64(selectedPayloadRetentionSeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: delay)

            guard !Task.isCancelled else {
                return
            }

            clearSelectedPayload()
        }
        .task(id: qrCodeText) {
            guard qrCodeText != nil else {
                return
            }

            let delay = UInt64(selectedPayloadRetentionSeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else {
                return
            }
            qrCodeText = nil
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                Label("\(manager.items.count) items", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            panel {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)

                    TextField("Search text, URLs, files, snippets", text: $manager.searchText)
                        .textFieldStyle(.plain)
                        .focused($searchFieldFocused)
                        .accessibilityIdentifier("historySearch")

                    if !manager.searchText.isEmpty {
                        Button {
                            manager.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 10) {
                Label(monitoringStatusLabel, systemImage: monitoringStatusIcon)
                    .font(.caption)
                    .foregroundStyle(manager.isPrivacyPaused ? .orange : .secondary)

                if manager.securityCounters.sensitiveContentBlocked > 0 {
                    Label("\(manager.securityCounters.sensitiveContentBlocked) sensitive blocked", systemImage: "shield.slash")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if manager.securityCounters.excludedApplicationSkips > 0 {
                    Label("\(manager.securityCounters.excludedApplicationSkips) app skips", systemImage: "app.badge")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if manager.securityCounters.expiredEntriesRemoved > 0 {
                    Label("\(manager.securityCounters.expiredEntriesRemoved) expired", systemImage: "timer")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if manager.securityCounters.privacyPauses > 0 {
                    Label("\(manager.securityCounters.privacyPauses) privacy pauses", systemImage: "pause.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 2)

            Picker("Filter", selection: $manager.activeFilter) {
                ForEach(ClipboardFilter.allCases) { filter in
                    Text(filter.label).tag(filter)
                }
            }
            .pickerStyle(.segmented)

            if manager.hasSavedSnippetsAvailable && !manager.savedSnippetsLoaded {
                panel {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Saved snippets are locked at rest")
                                .font(.subheadline.weight(.semibold))

                            Text("Load them only when you need them. This may trigger a single system authentication prompt.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button("Load") {
                            Task {
                                await manager.loadSavedSnippets()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }

            ScrollViewReader { proxy in
                ZStack {
                    List {
                        ForEach(manager.filteredItems) { item in
                            ClipboardRowView(
                                item: item,
                                isSelected: selectedItemID == item.id,
                                sourceAppName: manager.sourceApplicationName(for: item),
                                onCopy: { manager.copyToClipboard(item) },
                                onCopyPlainText: supportsPlainTextCopy(for: item) ? { manager.copyAsPlainText(item) } : nil,
                                onCopyCleanText: supportsPlainTextCopy(for: item) ? { manager.copyCleanText(item) } : nil,
                                onCopyMarkdown: supportsMarkdownCopy(for: item) ? { manager.copyAsMarkdown(item) } : nil,
                                onOpenURL: item.type == .url ? { manager.openURL(item) } : nil,
                                onSearchWeb: manager.canSearchWeb(item) ? { manager.requestWebSearch(for: item) } : nil,
                                onShowQRCode: supportsPlainTextCopy(for: item) ? { qrCodeText = manager.qrCodeText(for: item) } : nil,
                                onEditSnippet: item.isSnippet ? { openSnippetEditor(for: item, mode: .edit(item.id)) } : nil,
                                onDuplicateSnippet: item.isSnippet ? { openSnippetEditor(for: item, mode: .duplicate(item.id)) } : nil,
                                onSaveAsSnippet: canPromoteToSnippet(item) ? { openSnippetEditor(for: item, mode: .promote(item.id)) } : nil,
                                onTogglePin: { manager.togglePin(itemID: item.id) },
                                onDelete: { manager.remove(itemID: item.id) }
                            )
                            .id(item.id)
                            .onTapGesture {
                                selectedItemID = item.id
                            }
                            .listRowInsets(EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .padding(2)
                    .onChange(of: manager.items.map(\.id)) { oldIDs, newIDs in
                        autoScrollToLatest(with: proxy, oldIDs: oldIDs, newIDs: newIDs)
                    }
                    .onAppear {
                        if let firstVisibleItemID = manager.filteredItems.first?.id {
                            DispatchQueue.main.async {
                                proxy.scrollTo(firstVisibleItemID, anchor: .top)
                            }
                        }
                    }

                    if manager.filteredItems.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "tray")
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(.secondary)

                            Text("No clipboard items")
                                .font(.headline)

                            Text("Copy something on macOS to start history capture.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(22)
                    }
                }
                .background(panelColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(panelBorderColor, lineWidth: 0.9)
                )
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var lockedView: some View {
        panel {
            VStack(spacing: 14) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text("CoPaRe is locked")
                    .font(.title2.bold())

                Text("Unlock the app to restore clipboard history. Capture is paused while CoPaRe is locked.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if settings.lockProtectionEnabled {
                    Button("Unlock CoPaRe") {
                        Task {
                            await manager.unlock()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(manager.isVaultTransitioning)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var vaultTransitionView: some View {
        panel {
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)

                Text("Updating the secure vault…")
                    .font(.title2.bold())

                Text("Clipboard capture and history changes are paused until this finishes.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var detailPane: some View {
        Group {
            if let item = selectedItem {
                panel {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: item.type.symbolName)
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 34, height: 34)
                                .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.preview.isEmpty ? item.type.label : item.preview)
                                    .font(.title3.weight(.semibold))
                                    .lineLimit(2)

                                Text(item.isSnippet ? item.origin.label : item.type.label)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)

                                if let sourceAppName = manager.sourceApplicationName(for: item), !item.isSnippet {
                                    Label(sourceAppName, systemImage: "app")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                if !item.tags.isEmpty {
                                    HStack(spacing: 6) {
                                        ForEach(item.tags, id: \.self) { tag in
                                            Text("#\(tag)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .padding(.vertical, 2)
                                                .padding(.horizontal, 6)
                                                .background(Color.secondary.opacity(0.12), in: Capsule())
                                        }
                                    }
                                }
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 3) {
                                Text(item.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        detailContent(for: item, payload: displayedPayload(for: item))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(14)
                            .background(Color(nsColor: NSColor.textBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        if item.type == .image {
                            imageTextStatus
                        }

                        HStack(spacing: 10) {
                            if item.encryptedPayload != nil && displayedPayload(for: item) == nil {
                                Button {
                                    revealSelectedPayload()
                                } label: {
                                    Label("Reveal Content", systemImage: "eye")
                                }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("revealClipboardContent")
                            }

                            Button {
                                manager.copyToClipboard(item)
                            } label: {
                                Label("Copy Again", systemImage: "doc.on.doc")
                            }
                            .buttonStyle(.borderedProminent)

                            if item.type == .image {
                                Button {
                                    copyTextFromSelectedImage()
                                } label: {
                                    if imageTextExtraction.status == .recognizing {
                                        HStack(spacing: 6) {
                                            ProgressView().controlSize(.small)
                                            Text("Reading Text…")
                                        }
                                    } else {
                                        Label("Copy Text", systemImage: "text.viewfinder")
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(displayedPayload(for: item)?.imagePNGData == nil
                                          || imageTextExtraction.status == .recognizing)
                                .help("Reveal the image, then recognize and copy its text locally on this Mac.")
                                .accessibilityIdentifier("copyImageText")
                            }

                            Menu {
                                if item.isSnippet {
                                    Button("Edit Snippet…") {
                                        openSnippetEditor(for: item, mode: .edit(item.id))
                                    }
                                    Button("Duplicate Snippet…") {
                                        openSnippetEditor(for: item, mode: .duplicate(item.id))
                                    }
                                    Divider()
                                } else if canPromoteToSnippet(item) {
                                    Button("Save as Snippet…") {
                                        openSnippetEditor(for: item, mode: .promote(item.id))
                                    }
                                    Divider()
                                }

                                if supportsPlainTextCopy(for: item) {
                                    Button("Copy as Plain Text") {
                                        manager.copyAsPlainText(item)
                                    }
                                    Button("Copy Clean Text") {
                                        manager.copyCleanText(item)
                                    }
                                    if supportsMarkdownCopy(for: item) {
                                        Button("Copy as Markdown") {
                                            manager.copyAsMarkdown(item)
                                        }
                                    }
                                    if manager.canSearchWeb(item) {
                                        Button("Search Web…") {
                                            manager.requestWebSearch(for: item)
                                        }
                                    }
                                    Button("Show QR Code") {
                                        qrCodeText = manager.qrCodeText(for: item)
                                    }
                                    Divider()
                                }

                                if item.type == .file {
                                    Button("Reveal in Finder") {
                                        manager.revealFiles(of: item)
                                    }
                                }

                                if item.type == .url {
                                    Button("Open URL") {
                                        manager.openURL(item)
                                    }
                                }

                                Button(item.isPinned ? "Unpin" : "Pin") {
                                    manager.togglePin(itemID: item.id)
                                }

                                Divider()

                                Button("Secure Delete", role: .destructive) {
                                    manager.remove(itemID: item.id)
                                }
                            } label: {
                                Label("More", systemImage: "ellipsis.circle")
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("clipboardItemActions")

                            Spacer()
                        }
                    }
                }
            } else {
                panel {
                    VStack(spacing: 10) {
                        Image(systemName: "rectangle.stack")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(.secondary)

                        Text("Clipboard history")
                            .font(.title2.bold())

                        Text("Select an entry from the list to view and manage its content.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var qrCodeSheet: some View {
        VStack(spacing: 14) {
            Text("QR Code")
                .font(.title3.bold())

            if let qrCodeText, let image = qrImage(from: qrCodeText) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 260, height: 260)

                Text(qrCodeText.previewSnippet(maxLength: 120))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            } else {
                Label(
                    "This content is too large to encode as a QR code.",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }

            Button("Close") {
                qrCodeText = nil
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(20)
        .frame(width: 340, height: 390)
    }

    @ViewBuilder
    private func detailContent(for item: ClipboardHistoryItem, payload: ClipboardItemPayload?) -> some View {
        switch item.type {
        case .text, .url:
            ScrollView {
                if let plainText = payload?.plainText {
                    Text(plainText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .font(.system(size: 14, weight: .regular, design: .monospaced))
                } else {
                    protectedContentPlaceholder("Text content is hidden until you choose Reveal Content or Copy Again.")
                }
            }

        case .image:
            if let data = payload?.imagePNGData, let image = NSImage(data: data) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 420)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        Text(item.preview)
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                protectedContentPlaceholder("Image content is hidden until you choose Reveal Content or Copy Again.")
            }

        case .file:
            if let paths = payload?.filePaths {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(paths, id: \.self) { path in
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                            } label: {
                                HStack(spacing: 8) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                        .resizable()
                                        .frame(width: 24, height: 24)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(URL(fileURLWithPath: path).lastPathComponent)
                                            .font(.system(size: 13, weight: .semibold))
                                            .lineLimit(1)

                                        Text(fileMetadataSummary(for: path))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 10)
                                .background(panelColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                protectedContentPlaceholder("File paths are hidden until you choose Reveal Content or Copy Again.")
            }
        }
    }

    @ViewBuilder
    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(panelColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(panelBorderColor, lineWidth: 0.9)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func autoScrollToLatest(with proxy: ScrollViewProxy, oldIDs: [UUID], newIDs: [UUID]) {
        guard let newestItemID = newIDs.first else {
            return
        }

        guard oldIDs.first != newestItemID else {
            return
        }

        guard manager.filteredItems.contains(where: { $0.id == newestItemID }) else {
            return
        }

        selectedItemID = newestItemID

        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.2)) {
                proxy.scrollTo(newestItemID, anchor: .top)
            }
        }
    }

    private func refreshSelectedPayload() {
        guard let item = selectedItem else {
            clearSelectedPayload()
            return
        }

        if selectedPayloadItemID == item.id, selectedPayload != nil {
            return
        }

        selectedPayload = item.decryptedPayload()
        selectedPayloadItemID = item.id
        selectedPayloadRefreshID = UUID()
    }

    private func displayedPayload(for item: ClipboardHistoryItem) -> ClipboardItemPayload? {
        selectedPayloadItemID == item.id ? selectedPayload : nil
    }

    private func revealSelectedPayload() {
        refreshSelectedPayload()
    }

    private func clearSelectedPayload() {
        imageTextExtraction.cancel()
        selectedPayload = nil
        selectedPayloadItemID = nil
        selectedPayloadRefreshID = UUID()
    }

    private func protectedContentPlaceholder(_ message: String) -> some View {
        Text(message)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func resetSnippetComposer() {
        snippetDraft = nil
    }

    private func canPromoteToSnippet(_ item: ClipboardHistoryItem) -> Bool {
        !item.isSnippet && (item.type == .text || item.type == .url)
    }

    private func openSnippetEditor(for item: ClipboardHistoryItem, mode: SnippetEditorDraft.Mode) {
        guard !manager.isLocked, !manager.isVaultTransitioning,
              let currentItem = manager.item(with: item.id),
              let body = currentItem.decryptedPayload()?.plainText
        else { return }

        let title: String
        if case .duplicate = mode {
            title = String(currentItem.preview.prefix(75)) + " copy"
        } else {
            title = currentItem.isSnippet ? currentItem.preview : ""
        }
        snippetDraft = SnippetEditorDraft(
            mode: mode,
            title: title,
            body: body,
            tags: currentItem.tags.joined(separator: ", ")
        )
    }

    private func saveSnippet(_ draft: SnippetEditorDraft) -> Bool {
        guard draft.canSave, !manager.isLocked, !manager.isVaultTransitioning else { return false }
        let tags = ClipboardHistoryItem.parseTags(draft.tags)
        if case .edit(let itemID) = draft.mode {
            let saved = manager.updateSnippet(itemID: itemID, title: draft.title, body: draft.body, tags: tags)
            if saved { clearSelectedPayload() }
            return saved
        }
        if let sourceID = draft.mode.sourceItemID, manager.item(with: sourceID) == nil {
            return false
        }
        return manager.addSnippet(title: draft.title, body: draft.body, tags: tags) != nil
    }

    private func copyTextFromSelectedImage() {
        guard !manager.isLocked, !manager.isVaultTransitioning, NSApp.isActive,
              let item = selectedItem, item.type == .image,
              let imageData = displayedPayload(for: item)?.imagePNGData
        else { return }

        imageTextExtraction.extractAndCopy(imageData: imageData) { text in
            guard !manager.isLocked, !manager.isVaultTransitioning, NSApp.isActive,
                  selectedItemID == item.id,
                  selectedPayloadItemID == item.id,
                  displayedPayload(for: item)?.imagePNGData != nil,
                  let currentItem = manager.item(with: item.id),
                  currentItem.encryptedPayload == item.encryptedPayload,
                  currentItem.digest == item.digest
            else { return false }
            return manager.copyRecognizedText(text, from: item.id)
        }
    }

    @ViewBuilder
    private var imageTextStatus: some View {
        switch imageTextExtraction.status {
        case .idle, .recognizing:
            EmptyView()
        case .copied:
            Label("Recognized text copied. No text was added to history.", systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .noText:
            Label("No readable text was found in this image.", systemImage: "text.viewfinder")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .failed:
            Label("Text recognition could not finish. Try another image.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func supportsPlainTextCopy(for item: ClipboardHistoryItem) -> Bool {
        item.type != .image
    }

    private func supportsMarkdownCopy(for item: ClipboardHistoryItem) -> Bool {
        item.type != .image
    }

    private var monitoringStatusLabel: String {
        if let privacyPauseStatus = manager.privacyPauseStatus {
            return "Privacy paused \(privacyPauseStatus)"
        }
        return manager.isMonitoringEnabled ? "Monitoring on" : "Monitoring paused"
    }

    private var monitoringStatusIcon: String {
        if manager.isPrivacyPaused {
            return "pause.shield"
        }
        return manager.isMonitoringEnabled ? "waveform" : "pause.fill"
    }

    private func fileMetadataSummary(for path: String) -> String {
        let url = URL(fileURLWithPath: path)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else {
            return url.path
        }

        var parts = [url.path]
        if let fileSize = attributes[.size] as? NSNumber {
            parts.append(ByteCountFormatter.string(fromByteCount: fileSize.int64Value, countStyle: .file))
        }
        if let modifiedAt = attributes[.modificationDate] as? Date {
            parts.append(modifiedAt.formatted(date: .abbreviated, time: .omitted))
        }
        return parts.joined(separator: " · ")
    }

    private func qrImage(from text: String) -> NSImage? {
        guard let data = text.data(using: .utf8) else {
            return nil
        }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else {
            return nil
        }

        let scaledImage = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let representation = NSCIImageRep(ciImage: scaledImage)
        let image = NSImage(size: representation.size)
        image.addRepresentation(representation)
        return image
    }
}
