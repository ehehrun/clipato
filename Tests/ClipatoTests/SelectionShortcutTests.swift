import AppKit
import XCTest
@testable import Clipato

@MainActor
final class SelectionShortcutTests: XCTestCase {
    func testShiftCommandUppercaseZRestoresTheUndoneAnnotationAndCapsLockCanUndo() throws {
        let view = try makeView()
        let rectangle = try XCTUnwrap(findButton("rectangle", in: view))
        rectangle.performClick(nil)
        view.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 200, y: 200), in: view))
        view.mouseDragged(with: try mouse(.leftMouseDragged, at: CGPoint(x: 340, y: 300), in: view))
        view.mouseUp(with: try mouse(.leftMouseUp, at: CGPoint(x: 340, y: 300), in: view))
        let original = view.annotations
        XCTAssertEqual(original.count, 1)

        view.keyDown(with: try key(6, "z", .command))
        XCTAssertTrue(view.annotations.isEmpty)
        view.keyDown(with: try key(6, "Z", [.command, .shift]))
        XCTAssertEqual(view.annotations, original)
        view.keyDown(with: try key(6, "Z", [.command, .shift]))
        XCTAssertEqual(view.annotations, original)
        view.keyDown(with: try key(6, "Z", [.command, .option]))
        XCTAssertEqual(view.annotations, original)
        view.keyDown(with: try key(6, "Z", [.command, .capsLock]))
        XCTAssertTrue(view.annotations.isEmpty)
        XCTAssertNil(view.window)
    }

    func testCommandCWithCapsLockCompletesOnceAndPreservesTheSelection() throws {
        let view = try makeView()
        var count = 0
        view.onFinish = { rect, action in
            count += 1
            XCTAssertEqual(rect, CGRect(x: 0, y: 0, width: 1600, height: 1200))
            if case .copy = action {} else { XCTFail("Expected copy") }
        }

        view.keyDown(with: try key(8, "c", [.command, .option]))
        XCTAssertEqual(count, 0)
        view.keyDown(with: try key(8, "C", [.command, .capsLock]))
        view.keyDown(with: try key(8, "C", [.command, .capsLock]))

        XCTAssertEqual(count, 1)
        XCTAssertNil(view.window)
    }

    private func makeView() throws -> SelectionView {
        _ = NSApplication.shared
        let context = try XCTUnwrap(CGContext(data: nil, width: 1600, height: 1200, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return SelectionView(image: try XCTUnwrap(context.makeImage()), frame: CGRect(x: 0, y: 0, width: 800, height: 600),
            initialFullScreen: true)
    }

    private func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: code))
    }

    private func mouse(_ type: NSEvent.EventType, at point: CGPoint, in view: SelectionView) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func findButton(_ id: String, in view: NSView) -> NSButton? {
        if view.identifier?.rawValue == id { return view as? NSButton }
        for child in view.subviews {
            if let button = findButton(id, in: child) { return button }
        }
        return nil
    }
}
