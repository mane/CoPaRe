import AppKit
import Foundation
import Testing
@testable import CoPaRe

@MainActor
struct CapturePrivacyTests {
    private func write(_ items: [NSPasteboardItem], to board: NSPasteboard) throws {
        board.clearContents()
        try #require(board.writeObjects(items))
    }

    private func text(_ value: String) throws -> NSPasteboardItem {
        let item = NSPasteboardItem()
        try #require(item.setString(value, forType: .string))
        return item
    }

    private func picture() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 180, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 320, height: 180).fill()
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    @Test(arguments: [true, false])
    func refusedFileCannotFallBackToText(fileFirst: Bool) throws {
        let f = try IsolatedClipboardFixture()
        let url = f.directory.appendingPathComponent("sample.key")
        try Data("fixture".utf8).write(to: url)
        let item = NSPasteboardItem()
        if fileFirst { try #require(item.setString(url.absoluteString, forType: .fileURL)) }
        try #require(item.setString("innocent-looking alternate representation", forType: .string))
        if !fileFirst { try #require(item.setString(url.absoluteString, forType: .fileURL)) }
        try write([item], to: f.pasteboard)
        f.captureService.pollPasteboard()
        #expect(f.manager.items.isEmpty)
        #expect(f.manager.securityCounters.sensitiveContentBlocked == 1)
    }

    @Test func sensitiveTextCancelsImageAndSecondaryURLCanVetoText() throws {
        let f = try IsolatedClipboardFixture()
        let item = try text("123456")
        try #require(item.setData(picture(), forType: .png))
        try write([item], to: f.pasteboard)
        f.captureService.pollPasteboard()
        let link = try text("Read document")
        try #require(link.setString("https://example.org/doc?token=0123456789abcdef", forType: .URL))
        try write([link], to: f.pasteboard)
        f.captureService.pollPasteboard()
        #expect(f.manager.items.isEmpty)
        #expect(f.manager.securityCounters.sensitiveContentBlocked == 2)
        try write([text("Read document")], to: f.pasteboard)
        f.captureService.pollPasteboard()
        #expect(f.manager.items.first?.decryptedPayload()?.plainText == "Read document")
    }

    @Test func laterSensitiveItemAndTransientMarkerVetoTheWholeCopy() throws {
        let f = try IsolatedClipboardFixture()
        try write([text("first"), text("123456")], to: f.pasteboard)
        f.captureService.pollPasteboard()
        f.settings.filterSensitiveContent = false
        let transient = try text("second")
        try #require(transient.setData(Data(), forType: .init("org.nspasteboard.TransientType")))
        try write([text("first"), transient], to: f.pasteboard)
        f.captureService.pollPasteboard()
        #expect(f.manager.items.isEmpty)
        #expect(f.manager.securityCounters.sensitiveContentBlocked == 2)
    }

    @Test func disguisedPathIsFilteredEvenWithoutAFileFlavor() {
        #expect(SensitiveContentDetector.shouldBlock(text: "/tmp/example.key"))
        #expect(SensitiveContentDetector.shouldBlock(text: "file:///tmp/%2Eenv"))
        #expect(!SensitiveContentDetector.shouldBlock(text: "/tmp/readme.txt"))
    }

    @Test func checksURLFragmentsForSensitiveCredentials() {
        #expect(SensitiveContentDetector.shouldBlock(text: "https://example.org/#access_token=0123456789ab"))
        #expect(SensitiveContentDetector.shouldBlock(text: "see https://example.org/#/oauth?tok%65n=0123456789ab now"))
        #expect(!SensitiveContentDetector.shouldBlock(text: "https://example.org/#reference"))
    }

    @Test func previousForegroundExclusionAndTextOnlyRulesSurviveAnAppSwitch() throws {
        let f = try IsolatedClipboardFixture()
        f.settings.excludedAppsRawText = "org.example.blocked"
        f.settings.appCaptureRulesRawText = "org.example.text text-only"
        var source = "org.example.blocked"
        let service = ClipboardCaptureService(pasteboard: f.pasteboard, settings: f.settings,
                                              sourceBundleIdentifierProvider: { source })
        var captured: [String] = []
        service.onCapture = { captured.append($0.preview) }
        source = "org.example.text"
        try write([text("Excluded")], to: f.pasteboard)
        service.pollPasteboard()
        source = "org.example.editor"
        let item = NSPasteboardItem()
        try #require(item.setData(picture(), forType: .png))
        try write([item], to: f.pasteboard)
        service.pollPasteboard()
        try write([text("Allowed")], to: f.pasteboard)
        service.pollPasteboard()
        #expect(captured == ["Allowed"])
    }

    @Test func tiffWithoutPNGIsCapturedAndRestoredAsPNG() throws {
        let f = try IsolatedClipboardFixture()
        let bitmap = try #require(NSBitmapImageRep(data: picture()))
        let data = try #require(bitmap.tiffRepresentation)
        let item = NSPasteboardItem()
        try #require(item.setData(data, forType: .tiff))
        try write([item], to: f.pasteboard)
        f.captureService.pollPasteboard()
        let capture = try #require(f.manager.items.first)
        #expect(capture.type == .image)
        let png = try #require(capture.decryptedPayload()?.imagePNGData)
        #expect(ClipboardImageSource(png, type: NSPasteboard.PasteboardType.png.rawValue) != nil)
        #expect(ClipboardImageSource(data, type: NSPasteboard.PasteboardType.png.rawValue) == nil)
        #expect(f.captureService.writeToPasteboard(item: capture))
        #expect(f.pasteboard.data(forType: .png) == png)
    }

    @Test func declaredOriginCanTightenButCannotOverrideExclusions() throws {
        let f = try IsolatedClipboardFixture()
        f.settings.excludedAppsRawText = "com.example.blocked"
        let marker = NSPasteboard.PasteboardType("org.nspasteboard.source")
        let untrusted = try text("not attributed to the frontmost app")
        try #require(untrusted.setString("COM.EXAMPLE.BLOCKED", forType: marker))
        try write([untrusted], to: f.pasteboard)
        f.captureService.pollPasteboard()
        f.settings.appCaptureRulesRawText = "io.copare.test-source ignore"
        let forged = try text("foreground exclusion still applies")
        try #require(forged.setString("com.example.allowed", forType: marker))
        try write([forged], to: f.pasteboard)
        f.captureService.pollPasteboard()
        #expect(f.manager.items.isEmpty)
        #expect(f.manager.securityCounters.excludedApplicationSkips == 2)
    }

    @Test func strictRefusesAmbiguousAndRemoteCopiesAndAllowsStableLocalCopies() throws {
        let f = try IsolatedClipboardFixture()
        f.settings.securityPreset = .strict
        var source: String? = "org.example.first"
        let service = ClipboardCaptureService(pasteboard: f.pasteboard, settings: f.settings,
                                              sourceBundleIdentifierProvider: { source })
        var captured: [String] = []
        service.onCapture = { captured.append($0.preview) }
        let remote = try text("Remote")
        try #require(remote.setData(Data(), forType: .init("com.apple.is-remote-clipboard")))
        try write([remote], to: f.pasteboard)
        service.pollPasteboard()
        let mismatched = try text("Conflicting")
        try #require(mismatched.setString("org.example.second", forType: .init("org.nspasteboard.source")))
        try write([mismatched], to: f.pasteboard)
        service.pollPasteboard()
        source = nil
        try write([text("Unknown")], to: f.pasteboard)
        service.pollPasteboard()
        source = "org.example.second"
        try write([text("Changed")], to: f.pasteboard)
        service.pollPasteboard()
        try write([text("Local")], to: f.pasteboard)
        service.pollPasteboard()
        #expect(captured == ["Local"])
        #expect(service.writeString("Local copy"))
        service.pollPasteboard()
        #expect(captured == ["Local"])
        #expect(f.pasteboard.string(forType: .string) == "Local copy")
        #expect(f.pasteboard.types?.contains(.init("org.nspasteboard.ConcealedType")) == true)
    }

    @Test func privacyScanDistinguishesBlankImageAndInvalidData() async throws {
        let blank = try picture()
        #expect(try await !ImageOCRService().containsSensitiveText(in: blank))
        await #expect(throws: ImageTextExtractionError.invalidImage) {
            _ = try await ImageOCRService().containsSensitiveText(in: Data("invalid".utf8))
        }
    }

    @Test(arguments: [true, false, nil] as [Bool?])
    func textWaitsForAllEnabledImageChecks(sensitive: Bool?) async throws {
        let f = try IsolatedClipboardFixture()
        f.settings.imageOCRIndexingEnabled = true
        let service = ClipboardCaptureService(pasteboard: f.pasteboard, settings: f.settings,
            sourceBundleIdentifierProvider: { "org.example" }, scanImage: { _ in
                guard let sensitive else { throw ImageTextExtractionError.invalidImage }
                return sensitive
            })
        let mixed = try text("Picture caption")
        try #require(mixed.setData(picture(), forType: .png))
        try write([mixed], to: f.pasteboard)
        var captured = false
        var blocked = false
        service.onCapture = { _ in captured = true }
        service.onSensitiveContentSkipped = { blocked = true }
        service.pollPasteboard()
        #expect(!captured)
        for _ in 0..<100 where !captured && !blocked { try await Task.sleep(for: .milliseconds(5)) }
        #expect(captured == (sensitive == false))
        #expect(blocked == (sensitive != false))
    }

    @Test func pausingActivelyCancelsInFlightOCR() async throws {
        let f = try IsolatedClipboardFixture()
        f.settings.imageOCRIndexingEnabled = true
        let scan = PendingImageScan()
        let service = ClipboardCaptureService(pasteboard: f.pasteboard, settings: f.settings,
            sourceBundleIdentifierProvider: { "org.example" }, scanImage: { _ in try await scan.run() })
        let item = NSPasteboardItem()
        try #require(item.setData(picture(), forType: .png))
        try write([item], to: f.pasteboard)
        var captured = false
        service.onCapture = { _ in captured = true }
        service.pollPasteboard()
        for _ in 0..<100 where await !scan.started { try await Task.sleep(for: .milliseconds(5)) }
        try #require(await scan.started)
        service.isMonitoringEnabled = false
        service.isMonitoringEnabled = true
        for _ in 0..<100 where await !scan.cancelled { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await scan.cancelled)
        #expect(!captured)
    }
}

private actor PendingImageScan {
    private(set) var started = false
    private(set) var cancelled = false
    func run() async throws -> Bool {
        started = true
        do {
            try await Task.sleep(for: .seconds(3))
        } catch {
            cancelled = Task.isCancelled
        }
        // A recognizer can still return a result after receiving cancellation.
        return false
    }
}
