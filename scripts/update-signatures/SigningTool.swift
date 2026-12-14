import CryptoKit
import Darwin
import Foundation

// Only this release tool can create or use the ML-DSA private key.
// Paths, never secret bytes, are supplied on the command line.
@main
struct SigningTool {
    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("Update signing failed. \(message)\n".utf8))
        exit(1)
    }

    private static func generate(_ path: String) throws {
        let key = try MLDSA87.PrivateKey()
        let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { fail("Cannot create the key file. Choose a new path on encrypted storage.") }
        let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var seed = key.seedRepresentation
        defer { seed.resetBytes(in: 0..<seed.count) }
        try output.write(contentsOf: seed)
        try output.synchronize()
        try output.close()
        print(key.publicKey.rawRepresentation.base64EncodedString())
    }

    private static func load(_ path: String) throws -> MLDSA87.PrivateKey {
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { fail("Cannot open the private key.") }
        let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), info.st_nlink == 1, info.st_mode & 0o077 == 0,
              info.st_size == 32, var seed = try input.read(upToCount: 33), seed.count == 32 else {
            fail("Use a private 32-byte key file owned by the current user with mode 0600.")
        }
        defer { seed.resetBytes(in: 0..<seed.count) }
        return try MLDSA87.PrivateKey(seedRepresentation: seed, publicKey: nil)
    }

    static func main() {
        do {
            let args = CommandLine.arguments
            if args.count == 3 && args[1] == "generate" {
                try generate(args[2])
                return
            }
            if args.count == 3 && args[1] == "public" {
                print(try load(args[2]).publicKey.rawRepresentation.base64EncodedString())
                return
            }
            guard (args.count == 5 && args[1] == "sign") || (args.count == 4 && args[1] == "verify") else {
                fail("Use generate KEY, public KEY, sign KEY ZIP APP or verify ZIP APP.")
            }
            let app = URL(fileURLWithPath: args[args.count - 1])
            let zip = URL(fileURLWithPath: args[args.count - 2])
            let bytes = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            guard let info = try PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
                  let pin = ArchiveSeal.publicKey(info),
                  let marketing = info["CFBundleShortVersionString"] as? String,
                  let build = info["CFBundleVersion"] as? String else {
                fail("Invalid GitHub update policy, public keys or release metadata.")
            }
            let attrs = try FileManager.default.attributesOfItem(atPath: zip.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  let size = attrs[.size] as? Int, size <= ArchiveSeal.maxBytes else { fail("Invalid ZIP.") }
            if args[1] == "sign" {
                let key = try load(args[2])
                guard key.publicKey.rawRepresentation == pin.rawRepresentation else { fail("Wrong signing key.") }
                let sealed = try ArchiveSeal.seal(Data(contentsOf: zip), key: key, marketing: marketing, build: build)
                try sealed.write(to: zip, options: .atomic)
            }
            guard try ArchiveSeal.verifiedVersion(Data(contentsOf: zip), key: pin, build: build) == marketing else {
                fail("Missing or invalid ML-DSA-87 signature.")
            }
            print("Verified ML-DSA-87 ZIP signature for CoPaRe \(marketing) (\(build))")
        } catch {
            fail(error.localizedDescription)
        }
    }
}
