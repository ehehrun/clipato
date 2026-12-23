import AppKit
import ClipatoCore
import SwiftUI

struct GIFCompressionView: View {
    @ObservedObject var compression: GIFCompressionModel
    let isActive: Bool
    let onSave: (URL) -> Void
    let onClose: () -> Void
    @State private var showingOriginal = false
    @State private var closing = false
    @State private var showingAdvanced = false
    @Environment(\.consoleFontScale) private var fontScale

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let layout = geometry.size.width >= 900 * max(1, fontScale)
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        header
                        layout {
                            controls
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                                .padding(14).processingCard()
                            results
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                                .padding(14).processingCard()
                        }
                    }
                    .padding(.horizontal, 24).padding(.vertical, 16)
                }
            }
            footer.processingFooter()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background)
        .foregroundStyle(Palette.foreground)
        .tint(Palette.accent)
        .environment(\.locale, LanguageSettings.shared.locale)
        .focusEffectDisabled()
        .accessibilityIdentifier("gif-compression-page")
        .onChange(of: isActive, initial: true) { _, active in compression.setActive(active) }
        .onChange(of: compression.outputURL, initial: true) { _, output in
            if compression.isMovie { showingOriginal = output == nil }
        }
        .onDisappear { compression.setActive(false) }
    }

    private var header: some View {
        ProcessingInputSummary(
            symbol: compression.isMovie ? "film" : "livephoto",
            title: compression.sourceURL.lastPathComponent,
            detail: compression.isMovie ? L("将视频或所选片段转为 GIF；另存副本，原视频不变。")
                : L("保留动画时长、循环和透明度；另存副本，原文件不变。")
        )
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = compression.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .consoleFont(11).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            preview
            metrics
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 9) {
                Toggle(L("指定宽高"), isOn: Binding(get: { compression.options.width != nil }, set: { enabled in
                    var options = compression.options
                    options.width = enabled ? 320 : nil
                    options.height = enabled ? 240 : nil
                    compression.options = options
                }))
                .accessibilityIdentifier("gif-compression-custom-dimensions")
                if compression.options.width != nil {
                    HStack(spacing: 8) {
                        Text(L("宽"))
                        TextField(L("宽"), value: Binding(get: { compression.options.width ?? 320 },
                                                          set: { compression.options.width = $0 }), format: .number.grouping(.never))
                            .frame(width: 76 * max(1, fontScale))
                            .accessibilityIdentifier("gif-compression-width")
                        Text(verbatim: "×").foregroundStyle(Palette.muted)
                        Text(L("高"))
                        TextField(L("高"), value: Binding(get: { compression.options.height ?? 240 },
                                                          set: { compression.options.height = $0 }), format: .number.grouping(.never))
                            .frame(width: 76 * max(1, fontScale))
                            .accessibilityIdentifier("gif-compression-height")
                        Text(verbatim: "px").foregroundStyle(Palette.muted)
                    }
                    Text(L("按指定宽高输出画布；画面保持比例，不放大，空余区域透明补边。"))
                        .consoleFont(11).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Picker(L("最长边"), selection: $compression.options.maximumDimension) {
                        ForEach([320, 480, 640, 800, 960, 1280, 1920], id: \.self) { value in
                            Text(verbatim: "\(value) px").tag(value)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityIdentifier("gif-compression-dimension")
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { qualityPicker; frameRatePicker }
                VStack(alignment: .leading, spacing: 9) { qualityPicker; frameRatePicker }
            }
            Text(L("默认 960 px / 15 fps / 256 色。色数越多颜色越细腻，帧率越高运动越流畅。"))
                .consoleFont(11).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text(compression.isMovie
                 ? L("视频参数调整后，点击生成预览；不会自动反复转换整段视频。")
                 : L("调整后自动更新预览；保留时长，仅缩小画面和减少帧数，不放大、不补帧。"))
                .consoleFont(11).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            targetControls
            DisclosureGroup(isExpanded: $showingAdvanced) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(L("颜色抖动"), isOn: $compression.options.dither)
                        .accessibilityIdentifier("gif-compression-dither")
                    Text(L("用细小色点改善渐变，可能增加体积；屏幕文字和图标通常无需开启。"))
                        .consoleFont(11).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if compression.isMovie { movieRangeControls }
                }
                .padding(.top, 8)
            } label: {
                Text(L("高级选项"))
            }
            .disclosureGroupStyle(FullRowDisclosureGroupStyle())
        }
        .toggleStyle(.checkbox)
        .pickerStyle(.menu)
        .controlSize(.large)
        .textFieldStyle(.roundedBorder)
        .consoleFont(12)
        .disabled(closing)
    }

    private var qualityPicker: some View {
        Picker(L("画面质量"), selection: $compression.options.colorCount) {
            Text(L("高画质 · 256 色")).tag(256)
            Text(L("均衡 · 128 色")).tag(128)
            Text(L("较小体积 · 64 色")).tag(64)
            Text(L("最小体积 · 32 色")).tag(32)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityIdentifier("gif-compression-quality")
    }

    private var frameRatePicker: some View {
        Picker(L("目标帧率"), selection: $compression.options.frameRate) {
            ForEach([5, 10, 15, 20, 24, 30], id: \.self) { value in
                Text(verbatim: "\(value) fps").tag(value)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityIdentifier("gif-compression-frame-rate")
    }

    private var targetControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle(L("目标体积"), isOn: Binding(get: { compression.options.targetBytes != nil }, set: { enabled in
                compression.options.targetBytes = enabled ? 10_000_000 : nil
            }))
            .accessibilityIdentifier("gif-compression-target-enabled")
            if compression.options.targetBytes != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { targetPresets; targetField }
                    VStack(alignment: .leading, spacing: 9) { targetPresets; targetField }
                }
                Text(L("1 MB = 1,000,000 字节。保持所设尺寸与时长，自动降低色数或帧率以尝试达到上限；无法达到时会提示失败。"))
                    .consoleFont(11).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var targetPresets: some View {
        HStack(spacing: 6) {
            Button { compression.options.targetBytes = 1_000_000 } label: { Text(verbatim: "1 MB") }
            Button { compression.options.targetBytes = 10_000_000 } label: { Text(verbatim: "10 MB") }
        }
        .buttonStyle(QuietButtonStyle())
        .fixedSize()
    }

    private var targetField: some View {
        HStack(spacing: 6) {
            Text(L("自定义上限"))
            TextField(L("目标体积"), value: Binding(get: {
                Double(compression.options.targetBytes ?? 10_000_000) / 1_000_000
            }, set: { megabytes in
                let bytes = (megabytes * 1_000_000).rounded(.down)
                compression.options.targetBytes = bytes > 0 && bytes < Double(Int.max) ? Int(bytes) : 0
            }), format: .number.grouping(.never).precision(.fractionLength(0...3)))
                .frame(width: 86 * max(1, fontScale))
                .accessibilityIdentifier("gif-compression-target-mb")
            Text(verbatim: "MB").foregroundStyle(Palette.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder private var movieRangeControls: some View {
        Divider()
        Text(L("视频片段")).consoleFont(12, weight: .semibold)
        if let source = compression.sourceInfo {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { movieStartField; movieEndField(duration: source.duration) }
                VStack(alignment: .leading, spacing: 9) { movieStartField; movieEndField(duration: source.duration) }
            }
            Toggle(L("直到片尾"), isOn: Binding(get: { compression.endTime == nil }, set: { untilEnd in
                compression.endTime = untilEnd ? nil : source.duration
            }))
            .accessibilityIdentifier("gif-compression-until-end")
            Text(L("只导出需要的片段，通常比进一步降低画质更能减少体积。"))
                .consoleFont(11).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(L("读取视频信息后可选择开始和结束时间。"))
                .consoleFont(11).foregroundStyle(Palette.muted)
        }
    }

    private var movieStartField: some View {
        HStack(spacing: 6) {
            Text(L("开始时间"))
            TextField(L("开始时间"), value: $compression.startTime,
                      format: .number.grouping(.never).precision(.fractionLength(0...2)))
                .frame(width: 86 * max(1, fontScale))
                .accessibilityIdentifier("gif-compression-start-time")
            Text(L("秒")).foregroundStyle(Palette.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func movieEndField(duration: Double) -> some View {
        HStack(spacing: 6) {
            Text(L("结束时间"))
            TextField(L("结束时间"), value: Binding(get: { compression.endTime ?? duration },
                                                     set: { compression.endTime = $0 }),
                      format: .number.grouping(.never).precision(.fractionLength(0...2)))
                .frame(width: 86 * max(1, fontScale))
                .disabled(compression.endTime == nil)
                .accessibilityIdentifier("gif-compression-end-time")
            Text(L("秒")).foregroundStyle(Palette.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Picker(L("预览"), selection: $showingOriginal) {
                    Text(compression.isMovie ? L("原视频首帧") : L("原图")).tag(true).disabled(compression.sourceImage == nil)
                    Text(L("GIF 结果")).tag(false).disabled(compression.resultImage == nil)
                }
                .consoleSegmentedPicker()
                .labelsHidden()
                .accessibilityIdentifier("gif-compression-preview-mode")
                Spacer(minLength: 8)
                if compression.isProcessing {
                    Text(compression.progress, format: .percent.precision(.fractionLength(0)))
                        .consoleFont(11).monospacedDigit().foregroundStyle(Palette.muted)
                }
            }
            RoundedRectangle(cornerRadius: 7).fill(Palette.canvas)
                .frame(height: 300 * max(1, fontScale))
                .overlay {
                    if let image = showingOriginal ? compression.sourceImage : compression.resultImage {
                        GIFCompressionAnimation(image: image, isActive: isActive && !closing,
                                                animates: !(showingOriginal && compression.isMovie),
                                                accessibilityLabel: showingOriginal && compression.isMovie
                                                    ? L("原视频首帧") : L("GIF 动画预览"))
                            .padding(12)
                    } else if compression.isProcessing {
                        ProgressView(L("正在生成 GIF 预览…")).controlSize(.small).consoleFont(12)
                    } else {
                        ProcessingEmptyState(symbol: "livephoto",
                                             title: compression.isCancelled ? L("压缩已取消") : L("暂无压缩预览"))
                    }
                }
                .overlay { SurfaceBorder(cornerRadius: 7) }
            if compression.isProcessing { ProgressView(value: compression.progress) }
        }
    }

    private var metrics: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let info = compression.sourceInfo, let bytes = compression.sourceBytes {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L("原文件")).foregroundStyle(Palette.muted)
                        Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                            .consoleFont(15, weight: .semibold).monospacedDigit()
                        Text(verbatim: "\(info.width) × \(info.height) px")
                        if !compression.isMovie { Text(L("\(info.frameCount) 帧")) }
                        Text(L("\(info.duration.formatted(.number.precision(.fractionLength(2)))) 秒"))
                    }
                    if let result = compression.resultInfo, let resultBytes = compression.resultBytes {
                        Image(systemName: "arrow.right").foregroundStyle(Palette.muted).padding(.top, 20)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L("GIF 结果")).foregroundStyle(Palette.muted)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(resultBytes), countStyle: .file))
                                .consoleFont(15, weight: .semibold).monospacedDigit()
                            Text(verbatim: "\(result.width) × \(result.height) px")
                            Text(L("\(result.frameCount) 帧"))
                            Text(L("\(result.duration.formatted(.number.precision(.fractionLength(2)))) 秒"))
                            HStack(spacing: 5) {
                                Text(L("平均帧率"))
                                Text(verbatim: "\((Double(result.frameCount) / result.duration).formatted(.number.precision(.fractionLength(1)))) fps")
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .consoleFont(11)
                if let resultBytes = compression.resultBytes {
                    if let target = compression.options.targetBytes {
                        Label(resultBytes <= target ? L("已达到目标体积") : L("结果超过目标体积"),
                              systemImage: resultBytes <= target ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .consoleFont(12, weight: .medium)
                            .foregroundStyle(resultBytes <= target ? Palette.accent : Palette.warning)
                    }
                    if !compression.isMovie, resultBytes < bytes {
                        Text(L("体积减少 \(Int(((1 - Double(resultBytes) / Double(bytes)) * 100).rounded()))%"))
                            .consoleFont(12, weight: .medium).foregroundStyle(Palette.accent)
                    } else if !compression.isMovie {
                        Label(L("当前设置未减小文件，请降低尺寸或帧率。"), systemImage: "exclamationmark.triangle.fill")
                            .consoleFont(11).foregroundStyle(Palette.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                navigation.fixedSize()
                Spacer(minLength: 0)
                saveButton.fixedSize()
            }
            VStack(alignment: .trailing, spacing: 8) {
                navigation.frame(maxWidth: .infinity, alignment: .leading)
                saveButton
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: 12) {
            Button(L("返回上一步")) {
                closing = true
                Task {
                    await compression.cancelAndWait()
                    onClose()
                }
            }
            .buttonStyle(QuietButtonStyle())
            .disabled(closing)
            if compression.isProcessing {
                Button(L("取消压缩"), action: compression.cancel).buttonStyle(QuietButtonStyle())
            } else if compression.isMovie || compression.isCancelled || compression.errorMessage != nil {
                Button(compression.isMovie && compression.outputURL == nil ? L("生成 GIF 预览") : L("重新生成预览"),
                       action: compression.retry).buttonStyle(QuietButtonStyle())
                    .disabled(closing)
            }
        }
    }

    private var saveButton: some View {
        Button(compression.isMovie ? L("另存 GIF…") : L("另存压缩副本…")) {
            if let output = compression.outputURL { onSave(output) }
        }
        .buttonStyle(AccentButtonStyle())
        .disabled(!compression.canSave || closing)
        .accessibilityIdentifier("gif-compression-save")
    }
}

struct GIFCompressionAnimation: NSViewRepresentable {
    let image: NSImage
    let isActive: Bool
    let animates: Bool
    let accessibilityLabel: String

    func makeNSView(context: Context) -> GIFCompressionImageView {
        GIFCompressionImageView(frame: .zero)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: GIFCompressionImageView, context: Context) -> CGSize? {
        // The preview card sets the viewport. NSImageView scales the animation inside it.
        guard let width = proposal.width, let height = proposal.height, width.isFinite, height.isFinite else { return nil }
        return CGSize(width: width, height: height)
    }

    func updateNSView(_ view: GIFCompressionImageView, context: Context) {
        view.isPreviewActive = isActive && animates
        view.setAccessibilityLabel(accessibilityLabel)
        let image = isActive ? image : nil
        if view.image !== image {
            view.animates = false
            view.image = image
        }
        view.updatePlayback()
    }

    static func dismantleNSView(_ view: GIFCompressionImageView, coordinator: ()) {
        view.isPreviewActive = false
        view.animates = false
        view.image = nil
    }
}

final class GIFCompressionImageView: NSImageView {
    var isPreviewActive = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        imageScaling = .scaleProportionallyDown
        imageAlignment = .alignCenter
        clipsToBounds = true
        isEditable = false
        focusRingType = .none
        setAccessibilityLabel(L("GIF 动画预览"))
        NotificationCenter.default.addObserver(self, selector: #selector(updatePlayback),
            name: NSWindow.didChangeOcclusionStateNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updatePlayback()
    }

    @objc func updatePlayback() {
        animates = isPreviewActive && image != nil && window?.isVisible == true
            && window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor
    }
}
