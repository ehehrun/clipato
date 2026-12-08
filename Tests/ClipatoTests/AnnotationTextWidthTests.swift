import AppKit
import XCTest
@testable import Clipato

@MainActor
final class AnnotationTextWidthTests: XCTestCase {
    private func editor(text: String = "文字标注", width: CGFloat = 240, maximumWidth: CGFloat = 600,
                        scale: CGFloat = 1) -> AnnotationTextEditor {
        let annotation = ImageAnnotation(tool: .text, points: [CGPoint(x: 15, y: 25)], color: .black, width: 0,
                                         text: text, fontSize: 24, textWidth: width)
        let editor = AnnotationTextEditor(annotation: annotation, maximumWidth: maximumWidth, maximumHeight: 1200)
        editor.place(at: CGPoint(x: 80, y: 60), scale: scale)
        return editor
    }

    private func handle(in editor: AnnotationTextEditor) throws -> NSView {
        try XCTUnwrap(editor.subviews.first { $0.identifier?.rawValue == "annotation-text-width-handle" })
    }

    private func mouse(_ type: NSEvent.EventType, x: CGFloat) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 100), modifierFlags: [],
                                        timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                                        clickCount: 1, pressure: 1))
    }

    func testDraggingUsesScreenDistanceAtEachScaleWithoutCumulativeDrift() async throws {
        var handleWidths: [CGFloat] = []
        for scale: CGFloat in [0.5, 1, 2] {
            let container = NSView(frame: CGRect(x: 0, y: 0, width: 2000, height: 1200))
            let editor = editor(scale: scale)
            defer { editor.finish(commit: false) }
            container.addSubview(editor)
            XCTAssertNil(editor.window)
            let handle = try handle(in: editor)
            handleWidths.append(handle.frame.width * scale)
            XCTAssertFalse(handle.mouseDownCanMoveWindow)
            XCTAssertTrue(handle.acceptsFirstMouse(for: nil))
            let frame = editor.frame
            let originalWidth = editor.annotation.textWidth
            let handlePoint = CGPoint(x: handle.frame.midX, y: handle.frame.midY)
            XCTAssertTrue(editor.editingCursor(at: handlePoint) === NSCursor.resizeLeftRight)
            XCTAssertTrue(container.hitTest(editor.convert(handlePoint, to: container)) === handle)
            XCTAssertTrue(container.hitTest(editor.convert(CGPoint(x: 1, y: 1), to: container)) === editor)

            handle.mouseDown(with: try mouse(.leftMouseDown, x: 1000))
            XCTAssertTrue(editor.isResizingText)
            handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 1040))
            XCTAssertEqual(editor.frame.width - frame.width, 40, accuracy: 0.001)
            XCTAssertEqual(editor.annotation.textWidth, originalWidth + 40 / scale, accuracy: 0.001)
            handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 1060))
            XCTAssertEqual(editor.frame.width - frame.width, 60, accuracy: 0.001)
            XCTAssertEqual(editor.frame.origin, frame.origin)
            XCTAssertTrue(editor.editingCursor(at: CGPoint(x: -100, y: -100)) === NSCursor.resizeLeftRight)
            handle.mouseUp(with: try mouse(.leftMouseUp, x: 1060))
            XCTAssertFalse(editor.isResizingText)
            XCTAssertTrue(editor.editingCursor(at: CGPoint(x: 1, y: 1)) === NSCursor.iBeam)
            let resizedHandlePoint = CGPoint(x: handle.frame.midX, y: handle.frame.midY)
            XCTAssertTrue(container.hitTest(editor.convert(resizedHandlePoint, to: container)) === handle)
        }
        XCTAssertEqual(handleWidths[0], handleWidths[1], accuracy: 0.001)
        XCTAssertEqual(handleWidths[1], handleWidths[2], accuracy: 0.001)
    }

    func testResizingReflowsTextWithoutChangingItsContents() async throws {
        let text = String(repeating: "文字宽度调整", count: 8)
        let editor = editor(text: text, width: 500)
        defer { editor.finish(commit: false) }
        let wideHeight = editor.bounds.height

        editor.resizeText(to: 100)

        XCTAssertGreaterThan(editor.bounds.height, wideHeight)
        XCTAssertEqual(editor.string, text)
        XCTAssertEqual(editor.textContainer?.containerSize.width, 100)
        editor.resizeText(to: 500)
        XCTAssertEqual(editor.bounds.height, wideHeight, accuracy: 0.001)
        XCTAssertEqual(editor.string, text)
    }

    func testDraggingPreservesMarkedTextSelectionAndEditingSession() async throws {
        let editor = editor(text: "原文")
        defer { editor.finish(commit: false) }
        editor.setMarkedText("pin", selectedRange: NSRange(location: 3, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        let text = editor.string
        let markedRange = editor.markedRange()
        let selectedRange = editor.selectedRange()
        var finished = false
        editor.onFinish = { _ in finished = true }
        let handle = try handle(in: editor)

        handle.mouseDown(with: try mouse(.leftMouseDown, x: 300))
        handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 220))
        handle.mouseUp(with: try mouse(.leftMouseUp, x: 220))

        XCTAssertEqual(editor.annotation.textWidth, 160)
        XCTAssertEqual(editor.string, text)
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertEqual(editor.markedRange(), markedRange)
        XCTAssertEqual(editor.selectedRange(), selectedRange)
        XCTAssertFalse(finished)
    }

    func testWidthCannotEscapeAvailableAreaIncludingVeryNarrowRegions() async throws {
        let editor = editor(width: 200, maximumWidth: 220)
        let narrow = self.editor(width: 18, maximumWidth: 18)
        defer {
            editor.finish(commit: false)
            narrow.finish(commit: false)
        }
        editor.resizeText(to: 10000)
        XCTAssertEqual(editor.annotation.textWidth, 220)
        editor.resizeText(to: -1000)
        XCTAssertGreaterThan(editor.annotation.textWidth, 0)
        XCTAssertLessThanOrEqual(editor.annotation.textWidth, 220)
        XCTAssertEqual(editor.textContainer?.containerSize.width, editor.annotation.textWidth)
        let minimumWidth = editor.annotation.textWidth
        editor.resizeText(to: -2000)
        XCTAssertEqual(editor.annotation.textWidth, minimumWidth)

        narrow.resizeText(to: 0)
        XCTAssertEqual(narrow.annotation.textWidth, 18)
        narrow.resizeText(to: 10000)
        XCTAssertEqual(narrow.annotation.textWidth, 18)
        XCTAssertTrue(narrow.bounds.contains(try handle(in: narrow).frame))
    }

    func testCommittedWidthSurvivesReopeningAndStyleChangesPreserveUndo() async throws {
        let editor = editor(text: "")
        defer { editor.finish(commit: false) }
        let manager = try XCTUnwrap(editor.undoManager)
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        editor.insertText("保存的文字", replacementRange: NSRange(location: 0, length: 0))
        editor.breakUndoCoalescing()
        manager.endUndoGrouping()
        editor.resizeText(to: 184)
        editor.updateStyle(color: .systemRed, fontSize: 30)
        XCTAssertEqual(editor.annotation.textWidth, 184)
        XCTAssertEqual(editor.annotation.color, .systemRed)
        XCTAssertEqual(editor.annotation.fontSize, 30)
        manager.undo()
        XCTAssertEqual(editor.string, "")
        XCTAssertEqual(editor.annotation.textWidth, 184)
        manager.redo()
        XCTAssertEqual(editor.string, "保存的文字")
        XCTAssertEqual(editor.annotation.textWidth, 184)
        var saved: ImageAnnotation?
        editor.onFinish = { saved = $0 }
        editor.finish(commit: true)

        let annotation = try XCTUnwrap(saved)
        XCTAssertEqual(annotation.textWidth, 184)
        XCTAssertEqual(annotation.points, [CGPoint(x: 15, y: 25)])
        let reopened = AnnotationTextEditor(annotation: annotation, maximumWidth: 600, maximumHeight: 1200)
        defer { reopened.finish(commit: false) }
        reopened.place(at: .zero, scale: 0.5)
        XCTAssertEqual(reopened.textContainer?.containerSize.width, 184)
        XCTAssertEqual(reopened.frame.width, 92)
        XCTAssertEqual(reopened.string, "保存的文字")
    }

    func testMovedTextKeepsItsWidthUntilUserDragsItsAccessibleHandle() async throws {
        let editor = editor(width: 300, maximumWidth: 90, scale: 0.5)
        defer { editor.finish(commit: false) }
        let handle = try handle(in: editor)
        XCTAssertEqual(editor.annotation.textWidth, 300)
        XCTAssertGreaterThanOrEqual(handle.frame.minX, 0)
        XCTAssertLessThanOrEqual(handle.frame.maxX, 90)

        handle.mouseDown(with: try mouse(.leftMouseDown, x: 400))
        XCTAssertEqual(editor.annotation.textWidth, 300)
        handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 420))
        handle.mouseUp(with: try mouse(.leftMouseUp, x: 420))

        XCTAssertEqual(editor.annotation.textWidth, 90)
        XCTAssertEqual(editor.textContainer?.containerSize.width, 90)
    }

    func testFinishingOrDetachingDuringDragDiscardsSubsequentMouseEvents() async throws {
        for finish in [true, false] {
            let container = NSView()
            let editor = editor()
            defer { editor.finish(commit: false) }
            container.addSubview(editor)
            let handle = try handle(in: editor)
            let originalWidth = editor.annotation.textWidth
            handle.mouseDown(with: try mouse(.leftMouseDown, x: 400))
            XCTAssertTrue(editor.isResizingText)

            if finish { editor.finish(commit: false) }
            else { editor.removeFromSuperview() }

            XCTAssertFalse(editor.isResizingText)
            handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 700))
            XCTAssertEqual(editor.annotation.textWidth, originalWidth)
            handle.mouseDown(with: try mouse(.leftMouseDown, x: 400))
            XCTAssertFalse(editor.isResizingText)
            handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 700))
            handle.mouseUp(with: try mouse(.leftMouseUp, x: 700))
            XCTAssertEqual(editor.annotation.textWidth, originalWidth)
        }
    }
}
