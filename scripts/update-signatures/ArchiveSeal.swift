import CryptoKit
import Foundation

// Compiled into Sparkle's Autoupdate helper and the offline release tools only.
// The full ZIP, including the final ZIP comment, also requires Sparkle's signature.
@objc(CoPaReArchiveSeal)
public final class ArchiveSeal: NSObject {
    private static let context = Data("io.copare.app/github/zip/ML-DSA-87/v1".utf8)
    private static let endRecord = Data([0x50, 0x4b, 0x05, 0x06])
    private static let recordLength = 22
    private static let headerLength = 64
    private static let signatureLength = 4_627
    private static let encodedLength = ((signatureLength + 2) / 3) * 4
    private static let commentLength = headerLength + encodedLength
    static let maxBytes = 64 * 1024 * 1024

    static func publicKey(_ info: [String: Any]) -> MLDSA87.PublicKey? {
        guard info["CFBundleIdentifier"] as? String == "io.copare.app",
              info["CFBundlePackageType"] as? String == "APPL",
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              info["SURequireSignedFeed"] as? Bool == true,
              info["SURequireFeedBundleIdentifier"] as? Bool == true,
              info["SUAllowsPackageUpdates"] as? Bool == false,
              info["SUAllowsKeyRotationBeforeExtraction"] as? Bool == false,
              info["SUSignedFeedFailureExpirationInterval"] as? Int == 0,
              let ed = info["SUPublicEDKey"] as? String, Data(base64Encoded: ed)?.count == 32,
              let pin = info["CoPaReMLDSA87Key"] as? String,
              let key = Data(base64Encoded: pin), key.base64EncodedString() == pin else { return nil }
        return try? MLDSA87.PublicKey(rawRepresentation: key)
    }

    private static func version(_ text: String) -> (UInt32, UInt32, UInt32)? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, let major = UInt32(parts[0]), let minor = UInt32(parts[1]),
              let patch = UInt32(parts[2]), "\(major).\(minor).\(patch)" == text else { return nil }
        return (major, minor, patch)
    }

    private static func header(_ marketing: String, _ build: String) -> Data? {
        guard version(marketing) != nil, let number = UInt64(build),
              number > 0, String(number) == build else { return nil }
        var bytes = Data("CoPaRe1|\(marketing)|\(build)".utf8)
        guard bytes.count <= headerLength else { return nil }
        bytes.append(Data(repeating: 0x20, count: headerLength - bytes.count))
        return bytes
    }

    // Only the canonical comment written by the signer is accepted. No scanning
    // for markers or interpreting entries in the ZIP before authentication.
    static func verifiedVersion(_ zip: Data, key: MLDSA87.PublicKey, build: String) -> String? {
        guard zip.count <= maxBytes, zip.count >= recordLength + commentLength else { return nil }
        let tail = zip.suffix(recordLength + commentLength)
        let length = tail.prefix(recordLength).suffix(2)
        let metadata = tail.dropFirst(recordLength).prefix(headerLength)
        let encoded = tail.suffix(encodedLength)
        guard tail.starts(with: endRecord),
              length.elementsEqual([UInt8(truncatingIfNeeded: commentLength), UInt8(commentLength >> 8)]),
              let text = String(data: metadata, encoding: .ascii) else { return nil }
        let fields = text.split(separator: "|", omittingEmptySubsequences: false)
        guard fields.count == 3,
              header(String(fields[1]), build) == metadata,
              let signature = Data(base64Encoded: encoded), signature.count == signatureLength,
              signature.base64EncodedData() == encoded,
              key.isValidSignature(signature, for: zip.dropLast(encodedLength), context: context) else { return nil }
        return String(fields[1])
    }

    @objc(verifyArchiveAtPath:host:expectedBuild:expectedLength:)
    public static func verifyArchive(at path: String, host: [String: Any], expectedBuild: String?,
                              expectedLength: UInt64) -> String? {
        guard let key = publicKey(host), let expectedBuild, let next = UInt64(expectedBuild),
              let current = host["CFBundleVersion"] as? String, let installed = UInt64(current),
              String(installed) == current, installed > 0, next > installed,
              let currentVersion = host["CFBundleShortVersionString"] as? String,
              let floor = version(currentVersion), expectedLength > 0, expectedLength <= maxBytes,
              let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              attrs[.size] as? UInt64 == expectedLength,
              let zip = try? Data(contentsOf: URL(fileURLWithPath: path)), zip.count == expectedLength,
              let marketing = verifiedVersion(zip, key: key, build: expectedBuild),
              let target = version(marketing), target >= floor else { return nil }
        return marketing
    }

    @objc(validateCandidate:host:expectedBuild:verifiedVersion:)
    public static func validateCandidate(_ candidate: [String: Any], host: [String: Any],
                                  expectedBuild: String?, verifiedVersion: String?) -> Bool {
        guard let expectedBuild, let verifiedVersion, publicKey(candidate) != nil, publicKey(host) != nil,
              candidate["CFBundleVersion"] as? String == expectedBuild,
              candidate["CFBundleShortVersionString"] as? String == verifiedVersion,
              let feed = host["SUFeedURL"] as? String, feed.hasPrefix("https://"),
              candidate["SUFeedURL"] as? String == feed,
              candidate["SUPublicEDKey"] as? String == host["SUPublicEDKey"] as? String,
              candidate["CoPaReMLDSA87Key"] as? String == host["CoPaReMLDSA87Key"] as? String else { return false }
        return true
    }

    #if COPARE_SIGNER
    static func seal(_ zip: Data, key: MLDSA87.PrivateKey, marketing: String, build: String) throws -> Data {
        guard let metadata = header(marketing, build),
              zip.count >= recordLength, zip.count <= maxBytes - commentLength,
              zip.suffix(recordLength).starts(with: endRecord), zip.suffix(2).elementsEqual([0, 0]) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var result = Data(zip.dropLast(2))
        result.append(contentsOf: [UInt8(truncatingIfNeeded: commentLength), UInt8(commentLength >> 8)])
        result.append(metadata)
        let signature = try key.signature(for: result, context: context)
        result.append(signature.base64EncodedData())
        guard verifiedVersion(result, key: key.publicKey, build: build) == marketing else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return result
    }
    #endif
}
