import AppKit

@MainActor
class ToolbarTooltipsView: NSVisualEffectView {
    private var hoverArea: NSTrackingArea?
    private weak var hoveredControl: NSView?
    private var hoveredText: String?
    private var timer: Timer?
    private var tooltipWindow: NSPanel?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        updateTooltip(at: convert(event.locationInWindow, from: nil))
        super.mouseEntered(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        updateTooltip(at: convert(event.locationInWindow, from: nil))
        super.mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        dismissTooltip()
        super.mouseExited(with: event)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let event = NSApp.currentEvent, event.window === window,
           [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel].contains(event.type) {
            dismissTooltip()
        }
        return super.hitTest(point)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        dismissTooltip()
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidHide() {
        dismissTooltip()
        super.viewDidHide()
    }

    deinit {
        timer?.invalidate()
        if let tooltipWindow {
            Task { @MainActor in
                tooltipWindow.parent?.removeChildWindow(tooltipWindow)
                tooltipWindow.close()
            }
        }
    }

    func dismissTooltip() {
        timer?.invalidate()
        timer = nil
        hideTooltipWindow()
        hoveredControl = nil
        hoveredText = nil
    }

    func tooltip(at point: NSPoint) -> (control: NSView, text: String)? {
        guard bounds.contains(point), !isHiddenOrHasHiddenAncestor else { return nil }
        var view = super.hitTest(convert(point, to: superview))
        while let current = view, current !== self {
            if let text = current.toolTip, !text.isEmpty { return (current, text) }
            view = current.superview
        }
        return nil
    }

    private func updateTooltip(at point: NSPoint) {
        guard let source = tooltip(at: point) else { dismissTooltip(); return }
        guard source.control !== hoveredControl || source.text != hoveredText else { return }
        dismissTooltip()
        hoveredControl = source.control
        hoveredText = source.text
        let timer = Timer(timeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.showTooltip() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func showTooltip() {
        timer = nil
        guard let window, window.isVisible, !isHiddenOrHasHiddenAncestor,
              let control = hoveredControl, control.window === window,
              !control.isHiddenOrHasHiddenAncestor, let text = control.toolTip,
              let screen = window.screen else { dismissTooltip(); return }
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .labelColor
        let textWidth = min(340, screen.visibleFrame.width - 36)
        let measured = label.cell!.cellSize(forBounds: CGRect(x: 0, y: 0, width: textWidth, height: .greatestFiniteMagnitude))
        let size = CGSize(width: min(textWidth, ceil(measured.width)) + 20, height: ceil(measured.height) + 14)
        let anchor = window.convertToScreen(control.convert(control.bounds, to: nil))
        let frame = Self.tooltipFrame(size: size, anchor: anchor, within: screen.visibleFrame)
        let panel = ToolbarTooltipWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        panel.level = .init(rawValue: window.level.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        let content = NSVisualEffectView(frame: CGRect(origin: .zero, size: frame.size))
        content.material = .popover
        content.state = .active
        content.wantsLayer = true
        content.layer!.cornerRadius = 7
        content.layer!.masksToBounds = true
        label.frame = content.bounds.insetBy(dx: 10, dy: 7)
        content.addSubview(label)
        panel.contentView = content
        window.addChildWindow(panel, ordered: .above)
        tooltipWindow = panel
        panel.orderFrontRegardless()
        let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.timer = nil
                self?.hideTooltipWindow()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func hideTooltipWindow() {
        if let tooltipWindow {
            tooltipWindow.parent?.removeChildWindow(tooltipWindow)
            tooltipWindow.close()
        }
        tooltipWindow = nil
    }

    static func tooltipFrame(size: CGSize, anchor: CGRect, within visibleFrame: CGRect) -> CGRect {
        let width = min(size.width, visibleFrame.width)
        let height = min(size.height, visibleFrame.height)
        let x = min(max(anchor.midX - width / 2, visibleFrame.minX), visibleFrame.maxX - width)
        let below = anchor.minY - 7 - height
        let y = below >= visibleFrame.minY ? below : min(anchor.maxY + 7, visibleFrame.maxY - height)
        return CGRect(x: x, y: max(visibleFrame.minY, y), width: width, height: height)
    }
}

// Keep help available to VoiceOver while this toolbar owns its timing and presentation.
class ToolbarHelpButton: NSButton {
    override var toolTip: String? {
        get { accessibilityHelp() }
        set { setAccessibilityHelp(newValue) }
    }
}

private final class ToolbarTooltipWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
