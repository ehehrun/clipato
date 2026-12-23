import AppKit
import SwiftUI

final class StrokeWidthControl: NSView {
    static let size = CGSize(width: 202, height: 28)
    let slider = NSSlider()
    private let readout = NSTextField(labelWithString: "")
    private let unit: String
    var onChange: ((CGFloat) -> Void)?
    var color = NSColor.black {
        didSet { if color != oldValue { needsDisplay = true } }
    }
    var value: CGFloat {
        get { slider.doubleValue }
        set {
            slider.doubleValue = newValue
            updatePreview()
        }
    }

    init(range: ClosedRange<CGFloat>, value: CGFloat, unit: String) {
        self.unit = unit
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        slider.frame = CGRect(x: 29, y: 0, width: 116, height: Self.size.height)
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.numberOfTickMarks = 0
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(widthChanged)
        addSubview(slider)
        readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        readout.alignment = .right
        readout.frame = CGRect(x: 146, y: 6, width: 56, height: 16)
        readout.setAccessibilityElement(false)
        addSubview(readout)
        self.value = value
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }
    override var intrinsicContentSize: NSSize { Self.size }

    @objc private func widthChanged() {
        updatePreview()
        onChange?(value)
    }

    private func updatePreview() {
        readout.stringValue = slider.doubleValue.formatted(.number.precision(.fractionLength(0...1))) + " " + unit
        slider.setAccessibilityValueDescription(readout.stringValue)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let height = 1 + 15 * value / slider.maxValue
        let rect = CGRect(x: 1, y: (bounds.height - height) / 2, width: 21, height: height)
        let stroke = NSBezierPath(roundedRect: rect, xRadius: height / 2, yRadius: height / 2)
        color.setFill()
        stroke.fill()
        NSColor.labelColor.withAlphaComponent(0.22).setStroke()
        stroke.lineWidth = 0.5
        stroke.stroke()
    }
}

struct EditorStrokeWidth: NSViewRepresentable {
    let label: String
    let range: ClosedRange<CGFloat>
    let color: NSColor
    @Binding var value: CGFloat

    func makeNSView(context: Context) -> StrokeWidthControl {
        StrokeWidthControl(range: range, value: value, unit: "px")
    }

    func updateNSView(_ control: StrokeWidthControl, context: Context) {
        control.slider.setAccessibilityLabel(label)
        control.color = color
        if control.value != value { control.value = value }
        control.onChange = { value = $0 }
    }
}
