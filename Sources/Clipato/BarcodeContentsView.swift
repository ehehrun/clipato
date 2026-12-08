import AppKit
import SwiftUI
import Vision

struct BarcodeContentsView: View {
    let url: URL
    let onClose: () -> Void
    @Environment(\.consoleFontScale) private var fontScale
    @State private var observations: [VNBarcodeObservation] = []
    @State private var running = true
    @State private var error: String?
    @State private var copyError: String?
    @State private var copiedID: UUID?
    @State private var generation = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("查看二维码/条形码内容")).consoleFont(16, weight: .semibold)
                    Text(url.lastPathComponent).consoleFont(11).foregroundStyle(Palette.muted)
                        .lineLimit(1).truncationMode(.middle).help(url.path)
                }
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark").consoleFont(11, weight: .semibold)
                        .frame(width: 28 * max(1, fontScale), height: 28 * max(1, fontScale))
                        .background(Palette.foreground.opacity(0.06), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain).foregroundStyle(Palette.muted)
                .help(L("关闭")).accessibilityLabel(L("关闭"))
                .keyboardShortcut(.cancelAction)
            }
            Divider().overlay(Palette.line)
            Group {
                if running {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.small)
                        Text(L("正在识别二维码/条形码…")).consoleFont(12).foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(L("检测未完成"), systemImage: "exclamationmark.triangle.fill")
                            .consoleFont(13, weight: .medium).foregroundStyle(Palette.warning)
                        Text(verbatim: error).consoleFont(12).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if observations.isEmpty {
                    ContentUnavailableView(L("未发现二维码或条形码"), systemImage: "barcode.viewfinder")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            codes(observations.filter { $0.symbology == .qr || $0.symbology == .microQR },
                                  title: L("二维码"), symbol: "qrcode")
                            codes(observations.filter { $0.symbology != .qr && $0.symbology != .microQR },
                                  title: L("条形码"), symbol: "barcode")
                        }
                        .padding(.trailing, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 12) {
                if let copyError {
                    Label(copyError, systemImage: "exclamationmark.triangle.fill")
                        .consoleFont(11).foregroundStyle(Palette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button(L("重新检测")) { generation += 1 }
                    .buttonStyle(QuietButtonStyle()).disabled(running)
            }
        }
        .padding(20)
        .frame(width: 580 * max(1, fontScale), height: 460 * max(1, fontScale))
        .foregroundStyle(Palette.foreground).background(Palette.background).tint(Palette.accent)
        .consoleTypography()
        .accessibilityIdentifier("barcode-contents")
        .task(id: generation) { await recognize() }
    }

    @ViewBuilder private func codes(_ values: [VNBarcodeObservation], title: String, symbol: String) -> some View {
        if !values.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Label(title, systemImage: symbol).consoleFont(13, weight: .semibold)
                    Text(String(values.count)).consoleFont(11).foregroundStyle(Palette.muted)
                }
                ForEach(Array(values.enumerated()), id: \.element.uuid) { index, observation in
                    HStack(alignment: .top, spacing: 12) {
                        Text(String(index + 1)).consoleFont(11, weight: .medium)
                            .foregroundStyle(Palette.muted).frame(minWidth: 16, alignment: .leading)
                        if let text = observation.payloadStringValue, !text.isEmpty {
                            Text(verbatim: text).consoleFont(12).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button(copiedID == observation.uuid ? L("已复制") : L("复制")) {
                                let pasteboard = NSPasteboard.general
                                pasteboard.clearContents()
                                if pasteboard.setString(text, forType: .string) {
                                    copiedID = observation.uuid
                                    copyError = nil
                                } else {
                                    copiedID = nil
                                    copyError = L("无法复制内容到剪贴板。")
                                }
                            }
                            .buttonStyle(QuietButtonStyle()).consoleFont(11)
                            .accessibilityIdentifier("copy-barcode-content")
                        } else {
                            Text(L("没有可复制的文本内容。")).consoleFont(12).foregroundStyle(Palette.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { SurfaceBorder(cornerRadius: 8) }
                }
            }
        }
    }

    private func recognize() async {
        running = true
        error = nil
        copyError = nil
        copiedID = nil
        observations = []
        let source = url
        let worker = Task.detached(priority: .utility) {
            try await BarcodeRecognition.observations(in: source)
        }
        do {
            let result = try await withTaskCancellationHandler(operation: {
                try await worker.value
            }, onCancel: { worker.cancel() })
            try Task.checkCancellation()
            observations = result
            running = false
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
            running = false
        }
    }
}
