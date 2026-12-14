import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SnippetBackupAction: String, Identifiable {
    case export, restore

    var id: String { rawValue }
}

struct SnippetBackupView: View {
    @EnvironmentObject private var manager: ClipboardManager
    @Environment(\.dismiss) private var dismiss
    let action: SnippetBackupAction
    let onComplete: (String) -> Void
    @State private var password = ""
    @State private var confirmation = ""
    @State private var generatedPassword = false
    @State private var revealGeneratedPassword = false
    @State private var savedPassword = false
    @State private var recoveryKey: String?
    @State private var revealRecoveryKey = false
    @State private var savedRecoveryKey = false
    @State private var usingRecoveryKey = false
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var operation: Task<Void, Never>?

    private var isExport: Bool { action == .export }
    private var canContinue: Bool {
        guard !isWorking, !manager.isLocked, !manager.isVaultTransitioning, !password.isEmpty,
              password.utf8.count <= EncryptedSnippetBackup.maximumPasswordBytes else { return false }
        guard isExport else { return true }
        guard recoveryKey == nil || savedRecoveryKey else { return false }
        if generatedPassword { return savedPassword }
        return password.count >= EncryptedSnippetBackup.minimumPasswordCharacters
            && confirmation.utf8.count <= EncryptedSnippetBackup.maximumPasswordBytes && password == confirmation
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isExport ? "Create Encrypted Backup" : "Restore Encrypted Backup")
                .font(.title2.bold())
            Text(isExport
                 ? "Restore this backup with CoPaRe 1.7 or later. Keep your password separate from the file. CoPaRe cannot retrieve it."
                 : "Open a backup from CoPaRe 1.5, 1.6 or 1.7. Existing snippets are kept and duplicates are skipped.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !isWorking {
                if isExport { exportFields } else { restoreFields }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("backupError")
            }

            HStack {
                if isWorking {
                    ProgressView().controlSize(.small)
                    Text(isExport ? "Encrypting snippets…" : "Decrypting backup…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { cancelAndDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isExport ? "Save Backup…" : "Choose Backup…") { chooseFileAndTransfer() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canContinue)
            }
        }
        .padding(24)
        .frame(width: 500)
        .onChange(of: manager.isLocked) { _, locked in
            if locked { cancelAndDismiss() }
        }
        .onChange(of: manager.isVaultTransitioning) { _, transitioning in
            if transitioning { cancelAndDismiss() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            hideSecrets()
        }
        .onDisappear {
            operation?.cancel()
            clearCredentials()
        }
    }

    @ViewBuilder
    private var exportFields: some View {
        if generatedPassword {
            generatedSecret("Backup password", value: password, visible: $revealGeneratedPassword,
                            recorded: $savedPassword, acknowledgement: "I saved the password, including all hyphens.")
            Button("Use my own password") { clearPassword() }
        } else {
            SecureField("Backup password", text: $password).textContentType(.newPassword)
            if password.isEmpty {
                Button("Generate and Show Password") { generateSecret(recovery: false) }
            }
            SecureField("Repeat password", text: $confirmation).textContentType(.newPassword)
            if !confirmation.isEmpty, confirmation != password {
                Text("The passwords do not match.").font(.footnote).foregroundStyle(.red)
            } else {
                Text("Use a long, unique passphrase of at least 12 characters.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }

        Divider()
        if let recoveryKey {
            generatedSecret("Recovery key", value: recoveryKey, visible: $revealRecoveryKey,
                            recorded: $savedRecoveryKey, acknowledgement: "I stored this key separately from my backup.")
            Text("Anyone with this key and the file can read the backup without your password.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Remove Recovery Key") { clearRecoveryKey() }
        } else {
            Button("Generate and Show Recovery Key") { generateSecret(recovery: true) }
            Text("Optional. This separate key can open this backup if you forget the password.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var restoreFields: some View {
        Picker("Unlock with", selection: $usingRecoveryKey) {
            Text("Password").tag(false)
            Text("Recovery Key").tag(true)
        }
        .pickerStyle(.segmented)
        .onChange(of: usingRecoveryKey) { _, _ in
            clearCredentials()
            errorMessage = nil
        }
        SecureField(usingRecoveryKey ? "Recovery key" : "Backup password", text: $password)
            .textContentType(.password)
        if usingRecoveryKey {
            Text("Use the key generated for this specific backup in CoPaRe 1.7 or later. Hyphens and spaces are optional.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func generatedSecret(_ title: String, value: String, visible: Binding<Bool>,
                                 recorded: Binding<Bool>, acknowledgement: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button(visible.wrappedValue ? "Hide" : "Show") {
                    let show = !visible.wrappedValue
                    hideSecrets()
                    visible.wrappedValue = show
                }
                .accessibilityLabel(visible.wrappedValue ? "Hide \(title)" : "Show \(title)")
            }
            if visible.wrappedValue {
                Text(verbatim: value)
                    .font(.system(.body, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.disabled)
                    .privacySensitive()
            }
            Toggle(acknowledgement, isOn: recorded)
                .onChange(of: recorded.wrappedValue) { _, checked in
                    if checked { visible.wrappedValue = false }
                }
        }
    }

    private func generateSecret(recovery: Bool) {
        do {
            let generated = try EncryptedSnippetBackup.generatePassword()
            hideSecrets()
            if recovery {
                recoveryKey = generated
                savedRecoveryKey = false
                revealRecoveryKey = true
            } else {
                password = generated
                confirmation = ""
                generatedPassword = true
                savedPassword = false
                revealGeneratedPassword = true
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func hideSecrets() {
        revealGeneratedPassword = false
        revealRecoveryKey = false
    }

    private func clearCredentials() {
        clearPassword()
        clearRecoveryKey()
    }

    private func clearPassword() {
        revealGeneratedPassword = false
        generatedPassword = false
        savedPassword = false
        password = ""
        confirmation = ""
    }

    private func clearRecoveryKey() {
        revealRecoveryKey = false
        recoveryKey = nil
        savedRecoveryKey = false
    }

    private func chooseFileAndTransfer() {
        guard canContinue else { return }
        hideSecrets()
        let url: URL
        if isExport {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "CoPaRe Snippets v3.encrypted.json"
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
            url = selectedURL
        } else {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
            url = selectedURL
        }

        guard canContinue else { return }
        let transferPassword = password
        let transferRecoveryKey = recoveryKey
        let restoreWithKey = usingRecoveryKey
        clearCredentials()
        errorMessage = nil
        isWorking = true
        operation = Task { @MainActor in
            defer { isWorking = false }
            do {
                let message: String
                if isExport {
                    try await manager.exportEncryptedSnippets(to: url, password: transferPassword, recoveryKey: transferRecoveryKey)
                    message = transferRecoveryKey == nil
                        ? "Encrypted backup saved and verified. Keep its password in a safe place."
                        : "Encrypted backup saved and verified. Either the password or the recovery key can open this file."
                } else {
                    let count = try await manager.importEncryptedSnippets(from: url, password: transferPassword, usingRecoveryKey: restoreWithKey)
                    message = count == 0 ? "No new snippets to restore." : "Restored \(count) snippet\(count == 1 ? "" : "s") from the encrypted backup."
                }
                try Task.checkCancellation()
                onComplete(message)
                dismiss()
            } catch is CancellationError {
                // Dismissal, locking, or cancellation intentionally ends the operation.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func cancelAndDismiss() {
        operation?.cancel()
        clearCredentials()
        dismiss()
    }
}
