import CryptoKit
import Foundation
import LocalAuthentication
import Security

enum KeychainKeyProviderError: Error {
    case invalidKeyData
    case missingKey
    case keychainFailure(OSStatus)
    case accessControlCreationFailed
}

/// Keychain is authoritative. Never cache key bytes or use preferences to decide
/// whether it is safe to replace a key. Legacy items are only candidates for
/// authenticated reads of data written by previous versions.
nonisolated struct KeychainKeyProvider {
    enum Location: Sendable { case dataProtection, legacy }

    private let service: String
    private let requiresUserPresence: Bool
    private let account = "clipboard-history-encryption-key"
    private let operationPrompt = "Authenticate to access saved CoPaRe snippets"

    init(service: String = "io.copare.app", requiresUserPresence: Bool = false) {
        self.service = service
        self.requiresUserPresence = requiresUserPresence
    }

    func loadExistingKey(
        authenticationContext: LAContext? = nil,
        validating: ((SymmetricKey) -> Bool)? = nil
    ) throws -> SymmetricKey {
        for location in [Location.dataProtection, .legacy] {
            if let key = try readKey(at: location, authenticationContext: authenticationContext),
               validating?(key) ?? true {
                return key
            }
        }
        throw KeychainKeyProviderError.missingKey
    }

    /// Only call this for a new vault or session. SecItemAdd is insert-only.
    /// If another writer won the race, read its key instead of overwriting it.
    func loadOrCreateKey(authenticationContext: LAContext? = nil) throws -> SymmetricKey {
        let context = requiresUserPresence ? (authenticationContext ?? makeAuthenticationContext()) : nil
        if let key = try readKey(at: .dataProtection, authenticationContext: context) {
            return key
        }

        let key = SymmetricKey(size: .bits256)
        var query = baseQuery(at: .dataProtection)
        query[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        if requiresUserPresence {
            guard let accessControl = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, nil
            ) else {
                throw KeychainKeyProviderError.accessControlCreationFailed
            }
            query[kSecAttrAccessControl as String] = accessControl
            query[kSecUseAuthenticationContext as String] = context
        } else {
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            throw KeychainKeyProviderError.keychainFailure(status)
        }
        // Verify custody before allowing any ciphertext to depend on this key.
        guard let persisted = try readKey(at: .dataProtection, authenticationContext: context) else {
            throw KeychainKeyProviderError.missingKey
        }
        guard status == errSecDuplicateItem || persisted == key else {
            throw KeychainKeyProviderError.invalidKeyData
        }
        return persisted
    }

    func deleteKey() throws {
        var firstFailure: OSStatus?
        for location in [Location.dataProtection, .legacy] {
            var query = baseQuery(at: location)
            var status = SecItemDelete(query as CFDictionary)
            if requiresUserPresence && (status == errSecInteractionNotAllowed || status == errSecAuthFailed) {
                query[kSecUseAuthenticationContext as String] = makeAuthenticationContext()
                status = SecItemDelete(query as CFDictionary)
            }
            if status != errSecSuccess && status != errSecItemNotFound {
                firstFailure = firstFailure ?? status
            }
        }
        if let firstFailure {
            throw KeychainKeyProviderError.keychainFailure(firstFailure)
        }
    }

    func readKey(at location: Location, authenticationContext: LAContext?) throws -> SymmetricKey? {
        var query = baseQuery(at: location)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        if requiresUserPresence {
            query[kSecUseAuthenticationContext as String] = authenticationContext ?? makeAuthenticationContext()
        }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let bytes = result as? Data, bytes.count == 32 else {
                throw KeychainKeyProviderError.invalidKeyData
            }
            return SymmetricKey(data: bytes)
        case errSecItemNotFound:
            return nil
        default:
            // Cancellation, permissions and transient failures never become
            // "missing" and must not trigger a fallback to a weaker keychain.
            throw KeychainKeyProviderError.keychainFailure(status)
        }
    }

    private func baseQuery(at location: Location) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: location == .dataProtection,
        ]
    }

    private func makeAuthenticationContext() -> LAContext {
        let context = LAContext()
        context.localizedReason = operationPrompt
        return context
    }
}
