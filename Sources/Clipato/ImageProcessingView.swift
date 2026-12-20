import SwiftUI

struct ImageProcessingView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryStore
    @Environment(\.consoleFontScale) private var fontScale

    private var presentingOperation: Bool {
        model.isExporting || model.batchExportMode != nil || model.scanDeletionInProgress
    }

    var body: some View {
        Group {
            switch model.imageProcessingRoute {
            case .sourceSelection(let capability):
                ProcessingSourcesView(model: model, capability: capability)
                    .id(capability)
            case .toolSelection(let tool):
                VaultImagePickerView(library: library, selected: $model.selected,
                                     allowsMultipleSelection: tool != .grid,
                                     onCancel: model.returnToImageProcessingInput) { images in
                    model.prepareImageExport(images, mode: .files, tool: tool)
                }.id(tool)
            case .processing(let tool):
                BatchExportView(model: model, mode: .files, embedded: true).id(tool)
            case .gifSelection:
                VaultImagePickerView(library: library, selected: $model.selected,
                                     allowsMultipleSelection: false, gifOnly: true,
                                     onCancel: model.returnToImageProcessingInput) { images in
                    model.prepareGIFCompression(images[0])
                }
            case .gifCompression:
                if let compression = model.gifCompression {
                    GIFCompressionView(compression: compression, isActive: model.section == .imageProcessing,
                                       onSave: { model.saveCompressedGIF(at: $0, sourceURL: compression.sourceURL) },
                                       onClose: model.returnToImageProcessingInput)
                        .id(ObjectIdentifier(compression))
                        .disabled(model.isExporting)
                }
            case .renameSelection:
                VaultImagePickerView(library: library, selected: $model.selected,
                                     allowsMultipleSelection: true, minimumSelectionCount: 2,
                                     onCancel: model.returnToImageProcessingInput) { images in
                    model.prepareBatchRename(images.map { .image($0.id) })
                }
            case .renamePreview:
                BatchRenameView(model: model, library: library)
                    .id(model.batchRenameAssets).id(model.externalRenameURLs)
            case .scanSelection:
                VaultImagePickerView(library: library, selected: $model.selected,
                                     allowsMultipleSelection: true, minimumSelectionCount: model.scanMode.minimumSelectionCount,
                                     onCancel: model.returnToImageProcessingInput) { images in
                    model.prepareAssetScan(images.map { .image($0.id) }, mode: model.scanMode)
                }
            case .scanResults:
                if model.scanMode == .barcodes {
                    BarcodeFilterView(model: model, library: library,
                                      assets: model.scanAssets, externalURLs: model.externalScanURLs)
                        .id(model.scanAssets).id(model.externalScanURLs)
                } else {
                    AssetScanView(model: model, library: library, mode: model.scanMode,
                                  assets: model.scanAssets, externalURLs: model.externalScanURLs)
                        .id(model.scanMode).id(model.scanAssets)
                }
            case nil:
                overview
            }
        }
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 286 * max(1, fontScale)), spacing: 14)]
    }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(ImageProcessingCapability.editingTools, id: \.self) { toolCard($0) }
                }
                organization
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("image-processing-overview")
    }

    private var organization: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("图片检测与识别")).consoleFont(14, weight: .semibold)
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(ImageProcessingCapability.scanTools, id: \.self) { toolCard($0) }
            }
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                Text(L("重复与相似检测不会自动删除图片。"))
            }
            .consoleFont(11).foregroundStyle(Palette.muted).padding(.horizontal, 2)
        }
    }

    private func toolCard(_ capability: ImageProcessingCapability) -> some View {
        Button { model.selectImageProcessingSource(capability) } label: {
            HStack(spacing: 12) {
                Image(systemName: capability.symbol).consoleFont(18, weight: .medium).foregroundStyle(Palette.accent)
                    .frame(width: 40 * max(1, fontScale), height: 40 * max(1, fontScale))
                    .background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 5) {
                    Text(capability.title).consoleFont(13, weight: .semibold)
                    Text(capability.detail).consoleFont(11).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").consoleFont(10, weight: .semibold)
                    .foregroundStyle(Palette.muted)
            }
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .buttonStyle(ProcessingCardStyle())
        .disabled(presentingOperation || (capability == .rename && model.recordingBusy))
        .accessibilityIdentifier(capability.entryIdentifier)
    }
}

extension ImageProcessingCapability {
    static let editingTools: [Self] = [
        .tool(.compress), .gifCompression, .tool(.resize), .tool(.convert), .tool(.grid), .rename
    ]
    static let scanTools: [Self] = [.scan(.duplicates), .scan(.similarImages), .scan(.barcodes)]

    fileprivate var entryIdentifier: String {
        switch self {
        case .tool(let tool): "processing-\(tool.id)-entry"
        case .gifCompression: "processing-gif-compression-entry"
        case .rename: "processing-rename-entry"
        case .scan(.duplicates): "scan-duplicates-entry"
        case .scan(.similarImages): "scan-similar-entry"
        case .scan(.barcodes): "processing-barcode-filter-entry"
        }
    }

    var symbol: String {
        switch self {
        case .tool(.compress): "arrow.down.right.and.arrow.up.left"
        case .tool(.resize): "arrow.up.left.and.arrow.down.right"
        case .tool(.convert): "arrow.triangle.2.circlepath"
        case .tool(.grid): "square.grid.3x3"
        case .gifCompression: "livephoto"
        case .rename: "textformat.123"
        case .scan(.barcodes): "barcode.viewfinder"
        case .scan(.duplicates): "square.on.square"
        case .scan(.similarImages): "photo.on.rectangle.angled"
        }
    }

    var detail: String {
        switch self {
        case .tool(.compress): L("压缩到目标体积，尽量保留画质。")
        case .tool(.resize): L("批量输出指定尺寸，支持裁剪和补白。")
        case .tool(.convert): L("转换 JPEG、PNG 和 WebP 格式。")
        case .tool(.grid): L("先裁切正方形，再切为 4 或 9 宫格。")
        case .gifCompression: L("设置尺寸、色数与目标体积，支持截取视频片段并预览实际结果。")
        case .rename: L("按顺序添加前缀和递增编号。")
        case .scan(.barcodes): L("找出含有二维码或条形码的图片。")
        case .scan(.duplicates): L("比较文件内容，找出完全相同的图片。")
        case .scan(.similarImages): L("识别画质差异、局部包含等相似内容。")
        }
    }
}

private struct ProcessingCardStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Palette.card)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Palette.accent.opacity(isHovered && isEnabled ? 0.05 : 0))
                    }
            }
            .overlay {
                SurfaceBorder(color: isHovered && isEnabled ? Palette.accent.opacity(0.4) : Palette.line,
                              cornerRadius: 12, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .opacity(isEnabled ? configuration.isPressed ? 0.75 : 1 : 0.45)
            .onHover { isHovered = $0 }
    }
}
