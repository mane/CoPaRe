import CryptoKit
import Foundation

// Drive the actual Sparkle validator with metadata-only bundles, ephemeral keys
// and real ZIPs. Every trial runs in a separate process to avoid bundle caches.
@main
struct Fixture {
    enum Outcome: Int32 {
        case accepted = 0, rejectedBeforeExtraction = 10, rejectedAfterExtraction = 11
    }

    private static let fm = FileManager.default
    private static let identifier = "io.copare.app"

    private static func plist(_ values: [String: Any], in bundle: URL) throws {
        let contents = bundle.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
    }

    private static func run(_ tool: String, _ arguments: [String], in root: URL) throws -> Int32 {
        let process = Process()
        process.currentDirectoryURL = root
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let log = root.appendingPathComponent("result.log")
        if arguments.isEmpty {
            try Data().write(to: log)
            process.standardError = try FileHandle(forWritingTo: log)
        }
        try process.run()
        process.waitUntilExit()
        if process.terminationReason != .exit || (!arguments.isEmpty && process.terminationStatus != 0) {
            throw CocoaError(.executableRuntimeMismatch)
        }
        return process.terminationStatus
    }

    private static func sign(_ bundle: URL, as identity: String) throws {
        // Ad hoc designated requirements normally depend on the bundle hash.
        // Set an explicit identifier to model two signed versions of one app.
        _ = try run("/usr/bin/codesign", [
            "--force", "--sign", "-", "--timestamp=none", "--identifier", identity,
            "-r=designated => identifier \"\(identity)\"", bundle.path
        ], in: bundle.deletingLastPathComponent())
    }

    private static func nestedResource(in app: URL) throws -> URL {
        let nested = app.appendingPathComponent("Contents/PlugIns/Test.bundle")
        try plist(["CFBundleName": "Test", "CFBundlePackageType": "BNDL",
                   "CFBundleIdentifier": "org.example.nested", "CFBundleVersion": "1"], in: nested)
        let file = nested.appendingPathComponent("Contents/Resources/test.txt")
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("resource".utf8).write(to: file)
        try sign(nested, as: "org.example.nested")
        return file
    }

    static func main() throws {
        let work = URL(fileURLWithPath: fm.currentDirectoryPath)
        let env = ProcessInfo.processInfo.environment
        guard work.lastPathComponent.hasPrefix("installer-test."), work.path == env["COPARE_TEST_ROOT"],
              env["HOME"] == work.appendingPathComponent("home").path, env["CFFIXED_USER_HOME"] == env["HOME"]
        else { exit(40) }

        let ed = Curve25519.Signing.PrivateKey()
        let ml = try MLDSA87.PrivateKey()
        let host: [String: Any] = [
            "CFBundleIdentifier": identifier, "CFBundleName": "CoPaRe", "CFBundlePackageType": "APPL",
            "CFBundleVersion": "24", "CFBundleShortVersionString": "1.7.0",
            "SUDefaultsDomain": "org.example.disposable.\(UUID().uuidString)",
            "SUVerifyUpdateBeforeExtraction": true, "SURequireSignedFeed": true,
            "SURequireFeedBundleIdentifier": true, "SUAllowsKeyRotationBeforeExtraction": false,
            "SUAllowsPackageUpdates": false, "SUSignedFeedFailureExpirationInterval": 0,
            "SUFeedURL": "https://example.invalid/appcast.xml",
            "SUPublicEDKey": ed.publicKey.rawRepresentation.base64EncodedString(),
            "CoPaReMLDSA87Key": ml.publicKey.rawRepresentation.base64EncodedString()
        ]
        let groups: [(Outcome, [String])] = [
            (.accepted, ["valid", "nested"]),
            (.rejectedBeforeExtraction, [
                "noML", "badML", "noEd", "badEd", "missingBuild", "wrongBuild", "missingLength",
                "wrongLength", "package", "nonZip", "rotation", "unsignedFeed", "allowPackages",
                "allowUnverified", "missingHostPin", "buildReplay"
            ]),
            (.rejectedAfterExtraction, [
                "wrongIdentifier", "wrongVersion", "changedFeed", "tamperedNested", "changedML",
                "changedEd", "differentCandidateBuild", "foreignBundleID", "missingCandidatePin"
            ])
        ]

        for (expected, name) in groups.flatMap({ outcome, names in names.map { (outcome, $0) } }) {
            let root = work.appendingPathComponent(name)
            let base = root.appendingPathComponent("host/CoPaRe.app")
            let app = root.appendingPathComponent("candidate/CoPaRe.app")
            let extracted = root.appendingPathComponent("extracted")
            let archive = root.appendingPathComponent(name == "nonZip" ? "CoPaRe.tar" : "CoPaRe.zip")
            try fm.createDirectory(at: extracted, withIntermediateDirectories: true)

            var previous = host
            if name == "rotation" { previous["SUAllowsKeyRotationBeforeExtraction"] = true }
            if name == "unsignedFeed" { previous["SURequireSignedFeed"] = false }
            if name == "allowPackages" { previous["SUAllowsPackageUpdates"] = true }
            if name == "allowUnverified" { previous["SUVerifyUpdateBeforeExtraction"] = false }
            if name == "missingHostPin" { previous["CoPaReMLDSA87Key"] = nil }
            if name == "buildReplay" { previous["CFBundleVersion"] = "25" }
            try plist(previous, in: base)
            try sign(base, as: identifier)

            var candidate = host
            candidate["CFBundleVersion"] = name == "differentCandidateBuild" ? "26" : "25"
            candidate["CFBundleShortVersionString"] = name == "wrongVersion" ? "1.7.2" : "1.7.1"
            if name == "changedFeed" { candidate["SUFeedURL"] = "https://other.invalid/appcast.xml" }
            if name == "changedML" {
                candidate["CoPaReMLDSA87Key"] = try MLDSA87.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
            }
            if name == "changedEd" {
                candidate["SUPublicEDKey"] = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
            }
            if name == "foreignBundleID" { candidate["CFBundleIdentifier"] = "org.example.alien" }
            if name == "missingCandidatePin" { candidate["CoPaReMLDSA87Key"] = nil }
            try plist(candidate, in: app)
            let nested = try ["nested", "tamperedNested"].contains(name) ? nestedResource(in: app) : nil
            try sign(app, as: name == "wrongIdentifier" ? "org.example.notcopare" : identifier)
            if name == "tamperedNested", let nested {
                try Data("altered".utf8).write(to: nested)
                _ = try run("/usr/bin/codesign", ["--verify", app.path], in: root)
            }

            _ = try run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", app.path, archive.path], in: root)
            let zip = try Data(contentsOf: archive)
            let payload = name == "noML" ? zip : try ArchiveSeal.seal(
                zip, key: name == "badML" ? MLDSA87.PrivateKey() : ml, marketing: "1.7.1", build: "25")
            try payload.write(to: archive, options: .atomic)
            var input: [String: Any] = [
                "filename": archive.lastPathComponent, "build": name == "wrongBuild" ? "26" : "25",
                "length": name == "wrongLength" ? payload.count + 1 : payload.count
            ]
            if name != "noEd" {
                let key = name == "badEd" ? Curve25519.Signing.PrivateKey() : ed
                input["signature"] = try key.signature(for: payload).base64EncodedString()
            }
            if name == "package" { input["kind"] = "package" }
            if name == "missingBuild" { input["build"] = nil }
            if name == "missingLength" { input["length"] = nil }
            try PropertyListSerialization.data(fromPropertyList: input, format: .xml, options: 0)
                .write(to: root.appendingPathComponent("fixture.plist"))

            let result = try run(work.appendingPathComponent("harness").path, [], in: root)
            let found = fm.fileExists(atPath: extracted.appendingPathComponent("CoPaRe.app/Contents/Info.plist").path)
            guard result == expected.rawValue, found == (expected != .rejectedBeforeExtraction) else {
                print("FAIL \(name) got \(result), expected \(expected), extracted \(found)")
                print(try String(contentsOf: root.appendingPathComponent("result.log"), encoding: .utf8))
                exit(1)
            }
            print("PASS \(name) \(expected)")
        }
    }
}
