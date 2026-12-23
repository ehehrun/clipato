import AppKit

final class AnnotationTextEditor: NSTextView, NSTextViewDelegate {
    private(set) var annotation: ImageAnnotation
    var onFinish: ((ImageAnnotation?) -> Void)?
    private let storage: NSTextStorage
    private let textUndoManager = UndoManager()
    private let maximumWidth: CGFloat
    private let maximumHeight: CGFloat
    private var displayScale: CGFloat = 1
    private var displayOrigin = CGPoint.zero
    private lazy var widthHandle = WidthHandle(editor: self)
    var isResizingText: Bool { widthHandle.isDragging }

    init(annotation: ImageAnnotation, maximumWidth: CGFloat, maximumHeight: CGFloat) {
        self.annotation = annotation
        self.maximumWidth = maximumWidth
        self.maximumHeight = maximumHeight
        let storage = NSTextStorage()
        self.storage = storage
        let layout = NSLayoutManager()
        let container = NSTextContainer(containerSize: CGSize(width: annotation.textWidth, height: .greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        identifier = NSUserInterfaceItemIdentifier("annotation-text-input")
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = true
        backgroundColor = .black.withAlphaComponent(0.06)
        textContainerInset = .zero
        textContainer!.lineFragmentPadding = 0
        textContainer!.widthTracksTextView = false
        textContainer!.heightTracksTextView = false
        textContainer!.containerSize = CGSize(width: annotation.textWidth, height: .greatestFiniteMagnitude)
        isHorizontallyResizable = false
        isVerticallyResizable = false
        string = annotation.text
        delegate = self
        wantsLayer = true
        layer!.borderWidth = 1
        layer!.borderColor = NSColor.systemBlue.cgColor
        addSubview(widthHandle)
        applyStyle()
        updateLanguage()
        NotificationCenter.default.addObserver(self, selector: #selector(updateLanguage), name: .clipatoLanguageDidChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }

    // A window can outlive several temporary text editors; their undo targets cannot.
    override var undoManager: UndoManager? { textUndoManager }

    deinit { textUndoManager.removeAllActions() }

    override func viewWillMove(toSuperview newSuperview: NSView?) {
        if newSuperview == nil, superview != nil { endTextUndo() }
        super.viewWillMove(toSuperview: newSuperview)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, window != nil { endTextUndo() }
        super.viewWillMove(toWindow: newWindow)
    }

    private func endTextUndo() {
        widthHandle.cancelDrag()
        guard allowsUndo else { return }
        breakUndoCoalescing()
        allowsUndo = false
        textUndoManager.removeAllActions()
    }

    @objc private func updateLanguage() {
        setAccessibilityLabel(L("标注文字，回车换行，Command 回车完成，Esc 取消"))
        widthHandle.setAccessibilityLabel(L("拖拽调整文字宽度"))
        widthHandle.toolTip = L("拖拽调整文字宽度")
    }

    func place(at origin: CGPoint, scale: CGFloat) {
        displayOrigin = origin
        displayScale = scale
        updateSize()
    }

    func placeCaret(atWindowPoint point: CGPoint) {
        let index = characterIndexForInsertion(at: convert(point, from: nil))
        setSelectedRange(NSRange(location: index, length: 0))
    }

    func updateStyle(color: NSColor, fontSize: CGFloat) {
        annotation = ImageAnnotation(tool: .text, points: annotation.points, color: color, width: annotation.width,
                                     text: string, fontSize: fontSize, textWidth: annotation.textWidth)
        applyStyle()
        updateSize()
    }

    private func applyStyle() {
        font = NSFont.systemFont(ofSize: annotation.fontSize)
        textColor = annotation.color
        insertionPointColor = annotation.color
        typingAttributes = annotation.textAttributes
        textStorage!.addAttributes(annotation.textAttributes, range: NSRange(location: 0, length: textStorage!.length))
    }

    func textDidChange(_ notification: Notification) {
        annotation.text = string
        updateSize()
    }

    func resizeText(to width: CGFloat) {
        let minimumWidth = min(maximumWidth, max(annotation.fontSize * 2, 44 / displayScale))
        let width = min(maximumWidth, max(minimumWidth, width))
        guard width != annotation.textWidth else { return }
        annotation.textWidth = width
        textContainer!.containerSize = CGSize(width: width, height: .greatestFiniteMagnitude)
        updateSize()
    }

    func editingCursor(at point: CGPoint) -> NSCursor {
        isResizingText || widthHandle.frame.contains(point) ? .resizeLeftRight : .iBeam
    }

    private func updateSize() {
        let container = textContainer!
        layoutManager!.ensureLayout(for: container)
        let height = min(maximumHeight, max(annotation.fontSize * 1.5, ceil(layoutManager!.usedRect(for: container).maxY)))
        let size = CGSize(width: annotation.textWidth, height: height)
        frame = CGRect(origin: displayOrigin, size: CGSize(width: size.width * displayScale, height: size.height * displayScale))
        bounds = CGRect(origin: .zero, size: size)
        // Moved short text can retain a wider container; keep its handle inside the capture area.
        let rightEdge = min(annotation.textWidth, maximumWidth)
        let handleSize = CGSize(width: min(rightEdge, 12 / displayScale), height: min(height, 28 / displayScale))
        widthHandle.frame = CGRect(x: rightEdge - handleSize.width, y: (height - handleSize.height) / 2,
                                   width: handleSize.width, height: handleSize.height)
        widthHandle.updateGrip(scale: displayScale)
    }

    func finish(commit: Bool) {
        // Complete the current IME composition before reading the final plain text.
        if commit { unmarkText() }
        annotation.text = string
        let result = commit && !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? annotation : nil
        endTextUndo()
        let callback = onFinish
        onFinish = nil
        callback?(result)
    }

    override func cancelOperation(_ sender: Any?) {
        if hasMarkedText() {
            let range = markedRange()
            inputContext?.discardMarkedText()
            insertText("", replacementRange: range)
        } else {
            finish(commit: false)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cancelOperation(nil) }
        else if (event.keyCode == 36 || event.keyCode == 76), event.modifierFlags.contains(.command), !hasMarkedText() {
            finish(commit: true)
        } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        if event.keyCode == 53 {
            cancelOperation(nil)
            return true
        }
        if event.keyCode == 36 || event.keyCode == 76 {
            // An IME owns Return while composing; leave that event on its normal input path.
            guard !hasMarkedText() else { return false }
            if event.modifierFlags.contains(.command) { finish(commit: true) }
            else { insertNewline(nil) }
            return true
        }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if (modifiers == .command || modifiers == [.command, .shift]), event.charactersIgnoringModifiers?.lowercased() == "z" {
            if modifiers.contains(.shift) { undoManager?.redo() } else { undoManager?.undo() }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private final class WidthHandle: NSView {
        private weak var editor: AnnotationTextEditor?
        private let grip = CALayer()
        private var drag: (x: CGFloat, width: CGFloat, scale: CGFloat)?
        var isDragging: Bool { drag != nil }

        init(editor: AnnotationTextEditor) {
            self.editor = editor
            super.init(frame: .zero)
            identifier = NSUserInterfaceItemIdentifier("annotation-text-width-handle")
            setAccessibilityRole(.splitter)
            wantsLayer = true
            grip.backgroundColor = NSColor.white.cgColor
            grip.borderColor = NSColor.systemBlue.cgColor
            layer!.addSublayer(grip)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        func updateGrip(scale: CGFloat) {
            let width = min(bounds.width, 5 / scale)
            let height = min(bounds.height, 16 / scale)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            grip.frame = CGRect(x: bounds.maxX - width, y: bounds.midY - height / 2, width: width, height: height)
            grip.cornerRadius = 2 / scale
            grip.borderWidth = 1 / scale
            CATransaction.commit()
        }

        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

        func cancelDrag() { drag = nil }

        override func mouseDown(with event: NSEvent) {
            guard let editor, editor.allowsUndo else { return }
            drag = (event.locationInWindow.x, min(editor.annotation.textWidth, editor.maximumWidth), editor.displayScale)
            if window?.isVisible == true { NSCursor.resizeLeftRight.set() }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let drag, let editor else { return }
            editor.resizeText(to: drag.width + (event.locationInWindow.x - drag.x) / drag.scale)
            if window?.isVisible == true { NSCursor.resizeLeftRight.set() }
        }

        override func mouseUp(with event: NSEvent) {
            cancelDrag()
            window?.invalidateCursorRects(for: self)
        }
    }
}
