import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Validate before AppKit or Vision decompresses clipboard data. A small
/// compressed file can expand to a very large bitmap. A single-frame scan
/// would not cover the rest of an animated PNG or multi-page TIFF.
nonisolated struct ClipboardImageSource {
    let source: CGImageSource
    let width: Int
    let height: Int

    init?(_ data: Data, type: String? = nil) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let format = CGImageSourceGetType(source) as String?,
              format == UTType.png.identifier || format == UTType.tiff.identifier,
              type == nil || type == format,
              CGImageSourceGetCount(source) == 1,
              CGImageSourceGetStatus(source) == .statusComplete,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              (1...32_768).contains(width), (1...32_768).contains(height),
              width * height <= 24_000_000 else { return nil }
        self.source = source
        self.width = width
        self.height = height
    }
}

nonisolated enum ImageTextExtractionError: Error, Equatable {
    case invalidImage
    case noText
}

struct ImageOCRService: Sendable {
    nonisolated init() {}

    /// An explicit extraction preserves line breaks and favors accuracy.
    nonisolated func extractText(fromPNGData data: Data) async throws -> String {
        let lines = try await recognizeLines(data, accurate: true)
        guard !lines.isEmpty else { throw ImageTextExtractionError.noText }
        return lines.joined(separator: "\n")
    }

    /// Empty results are valid. Failed or cancelled Vision requests must
    /// never be interpreted as a successful scan with no sensitive text.
    nonisolated func containsSensitiveText(in data: Data) async throws -> Bool {
        let lines = try await recognizeLines(data, accurate: false)
        return lines.contains(where: SensitiveContentDetector.shouldBlock(text:))
            || SensitiveContentDetector.shouldBlock(text: lines.joined(separator: " "))
    }

    private nonisolated func recognizeLines(_ data: Data, accurate: Bool) async throws -> [String] {
        try Task.checkCancellation()
        let cancellation = ImageOCRCancellation()
        let worker = Task.detached(priority: accurate ? .userInitiated : .utility) {
            try Task.checkCancellation()
            guard let checked = ClipboardImageSource(data),
                  let image = CGImageSourceCreateImageAtIndex(checked.source, 0, nil),
                  CGImageSourceGetStatusAtIndex(checked.source, 0) == .statusComplete
            else {
                throw ImageTextExtractionError.invalidImage
            }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = accurate ? .accurate : .fast
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = accurate
            request.minimumTextHeight = accurate ? 0.005 : 0.02
            try cancellation.register(request)
            defer { cancellation.finish() }

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try handler.perform([request])
            try Task.checkCancellation()
            guard let observations = request.results else {
                throw ImageTextExtractionError.invalidImage
            }
            return observations
                .compactMap { $0.topCandidates(1).first?.string }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        return try await withTaskCancellationHandler {
            let lines = try await worker.value
            try Task.checkCancellation()
            return lines
        } onCancel: {
            cancellation.cancel()
            worker.cancel()
        }
    }
}

/// VNRequest cancellation is safe to request while Vision is working. The
/// lock also covers cancellation arriving before the request is registered.
private final class ImageOCRCancellation: @unchecked Sendable {
    private nonisolated let lock = NSLock()
    private nonisolated(unsafe) var request: VNRequest?
    private nonisolated(unsafe) var isCancelled = false

    nonisolated init() {}

    nonisolated func register(_ request: VNRequest) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !isCancelled else { throw CancellationError() }
        self.request = request
    }

    nonisolated func finish() {
        lock.lock()
        request = nil
        lock.unlock()
    }

    nonisolated func cancel() {
        lock.lock()
        isCancelled = true
        let activeRequest = request
        lock.unlock()
        activeRequest?.cancel()
    }
}
