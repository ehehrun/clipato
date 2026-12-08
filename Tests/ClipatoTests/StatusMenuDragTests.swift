import AppKit
import XCTest
@testable import Clipato

@MainActor
final class StatusMenuDragTests: XCTestCase {
    func testNativeDragPayloadKeepsTheExactEntryIdentityWithoutUsingPlainText() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        for entry in StatusMenuEntry.allCases {
            let item = StatusMenuDrag.pasteboardItem(for: entry)
            XCTAssertEqual(item.types, [StatusMenuDrag.pasteboardType])
            pasteboard.clearContents()
            XCTAssertTrue(pasteboard.writeObjects([item]))
            XCTAssertEqual(pasteboard.string(forType: StatusMenuDrag.pasteboardType), entry.rawValue)
            XCTAssertNil(pasteboard.string(forType: .string))
        }
    }

    func testWholeNativeHandleAcceptsTheFirstMouseWithoutMovingTheWindowOrStartingOnAClick() throws {
        _ = NSApplication.shared
        let row = NSView(frame: CGRect(x: 0, y: 0, width: 400, height: 34))
        let checkbox = NSButton(checkboxWithTitle: "Visible", target: nil, action: nil)
        checkbox.frame = CGRect(x: 38, y: 6, width: 80, height: 22)
        row.addSubview(checkbox)
        let handle = StatusMenuDragHandleView(rowView: row, entry: .console)
        let parent = NSView(frame: CGRect(x: 0, y: 0, width: 500, height: 100))
        handle.setFrameOrigin(CGPoint(x: 20, y: 30))
        parent.addSubview(handle)

        XCTAssertEqual(handle.bounds.size, CGSize(width: 400, height: 34))
        XCTAssertEqual(row.frame, handle.bounds)
        XCTAssertTrue(parent.hitTest(CGPoint(x: 20.5, y: 32.5)) === handle)
        XCTAssertTrue(parent.hitTest(CGPoint(x: 80, y: 47)) === checkbox)
        XCTAssertTrue(handle.acceptsFirstMouse(for: nil))
        XCTAssertFalse(handle.mouseDownCanMoveWindow)
        handle.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 5, y: 10), in: handle))
        handle.mouseDragged(with: try mouse(.leftMouseDragged, at: CGPoint(x: 7, y: 11), in: handle))
        handle.mouseUp(with: try mouse(.leftMouseUp, at: CGPoint(x: 7, y: 11), in: handle))
        XCTAssertNil(handle.window)
    }

    func testFullRowPreviewKeepsThePickupPointWhenDraggingAcrossFlippedCoordinates() {
        let container = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let row = FlippedView(frame: CGRect(x: 50, y: 200, width: 500, height: 34))
        container.addSubview(row)
        row.setBoundsOrigin(CGPoint(x: 12, y: 8))

        let frame = StatusMenuDrag.draggingFrame(for: row, in: container,
            from: CGPoint(x: 25, y: 20), to: CGPoint(x: 32, y: 14))

        XCTAssertEqual(frame, CGRect(x: 57, y: 206, width: 500, height: 34))
        let cursor = container.convert(CGPoint(x: 32, y: 14), from: row)
        XCTAssertEqual(CGPoint(x: cursor.x - frame.minX, y: cursor.y - frame.minY), CGPoint(x: 13, y: 22))
        XCTAssertNil(row.window)
    }

    func testFullRowPreviewFollowsTheCursorBeforeTheFirstDragEventWithoutJumpingOrScaling() {
        let container = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let row = NSView(frame: CGRect(x: -30, y: 80, width: 450, height: 40))
        container.addSubview(row)
        row.setBoundsOrigin(CGPoint(x: 4, y: 6))

        let frame = StatusMenuDrag.draggingFrame(for: row, in: container,
            from: CGPoint(x: 10, y: 20), to: CGPoint(x: 2, y: 29))

        XCTAssertEqual(frame, CGRect(x: -38, y: 89, width: 450, height: 40))
        let cursor = container.convert(CGPoint(x: 2, y: 29), from: row)
        XCTAssertEqual(CGPoint(x: cursor.x - frame.minX, y: cursor.y - frame.minY), CGPoint(x: 6, y: 14))
    }

    func testNativeDestinationMovesThePlaceholderAndRowsBeforePersistingAnAcceptedDrop() throws {
        let defaults = try defaults()
        let settings = StatusMenuSettings(defaults: defaults)
        let list = makeList(settings: settings)
        let pasteboard = pasteboard(for: .captureRegion)
        defer { pasteboard.releaseGlobally() }
        let originalOrder = settings.order

        XCTAssertEqual(list.registeredDraggedTypes, [StatusMenuDrag.pasteboardType])
        XCTAssertTrue(list.isFlipped)
        list.beginReordering(.captureRegion)
        let initialPlaceholder = try XCTUnwrap(list.placeholderFrame)
        XCTAssertEqual(initialPlaceholder.height, 34)
        XCTAssertEqual(list.draggingEntry, .captureRegion)

        let info = DraggingInfo(pasteboard: pasteboard, source: list,
            location: list.convert(CGPoint(x: 80, y: initialPlaceholder.midY), to: nil))
        XCTAssertEqual(list.draggingEntered(info), .move)

        let target = list.rowViews[.pinLatest]!.frame
        info.draggingLocation = list.convert(CGPoint(x: 80, y: target.maxY - 1), to: nil)
        XCTAssertEqual(list.draggingUpdated(info), .move)
        XCTAssertEqual(list.insertionIndex, 3)
        let movedPlaceholder = try XCTUnwrap(list.placeholderFrame)
        XCTAssertGreaterThan(movedPlaceholder.minY, initialPlaceholder.minY)
        XCTAssertEqual(movedPlaceholder.height, initialPlaceholder.height)
        XCTAssertEqual(list.rowViews[.fixedCapture]!.frame.minY, initialPlaceholder.minY)
        XCTAssertEqual(settings.order, originalOrder)
        XCTAssertNil(defaults.object(forKey: "statusMenuOrder"))

        XCTAssertTrue(list.prepareForDragOperation(info))
        XCTAssertTrue(list.performDragOperation(info))

        let expected: [StatusMenuEntry] = [
            .fixedCapture, .captureDisplay, .pinLatest, .captureRegion, .togglePinnedMousePassthrough,
            .toggleRecording, .toggleGIFRecording, .pauseRecording, .shortcutSettings, .toggleShortcuts,
            .clearOperationHistory, .console, .quit,
        ]
        XCTAssertEqual(settings.order, expected)
        XCTAssertEqual(defaults.stringArray(forKey: "statusMenuOrder"), expected.map(\.rawValue))
        XCTAssertEqual(StatusMenuSettings(defaults: defaults).order, expected)
        list.endReordering()
        XCTAssertNil(list.draggingEntry)
        XCTAssertNil(list.insertionIndex)
        XCTAssertNil(list.placeholderFrame)
        XCTAssertNil(list.window)
    }

    func testNativeDestinationAcceptsBothTheLastAndFirstInsertionPositions() throws {
        let defaults = try defaults()
        let settings = StatusMenuSettings(defaults: defaults)
        let list = makeList(settings: settings)
        let pasteboard = pasteboard(for: .captureRegion)
        defer { pasteboard.releaseGlobally() }

        list.beginReordering(.captureRegion)
        let bottom = DraggingInfo(pasteboard: pasteboard, source: list,
            location: list.convert(CGPoint(x: 80, y: list.bounds.maxY - 1), to: nil))
        XCTAssertEqual(list.draggingEntered(bottom), .move)
        XCTAssertEqual(list.insertionIndex, 12)
        XCTAssertGreaterThan(try XCTUnwrap(list.placeholderFrame).minY, list.rowViews[.quit]!.frame.minY)
        XCTAssertEqual(settings.order, StatusMenuEntry.allCases)
        XCTAssertTrue(list.prepareForDragOperation(bottom))
        XCTAssertTrue(list.performDragOperation(bottom))
        list.endReordering()

        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects([StatusMenuDrag.pasteboardItem(for: .quit)]))
        list.beginReordering(.quit)
        let top = DraggingInfo(pasteboard: pasteboard, source: list,
            location: list.convert(CGPoint(x: 80, y: list.bounds.minY + 1), to: nil))
        XCTAssertEqual(list.draggingEntered(top), .move)
        XCTAssertEqual(list.insertionIndex, 0)
        XCTAssertEqual(try XCTUnwrap(list.placeholderFrame).minY, 6)
        XCTAssertTrue(list.prepareForDragOperation(top))
        XCTAssertTrue(list.performDragOperation(top))
        list.endReordering()

        let expected: [StatusMenuEntry] = [
            .quit, .fixedCapture, .captureDisplay, .pinLatest, .togglePinnedMousePassthrough,
            .toggleRecording, .toggleGIFRecording, .pauseRecording, .shortcutSettings, .toggleShortcuts,
            .clearOperationHistory, .console, .captureRegion,
        ]
        XCTAssertEqual(settings.order, expected)
        XCTAssertEqual(StatusMenuSettings(defaults: defaults).order, expected)
        XCTAssertTrue(settings.isVisible(.quit))
        XCTAssertTrue(settings.isVisible(.console))
    }

    func testNativeDropInEitherHalfOfTheSourcePlaceholderDoesNotReorderOrWritePreferences() throws {
        let defaults = try defaults()
        let settings = StatusMenuSettings(defaults: defaults)
        let list = makeList(settings: settings)
        let pasteboard = pasteboard(for: .pinLatest)
        defer { pasteboard.releaseGlobally() }

        for offset in [1.0, 33.0] {
            list.beginReordering(.pinLatest)
            let placeholder = try XCTUnwrap(list.placeholderFrame)
            let info = DraggingInfo(pasteboard: pasteboard, source: list,
                location: list.convert(CGPoint(x: 80, y: placeholder.minY + offset), to: nil))
            XCTAssertEqual(list.draggingEntered(info), .move)
            XCTAssertEqual(list.insertionIndex, 3)
            XCTAssertTrue(list.prepareForDragOperation(info))
            XCTAssertTrue(list.performDragOperation(info))
            list.endReordering()
        }

        XCTAssertEqual(settings.order, StatusMenuEntry.allCases)
        XCTAssertNil(defaults.object(forKey: "statusMenuOrder"))
    }

    func testLeavingReenteringAndCancellingRestoresRowsWithoutSavingThePreviewOrder() throws {
        let defaults = try defaults()
        let settings = StatusMenuSettings(defaults: defaults)
        let list = makeList(settings: settings)
        let pasteboard = pasteboard(for: .captureRegion)
        defer { pasteboard.releaseGlobally() }
        let originalFrames = list.rowViews.mapValues(\.frame)

        list.beginReordering(.captureRegion)
        let info = DraggingInfo(pasteboard: pasteboard, source: list,
            location: list.convert(CGPoint(x: 80, y: list.bounds.maxY - 1), to: nil))
        XCTAssertEqual(list.draggingEntered(info), .move)
        XCTAssertEqual(list.insertionIndex, 12)
        list.draggingExited(info)
        XCTAssertEqual(settings.order, StatusMenuEntry.allCases)
        XCTAssertNil(defaults.object(forKey: "statusMenuOrder"))

        info.draggingLocation = list.convert(CGPoint(x: 80, y: list.bounds.minY + 1), to: nil)
        XCTAssertEqual(list.draggingEntered(info), .move)
        XCTAssertEqual(list.insertionIndex, 0)
        XCTAssertNotNil(list.placeholderFrame)
        list.endReordering()

        XCTAssertNil(list.draggingEntry)
        XCTAssertNil(list.insertionIndex)
        XCTAssertNil(list.placeholderFrame)
        XCTAssertEqual(list.rowViews.mapValues(\.frame), originalFrames)
        XCTAssertEqual(settings.order, StatusMenuEntry.allCases)
        XCTAssertNil(defaults.object(forKey: "statusMenuOrder"))
    }

    func testNativeDestinationRejectsAnotherSourceInvalidPayloadAndDisallowedOperations() throws {
        let defaults = try defaults()
        let settings = StatusMenuSettings(defaults: defaults)
        let list = makeList(settings: settings)
        let cases: [(String, Any, String, NSPasteboard.PasteboardType, NSDragOperation)] = [
            ("another source", NSObject(), StatusMenuEntry.captureRegion.rawValue, StatusMenuDrag.pasteboardType, .move),
            ("another entry", list, StatusMenuEntry.quit.rawValue, StatusMenuDrag.pasteboardType, .move),
            ("unknown entry", list, "unknown-menu-entry", StatusMenuDrag.pasteboardType, .move),
            ("plain text", list, StatusMenuEntry.captureRegion.rawValue, .string, .move),
            ("copy only", list, StatusMenuEntry.captureRegion.rawValue, StatusMenuDrag.pasteboardType, .copy),
        ]

        for (name, source, rawValue, type, operation) in cases {
            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }
            XCTAssertTrue(pasteboard.setString(rawValue, forType: type))
            list.beginReordering(.captureRegion)
            let info = DraggingInfo(pasteboard: pasteboard, source: source,
                location: list.convert(CGPoint(x: 80, y: list.bounds.maxY - 1), to: nil), operation: operation)
            XCTAssertEqual(list.draggingEntered(info), [], name)
            XCTAssertEqual(list.draggingUpdated(info), [], name)
            XCTAssertFalse(list.prepareForDragOperation(info), name)
            XCTAssertFalse(list.performDragOperation(info), name)
            list.endReordering()
        }

        XCTAssertEqual(settings.order, StatusMenuEntry.allCases)
        XCTAssertNil(defaults.object(forKey: "statusMenuOrder"))
    }

    func testPreviewGroupBoundariesAndPlaceholderSurviveAnOrdinaryContentUpdate() throws {
        let defaults = try defaults()
        let settings = StatusMenuSettings(defaults: defaults)
        let list = makeList(settings: settings)
        let source = try XCTUnwrap(list.rowViews[.captureRegion])
        let pasteboard = pasteboard(for: .captureRegion)
        defer { pasteboard.releaseGlobally() }
        list.beginReordering(.captureRegion)
        let target = list.rowViews[.toggleRecording]!.frame
        let info = DraggingInfo(pasteboard: pasteboard, source: list,
            location: list.convert(CGPoint(x: 80, y: target.maxY - 1), to: nil))

        XCTAssertEqual(list.draggingEntered(info), .move)
        XCTAssertEqual(list.insertionIndex, 5)
        XCTAssertTrue(list.separatorEntries.contains(.captureRegion))
        XCTAssertTrue(list.separatorEntries.contains(.toggleGIFRecording))
        let placeholder = list.placeholderFrame
        list.update(visibleEntries: Set(settings.visibleItems))

        XCTAssertTrue(list.rowViews[.captureRegion] === source)
        XCTAssertEqual(list.draggingEntry, .captureRegion)
        XCTAssertEqual(list.insertionIndex, 5)
        XCTAssertEqual(list.placeholderFrame, placeholder)
        XCTAssertEqual(settings.order, StatusMenuEntry.allCases)
        list.endReordering()
        XCTAssertFalse(list.separatorEntries.contains(.captureRegion))
        XCTAssertFalse(list.separatorEntries.contains(.toggleGIFRecording))
        XCTAssertNil(defaults.object(forKey: "statusMenuOrder"))
    }

    private func makeList(settings: StatusMenuSettings) -> StatusMenuOrderListView {
        _ = NSApplication.shared
        let rows = Dictionary(uniqueKeysWithValues: settings.order.map { entry in
            let content = NSView(frame: CGRect(x: 0, y: 0, width: 400, height: 34))
            return (entry, StatusMenuDragHandleView(rowView: content, entry: entry))
        })
        let list = StatusMenuOrderListView(settings: settings, rows: rows, visibleEntries: Set(settings.visibleItems))
        list.frame = CGRect(x: 40, y: 30, width: 400, height: StatusMenuOrderListView.height(for: settings.order.count))
        list.layoutSubtreeIfNeeded()
        return list
    }

    private func pasteboard(for entry: StatusMenuEntry) -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        XCTAssertTrue(pasteboard.writeObjects([StatusMenuDrag.pasteboardItem(for: entry)]))
        return pasteboard
    }

    private func defaults() throws -> UserDefaults {
        let name = "Clipato.StatusMenuDragTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func mouse(_ type: NSEvent.EventType, at point: CGPoint, in view: NSView) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    @MainActor
    private final class DraggingInfo: NSObject, NSDraggingInfo {
        let draggingPasteboard: NSPasteboard
        let draggingSource: Any?
        let draggingSourceOperationMask: NSDragOperation
        var draggingLocation: NSPoint
        var draggingDestinationWindow: NSWindow? { nil }
        var draggedImageLocation: NSPoint { draggingLocation }
        nonisolated var draggedImage: NSImage? { nil }
        var draggingSequenceNumber: Int { 1 }
        var draggingFormation: NSDraggingFormation = .none
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }

        init(pasteboard: NSPasteboard, source: Any, location: NSPoint, operation: NSDragOperation = .move) {
            draggingPasteboard = pasteboard
            draggingSource = source
            draggingLocation = location
            draggingSourceOperationMask = operation
            super.init()
        }

        func slideDraggedImage(to screenPoint: NSPoint) {
            XCTFail("Reordering must not manipulate the system drag image")
        }

        nonisolated override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? {
            XCTFail("Reordering must not request promised files")
            return nil
        }

        func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?,
            classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
            using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {
            XCTFail("Reordering must not enumerate drag images")
        }

        func resetSpringLoading() {
            XCTFail("Reordering must not request spring loading")
        }
    }
}
