import AppKit
import XCTest
@testable import Clipato

@MainActor
final class SelectionSystemAudioTests: XCTestCase {
    private let frame = CGRect(x: 0, y: 0, width: 800, height: 600)

    func testVideoSelectionIsSilentByDefault() throws {
        let view = SelectionView(image: try image(), frame: frame, mode: .recording, recordingMode: .video,
            allowsTagSelection: false, colorFormat: .hex, colorPasteboard: pasteboard(), showsFullScreenCrosshair: false)

        XCTAssertFalse(view.capturesSystemAudio)
        XCTAssertFalse(view.effectiveCapturesSystemAudio)
        let button: NSButton = try control("system-audio", in: view)
        XCTAssertEqual(button.state, .off)
        XCTAssertEqual(button.isEnabled, KeyframeRecorder.supportsSystemAudio)
        XCTAssertNil(view.window)
    }

    func testVideoOptInRespectsHostCapabilityAndExplainsTheDisabledControl() throws {
        let view = try makeView(recordingMode: .video, capturesSystemAudio: true)
        let button: NSButton = try control("system-audio", in: view)

        XCTAssertTrue(view.capturesSystemAudio)
        XCTAssertEqual(view.effectiveCapturesSystemAudio, KeyframeRecorder.supportsSystemAudio)
        XCTAssertEqual(button.isEnabled, KeyframeRecorder.supportsSystemAudio)
        XCTAssertEqual(button.state, KeyframeRecorder.supportsSystemAudio ? .on : .off)
        if !KeyframeRecorder.supportsSystemAudio {
            XCTAssertEqual(button.toolTip, L("录制系统声音需要 macOS 27 或更高版本。"))
        } else {
            XCTAssertTrue(try XCTUnwrap(button.toolTip).contains(L("录制系统声音")))
        }
        XCTAssertNil(view.window)
    }

    func testKeyframesKeepTheStoredPreferenceWithoutEnablingAudio() throws {
        let view = try makeView(recordingMode: .keyframes, capturesSystemAudio: true)
        let button: NSButton = try control("system-audio", in: view)

        XCTAssertTrue(view.capturesSystemAudio)
        XCTAssertFalse(view.effectiveCapturesSystemAudio)
        XCTAssertFalse(button.isEnabled)
        XCTAssertEqual(button.state, .off)
        XCTAssertNil(view.window)
    }

    func testRealModeControlRetainsTheAudioPreferenceWhenSwitchingBackToVideo() throws {
        let view = try makeView(recordingMode: .video, capturesSystemAudio: true)
        let picker: NSSegmentedControl = try control("recording-mode-picker", in: view)
        let button: NSButton = try control("system-audio", in: view)
        var changes: [RecordingMode] = []
        view.onRecordingModeChange = { changes.append($0) }

        try select(.keyframes, using: picker)

        XCTAssertEqual(view.recordingMode, .keyframes)
        XCTAssertTrue(view.capturesSystemAudio)
        XCTAssertFalse(view.effectiveCapturesSystemAudio)
        XCTAssertFalse(button.isEnabled)
        XCTAssertEqual(button.state, .off)

        try select(.video, using: picker)

        XCTAssertEqual(view.recordingMode, .video)
        XCTAssertTrue(view.capturesSystemAudio)
        XCTAssertEqual(view.effectiveCapturesSystemAudio, KeyframeRecorder.supportsSystemAudio)
        XCTAssertEqual(button.isEnabled, KeyframeRecorder.supportsSystemAudio)
        XCTAssertEqual(button.state, KeyframeRecorder.supportsSystemAudio ? .on : .off)
        XCTAssertEqual(changes, [.keyframes, .video])
        XCTAssertNil(view.window)
    }

    func testGIFSelectionCannotOfferOrRequestSystemAudio() throws {
        let view = try makeView(mode: .gifRecording, recordingMode: .gif, capturesSystemAudio: true)

        XCTAssertTrue(view.capturesSystemAudio)
        XCTAssertFalse(view.effectiveCapturesSystemAudio)
        XCTAssertNil(find("system-audio", in: view))
        XCTAssertNil(find("recording-mode-picker", in: view))
        XCTAssertNotNil(find("gif-frame-rate", in: view))
        XCTAssertNil(view.window)
    }

    private func makeView(mode: SelectionView.Mode = .recording, recordingMode: RecordingMode,
                          capturesSystemAudio: Bool) throws -> SelectionView {
        SelectionView(image: try image(), frame: frame, mode: mode, recordingMode: recordingMode,
            capturesSystemAudio: capturesSystemAudio, allowsTagSelection: false, colorFormat: .hex,
            colorPasteboard: pasteboard(), showsFullScreenCrosshair: false)
    }

    private func image() throws -> CGImage {
        _ = NSApplication.shared
        let context = try XCTUnwrap(CGContext(data: nil, width: 1600, height: 1200, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1600, height: 1200))
        return try XCTUnwrap(context.makeImage())
    }

    private func pasteboard() -> NSPasteboard {
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { board.releaseGlobally() }
        return board
    }

    private func select(_ mode: RecordingMode, using picker: NSSegmentedControl) throws {
        picker.selectedSegment = try XCTUnwrap(SelectionView.videoRecordingModes.firstIndex(of: mode))
        XCTAssertTrue(picker.sendAction(try XCTUnwrap(picker.action), to: picker.target))
    }

    private func control<T: NSView>(_ identifier: String, in view: NSView) throws -> T {
        try XCTUnwrap(find(identifier, in: view) as? T, "Missing control: \(identifier)")
    }

    private func find(_ identifier: String, in view: NSView) -> NSView? {
        if view.identifier?.rawValue == identifier { return view }
        for child in view.subviews {
            if let match = find(identifier, in: child) { return match }
        }
        return nil
    }
}
