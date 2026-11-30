import AppKit
import XCTest
@testable import Clipato

@MainActor
final class ToolbarTooltipsTests: XCTestCase {
    func testDisabledNestedControlStillExplainsItsActionWithAnOffsetToolbar() throws {
        _ = NSApplication.shared
        let parent = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let toolbar = ToolbarTooltipsView(frame: CGRect(x: 250, y: 100, width: 200, height: 44))
        parent.addSubview(toolbar)
        let stack = NSView(frame: CGRect(x: 12, y: 4, width: 170, height: 36))
        toolbar.addSubview(stack)
        let button = ToolbarHelpButton(frame: CGRect(x: 35, y: 4, width: 28, height: 28))
        button.toolTip = L("录制系统声音需要 macOS 27 或更高版本。")
        button.isEnabled = false
        stack.addSubview(button)
        let point = toolbar.convert(CGPoint(x: 14, y: 14), from: button)

        let source = try XCTUnwrap(toolbar.tooltip(at: point))

        XCTAssertTrue(source.control === button)
        XCTAssertEqual(source.text, button.toolTip)
        XCTAssertNil(toolbar.window)
        button.isHidden = true
        XCTAssertNil(toolbar.tooltip(at: point))
        XCTAssertNil(toolbar.tooltip(at: CGPoint(x: -1, y: 14)))
    }

    func testRecordingControlsExposeCurrentHelpForModeTagsPauseAndFinish() throws {
        _ = NSApplication.shared
        let toolbar = RecordingControlsView(frame: .zero)
        toolbar.reset(canStop: true, canPause: true, mode: .video, tag: .purple)
        toolbar.setFrameSize(toolbar.preferredSize)
        toolbar.layoutSubtreeIfNeeded()

        XCTAssertEqual(try help("recording-mode", in: toolbar), RecordingMode.video.toolbarTitle)
        XCTAssertEqual(try help("recording-pause", in: toolbar), L("暂停录屏，暂停时间不计入录制"))
        XCTAssertEqual(try help("recording-stop", in: toolbar), L("停止录屏并保存录制"))
        XCTAssertTrue(try help("recording-tag", in: toolbar).contains(AssetTag.purple.title))

        toolbar.update(elapsed: 5, frameCount: 10, isPaused: true)
        toolbar.setFrameSize(toolbar.preferredSize)
        toolbar.layoutSubtreeIfNeeded()
        XCTAssertEqual(try help("recording-pause", in: toolbar), L("继续录屏"))

        toolbar.reset(canStop: true, canPause: true, mode: .gif)
        toolbar.setFrameSize(toolbar.preferredSize)
        toolbar.layoutSubtreeIfNeeded()
        XCTAssertEqual(try help("recording-stop", in: toolbar), L("完成 GIF 录制"))
        XCTAssertNil(toolbar.window)
    }

    func testRecordingAndGIFSelectionControlsUseTheSameTooltipPresentation() throws {
        _ = NSApplication.shared
        let context = try XCTUnwrap(CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let modes: [SelectionView.Mode] = [.recording, .gifRecording]
        for mode in modes {
            let selection = SelectionView(image: image, frame: CGRect(x: 0, y: 0, width: 800, height: 600), mode: mode,
                initialFullScreen: true, recordingMode: .video, colorFormat: .hex, colorPasteboard: board,
                showsFullScreenCrosshair: false)
            selection.layoutSubtreeIfNeeded()
            let toolbar = try XCTUnwrap(find("selection-toolbar", in: selection) as? ToolbarTooltipsView)
            let identifiers: [String]
            if case .recording = mode {
                identifiers = ["move", "recording-mode-picker", "system-audio", "selection-tag-picker", "cancel", "start"]
            } else {
                identifiers = ["move", "gif-frame-rate", "gif-quality", "cancel", "start-gif-recording"]
            }
            for id in identifiers {
                let text = try help(id, in: toolbar)
                XCTAssertFalse(text.isEmpty, id)
            }
            XCTAssertNil(selection.window)
        }
    }

    func testCustomHelpKeepsAccessibilityTextWithoutNativeTooltipRegistration() {
        _ = NSApplication.shared
        let button = ToolbarHelpButton(frame: .zero)
        button.toolTip = L("继续录屏")
        button.removeAllToolTips()
        XCTAssertEqual(button.toolTip, L("继续录屏"))
        XCTAssertEqual(button.accessibilityHelp(), button.toolTip)
        let picker = NativeAssetTagPicker()
        picker.usesToolbarTooltips = true
        picker.toolTip = L("为这次录制设置颜色标签")
        picker.assetTag = .blue
        picker.removeAllToolTips()
        XCTAssertEqual(picker.toolTip, L("为这次录制设置颜色标签") + " · " + AssetTag.blue.title)
        picker.assetTag = .green
        XCTAssertEqual(picker.toolTip, L("为这次录制设置颜色标签") + " · " + AssetTag.green.title)
    }

    func testHoverTrackingWorksInNonKeyWindowsWithoutAffectingCursorTracking() {
        _ = NSApplication.shared
        let toolbar = ToolbarTooltipsView(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        toolbar.updateTrackingAreas()
        toolbar.updateTrackingAreas()
        let hover = toolbar.trackingAreas.filter { $0.options.contains(.mouseMoved) }
        XCTAssertEqual(hover.count, 1)
        XCTAssertTrue(hover[0].options.contains(.activeAlways))
        XCTAssertTrue(hover[0].options.contains(.mouseEnteredAndExited))
        XCTAssertFalse(hover[0].options.contains(.cursorUpdate))
        XCTAssertNil(toolbar.window)
    }

    func testTooltipStaysNearItsControlInsideEachDisplayIncludingNegativeOrigins() {
        for visible in [CGRect(x: 0, y: 40, width: 1440, height: 860),
                        CGRect(x: -1600, y: -300, width: 1600, height: 900)] {
            let size = CGSize(width: 240, height: 50)
            let bottom = CGRect(x: visible.minX, y: visible.minY, width: 28, height: 28)
            let above = ToolbarTooltipsView.tooltipFrame(size: size, anchor: bottom, within: visible)
            XCTAssertTrue(visible.contains(above))
            XCTAssertEqual(above.minY, bottom.maxY + 7)
            let top = CGRect(x: visible.maxX - 28, y: visible.maxY - 28, width: 28, height: 28)
            let below = ToolbarTooltipsView.tooltipFrame(size: size, anchor: top, within: visible)
            XCTAssertTrue(visible.contains(below))
            XCTAssertEqual(below.maxY, top.minY - 7)
            let oversized = ToolbarTooltipsView.tooltipFrame(size: CGSize(width: 3000, height: 3000), anchor: top, within: visible)
            XCTAssertEqual(oversized, visible)
        }
    }

    private func help(_ id: String, in toolbar: ToolbarTooltipsView) throws -> String {
        let control = try XCTUnwrap(find(id, in: toolbar), id)
        let point = toolbar.convert(CGPoint(x: control.bounds.midX, y: control.bounds.midY), from: control)
        let source = try XCTUnwrap(toolbar.tooltip(at: point), id)
        XCTAssertTrue(source.control === control, id)
        return source.text
    }

    private func find(_ id: String, in view: NSView) -> NSView? {
        if view.identifier?.rawValue == id || view.accessibilityIdentifier() == id { return view }
        for child in view.subviews {
            if let match = find(id, in: child) { return match }
        }
        return nil
    }
}
