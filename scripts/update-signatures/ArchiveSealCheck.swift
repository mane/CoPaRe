import CryptoKit
import Foundation

// Exercise the exact methods called by Sparkle's Objective-C installer.
// Optionally check a full, test-signed ZIP against its packaged application.
@main
struct ArchiveSealCheck {
    private static func check(_ condition: Bool, _ label: String) {
        guard condition else {
            FileHandle.standardError.write(Data("FAIL \(label)\n".utf8))
            exit(1)
        }
        print("PASS \(label)")
    }

    private static func checkRelease(zip: URL, candidate: [String: Any]) throws {
        var host = candidate
        host["CFBundleVersion"] = "23"
        host["CFBundleShortVersionString"] = "1.6.0"
        let size = UInt64(try Data(contentsOf: zip).count)
        let build = candidate["CFBundleVersion"] as? String
        let version = ArchiveSeal.verifyArchive(at: zip.path, host: host, expectedBuild: build, expectedLength: size)
        check(version != nil && ArchiveSeal.validateCandidate(candidate, host: host, expectedBuild: build,
                                                             verifiedVersion: version), "packaged ZIP and signed bundle metadata")
    }

    static func main() throws {
        let args = CommandLine.arguments
        if args.count == 3 {
            let app = URL(fileURLWithPath: args[2], isDirectory: true)
            let info = CFBundleCopyInfoDictionaryInDirectory(app as CFURL) as? [String: Any]
            try checkRelease(zip: URL(fileURLWithPath: args[1]), candidate: info ?? [:])
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let zip = dir.appendingPathComponent("CoPaRe.zip")
        let key = try MLDSA87.PrivateKey()
        let other = try MLDSA87.PrivateKey()
        let ed = Curve25519.Signing.PrivateKey()
        let host: [String: Any] = [
            "CFBundleIdentifier": "io.copare.app", "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.7.0", "CFBundleVersion": "24",
            "SURequireSignedFeed": true, "SURequireFeedBundleIdentifier": true,
            "SUAllowsKeyRotationBeforeExtraction": false, "SUVerifyUpdateBeforeExtraction": true,
            "SUAllowsPackageUpdates": false, "SUSignedFeedFailureExpirationInterval": 0,
            "SUFeedURL": "https://updates.example.org/appcast.xml",
            "SUPublicEDKey": ed.publicKey.rawRepresentation.base64EncodedString(),
            "CoPaReMLDSA87Key": key.publicKey.rawRepresentation.base64EncodedString()
        ]
        var candidate = host
        candidate["CFBundleVersion"] = "25"
        candidate["CFBundleShortVersionString"] = "1.7.1"
        // End of central directory of an empty ZIP.
        let empty = Data([80, 75, 5, 6]) + Data(repeating: 0, count: 18)
        let sealed = try ArchiveSeal.seal(empty, key: key, marketing: "1.7.1", build: "25")

        func accepted(_ data: Data, build: String? = "25", length: UInt64? = nil,
                      installed: [String: Any]? = nil) throws -> Bool {
            try data.write(to: zip, options: .atomic)
            return ArchiveSeal.verifyArchive(at: zip.path, host: installed ?? host, expectedBuild: build,
                                              expectedLength: length ?? UInt64(data.count)) != nil
        }
        func matches(_ info: [String: Any]) -> Bool {
            ArchiveSeal.validateCandidate(info, host: host, expectedBuild: "25", verifiedVersion: "1.7.1")
        }

        check(try accepted(sealed) && matches(candidate), "valid upgrade")
        check(try !accepted(empty), "missing seal")
        check(try !accepted(sealed, build: nil), "missing feed build")
        check(try !accepted(sealed, build: "26"), "mismatched feed build")
        check(try !accepted(sealed, length: 0), "missing length")
        check(try !accepted(sealed, length: UInt64(sealed.count + 1)), "mismatched length")
        check(try !accepted(sealed, length: UInt64.max), "excessive length")
        check(try !accepted(sealed, installed: candidate), "build replay")
        check(try !accepted(ArchiveSeal.seal(empty, key: key, marketing: "1.6.9", build: "25")), "signed rollback")
        check(try !accepted(ArchiveSeal.seal(empty, key: other, marketing: "1.7.1", build: "25")), "untrusted ML-DSA-87 key")
        check(try !accepted(sealed.dropLast()), "truncated archive")
        check(try !accepted(sealed + Data([0])), "trailing bytes")
        for index in [0, 6, 20, 22, 32, 63, 90, sealed.count - 1] {
            var changed = sealed
            changed[index] ^= 1
            check(try !accepted(changed), "alteration at offset \(index)")
        }
        for (field, value) in [
            ("CFBundleIdentifier", "other.id"), ("CFBundleVersion", "26"),
            ("CFBundleShortVersionString", "1.8.0"), ("SUFeedURL", "https://other.invalid/appcast.xml"),
            ("CoPaReMLDSA87Key", other.publicKey.rawRepresentation.base64EncodedString()),
            ("SUPublicEDKey", Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString())
        ] {
            var changed = candidate
            changed[field] = value
            check(!matches(changed), "candidate substitution of \(field)")
        }
        for field in ["SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed", "SURequireFeedBundleIdentifier",
                      "SUAllowsPackageUpdates", "SUAllowsKeyRotationBeforeExtraction", "SUSignedFeedFailureExpirationInterval",
                      "SUPublicEDKey", "CoPaReMLDSA87Key"] {
            var changed = candidate
            changed[field] = nil
            var previous = host
            previous[field] = nil
            check(try !accepted(sealed, installed: previous) && !matches(changed), "missing \(field)")
        }
        for version in ["1.7", "1.7.1.0", "1.07.1", "-1.0.0", "1.7.1|2"] {
            check((try? ArchiveSeal.seal(empty, key: key, marketing: version, build: "25")) == nil,
                  "noncanonical version \(version)")
        }
        check((try? ArchiveSeal.seal(sealed, key: key, marketing: "1.7.1", build: "25")) == nil, "second seal")
    }
}
