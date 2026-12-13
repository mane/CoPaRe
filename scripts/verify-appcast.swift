// Verify the exact single-item feed emitted by release.sh before replacing any release files.
import CryptoKit
import Foundation

private typealias VerificationKey = Curve25519.Signing.PublicKey
private let sparkle = "http://www.andymatuschak.org/xml-namespaces/sparkle"

private func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Appcast verification failed: \(message)\n".utf8))
    exit(1)
}

private func verifySignature(_ encoded: String?, over data: Data, key: VerificationKey, label: String) {
    guard let encoded, let signature = Data(base64Encoded: encoded),
          signature.count == 64, key.isValidSignature(signature, for: data) else {
        fail("missing or invalid \(label) Ed25519 signature")
    }
}

private func signedXML(_ feed: Data, key: VerificationKey) throws -> XMLElement {
    // The bytes before Sparkle's trailing comment are signed, including the warning.
    // Parse only those bytes and never serialize the XML again.
    let marker = Data("<!-- sparkle-signatures:\n".utf8)
    guard let boundary = feed.range(of: marker),
          let trailer = String(data: feed[boundary.upperBound...], encoding: .utf8),
          let fields = trailer.wholeMatch(of: #/edSignature: ([A-Za-z0-9+/]{86}==)\nlength: ([0-9]+)\n-->\n/#),
          String(fields.2) == String(boundary.lowerBound) else {
        fail("missing or malformed Sparkle signature trailer or incorrect XML length")
    }
    let xml = feed.prefix(boundary.lowerBound)
    verifySignature(String(fields.1), over: xml, key: key, label: "XML")
    guard xml.range(of: Data("<!DOCTYPE".utf8)) == nil,
          let rss = try XMLDocument(data: xml, options: .nodeLoadExternalEntitiesNever).rootElement(),
          rss.name == "rss", rss.uri == nil else {
        fail("invalid RSS document")
    }
    return rss
}

// Reject missing, duplicated, or incorrectly namespaced fields.
private func element(_ name: String, in parent: XMLElement, namespace: String? = nil) -> XMLElement {
    let matches = (parent.children ?? []).compactMap { $0 as? XMLElement }.filter { $0.localName == name }
    guard matches.count == 1, let match = matches.first, match.uri == namespace else {
        fail("expected one \(name) element in \(parent.name ?? "XML")")
    }
    return match
}

private func verifyArchivedPlist(_ archive: URL, matches stagedPlist: Data) throws {
    // Read only the metadata, after authenticating the ZIP. A duplicate plist
    // produces concatenated output and fails the exact comparison as well.
    let unzip = Process()
    unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    unzip.arguments = ["-p", archive.path, "CoPaRe.app/Contents/Info.plist"]
    let pipe = Pipe()
    unzip.standardOutput = pipe
    try unzip.run()
    let archived = pipe.fileHandleForReading.readDataToEndOfFile()
    unzip.waitUntilExit()
    guard unzip.terminationStatus == 0, archived == stagedPlist else {
        fail("the archived CoPaRe.app metadata differs from the signed staging app")
    }
}

private func verify(feed: URL, archive: URL, stagedApp: URL, version: String, prefix: String) throws {
    // The staging app has already passed Developer ID verification. Never trust a
    // signing key supplied by the feed or extracted from the candidate ZIP.
    let stagedPlist = try Data(contentsOf: stagedApp.appendingPathComponent("Contents/Info.plist"))
    guard let info = try PropertyListSerialization.propertyList(from: stagedPlist, format: nil) as? [String: Any],
          let bundleID = info["CFBundleIdentifier"] as? String, bundleID == "io.copare.app",
          info["CFBundleShortVersionString"] as? String == version,
          let build = info["CFBundleVersion"] as? String, let number = UInt64(build),
          number > 0, String(number) == build,
          let publicKey = info["SUPublicEDKey"] as? String, let rawKey = Data(base64Encoded: publicKey) else {
        fail("invalid staging app identifier, version, build or public key")
    }
    let key = try VerificationKey(rawRepresentation: rawKey)
    let rss = try signedXML(Data(contentsOf: feed), key: key)
    let channel = element("channel", in: rss)
    let item = element("item", in: channel)
    let enclosure = element("enclosure", in: item)
    // Sparkle also accepts legacy version overrides on enclosures. Reject all
    // attributes outside the four generated for this single ZIP.
    guard enclosure.attributes?.count == 4,
          enclosure.attribute(forName: "type")?.stringValue == "application/octet-stream",
          try rss.nodes(forXPath: ".//*[local-name()='enclosure']").count == 1 else {
        fail("expected exactly one ZIP enclosure without overrides or deltas")
    }
    let name = "CoPaRe-v\(version).zip"
    guard archive.lastPathComponent == name,
          let url = URLComponents(string: prefix), prefix.hasSuffix("/"),
          url.scheme == "https", !(url.host ?? "").isEmpty,
          url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
          enclosure.attribute(forName: "url")?.stringValue == prefix + name else {
        fail("unexpected archive URL or filename")
    }
    guard element("version", in: item, namespace: sparkle).stringValue == build,
          element("shortVersionString", in: item, namespace: sparkle).stringValue == version else {
        fail("feed version or build differs from the staging app")
    }
    let zip = try Data(contentsOf: archive, options: .mappedIfSafe)
    guard enclosure.attribute(forName: "length")?.stringValue == String(zip.count) else {
        fail("incorrect ZIP length")
    }
    let signature = enclosure.attribute(forLocalName: "edSignature", uri: sparkle)?.stringValue
    verifySignature(signature, over: zip, key: key, label: "ZIP")
    try verifyArchivedPlist(archive, matches: stagedPlist)
    print("Verified XML and ZIP signatures, URL and app metadata for \(bundleID) \(version) (\(build))")
    guard element("bundleIdentifier", in: channel, namespace: sparkle).stringValue == bundleID else {
        fail("feed bundle identifier differs from the staging app")
    }
    print("Verified Sparkle feed bundle identifier")
}

let arguments = CommandLine.arguments
guard arguments.count == 6 else {
    fail("usage: swift scripts/verify-appcast.swift appcast.xml archive.zip staged.app version download-url-prefix")
}
do {
    try verify(feed: URL(fileURLWithPath: arguments[1]), archive: URL(fileURLWithPath: arguments[2]),
               stagedApp: URL(fileURLWithPath: arguments[3]), version: arguments[4], prefix: arguments[5])
} catch {
    fail(error.localizedDescription)
}
