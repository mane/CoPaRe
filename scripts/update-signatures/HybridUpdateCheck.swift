// Offline rehearsal only. No signing material, app bundles or feeds are read.
import CryptoKit
import Foundation

private extension Data {
    mutating func appendNumber(_ value: UInt64) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    mutating func appendField(_ value: Data) {
        appendNumber(UInt64(value.count))
        append(value)
    }
}

private struct Version: Comparable {
    let major: UInt64
    let minor: UInt64
    let patch: UInt64

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

private struct Signatures {
    var ed25519: Data
    var mlDSA65: Data
}

private struct Pins {
    let classical: Curve25519.Signing.PublicKey
    let quantum: MLDSA65.PublicKey

    var fingerprint: Data {
        var bytes = Data("CoPaRe/update-keys/Ed25519+ML-DSA-65/v1".utf8)
        bytes.appendField(classical.rawRepresentation)
        bytes.appendField(quantum.rawRepresentation)
        return Data(SHA256.hash(data: bytes))
    }

    func accepts(_ signatures: Signatures, over bytes: Data) -> Bool {
        classical.isValidSignature(signatures.ed25519, for: bytes)
            && quantum.isValidSignature(signatures.mlDSA65, for: bytes)
    }
}

private struct TestSigner {
    private let classical = Curve25519.Signing.PrivateKey()
    private let quantum: MLDSA65.PrivateKey

    init() throws { quantum = try MLDSA65.PrivateKey() }

    var pins: Pins { Pins(classical: classical.publicKey, quantum: quantum.publicKey) }

    func sign(_ bytes: Data) throws -> Signatures {
        try Signatures(ed25519: classical.signature(for: bytes), mlDSA65: quantum.signature(for: bytes))
    }
}

private struct Manifest {
    var bundle = "io.copare.app"
    var channel = "github"
    var version: Version
    var build: UInt64
    var archiveDigest: Data
    var signerEpoch: UInt64
    var signerID: Data
    var nextPins: Pins?

    // Integer fields are fixed-width big-endian. All variable-length fields
    // are length-prefixed. The domain fixes the required algorithm suite.
    var signedBytes: Data {
        var bytes = Data("CoPaRe/update/Ed25519+ML-DSA-65/SHA-256/v1".utf8)
        bytes.appendField(Data(bundle.utf8))
        bytes.appendField(Data(channel.utf8))
        for number in [version.major, version.minor, version.patch, build, signerEpoch] {
            bytes.appendNumber(number)
        }
        bytes.appendField(archiveDigest)
        bytes.appendField(signerID)
        bytes.appendField(nextPins?.fingerprint ?? Data())
        return bytes
    }
}

private struct Trust {
    var pins: Pins
    var epoch: UInt64
    var version: Version
    var build: UInt64

    // A verified update proposes new state. Only an installation that actually
    // succeeds should commit it. The caller must persist the resulting floor.
    func verified(
        _ manifest: Manifest, archive: Data, signatures: Signatures,
        nextProof: Signatures? = nil
    ) -> Trust? {
        guard manifest.bundle == "io.copare.app", manifest.channel == "github",
              manifest.version >= version, manifest.build > build,
              manifest.archiveDigest == Data(SHA256.hash(data: archive)),
              manifest.signerEpoch == epoch, manifest.signerID == pins.fingerprint,
              pins.accepts(signatures, over: manifest.signedBytes) else { return nil }

        var proposed = Trust(pins: pins, epoch: epoch, version: manifest.version, build: manifest.build)
        if let next = manifest.nextPins {
            guard epoch < UInt64.max, next.fingerprint != pins.fingerprint,
                  let nextProof, next.accepts(nextProof, over: manifest.signedBytes) else { return nil }
            proposed.pins = next
            proposed.epoch += 1
        } else if nextProof != nil {
            return nil
        }
        return proposed
    }
}

private enum CheckFailure: Error { case unexpectedResult(String) }

private func check(_ passed: Bool, _ label: String) throws {
    guard passed else { throw CheckFailure.unexpectedResult(label) }
    print("PASS  " + label)
}

private func run() throws {
    let current = try TestSigner()
    let next = try TestSigner()
    let unrelated = try TestSigner()
    let oldVersion = Version(major: 1, minor: 5, patch: 1)
    let version = Version(major: 1, minor: 6, patch: 0)
    let initial = Trust(pins: current.pins, epoch: 1, version: oldVersion, build: 22)
    let archive = Data("synthetic archive bytes".utf8)
    let manifest = Manifest(version: version, build: 23, archiveDigest: Data(SHA256.hash(data: archive)),
                            signerEpoch: 1, signerID: current.pins.fingerprint)
    let signatures = try current.sign(manifest.signedBytes)
    try check(initial.verified(manifest, archive: archive, signatures: signatures) != nil, "both pinned signatures")
    try check(initial.verified(manifest, archive: archive + Data([0]), signatures: signatures) == nil, "modified archive rejected")

    let other = try unrelated.sign(manifest.signedBytes)
    for (label, invalid) in [
        ("missing Ed25519", Signatures(ed25519: Data(), mlDSA65: signatures.mlDSA65)),
        ("missing ML-DSA", Signatures(ed25519: signatures.ed25519, mlDSA65: Data())),
        ("wrong Ed25519", Signatures(ed25519: other.ed25519, mlDSA65: signatures.mlDSA65)),
        ("wrong ML-DSA", Signatures(ed25519: signatures.ed25519, mlDSA65: other.mlDSA65))
    ] {
        try check(initial.verified(manifest, archive: archive, signatures: invalid) == nil, label + " rejected")
    }

    var changed = manifest
    changed.build += 1
    try check(initial.verified(changed, archive: archive, signatures: signatures) == nil, "unsigned build change rejected")
    changed = manifest
    changed.version = Version(major: 1, minor: 7, patch: 0)
    try check(initial.verified(changed, archive: archive, signatures: signatures) == nil, "unsigned version change rejected")
    changed = manifest
    changed.bundle = "io.example.other"
    try check(initial.verified(changed, archive: archive, signatures: try current.sign(changed.signedBytes)) == nil,
              "signed foreign bundle rejected")
    changed = manifest
    changed.channel = "store"
    try check(initial.verified(changed, archive: archive, signatures: try current.sign(changed.signedBytes)) == nil,
              "signed foreign channel rejected")
    changed = manifest
    changed.build = 22
    try check(initial.verified(changed, archive: archive, signatures: try current.sign(changed.signedBytes)) == nil,
              "signed build replay rejected")
    changed = manifest
    changed.version = Version(major: 1, minor: 5, patch: 0)
    try check(initial.verified(changed, archive: archive, signatures: try current.sign(changed.signedBytes)) == nil,
              "signed version rollback rejected")

    var rotation = manifest
    rotation.nextPins = next.pins
    let approval = try current.sign(rotation.signedBytes)
    let proof = try next.sign(rotation.signedBytes)
    try check(initial.verified(rotation, archive: archive, signatures: signatures, nextProof: proof) == nil,
              "rotation without current authorization rejected")
    try check(initial.verified(rotation, archive: archive, signatures: approval) == nil,
              "rotation without new proof rejected")
    changed = rotation
    changed.nextPins = unrelated.pins
    try check(initial.verified(changed, archive: archive, signatures: approval,
                               nextProof: try unrelated.sign(changed.signedBytes)) == nil,
              "substituted rotation pins rejected")
    guard let rotated = initial.verified(rotation, archive: archive, signatures: approval, nextProof: proof) else {
        throw CheckFailure.unexpectedResult("authorized rotation")
    }
    try check(rotated.epoch == 2 && rotated.pins.fingerprint == next.pins.fingerprint, "authorized rotation")
    var later = manifest
    later.build = 24
    later.signerEpoch = 2
    later.signerID = rotated.pins.fingerprint
    try check(rotated.verified(later, archive: archive, signatures: try current.sign(later.signedBytes)) == nil,
              "retired signer rejected at higher build")
    try check(rotated.verified(later, archive: archive, signatures: try next.sign(later.signedBytes)) != nil,
              "next build accepted with rotated pins")
}

try run()
