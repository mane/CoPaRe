import Foundation
import Darwin

nonisolated struct SnippetTransferDocument: Codable, Sendable {
    let version: Int
    let exportedAt: Date
    let snippets: [SnippetTransferItem]
}

nonisolated struct SnippetTransferItem: Codable, Sendable {
    let title: String
    let body: String
    let tags: [String]
    let createdAt: Date
    let updatedAt: Date
    let pinned: Bool
}

nonisolated enum SnippetTransferError: LocalizedError, Equatable {
    case unavailable
    case stateChanged
    case emptyExport
    case unreadableSnippet
    case unsupportedVersion(Int)
    case fileTooLarge
    case invalidDocument
    case readFailed
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Unlock CoPaRe and wait for the vault operation to finish, then try again."
        case .stateChanged:
            return "The history or vault changed during the transfer. Please try again."
        case .emptyExport:
            return "There are no loaded snippets to export. Load your saved snippets first."
        case .unreadableSnippet:
            return "A snippet could not be decrypted. No export was written."
        case let .unsupportedVersion(version):
            return "Snippet file version \(version) is not supported by this version of CoPaRe."
        case .fileTooLarge:
            return "Snippet files must be 10 MB or smaller."
        case .invalidDocument:
            return "This file is not a valid CoPaRe snippet export."
        case .readFailed:
            return "The snippet file could not be read. Check its location and permissions."
        case .writeFailed:
            return "The snippet export could not be saved. Check the destination and permissions."
        }
    }
}

nonisolated enum SnippetTransfer {
    static let maximumFileBytes = 10_000_000

    private struct Header: Decodable {
        let version: Int
    }

    static func read(from url: URL) throws -> SnippetTransferDocument {
        try decode(readData(from: url, maximumBytes: maximumFileBytes))
    }

    static func readData(from url: URL, maximumBytes: Int) throws -> Data {
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            return try readData(from: handle, maximumBytes: maximumBytes)
        } catch let error as SnippetTransferError {
            throw error
        } catch {
            throw SnippetTransferError.readFailed
        }

    }

    // Bound the read itself: a metadata size check alone can race a growing file.
    static func readData(from handle: FileHandle, maximumBytes: Int) throws -> Data {
        var buffer = Data()
        while let chunk = try handle.read(upToCount: min(64_000, maximumBytes + 1 - buffer.count)),
              !chunk.isEmpty
        {
            buffer.append(chunk)
            guard buffer.count <= maximumBytes else {
                throw SnippetTransferError.fileTooLarge
            }
        }
        return buffer
    }

    // A vault or checkpoint path must never trigger recursive directory removal.
    static func removeFileIfPresent(at url: URL) throws {
        guard url.isFileURL else { throw POSIXError(.EINVAL) }
        try url.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw POSIXError(.EINVAL) }
            if Darwin.unlink(path) != 0 {
                let code = errno
                if code != ENOENT { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
            }
        }
    }

    static func decode(_ data: Data) throws -> SnippetTransferDocument {
        guard data.count <= maximumFileBytes else {
            throw SnippetTransferError.fileTooLarge
        }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let header = try decoder.decode(Header.self, from: data)
            guard header.version == 1 else {
                throw SnippetTransferError.unsupportedVersion(header.version)
            }
            return try decoder.decode(SnippetTransferDocument.self, from: data)
        } catch let error as SnippetTransferError {
            throw error
        } catch {
            throw SnippetTransferError.invalidDocument
        }
    }

    static func write(_ document: SnippetTransferDocument, to url: URL) throws {
        try writeData(encode(document), to: url)
    }

    static func encode(_ document: SnippetTransferDocument) throws -> Data {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(document)
            // Keep exports readable by the same bounded importer.
            guard data.count <= maximumFileBytes else {
                throw SnippetTransferError.fileTooLarge
            }
            return data
        } catch let error as SnippetTransferError {
            throw error
        } catch {
            throw SnippetTransferError.writeFailed
        }
    }

    typealias StagedReader = @Sendable (FileHandle, Int) throws -> Data

    static func writeData(_ data: Data, to url: URL, verifyingWith readback: StagedReader? = nil) throws {
        guard url.isFileURL else { throw SnippetTransferError.writeFailed }
        // A sandbox save panel can authorize a single file, not its siblings.
        // Ask macOS for a private staging directory on the destination volume.
        let manager = FileManager.default
        do {
            let directory = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                            appropriateFor: url, create: true)
            defer { try? manager.removeItem(at: directory) }
            let staged = directory.appendingPathComponent(UUID().uuidString)
            let fd = staged.withUnsafeFileSystemRepresentation { path in
                guard let path else { return Int32(-1) }
                let access = readback == nil ? O_WRONLY : O_RDWR
                return Darwin.open(path, access | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            }
            guard fd >= 0 else { throw SnippetTransferError.writeFailed }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var attributes = stat()
            guard fchmod(fd, 0o600) == 0, fstat(fd, &attributes) == 0,
                  attributes.st_mode & 0o777 == 0o600 else { throw SnippetTransferError.writeFailed }
            try handle.write(contentsOf: data)
            try handle.synchronize()
            // Read back the synchronized inode before replacing the old vault.
            // A short read, extra bytes or I/O error must abort before rename.
            if let readback {
                try handle.seek(toOffset: 0)
                guard try readback(handle, data.count) == data else { throw SnippetTransferError.writeFailed }
            }
            try handle.close()
            // Rename keeps the staged inode and its permissions. A failed
            // commit leaves any previous export untouched.
            let result = staged.withUnsafeFileSystemRepresentation { source in
                url.withUnsafeFileSystemRepresentation { destination in
                    guard let source, let destination else { return Int32(-1) }
                    return Darwin.rename(source, destination)
                }
            }
            guard result == 0 else { throw SnippetTransferError.writeFailed }
        } catch {
            throw SnippetTransferError.writeFailed
        }
    }
}
