import SwiftUI

extension View {
    func consoleSegmentedPicker() -> some View {
        modifier(ConsoleSegmentedPicker())
    }
}

private struct ConsoleSegmentedPicker: ViewModifier {
    @Environment(\.consoleFontScale) private var fontScale

    func body(content: Content) -> some View {
        content
            .pickerStyle(.segmented)
            .controlSize(.large)
            .consoleFont(12)
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: 28 * max(1, fontScale))
    }
}
