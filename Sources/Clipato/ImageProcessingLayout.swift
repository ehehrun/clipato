import SwiftUI

extension View {
    func processingCard() -> some View {
        background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay { SurfaceBorder(cornerRadius: 12) }
    }

    func processingFooter() -> some View {
        frame(maxWidth: .infinity)
            .padding(.horizontal, 24).padding(.vertical, 14)
            .background(Palette.card)
            .overlay(alignment: .top) { Divider().overlay(Palette.line) }
    }
}

struct ProcessingEmptyState: View {
    let symbol: String
    let title: String
    var detail: String?
    var color: Color = Palette.accent

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .consoleFont(34, weight: .light).foregroundStyle(color)
                .accessibilityHidden(true)
            Text(title).consoleFont(16, weight: .semibold)
            if let detail {
                Text(detail).consoleFont(12).foregroundStyle(Palette.muted)
                    .frame(maxWidth: 460)
            }
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ProcessingInputSummary: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).consoleFont(18).foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).consoleFont(12, weight: .semibold)
                    .lineLimit(1).truncationMode(.middle).help(title)
                Text(detail).consoleFont(11).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
