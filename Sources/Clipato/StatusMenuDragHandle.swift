import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum StatusMenuDrag {
    static let type = UTType(exportedAs: "dev.freddon.clipato.status-menu-entry")
    static let pasteboardType = NSPasteboard.PasteboardType(type.identifier)

    static func pasteboardItem(for entry: StatusMenuEntry) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(entry.rawValue, forType: pasteboardType)
        return item
    }

    @MainActor
    static func draggingFrame(for row: NSView, in container: NSView, from origin: CGPoint, to point: CGPoint) -> CGRect {
        let start = container.convert(origin, from: row)
        let current = container.convert(point, from: row)
        return container.convert(row.bounds, from: row)
            .offsetBy(dx: current.x - start.x, dy: current.y - start.y)
    }
}

struct StatusMenuOrderList<Content: View>: NSViewRepresentable {
    let settings: StatusMenuSettings
    let visibleEntries: Set<StatusMenuEntry>
    @ViewBuilder let content: (StatusMenuEntry) -> Content

    func makeNSView(context: Context) -> StatusMenuOrderListView {
        let rows = Dictionary(uniqueKeysWithValues: settings.order.map { entry in
            let row = NSHostingView(rootView: content(entry))
            row.sizingOptions = []
            return (entry, StatusMenuDragHandleView(rowView: row, entry: entry))
        })
        return StatusMenuOrderListView(settings: settings, rows: rows, visibleEntries: visibleEntries)
    }

    func updateNSView(_ view: StatusMenuOrderListView, context: Context) {
        for (entry, row) in view.rowViews {
            (row.rowView as! NSHostingView<Content>).rootView = content(entry)
            row.updateHelp()
        }
        view.update(visibleEntries: visibleEntries)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: StatusMenuOrderListView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: StatusMenuOrderListView.height(for: settings.order.count))
    }
}

final class StatusMenuOrderListView: NSView, NSDraggingSource {
    static let rowHeight: CGFloat = 34
    static let rowSpacing: CGFloat = 4
    static let padding: CGFloat = 6
    let rowViews: [StatusMenuEntry: StatusMenuDragHandleView]
    private let settings: StatusMenuSettings
    private var order: [StatusMenuEntry]
    private var visibleEntries: Set<StatusMenuEntry>
    private(set) var draggingEntry: StatusMenuEntry?
    private(set) var insertionIndex: Int?

    override var isFlipped: Bool { true }

    static func height(for count: Int) -> CGFloat {
        CGFloat(count) * rowHeight + CGFloat(max(0, count - 1)) * rowSpacing + 2 * padding
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.height(for: order.count))
    }

    var placeholderFrame: CGRect? {
        guard let draggingEntry else { return nil }
        return rowViews[draggingEntry]!.frame
    }

    init(settings: StatusMenuSettings, rows: [StatusMenuEntry: StatusMenuDragHandleView], visibleEntries: Set<StatusMenuEntry>) {
        self.settings = settings
        order = settings.order
        rowViews = rows
        self.visibleEntries = visibleEntries
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: Self.height(for: order.count)))
        registerForDraggedTypes([StatusMenuDrag.pasteboardType])
        for row in rows.values {
            row.orderList = self
            addSubview(row)
        }
        setAccessibilityRole(.list)
        setAccessibilityIdentifier("status-menu-order")
        needsLayout = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(visibleEntries: Set<StatusMenuEntry>) {
        if order != settings.order {
            order = settings.order
            endReordering()
        }
        if self.visibleEntries != visibleEntries {
            self.visibleEntries = visibleEntries
            needsDisplay = true
        }
    }

    override func layout() {
        super.layout()
        layoutRows()
    }

    private var previewOrder: [StatusMenuEntry] {
        guard let draggingEntry, let insertionIndex else { return order }
        var preview = order.filter { $0 != draggingEntry }
        preview.insert(draggingEntry, at: insertionIndex)
        return preview
    }

    var separatorEntries: Set<StatusMenuEntry> {
        var entries: Set<StatusMenuEntry> = []
        var previousGroup: Int?
        for entry in previewOrder where visibleEntries.contains(entry) {
            if let previousGroup, previousGroup != entry.group { entries.insert(entry) }
            previousGroup = entry.group
        }
        return entries
    }

    private func layoutRows() {
        for (index, entry) in previewOrder.enumerated() {
            let row = rowViews[entry]!
            row.frame = CGRect(x: Self.padding,
                y: Self.padding + CGFloat(index) * (Self.rowHeight + Self.rowSpacing),
                width: max(0, bounds.width - 2 * Self.padding), height: Self.rowHeight)
            row.isHidden = entry == draggingEntry
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        NSColor.separatorColor.setStroke()
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 8, yRadius: 8)
        border.lineWidth = 0.5
        border.stroke()
        let separators = separatorEntries
        for entry in previewOrder.dropFirst() where separators.contains(entry) && entry != draggingEntry {
            let frame = rowViews[entry]!.frame
            NSColor.separatorColor.setFill()
            CGRect(x: 62, y: frame.minY - Self.rowSpacing / 2, width: max(0, bounds.width - 68), height: 0.5).fill()
        }
        if let frame = placeholderFrame {
            let outline = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
            let color = insertionIndex == nil ? NSColor.secondaryLabelColor : NSColor(Palette.accent)
            color.withAlphaComponent(0.08).setFill()
            outline.fill()
            color.withAlphaComponent(0.8).setStroke()
            outline.setLineDash([4, 3], count: 2, phase: 0)
            outline.lineWidth = 1
            outline.stroke()
        }
    }

    func beginDragging(row: StatusMenuDragHandleView, origin: CGPoint, event: NSEvent) {
        guard let container = window?.contentView else { return }
        row.rowView.layoutSubtreeIfNeeded()
        guard let bitmap = row.rowView.bitmapImageRepForCachingDisplay(in: row.rowView.bounds) else { return }
        row.rowView.cacheDisplay(in: row.rowView.bounds, to: bitmap)
        let frame = StatusMenuDrag.draggingFrame(for: row, in: container, from: origin,
            to: row.convert(event.locationInWindow, from: nil))
        let preview = NSImage(size: frame.size)
        preview.addRepresentation(bitmap)
        let item = NSDraggingItem(pasteboardWriter: StatusMenuDrag.pasteboardItem(for: row.entry))
        item.setDraggingFrame(frame, contents: preview)
        beginReordering(row.entry)
        container.beginDraggingSession(with: [item], event: event, source: self)
    }

    func beginReordering(_ entry: StatusMenuEntry) {
        order = settings.order
        draggingEntry = entry
        insertionIndex = order.firstIndex(of: entry)!
        layoutRows()
    }

    func endReordering() {
        draggingEntry = nil
        insertionIndex = nil
        layoutRows()
    }

    private func accepts(_ sender: NSDraggingInfo) -> Bool {
        guard (sender.draggingSource as? StatusMenuOrderListView) === self, let draggingEntry else { return false }
        return sender.draggingSourceOperationMask.contains(.move)
            && sender.draggingPasteboard.string(forType: StatusMenuDrag.pasteboardType) == draggingEntry.rawValue
    }

    private func updateDrop(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accepts(sender), bounds.contains(convert(sender.draggingLocation, from: nil)) else { return [] }
        if let event = NSApp.currentEvent, event.type == .leftMouseDragged { autoscroll(with: event) }
        let point = convert(sender.draggingLocation, from: nil)
        let remaining = order.filter { $0 != draggingEntry! }
        let target = remaining.firstIndex { point.y < rowViews[$0]!.frame.midY } ?? remaining.count
        if insertionIndex != target {
            insertionIndex = target
            layoutRows()
        }
        return .move
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { updateDrop(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { updateDrop(sender) }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        insertionIndex = nil
        layoutRows()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { updateDrop(sender) == .move }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard updateDrop(sender) == .move, let draggingEntry, let insertionIndex else { return false }
        self.draggingEntry = nil
        self.insertionIndex = nil
        settings.move(draggingEntry, to: insertionIndex)
        order = settings.order
        layoutRows()
        return true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        endReordering()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { endReordering() }
        super.viewWillMove(toWindow: newWindow)
    }
}

final class StatusMenuDragHandleView: NSView {
    let rowView: NSView
    let entry: StatusMenuEntry
    weak var orderList: StatusMenuOrderListView?
    private var origin: CGPoint?

    private var handleFrame: CGRect { CGRect(x: bounds.minX, y: bounds.midY - 15, width: 26, height: 30) }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(rowView: NSView, entry: StatusMenuEntry) {
        self.rowView = rowView
        self.entry = entry
        super.init(frame: rowView.frame)
        rowView.frame = bounds
        rowView.autoresizingMask = [.width, .height]
        addSubview(rowView)
        updateHelp()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func updateHelp() {
        setAccessibilityLabel(L("拖动调整菜单顺序") + " · " + entry.title)
        setAccessibilityIdentifier("status-menu-drag-" + entry.id)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard !isHidden, bounds.contains(local) else { return nil }
        if handleFrame.contains(local) { return self }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        origin = nil
        let point = convert(event.locationInWindow, from: nil)
        guard handleFrame.contains(point) else {
            super.mouseDown(with: event)
            return
        }
        origin = point
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - origin.x, point.y - origin.y) >= 4 else { return }
        self.origin = nil
        orderList!.beginDragging(row: self, origin: origin, event: event)
    }

    override func mouseUp(with event: NSEvent) { origin = nil }
}
