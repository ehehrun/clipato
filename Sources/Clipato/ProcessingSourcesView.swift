import SwiftUI
import UniformTypeIdentifiers

struct ProcessingSourcesView: View {
    @ObservedObject var model: AppModel
    let capability: ImageProcessingCapability
    @State private var targeted = false
    @State private var preparing = false
    @State private var preview: CGImage?
    @State private var previewError: String?
    private var hasFolder: Bool { model.processingInputs.contains(where: \.hasDirectoryPath) }

    private var dropTitle: String {
        switch capability {
        case .gifCompression: L("拖入一个 GIF 或视频")
        case .tool(.grid): L("拖入一张图片")
        default: L("拖入图片或文件夹")
        }
    }

    private var detail: String {
        switch capability {
        case .scan(.duplicates): L("只比较文件内容完全相同的图片，不会导入保管箱。")
        case .rename: L("将直接重命名外部原文件，不会导入保管箱。")
        case .gifCompression: L("选择 GIF、MOV 或 MP4，设置尺寸、画质与目标体积。")
        default: capability.detail
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        addButtons.fixedSize()
                        Spacer(minLength: 10)
                        vaultButton.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 10) { addButtons; vaultButton }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                dropArea
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            .disabled(preparing)
            footer.processingFooter()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            !preparing && model.addProcessingSources(urls)
        } isTargeted: { targeted = $0 }
        .disabled(model.imageProcessingNavigationBlocked)
        .accessibilityIdentifier("image-processing-source-selection")
        .task(id: preparing) {
            guard preparing else { return }
            defer { if !Task.isCancelled { preparing = false } }
            do { try await model.startProcessingInputs() }
            catch is CancellationError { return }
            catch { if !Task.isCancelled { model.errorMessage = error.localizedDescription } }
        }
    }

    private var addButtons: some View {
        HStack(spacing: 8) {
            Button { model.chooseExternalImageProcessing(capability) } label: {
                if capability == .gifCompression {
                    Label(L("选择 GIF 或视频"), systemImage: "film")
                } else {
                    Label(capability.allowsMultipleInputs ? L("添加图片") : L("选择图片"), systemImage: "photo.badge.plus")
                }
            }.accessibilityIdentifier("processing-source-files")
            if capability.allowsMultipleInputs {
                Button { model.chooseExternalImageProcessing(capability, folders: true) } label: {
                    Label(L("添加文件夹"), systemImage: "folder.badge.plus")
                }.accessibilityIdentifier("processing-source-folders")
            }
        }.buttonStyle(QuietButtonStyle())
    }

    private var vaultButton: some View {
        Button { model.chooseVaultImageProcessing(capability) } label: {
            Label(L("从保管箱选择"), systemImage: "square.stack.3d.up")
        }
        .buttonStyle(.borderless).consoleFont(12)
        .accessibilityIdentifier("processing-source-vault")
    }

    private var dropArea: some View {
        let empty = model.processingInputs.isEmpty
        return VStack(spacing: 0) {
            if empty {
                Button { model.chooseExternalImageProcessing(capability) } label: {
                    ProcessingEmptyState(symbol: capability.symbol, title: dropTitle, detail: detail)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if capability == .scan(.duplicates) {
                    Text("JPEG  ·  PNG  ·  HEIC  ·  WebP  ·  GIF  ·  TIFF  ·  AVIF  ·  RAW  ·  …")
                        .consoleFont(11).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                        .padding([.horizontal, .bottom], 14)
                }
            } else {
                if capability.allowsMultipleInputs {
                    sourceList
                } else if let url = model.processingInputs.first {
                    sourceRow(url)
                    Divider()
                    singlePreview(url)
                }
                Divider()
                Label(dropTitle, systemImage: capability.allowsMultipleInputs ? "plus" : "arrow.triangle.2.circlepath")
                    .consoleFont(11).foregroundStyle(Palette.muted).padding(.vertical, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if targeted || empty {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Palette.accent.opacity(targeted ? 0.07 : 0))
                    .strokeBorder(targeted ? Palette.accent : Palette.muted.opacity(0.4),
                                  style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: [5, 4]))
                    .allowsHitTesting(false)
            } else { SurfaceBorder(cornerRadius: 12) }
        }
    }

    private var sourceList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(L("已选 \(model.processingInputs.count) 项")).consoleFont(12, weight: .semibold).monospacedDigit()
                Spacer()
                Button(L("清空列表")) { model.removeProcessingSources(Set(model.processingInputs)) }
                    .buttonStyle(.borderless).consoleFont(12)
            }.padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.processingInputs, id: \.self) { url in
                        sourceRow(url)
                        if url != model.processingInputs.last { Divider().padding(.leading, 50) }
                    }
                }
            }
        }
    }

    private func sourceRow(_ url: URL) -> some View {
        HStack(spacing: 12) {
            Image(systemName: url.hasDirectoryPath ? "folder.fill" : capability == .gifCompression ? "film" : "photo")
                .consoleFont(18).foregroundStyle(Palette.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(url.lastPathComponent).consoleFont(12, weight: .medium)
                Text(url.deletingLastPathComponent().path).consoleFont(11).foregroundStyle(Palette.muted)
            }
            .lineLimit(1).truncationMode(.middle).help(url.path)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.removeProcessingSources([url]) } label: {
                Image(systemName: "xmark.circle.fill").frame(width: 26, height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Palette.muted)
                .help(L("从列表移除")).accessibilityLabel(L("从列表移除"))
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    private func singlePreview(_ url: URL) -> some View {
        Group {
            if let preview {
                Image(decorative: preview, scale: 1).resizable().scaledToFit()
            } else if let previewError {
                Label(previewError, systemImage: "exclamationmark.triangle.fill")
                    .consoleFont(12).foregroundStyle(Palette.warning)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            preview = nil
            previewError = nil
            do {
                let movie = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
                let loader = ThumbnailLoader()
                let image = movie ? try await loader.video(at: url) : try await loader.image(at: url)
                try Task.checkCancellation()
                preview = image
            } catch is CancellationError { return }
            catch { if !Task.isCancelled { previewError = error.localizedDescription } }
        }
    }

    private var footer: some View {
        let insufficient = !hasFolder && model.processingInputs.count < capability.minimumInputCount
        return HStack(spacing: 12) {
            if preparing {
                ProgressView().controlSize(.small)
                Text(hasFolder ? L("正在读取文件夹…") : L("正在读取图片…")).foregroundStyle(Palette.muted)
                Spacer()
                Button(L("取消")) { preparing = false }.buttonStyle(QuietButtonStyle())
            } else {
                Button(L("返回图像处理")) { model.dismissImageProcessing() }.buttonStyle(QuietButtonStyle())
                Spacer(minLength: 8)
                if hasFolder {
                    Toggle(L("包含子文件夹"), isOn: $model.includeDuplicateSubfolders)
                        .toggleStyle(.checkbox)
                } else if insufficient && !model.processingInputs.isEmpty {
                    Label(L("请至少选择 2 张图片。"), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Palette.warning)
                }
                Button { preparing = true } label: {
                    switch capability {
                    case .scan: Label(L("开始检测"), systemImage: "magnifyingglass")
                    case .rename: Label(L("命名预览"), systemImage: "textformat.123")
                    case .tool, .gifCompression: Label(L("参数设置"), systemImage: "slider.horizontal.3")
                    }
                }.buttonStyle(AccentButtonStyle()).disabled(insufficient)
                    .accessibilityIdentifier("processing-source-continue")
            }
        }
        .consoleFont(12)
    }
}
