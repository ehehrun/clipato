import AppKit
import XCTest
@testable import Clipato

@MainActor
final class AnnotationTextUndoTests: XCTestCase {
    private func editor(text: String = "") -> AnnotationTextEditor {
        AnnotationTextEditor(annotation: ImageAnnotation(tool: .text, points: [.zero], color: .black, width: 0,
                                                       text: text, fontSize: 24, textWidth: 240),
                             maximumWidth: 600, maximumHeight: 400)
    }

    private func manager(for editor: AnnotationTextEditor) throws -> UndoManager {
        let manager = try XCTUnwrap(editor.undoManager)
        manager.groupsByEvent = false
        return manager
    }

    private func append(_ text: String, to editor: AnnotationTextEditor, using manager: UndoManager) {
        manager.beginUndoGrouping()
        editor.insertText(text, replacementRange: NSRange(location: (editor.string as NSString).length, length: 0))
        editor.breakUndoCoalescing()
        manager.endUndoGrouping()
    }

    func testEditorsKeepIndependentTextUndoAndRedoHistories() async throws {
        let first = editor()
        let second = editor()
        defer {
            first.finish(commit: false)
            second.finish(commit: false)
        }
        XCTAssertNil(first.window)
        XCTAssertNil(second.window)
        let firstManager = try manager(for: first)
        let secondManager = try manager(for: second)
        XCTAssertFalse(firstManager === secondManager)

        append("第一条标注", to: first, using: firstManager)
        append("第二条标注", to: second, using: secondManager)
        XCTAssertTrue(firstManager.canUndo)
        XCTAssertTrue(secondManager.canUndo)

        firstManager.undo()
        XCTAssertEqual(first.string, "")
        XCTAssertEqual(second.string, "第二条标注")
        XCTAssertTrue(firstManager.canRedo)
        XCTAssertTrue(secondManager.canUndo)
        firstManager.redo()
        XCTAssertEqual(first.string, "第一条标注")

        secondManager.undo()
        XCTAssertEqual(first.string, "第一条标注")
        XCTAssertEqual(second.string, "")
        secondManager.redo()
        XCTAssertEqual(second.string, "第二条标注")
    }

    func testCommitAndCancelClearUndoAndRedoBeforeFinishingCallback() async throws {
        for commit in [true, false] {
            for undoBeforeFinish in [true, false] {
                let editor = editor(text: "原文")
                let manager = try manager(for: editor)
                append("追加", to: editor, using: manager)
                XCTAssertTrue(manager.canUndo)
                if undoBeforeFinish {
                    manager.undo()
                    XCTAssertTrue(manager.canRedo)
                }
                let expectedText = undoBeforeFinish ? "原文" : "原文追加"
                var callbackCount = 0
                editor.onFinish = { result in
                    callbackCount += 1
                    XCTAssertEqual(result?.text, commit ? expectedText : nil)
                    XCTAssertFalse(manager.canUndo)
                    XCTAssertFalse(manager.canRedo)
                }

                editor.finish(commit: commit)

                XCTAssertEqual(callbackCount, 1)
                XCTAssertEqual(editor.string, expectedText)
                XCTAssertFalse(manager.canUndo)
                XCTAssertFalse(manager.canRedo)
                XCTAssertNil(editor.onFinish)
            }
        }
    }

    func testDetachedEditorClearsExternallyRetainedUndoHistory() async throws {
        let retainedManager = try autoreleasepool { () throws -> UndoManager in
            let container = NSView()
            let editor = editor()
            container.addSubview(editor)
            let manager = try manager(for: editor)
            append("即将关闭的标注", to: editor, using: manager)
            XCTAssertTrue(manager.canUndo)
            editor.removeFromSuperview()
            XCTAssertFalse(manager.canUndo)
            XCTAssertFalse(manager.canRedo)
            let text = editor.string
            manager.undo()
            manager.redo()
            XCTAssertEqual(editor.string, text)
            return manager
        }

        XCTAssertFalse(retainedManager.canUndo)
        XCTAssertFalse(retainedManager.canRedo)
        retainedManager.undo()
        retainedManager.redo()
    }

    func testReopenedAnnotationOnlyUndoesCurrentEditingSession() async throws {
        let first = editor()
        let firstManager = try manager(for: first)
        append("已提交标注", to: first, using: firstManager)
        var saved: ImageAnnotation?
        first.onFinish = { saved = $0 }
        first.finish(commit: true)

        let second = AnnotationTextEditor(annotation: try XCTUnwrap(saved), maximumWidth: 600, maximumHeight: 400)
        defer { second.finish(commit: false) }
        let secondManager = try manager(for: second)
        append("，继续编辑", to: second, using: secondManager)
        secondManager.undo()
        XCTAssertEqual(second.string, "已提交标注")
        XCTAssertEqual(first.string, "已提交标注")
        XCTAssertFalse(firstManager.canUndo)
        XCTAssertFalse(firstManager.canRedo)
        secondManager.redo()
        XCTAssertEqual(second.string, "已提交标注，继续编辑")
    }
}
