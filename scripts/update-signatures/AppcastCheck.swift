// From the repository root, run:
// swift scripts/update-signatures/AppcastCheck.swift /path/to/Sparkle/bin/generate_appcast
// Uses a metadata-only CoPaRe 1.7.0 fixture. No real private key or app is needed.
import CryptoKit
import Foundation

guard (2...3).contains(CommandLine.arguments.count) else {
    print("Provide the path to Sparkle 2.11's generate_appcast")
    exit(2)
}
let generator = URL(fileURLWithPath: CommandLine.arguments[1]).path
let root = FileManager.default.temporaryDirectory.appendingPathComponent("CoPaRe-Appcast-\(UUID())")
let app = root.appendingPathComponent("CoPaRe.app")
let plist = app.appendingPathComponent("Contents/Info.plist")
let releases = root.appendingPathComponent("updates")
let zip = releases.appendingPathComponent("CoPaRe-v1.7.0.zip")
let feed = releases.appendingPathComponent("appcast.xml")
let verifier = root.appendingPathComponent("verify-appcast")
let signer = root.appendingPathComponent("sign-update")
let keyFile = root.appendingPathComponent("temporary-seed")
let prefix = "https://updates.example.org/v1.7.0/"
let key = Curve25519.Signing.PrivateKey()

struct TestFailure: Error {
    let message: String
}

func run(_ command: String, _ arguments: [String], stdin: Data? = nil, rejection: String? = nil) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: command)
    process.arguments = arguments
    let input = Pipe(), output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    process.standardError = output
    if command == generator || command.hasSuffix("/sign_update") {
        // Keep even Sparkle's unarchiving cache out of the user's normal release workflow.
        process.currentDirectoryURL = root
        process.environment = ["HOME": root.path, "CFFIXED_USER_HOME": root.path, "PATH": "/usr/bin:/bin"]
    }
    try process.run()
    if let stdin { try input.fileHandleForWriting.write(contentsOf: stdin) }
    try input.fileHandleForWriting.close()
    let message = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    if let rejection {
        let expected = command == signer.path ? "Update signing failed. " : "Appcast verification failed: "
        guard process.terminationStatus == 1, message.contains(expected + rejection) else {
            throw TestFailure(message: "Expected rejection for \(rejection), got \(message)")
        }
    } else if process.terminationStatus != 0 {
        throw TestFailure(message: "\(command) failed: \(message)")
    }
}

func check(_ name: String, rejecting reason: String? = nil) throws {
    try run(verifier.path, [feed.path, zip.path, app.path, "1.7.0", prefix], rejection: reason)
    print("PASS \(name)")
}

func signXML(_ contents: String) throws {
    let bytes = Data(contents.utf8)
    let signature = try key.signature(for: bytes).base64EncodedString()
    let trailer = "<!-- sparkle-signatures:\nedSignature: \(signature)\nlength: \(bytes.count)\n-->\n"
    try (bytes + Data(trailer.utf8)).write(to: feed)
}

func exercise() throws {
    try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: releases, withIntermediateDirectories: true)
    try run("/usr/bin/swiftc", ["-module-cache-path", root.appendingPathComponent("Modules").path,
                               "scripts/verify-appcast.swift", "-o", verifier.path])
    try run("/usr/bin/swiftc", ["-module-cache-path", root.appendingPathComponent("Modules").path,
                               "-D", "COPARE_SIGNER", "scripts/update-signatures/ArchiveSeal.swift",
                               "scripts/update-signatures/SigningTool.swift", "-o", signer.path])
    let quantum = try MLDSA87.PrivateKey()
    guard FileManager.default.createFile(atPath: keyFile.path, contents: quantum.seedRepresentation,
                                         attributes: [.posixPermissions: 0o600]) else {
        throw TestFailure(message: "Cannot write temporary test key.")
    }
    var info: [String: Any] = [
        "CFBundleIdentifier": "io.copare.app", "CFBundleName": "CoPaRe", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "1.7.0", "CFBundleVersion": "24", "LSMinimumSystemVersion": "26.2",
        "SURequireSignedFeed": true, "SUVerifyUpdateBeforeExtraction": true,
        "SURequireFeedBundleIdentifier": true, "SUAllowsPackageUpdates": false,
        "SUAllowsKeyRotationBeforeExtraction": false, "SUSignedFeedFailureExpirationInterval": 0,
        "CoPaReMLDSA87Key": quantum.publicKey.rawRepresentation.base64EncodedString(),
        "SUFeedURL": "https://updates.example.org/appcast.xml",
        "SUPublicEDKey": key.publicKey.rawRepresentation.base64EncodedString()
    ]
    func archive() throws {
        try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0).write(to: plist)
        try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, zip.path])
    }
    try archive()
    let verifySeal = ["verify", zip.path, app.path]
    try run(signer.path, verifySeal, rejection: "Missing or invalid ML-DSA-87 signature.")
    try run(signer.path, ["sign", keyFile.path, zip.path, app.path])
    try run(generator, ["--ed-key-file", "-", "--download-url-prefix", prefix, releases.path],
            stdin: Data((key.rawRepresentation.base64EncodedString() + "\n").utf8))
    try run(signer.path, verifySeal)
    let extracted = root.appendingPathComponent("extracted")
    try run("/usr/bin/ditto", ["-x", "-k", "-", extracted.path], stdin: Data(contentsOf: zip))
    guard try Data(contentsOf: extracted.appendingPathComponent("CoPaRe.app/Contents/Info.plist")) == Data(contentsOf: plist) else {
        throw TestFailure(message: "Streaming ditto extraction did not preserve the app metadata.")
    }
    print("PASS ML-DSA-87 ZIP signature and streaming extraction")
    try check("signed Sparkle feed and ZIP")

    let original = try String(contentsOf: feed, encoding: .utf8)
    let xml = original.components(separatedBy: "<!-- sparkle-signatures:")[0]
    let archiveBytes = try Data(contentsOf: zip)
    let seed = Data((key.rawRepresentation.base64EncodedString() + "\n").utf8)
    guard let originalSignature = xml.firstMatch(of: #/sparkle:edSignature="([^"]+)"/#)?.1 else {
        throw TestFailure(message: "Missing signature in generated feed")
    }
    var tools = [URL(fileURLWithPath: generator).deletingLastPathComponent().appendingPathComponent("sign_update").path]
    if CommandLine.arguments.count == 3 {
        tools.append(URL(fileURLWithPath: CommandLine.arguments[2]).path)
    }
    for tool in tools {
        try run(tool, ["--verify", "--ed-key-file", "-", feed.path], stdin: seed)
        try run(tool, ["--verify", "--ed-key-file", "-", zip.path, String(originalSignature)], stdin: seed)
        print("PASS XML and ZIP verification with \(tool)")
    }
    try original.replacingOccurrences(of: "io.copare.app", with: "io.copare.bad").write(to: feed, atomically: true, encoding: .utf8)
    try check("tampered XML", rejecting: "missing or invalid XML Ed25519 signature")
    try original.write(to: feed, atomically: true, encoding: .utf8)
    var tampered = archiveBytes
    tampered[0] ^= 1
    try tampered.write(to: zip)
    try check("tampered ZIP", rejecting: "missing or invalid ZIP Ed25519 signature")
    try run(signer.path, verifySeal, rejection: "Missing or invalid ML-DSA-87 signature.")
    let forged = try key.signature(for: tampered).base64EncodedString()
    try signXML(xml.replacingOccurrences(of: String(originalSignature), with: forged))
    try run(tools[0], ["--verify", "--ed-key-file", "-", zip.path, forged], stdin: seed)
    try run(signer.path, verifySeal, rejection: "Missing or invalid ML-DSA-87 signature.")
    print("PASS modified ZIP rejected even with a fresh valid Ed25519 signature")
    try archiveBytes.write(to: zip)

    for (before, after, reason) in [
        ("io.copare.app", "io.other.app", "feed bundle identifier"),
        ("<sparkle:version>24<", "<sparkle:version>22<", "feed version or build"),
        ("<sparkle:shortVersionString>1.7.0<", "<sparkle:shortVersionString>1.5.1<", "feed version or build"),
        (prefix, "https://other.example.org/", "unexpected archive URL"),
        ("<enclosure ", "<enclosure sparkle:version=\"19\" ", "expected exactly one ZIP enclosure"),
        ("<sparkle:bundleIdentifier>io.copare.app</sparkle:bundleIdentifier>", "", "expected one bundleIdentifier")
    ] {
        try signXML(xml.replacingOccurrences(of: before, with: after))
        try check("re-signed change to \(before)", rejecting: reason)
    }

    let originalPlist = try Data(contentsOf: plist)
    for (field, value) in [("CFBundleVersion", "21"), ("CFBundleIdentifier", "io.other.app")] {
        let saved = info[field]
        info[field] = value
        try archive()
        info[field] = saved
        try originalPlist.write(to: plist)
        let replacement = try Data(contentsOf: zip)
        let newSignature = try key.signature(for: replacement).base64EncodedString()
        try signXML(xml.replacingOccurrences(of: String(originalSignature), with: newSignature)
            .replacingOccurrences(of: "length=\"\(archiveBytes.count)\"", with: "length=\"\(replacement.count)\""))
        try check("re-signed ZIP with different \(field)", rejecting: "the archived CoPaRe.app metadata differs")
    }
}

do {
    try exercise()
} catch {
    print(error)
    exit(1)
}
