import CryptoKit
import Foundation
import Testing
@testable import CoPaRe

@Suite(.serialized)
struct EncryptedSnippetBackupTests {
    // Produced once by compiling the original EncryptedSnippetBackup and
    // SnippetTransfer from tag v1.5.1. The source password used NFD.
    private let legacyBackup = Data(#"{"cipher":"AES-256-GCM","format":"CoPaRe encrypted snippets","iterations":600000,"kdf":"PBKDF2-HMAC-SHA256","salt":"VD7EfEgWmDLG2/CskH4BzhYdY3HBvZHIbqO37ZsX9F8=","sealed":"ExQmZV4JKqqZXds9uZsS52anm/D1b5qxnG/3io3Fm5EX2nMDZm8Ods/TdX5YZZnOFOV/z4CnmiHptXKeevMgd0blZMYcF4Ne8epMm5W+CXE4r5bUNhcGaBf3bUe2tqwPLijsjaExfAWZWGPgSyox6UGzyzARxAHNIFlu54Ys/COoSc6eA9Jj+zs6Y0CHkonPa9/XCqB0IhZXvAnnphNnPDvMPT2TzjNhfQz7cQRqx3zyWUmGDQSIh9Gny/NkM7sqUku0Cjfi7+g1rAOi1hVK+/jOmZrwmhfQdxJ+/TlsjsMZ6eoYhTM1407DViNLUWNgR6YGZodwvhtSa6AiTcZNfP8fWa70VT6/uxd2Kz6O9BNCvJDaP9AjSLlxLfAnJqAK9KZLV/6FCAtsDweIEO+IxmxgsbDrHGbjT5uKOty/tOBZqqBAvVXp24aKjrG9bxuJ+XdWMkkibgA3CASCfMAJkUBp6dpoqgQYIPxd1i/trHUaM0ZLSGtsxPQ8704B","version":1}"#.utf8)
    private let legacyPassword = "backup-cafe\u{301}-v1-🔑"
    // Compiled EncryptedSnippetBackup and SnippetTransfer from tag v1.6.0
    // with its pinned Clibsodium dependency. This password also used NFD.
    private let v2Backup = Data(#"{"cipher":"AES-256-GCM","format":"CoPaRe encrypted snippets","iterations":3,"kdf":"Argon2id-v1.3","memoryKiB":65536,"normalization":"NFC","parallelism":1,"salt":"8WbkcjNP1xems2pV8YuYpg==","sealed":"BdzIGY0j66U7f8Hf9wwJ7cmlYTrAbX/UIBfwUWn4HPRMHEboVuCPh3WUMjwX8AdjTv2BNEvl9Dea1DnWH3L1S0E/uq4oRe24maDey1K/e2e/ZsPdCwSq+XXtwARi7VFbALlseLFQcMR3I9JAHeCVYb0nQqjJ08y2LXTvcNxYCazoE5+xnSzNaEzIBph3An9vFPka5vvh1rFo/8xcanzXo9Q2ZB5p+E5JrSazYtvn57UaNb/ZucVNK71c/ySpftkfzRjlP0yiUyW5Rz4UxaUBwv3wk/hc9TBSWWcIqvtZPzXSxfspQAv+0OZ1aPEfrqWGa6W0BqiFEqlM573+TEjNQNspX2idMJGtlISz+/8UzEI4XKL+JDrgHqMNvAStQawCjMckaqDGROMMVG2HIehA/b2RlqGmmlxgB0yVadbkIAUqX4b9T8vleG8lkFqOrLDpC+SNkQFByClHyFxCi3pkndPNgTtraRVvYeZbOKn97eTZZ0IzWee5zkP4PTQc","version":2}"#.utf8)
    private let v2Password = "backup-cafe\u{301}-v2-🔑"
    private let password = "correct horse battery staple"

    private func document() -> SnippetTransferDocument {
        let date = Date(timeIntervalSince1970: 1_750_000_000)
        return SnippetTransferDocument(version: 1, exportedAt: date, snippets: [
            SnippetTransferItem(title: "Private title", body: "  very private body\nwith whitespace  ", tags: ["work", "swift"], createdAt: date, updatedAt: date, pinned: true)
        ])
    }

    @Test func portableRoundTripPreservesAllContentAndRandomizesCiphertext() throws {
        let original = document()
        let first = try EncryptedSnippetBackup.encrypt(document: original, password: password)
        let second = try EncryptedSnippetBackup.encrypt(document: original, password: password)
        #expect(first != second)
        let visibleFile = try #require(String(data: first, encoding: .utf8))
        #expect(!visibleFile.contains("Private title"))
        #expect(!visibleFile.contains("very private body"))
        #expect(!visibleFile.contains(password))

        let restored = try EncryptedSnippetBackup.decrypt(data: first, password: password)
        #expect(restored.version == 1)
        #expect(restored.exportedAt == original.exportedAt)
        let snippet = try #require(restored.snippets.first)
        #expect(snippet.title == original.snippets[0].title)
        #expect(snippet.body == original.snippets[0].body)
        #expect(snippet.tags == original.snippets[0].tags)
        #expect(snippet.createdAt == original.snippets[0].createdAt)
        #expect(snippet.updatedAt == original.snippets[0].updatedAt)
        #expect(snippet.pinned)
    }

    @Test func wrongPasswordAndTamperedCiphertextReportSameFailure() throws {
        let data = try EncryptedSnippetBackup.encrypt(document: document(), password: password)
        #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
            try EncryptedSnippetBackup.decrypt(data: data, password: "another password entirely")
        }
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sealedString = try #require(json["sealed"] as? String)
        var sealed = try #require(Data(base64Encoded: sealedString))
        sealed[sealed.count - 1] ^= 1
        json["sealed"] = sealed.base64EncodedString()
        let modified = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
            try EncryptedSnippetBackup.decrypt(data: modified, password: password)
        }
    }

    @Test func restoresReal151BackupWithOriginalOrEquivalentUnicodePassword() throws {
        for spelling in [legacyPassword, "backup-café-v1-🔑"] {
            let restored = try EncryptedSnippetBackup.decrypt(data: legacyBackup, password: spelling)
            let item = try #require(restored.snippets.first)
            #expect(restored.snippets.count == 1)
            #expect(restored.exportedAt == Date(timeIntervalSince1970: 1_750_000_000))
            #expect(item.title == "1.5.1 fixture")
            #expect(item.body == "  portable content 🔐\nand newline  ")
            #expect(item.tags == ["legacy", "test"])
            #expect(item.pinned)
        }
        #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
            try EncryptedSnippetBackup.decrypt(data: legacyBackup, password: "backup-cafe-v1-🔑")
        }
    }

    @MainActor
    @Test func legacyBackupCanBeReexportedAndRestoredWithoutChangingTheOriginal() async throws {
        let source = try IsolatedClipboardFixture()
        let original = source.directory.appendingPathComponent("legacy.encrypted.json")
        try legacyBackup.write(to: original)
        #expect(try await source.manager.importEncryptedSnippets(from: original, password: legacyPassword) == 1)

        let upgraded = source.directory.appendingPathComponent("v3.encrypted.json")
        let newPassword = try EncryptedSnippetBackup.generatePassword()
        try await source.manager.exportEncryptedSnippets(to: upgraded, password: newPassword)
        #expect(try Data(contentsOf: original) == legacyBackup)
        let fields = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: upgraded)) as? [String: Any])
        #expect(fields["version"] as? Int == 3)

        let destination = try IsolatedClipboardFixture()
        #expect(try await destination.manager.importEncryptedSnippets(from: upgraded, password: newPassword) == 1)
        let restored = try #require(destination.manager.items.first)
        #expect(restored.preview == "1.5.1 fixture")
        #expect(restored.decryptedPayload()?.plainText == "  portable content 🔐\nand newline  ")
        #expect(restored.tags == ["legacy", "test"])
        #expect(restored.isPinned)
        #expect(try await destination.manager.importEncryptedSnippets(from: original, password: legacyPassword) == 0)
    }

    @Test func legacyMetadataIsAuthenticatedAndWorkBounded() throws {
        var json = try #require(JSONSerialization.jsonObject(with: legacyBackup) as? [String: Any])
        json["iterations"] = 600_001
        let changedMetadata = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
            try EncryptedSnippetBackup.decrypt(data: changedMetadata, password: legacyPassword)
        }
        for count in [0, 599_999, 2_000_001, Int.max] {
            json["iterations"] = count
            let modified = try JSONSerialization.data(withJSONObject: json)
            #expect(throws: EncryptedSnippetBackupError.invalidBackup) {
                try EncryptedSnippetBackup.decrypt(data: modified, password: legacyPassword)
            }
        }
    }

    @Test func readsV2UsingIndependentArgon2idReferenceVector() throws {
        // Reference implementation f57e61e, salt 0123456789abcdef,
        // -id -v 13 -m 16 -p 1 -t 3 -l 32 -r, UTF-8 input without newline.
        let key = SymmetricKey(data: Data([
            0xb3, 0x95, 0x3e, 0x07, 0x60, 0x57, 0x79, 0xfd, 0x17, 0x55, 0x90, 0x52, 0x9e, 0xb3, 0xdf, 0xfb,
            0x01, 0x73, 0xca, 0x59, 0x82, 0x6b, 0x6a, 0x74, 0x0a, 0xde, 0xdf, 0x13, 0xc1, 0x19, 0xa2, 0x13
        ]))
        let salt = Data("0123456789abcdef".utf8).base64EncodedString()
        let aad = Data("CoPaRe encrypted snippets\n2\nArgon2id-v1.3\nAES-256-GCM\n3\n65536\n1\nNFC\n\(salt)".utf8)
        let box = try AES.GCM.seal(SnippetTransfer.encode(document()), using: key, authenticating: aad)
        let sealed = try #require(box.combined)
        let fields: [String: Any] = [
            "format": "CoPaRe encrypted snippets", "version": 2, "kdf": "Argon2id-v1.3", "cipher": "AES-256-GCM",
            "iterations": 3, "memoryKiB": 65_536, "parallelism": 1, "normalization": "NFC",
            "salt": salt, "sealed": sealed.base64EncodedString()
        ]
        let data = try JSONSerialization.data(withJSONObject: fields)
        let restored = try EncryptedSnippetBackup.decrypt(data: data, password: "test-password-for-v2")
        #expect(restored.snippets.first?.body == document().snippets.first?.body)
    }

    @Test func restoresReal160BackupAndRejectsChangedCost() throws {
        for spelling in [v2Password, "backup-café-v2-🔑"] {
            let restored = try EncryptedSnippetBackup.decrypt(data: v2Backup, password: spelling)
            let item = try #require(restored.snippets.first)
            #expect(item.title == "1.6.0 fixture")
            #expect(item.body == "  portable content 🔐\nand newline  ")
            #expect(item.tags == ["legacy", "test"])
            #expect(item.pinned)
        }
        #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
            try EncryptedSnippetBackup.decrypt(data: v2Backup, password: "backup-cafe-v2-🔑")
        }
        var fields = try #require(JSONSerialization.jsonObject(with: v2Backup) as? [String: Any])
        fields["memoryKiB"] = 131_072
        let changed = try JSONSerialization.data(withJSONObject: fields)
        #expect(throws: EncryptedSnippetBackupError.invalidBackup) {
            try EncryptedSnippetBackup.decrypt(data: changed, password: v2Password)
        }
    }

    @MainActor
    @Test func v2ReexportsToRecoverableV3WithoutChangingOriginal() async throws {
        let fixture = try IsolatedClipboardFixture()
        let original = fixture.directory.appendingPathComponent("v2.encrypted.json")
        let upgraded = fixture.directory.appendingPathComponent("v3.encrypted.json")
        try v2Backup.write(to: original)
        #expect(try await fixture.manager.importEncryptedSnippets(from: original, password: v2Password) == 1)
        let key = try EncryptedSnippetBackup.generatePassword()
        try await fixture.manager.exportEncryptedSnippets(to: upgraded, password: password, recoveryKey: key)
        #expect(try Data(contentsOf: original) == v2Backup)
        let destination = try IsolatedClipboardFixture()
        #expect(try await destination.manager.importEncryptedSnippets(from: upgraded, password: key, usingRecoveryKey: true) == 1)
        #expect(destination.manager.items.first?.preview == "1.6.0 fixture")
        #expect(destination.manager.items.first?.decryptedPayload()?.plainText == "  portable content 🔐\nand newline  ")
        #expect(try await destination.manager.importEncryptedSnippets(from: upgraded, password: password) == 0)
    }

    @Test func opensIndependentV3FixtureWithBothCredentials() throws {
        // Generated with Python cryptography 51.0.1 (OpenSSL Argon2id, HKDF-SHA512, AESGCM).
        // File key 0x00...1f. Test nonces repeat 0x01, 0x02 and 0x03 respectively.
        let data = Data(#"{"format":"CoPaRe encrypted snippets","version":3,"kdf":"Argon2id-v1.3","cipher":"AES-256-GCM","iterations":3,"memoryKiB":131072,"parallelism":1,"normalization":"NFC","salt":"MDEyMzQ1Njc4OWFiY2RlZg==","passwordSlot":"AQEBAQEBAQEBAQEBBcvGrt+6NziNbp6W/6l46slBEoX3l7xVmwAn2yfVLf2cW4I7c65IhS6zOK9+3FhE","recoverySlot":"AgICAgICAgICAgICApmYd+czsIcggFlyU3vOME2Psl/eKM8ngxHzVUD2TWdsaWwQow2rpfCKPkZ4BiK/","sealed":"AwMDAwMDAwMDAwMDlWlKs3nhO3mwfzxP4Ygxf2o5hIS/nH3FoIdkLzQQn3+rMhHulNNG1XKbdDRbe2c43/QEwsLSNs9Kjm4r3LKBPG+7vFs/YaoxMe50l5zgxw=="}"#.utf8)
        let first = try EncryptedSnippetBackup.decrypt(data: data, password: "test-password-for-v3")
        let second = try EncryptedSnippetBackup.decrypt(
            data: data, password: String(repeating: "ABCD", count: 13), usingRecoveryKey: true)
        #expect(first.exportedAt == ISO8601DateFormatter().date(from: "2026-01-01T10:00:00Z"))
        #expect(first.exportedAt == second.exportedAt)
        #expect(first.snippets.isEmpty && second.snippets.isEmpty)
    }

    @Test func recoveryKeyIsOptionalAndIndependentOfPassword() throws {
        let key = try EncryptedSnippetBackup.generatePassword()
        let generatedPassword = try EncryptedSnippetBackup.generatePassword()
        let data = try EncryptedSnippetBackup.encrypt(document: document(), password: generatedPassword, recoveryKey: key)
        let visible = String(decoding: data, as: UTF8.self)
        #expect(!visible.contains(key) && !visible.contains(generatedPassword))
        #expect(!visible.contains(key.replacingOccurrences(of: "-", with: "")))
        for separator in ["-", " ", "", "\n"] {
            let input = key.replacingOccurrences(of: "-", with: separator)
            let content = try EncryptedSnippetBackup.decrypt(data: data, password: input, usingRecoveryKey: true)
            #expect(content.snippets.first?.body == document().snippets.first?.body)
        }
        #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
            try EncryptedSnippetBackup.decrypt(data: data, password: key)
        }
        for input in [generatedPassword, String(key.dropLast()), ""] {
            #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
                try EncryptedSnippetBackup.decrypt(data: data, password: input, usingRecoveryKey: true)
            }
        }
        for invalid in [generatedPassword, generatedPassword.replacingOccurrences(of: "-", with: ""), "short"] {
            #expect(throws: EncryptedSnippetBackupError.invalidRecoveryKey) {
                try EncryptedSnippetBackup.encrypt(document: document(), password: generatedPassword, recoveryKey: invalid)
            }
        }
        let passwordOnly = try EncryptedSnippetBackup.encrypt(document: document(), password: generatedPassword)
        for backup in [legacyBackup, v2Backup, passwordOnly] {
            #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
                try EncryptedSnippetBackup.decrypt(data: backup, password: generatedPassword, usingRecoveryKey: true)
            }
        }
    }

    @Test func bothCredentialsAuthenticateEntireEnvelope() throws {
        let key = try EncryptedSnippetBackup.generatePassword()
        let data = try EncryptedSnippetBackup.encrypt(document: document(), password: password, recoveryKey: key)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var nonces = Set<Data>()
        func checkRejected(_ modified: [String: Any]) throws {
            let changed = try JSONSerialization.data(withJSONObject: modified)
            #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
                try EncryptedSnippetBackup.decrypt(data: changed, password: password)
            }
            #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
                try EncryptedSnippetBackup.decrypt(data: changed, password: key, usingRecoveryKey: true)
            }
        }
        for name in ["salt", "sealed", "passwordSlot", "recoverySlot"] {
            let encoded = try #require(fields[name] as? String)
            var bytes = try #require(Data(base64Encoded: encoded))
            if name != "salt" { nonces.insert(bytes.prefix(12)) }
            bytes[bytes.count - 1] ^= 1
            var changed = fields
            changed[name] = bytes.base64EncodedString()
            try checkRejected(changed)
        }
        #expect(nonces.count == 3)
        var stripped = fields
        stripped["recoverySlot"] = nil
        try checkRejected(stripped)
        var swapped = fields
        swapped["passwordSlot"] = fields["recoverySlot"]
        swapped["recoverySlot"] = fields["passwordSlot"]
        try checkRejected(swapped)
        let passwordOnly = try EncryptedSnippetBackup.encrypt(document: document(), password: password)
        var injected = try #require(JSONSerialization.jsonObject(with: passwordOnly) as? [String: Any])
        injected["recoverySlot"] = fields["recoverySlot"]
        try checkRejected(injected)
    }

    @Test func v3RejectsUntrustedCostsAndDowngrades() throws {
        let data = try EncryptedSnippetBackup.encrypt(document: document(), password: password)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields["version"] as? Int == 3)
        #expect(fields["kdf"] as? String == "Argon2id-v1.3")
        #expect(fields["memoryKiB"] as? Int == 131_072)
        #expect(fields["iterations"] as? Int == 3)
        #expect(fields["parallelism"] as? Int == 1)
        #expect(fields["recoverySlot"] == nil)
        let mutations: [(String, Any)] = [
            ("version", 1), ("version", 2), ("kdf", "PBKDF2-HMAC-SHA256"), ("cipher", "AES-128-GCM"),
            ("iterations", 0), ("iterations", Int.max), ("memoryKiB", Int.max), ("memoryKiB", 8),
            ("memoryKiB", 65_536), ("passwordSlot", NSNull()), ("passwordSlot", ""), ("recoverySlot", ""),
            ("parallelism", 0), ("normalization", "NFD"), ("salt", Data([1, 2]).base64EncodedString())
        ]
        for (field, value) in mutations {
            var json = fields
            json[field] = value
            let modified = try JSONSerialization.data(withJSONObject: json)
            #expect(throws: EncryptedSnippetBackupError.invalidBackup) {
                try EncryptedSnippetBackup.decrypt(data: modified, password: password)
            }
        }
    }

    @Test func v3NormalizesAccentsButPreservesSpacesAndEmbeddedNull() throws {
        let data = try EncryptedSnippetBackup.encrypt(document: document(), password: "  cafe\u{301}-passphrase\0🔐  ")
        let restored = try EncryptedSnippetBackup.decrypt(data: data, password: "  café-passphrase\0🔐  ")
        #expect(restored.snippets.first?.body == document().snippets.first?.body)
        for different in ["café-passphrase\0🔐", "  café-passphrase\0other  "] {
            #expect(throws: EncryptedSnippetBackupError.authenticationFailed) {
                try EncryptedSnippetBackup.decrypt(data: data, password: different)
            }
        }
    }

    @Test func generatedPasswordIsPortableAndOpensItsBackup() throws {
        let generated = try EncryptedSnippetBackup.generatePassword()
        let another = try EncryptedSnippetBackup.generatePassword()
        #expect(generated != another)
        #expect(generated.split(separator: "-").map(\.count) == Array(repeating: 4, count: 13))
        #expect(generated.allSatisfy("ABCDEFGHJKLMNPQRSTUVWXYZ23456789-".contains))
        let data = try EncryptedSnippetBackup.encrypt(document: document(), password: generated)
        let restored = try EncryptedSnippetBackup.decrypt(data: data, password: generated)
        #expect(restored.snippets.first?.body == document().snippets.first?.body)
    }

    @Test func unsupportedMalformedAndOversizedFilesAreRejected() throws {
        let future = Data(#"{"format":"CoPaRe encrypted snippets","version":4}"#.utf8)
        #expect(throws: EncryptedSnippetBackupError.unsupportedVersion(4)) {
            try EncryptedSnippetBackup.decrypt(data: future, password: password)
        }
        #expect(throws: EncryptedSnippetBackupError.invalidBackup) {
            try EncryptedSnippetBackup.decrypt(data: Data("not JSON".utf8), password: password)
        }
        #expect(throws: EncryptedSnippetBackupError.fileTooLarge) {
            try EncryptedSnippetBackup.decrypt(data: Data(repeating: 0, count: EncryptedSnippetBackup.maximumFileBytes + 1), password: password)
        }
    }

    @Test func passwordLimitsApplyBeforeEncryption() throws {
        #expect(throws: EncryptedSnippetBackupError.passwordTooShort) {
            try EncryptedSnippetBackup.encrypt(document: document(), password: "short")
        }
        #expect(throws: EncryptedSnippetBackupError.passwordTooLong) {
            try EncryptedSnippetBackup.encrypt(document: document(), password: String(repeating: "a", count: EncryptedSnippetBackup.maximumPasswordBytes + 1))
        }
    }

    @Test func encryptedFileIsPrivateAndOversizedReadIsBounded() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("backup.encrypted.json")
        let encrypted = try EncryptedSnippetBackup.encrypt(document: document(), password: password)
        try EncryptedSnippetBackup.write(data: encrypted, to: url)
        #expect(try EncryptedSnippetBackup.read(from: url) == encrypted)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(EncryptedSnippetBackup.maximumFileBytes + 1))
        try handle.close()
        #expect(throws: EncryptedSnippetBackupError.fileTooLarge) {
            try EncryptedSnippetBackup.read(from: url)
        }
    }
}
