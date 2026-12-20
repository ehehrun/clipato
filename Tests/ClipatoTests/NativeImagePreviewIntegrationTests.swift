import AppKit
import Quartz
import SwiftUI
import XCTest
@testable import Clipato

@MainActor
final class NativeImagePreviewIntegrationTests: XCTestCase {
    func testScanResultsOpenOriginalFilesInOrderAndReopenAfterQuickLookDismissal() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLIPATO_NATIVE_PREVIEW_QA"] == "1",
                          "Run scripts/qa-system-image-preview.sh --run-native to open the system Quick Look panel")

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let urls = ["Z.png", "A.png"].map { directory.appendingPathComponent($0) }
        let context = try XCTUnwrap(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for (index, url) in urls.enumerated() {
            context.setFillColor(CGColor(gray: CGFloat(index), alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            try LibraryStore.writePNG(XCTUnwrap(context.makeImage()), to: url)
        }

        let previousApplication = NSWorkspace.shared.frontmostApplication
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        var selection: Binding<URL?>?
        let results = ScanResultList(previewItems: { urls }) { previewURL in
            Color.clear.frame(height: 48).onAppear { selection = previewURL }
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: results)
        let panel = try XCTUnwrap(QLPreviewPanel.shared())
        defer {
            if panel.isVisible { panel.close() }
            window.close()
            if let previousApplication, previousApplication.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                previousApplication.activate(options: [])
            }
        }
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        try await wait("The scan results did not enter the active window") {
            app.keyWindow === window && selection != nil
        }
        let preview = try XCTUnwrap(selection)
        for index in [1, 0] {
            preview.wrappedValue = urls[index]
            try await wait("Quick Look did not show the original file at index \(index)") {
                panel.isVisible && panel.currentPreviewItemIndex == index
                    && panel.currentPreviewItem?.previewItemURL == urls[index]
            }
        }

        panel.performClose(nil)
        try await wait("Closing Quick Look did not clear the selection") {
            !panel.isVisible && preview.wrappedValue == nil
        }
        preview.wrappedValue = urls[0]
        try await wait("The same file did not reopen after dismissal") {
            panel.isVisible && panel.currentPreviewItem?.previewItemURL == urls[0]
        }
        preview.wrappedValue = nil
        try await wait("Clearing the selection did not dismiss Quick Look") { !panel.isVisible }
    }

    private func wait(_ message: String, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline {
            while let event = NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            NSApp.updateWindows()
            try await Task.sleep(for: .milliseconds(20))
        }
        guard condition() else {
            throw NSError(domain: "NativeImagePreviewIntegrationTests", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: message])
        }
    }
}
