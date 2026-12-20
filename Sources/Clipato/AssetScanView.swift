import AppKit
import Darwin
import ClipatoCore
import QuickLook
import SwiftUI

enum AssetScanMode: Hashable, Sendable {
    case duplicates, similarImages, barcodes

    var title: String {
        switch self {
        case .duplicates: return L("查找重复文件")
        case .similarImages: return L("查找相似图片")
        case .barcodes: return L("二维码 / 条形码筛选")
        }
    }

    var minimumSelectionCount: Int { self == .barcodes ? 1 : 2 }

    func eligibleAssets(in assets: [CollectionAsset]) -> [CollectionAsset] {
        assets.filter {
            switch $0 {
            case .image: return true
            case .video: return self == .duplicates
            case .session: return false
            }
        }
    }
}

struct AssetScanMenu: View {
    @ObservedObject var model: AppModel
    let assets: [CollectionAsset]
    let selected: Set<CollectionAsset>
    @State private var pendingScan: (mode: AssetScanMode, assets: [CollectionAsset])?
    @State private var barcodeImage: VaultImage?

    var body: some View {
        let selection = assets.filter { selected.contains($0) }
        let scope = selection.isEmpty ? assets : selection
        Menu {
            Text(!selection.isEmpty ? L("检测已选 \(scope.count) 项") : L("检测当前列表 \(scope.count) 项"))
            Button(L("查找重复文件")) { requestScan(.duplicates) }
                .disabled(AssetScanMode.duplicates.eligibleAssets(in: scope).count < 2)
            Button(L("查找相似图片")) { requestScan(.similarImages) }
                .disabled(AssetScanMode.similarImages.eligibleAssets(in: scope).count < 2)
            Divider()
            Menu(L("二维码/条形码识别")) {
                Button(L("筛选含码图片")) { requestScan(.barcodes) }
                    .disabled(model.imageProcessingNavigationBlocked || AssetScanMode.barcodes.eligibleAssets(in: scope).isEmpty)
                if selection.count == 1, case .image(let id) = selection[0],
                   let image = model.library?.images.first(where: { $0.id == id }) {
                    Button(L("查看二维码/条形码内容")) { barcodeImage = image }
                }
                if model.section == .images, model.vaultBarcodeFilterIDs != nil {
                    Divider()
                    Button(L("清除筛选"), action: model.clearVaultBarcodeFilter)
                }
            }
        } label: {
            Image(systemName: "square.on.square").consoleFont(12)
                .menuLabel(minimumWidth: 0, padding: 4)
        }
        .menuStyle(.borderlessButton).fixedSize(horizontal: true, vertical: false)
        .help(L("图片检测与识别")).accessibilityLabel(L("图片检测与识别"))
        .sheet(item: $barcodeImage) { image in
            if let library = model.library {
                BarcodeContentsView(url: library.imageURL(image), onClose: { barcodeImage = nil })
            }
        }
        .confirmationDialog(L("确认检测当前列表？"), isPresented: Binding(
            get: { pendingScan != nil }, set: { if !$0 { pendingScan = nil } }),
            titleVisibility: .visible, presenting: pendingScan) { pending in
                Button(L("开始检测")) {
                    model.prepareAssetScan(pending.assets, mode: pending.mode)
                    pendingScan = nil
                }
            } message: { pending in
                Text(L("未选择项目，将检测当前列表中的 \(pending.assets.count) 项。"))
            }
    }

    private func requestScan(_ mode: AssetScanMode) {
        let selection = assets.filter { selected.contains($0) }
        let scope = mode.eligibleAssets(in: selection.isEmpty ? assets : selection)
        if selection.isEmpty { pendingScan = (mode, scope) }
        else { model.prepareAssetScan(scope, mode: mode) }
    }
}

func scannedFileValues(at url: URL) throws -> stat {
    var values = stat()
    guard lstat(url.path, &values) == 0 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }
    guard values.st_mode & S_IFMT == S_IFREG else { throw FileDuplicateError.notRegularFile(url) }
    return values
}

func validateScannedFile(at url: URL, against previous: stat) throws {
    let current = try scannedFileValues(at: url)
    guard current.st_dev == previous.st_dev, current.st_ino == previous.st_ino, current.st_size == previous.st_size,
          current.st_mtimespec.tv_sec == previous.st_mtimespec.tv_sec, current.st_mtimespec.tv_nsec == previous.st_mtimespec.tv_nsec,
          current.st_ctimespec.tv_sec == previous.st_ctimespec.tv_sec, current.st_ctimespec.tv_nsec == previous.st_ctimespec.tv_nsec else {
        throw NSError(domain: "Clipato", code: 1, userInfo: [
            NSLocalizedDescriptionKey: L("检测后文件已发生变化，请重新检测：\(url.lastPathComponent)")
        ])
    }
}

private func assetScanErrorDescription(_ error: Error) -> String {
    if let imageError = error as? ImageSimilarityError {
        switch imageError {
        case .unreadableImage(let url): return L("无法读取图片：\(url.path)")
        case .pixelAllocation: return L("无法分配图片比较所需的内存。")
        }
    }
    guard let duplicateError = error as? FileDuplicateError else { return error.localizedDescription }
    switch duplicateError {
    case .notRegularFile(let url): return L("不是可读取的普通文件：\(url.path)")
    case .fileChanged(let url): return L("检查期间文件已发生变化，请重新检查：\(url.path)")
    case .readAndCloseFailed(let read, let close):
        return L("\(assetScanErrorDescription(read))；关闭文件失败：\(close.localizedDescription)")
    }
}

struct AssetScanView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryStore
    let mode: AssetScanMode
    let assets: [CollectionAsset]
    let externalURLs: [URL]
    @State private var assetsByURL: [URL: CollectionAsset] = [:]
    @State private var fileValues: [URL: stat] = [:]
    @State private var checksums: [URL: String] = [:]
    @State private var duplicateGroups: [DuplicateFileGroup] = []
    @State private var similarMatches: [ImageSimilarityMatch] = []
    @State private var selected: Set<URL> = []
    @State private var removed: Set<URL> = []
    @State private var removedAssets: Set<CollectionAsset> = []
    @State private var running = true
    @State private var discovering = false
    @State private var scannedCount = 0
    @State private var progress = 0.0
    @State private var generation = 0
    @State private var error: String?
    @State private var confirmTrash = false
    @State private var deletionTask: Task<Void, Never>?

    init(model: AppModel, library: LibraryStore, mode: AssetScanMode, assets: [CollectionAsset], externalURLs: [URL] = []) {
        self.model = model
        self.library = library
        self.mode = mode
        self.assets = assets
        self.externalURLs = externalURLs
    }

    private var candidateCount: Int { mode == .duplicates ? duplicateGroups.count : similarMatches.count }
    private var selectedCollectionCount: Int {
        let selectedAssets = Set(selected.compactMap { assetsByURL[$0] })
        return library.collectionMembers.values.filter { !$0.isDisjoint(with: selectedAssets) }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if running {
                    ScanProgressView(progress: discovering ? nil : progress)
                } else if error != nil, candidateCount == 0 {
                    ProcessingEmptyState(symbol: "exclamationmark.triangle", title: L("检测未完成"), color: Palette.warning)
                } else if mode == .duplicates {
                    DuplicateResultsView(library: library, groups: duplicateGroups, assets: assetsByURL,
                                         scannedCount: scannedCount, removedCount: removed.count, selected: $selected)
                        .disabled(model.scanDeletionInProgress)
                } else {
                    similarResults.disabled(model.scanDeletionInProgress)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 24).padding(.vertical, 16)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .consoleFont(12).foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.bottom, 14)
            }
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background).foregroundStyle(Palette.foreground).tint(Palette.accent)
        .environment(\.locale, LanguageSettings.shared.locale).focusEffectDisabled()
        .accessibilityIdentifier("asset-scan-page")
        .task(id: generation) { await scan() }
        .onDisappear { deletionTask?.cancel() }
        .confirmationDialog(L("将选中的 \(selected.count) 项移入系统废纸篓？"), isPresented: $confirmTrash, titleVisibility: .visible) {
            Button(L("移入废纸篓"), role: .destructive) { trashSelection() }
        } message: {
            if selectedCollectionCount > 0 {
                Text(L("所选内容涉及 \(selectedCollectionCount) 个收藏夹，移入废纸篓后将从这些收藏夹中一并移除。"))
            } else { Text(L("原文件将移入系统废纸篓。")) }
        }
    }

    private var footer: some View {
        Group {
            if model.scanDeletionInProgress {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(L("移入废纸篓")).consoleFont(12, weight: .medium)
                    Spacer()
                    Button(L("取消")) { deletionTask?.cancel() }.buttonStyle(QuietButtonStyle())
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        selectionControls.fixedSize()
                        Spacer(minLength: 0)
                        scanControls.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        selectionControls
                        HStack {
                            Spacer(minLength: 0)
                            scanControls
                        }
                    }
                }
            }
        }
        .processingFooter()
    }

    private var selectionControls: some View {
        HStack(spacing: 10) {
            if !selected.isEmpty {
                Button(L("取消选择")) { selected = [] }.buttonStyle(QuietButtonStyle())
                let bytes = selected.reduce(Int64(0)) { $0 + fileValues[$1]!.st_size }
                let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                Text(L("已选 \(selected.count) 项 · \(size)")).consoleFont(12, weight: .medium)
            } else if mode == .duplicates, !duplicateGroups.isEmpty {
                Label(L("每组至少保留一份"), systemImage: "checkmark.shield")
                    .consoleFont(11).foregroundStyle(Palette.muted)
            }
        }
    }

    private var scanControls: some View {
        HStack(spacing: 8) {
            Button(running ? L("取消") : L("返回上一步"), action: model.returnToImageProcessingInput)
                .buttonStyle(QuietButtonStyle())
            if !running {
                Button(L("重新检测")) { generation += 1 }.buttonStyle(QuietButtonStyle())
                Button(role: .destructive) { confirmTrash = true } label: {
                    Label(L("移入废纸篓"), systemImage: "trash")
                }
                .buttonStyle(QuietButtonStyle()).disabled(selected.isEmpty)
            }
        }
    }

    private var similarResults: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScanResultsHeader(summary: L("找到 \(candidateCount) 对候选"),
                              count: removed.isEmpty ? L("已检测 \(scannedCount) 项") : L("已移入废纸篓 \(removed.count) 项"),
                              detail: L("比较图片首帧，识别画质差异和裁剪包含；请查看图片后决定是否移入废纸篓。"))
            if similarMatches.isEmpty {
                ProcessingEmptyState(symbol: "photo.on.rectangle.angled", title: L("未发现相似图片"))
            } else {
                ScanResultList(previewItems: { Self.similarPreviewURLs(in: similarMatches, excluding: removed) }) { previewURL in
                    ForEach(similarMatches.indices, id: \.self) { [similarMatches] index in
                        let match = similarMatches[index]
                        HStack {
                            Text(matchTitle(match)).consoleFont(12, weight: .semibold)
                            Spacer()
                            Text(match.score, format: .percent.precision(.fractionLength(0)))
                                .consoleFont(11).monospacedDigit().foregroundStyle(Palette.accent)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Palette.accent.opacity(0.05))
                        fileRow(match.first, previewURL: previewURL)
                        Divider()
                        fileRow(match.second, previewURL: previewURL)
                    }
                }
            }
        }
        .accessibilityIdentifier("asset-scan-results")
    }

    private func matchTitle(_ match: ImageSimilarityMatch) -> String {
        switch match.kind {
        case .similar: return L("相似图片")
        case .firstContainsSecond: return L("第一张包含第二张")
        case .secondContainsFirst: return L("第二张包含第一张")
        }
    }

    static func similarPreviewURLs(in matches: [ImageSimilarityMatch], excluding removed: Set<URL>) -> [URL] {
        // One file can appear in several pairs. Quick Look identifies the current item by URL.
        var seen = removed
        var urls: [URL] = []
        for match in matches {
            if seen.insert(match.first).inserted { urls.append(match.first) }
            if seen.insert(match.second).inserted { urls.append(match.second) }
        }
        return urls
    }

    @ViewBuilder private func fileRow(_ url: URL, previewURL: Binding<URL?>) -> some View {
        if removed.contains(url) {
            HStack {
                Image(systemName: "trash")
                Text(url.lastPathComponent).strikethrough().lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(L("已移入废纸篓"))
            }.consoleFont(11).foregroundStyle(Palette.muted).padding(.horizontal, 14).padding(.vertical, 8)
        } else {
            ScanFileRow(library: library, url: url, asset: assetsByURL[url], bytes: fileValues[url]!.st_size,
                        previewURL: previewURL, selected: Binding(get: { selected.contains(url) }, set: {
                            if $0 { selected.insert(url) } else { selected.remove(url) }
                        }))
        }
    }

    private func scan() async {
        running = true
        progress = 0
        error = nil
        selected = []
        duplicateGroups = []
        similarMatches = []
        fileValues = [:]
        checksums = [:]
        do {
            let images = assets.isEmpty ? [:] : Dictionary(uniqueKeysWithValues: library.images.map { ($0.id, $0) })
            let videos: Set<URL> = assets.isEmpty ? [] : Set(library.videos)
            var urls: [URL]
            if mode == .duplicates, model.imageProcessingSource == .files, !model.duplicateSources.isEmpty {
                discovering = true
                defer { discovering = false }
                urls = try await model.discoverDuplicateFiles()
                removed.removeAll()
            } else {
                urls = externalURLs.filter { !removed.contains($0) }
            }
            var references: [URL: CollectionAsset] = [:]
            for asset in assets {
                if removedAssets.contains(asset) { continue }
                let url: URL
                switch asset {
                case .image(let id):
                    guard let image = images[id] else { throw CollectionError.missingAsset }
                    url = library.imageURL(image)
                case .video(let video):
                    guard videos.contains(video) else { throw CollectionError.missingAsset }
                    url = video
                case .session: throw CollectionError.missingAsset
                }
                urls.append(url)
                references[url] = asset
            }
            assetsByURL = references
            let mode = mode
            let scanURLs = urls
            let generation = generation
            let worker = Task.detached(priority: .utility) {
                var values: [URL: stat] = [:]
                for url in scanURLs { try Task.checkCancellation(); values[url] = try scannedFileValues(at: url) }
                let report: @Sendable (Int, Int) -> Void = { completed, total in
                    if completed == total || completed % max(1, total / 100) == 0 {
                        Task { @MainActor in
                            guard self.generation == generation, running else { return }
                            progress = Double(completed) / Double(max(1, total))
                        }
                    }
                }
                let groups = mode == .duplicates ? try FileDuplicateStep.execute(urls: scanURLs, progress: report) : []
                let matches = mode == .similarImages ? try ImageSimilarityStep.execute(urls: scanURLs, progress: report) : []
                let matchedURLs = Set(matches.flatMap { [$0.first, $0.second] })
                var checksums: [URL: String] = [:]
                for url in scanURLs where matchedURLs.contains(url) {
                    try Task.checkCancellation()
                    checksums[url] = try FileDuplicateStep.sha256(at: url)
                }
                for url in scanURLs { try Task.checkCancellation(); try validateScannedFile(at: url, against: values[url]!) }
                let candidates = matchedURLs.union(groups.flatMap(\.urls))
                let initialSelection = DuplicateSelection.matching(in: groups, rule: .parenthesized, query: "")
                return (groups, matches, values.filter { candidates.contains($0.key) }, checksums, initialSelection)
            }
            let (groups, matches, values, hashes, initialSelection) = try await withTaskCancellationHandler(operation: {
                try await worker.value
            }, onCancel: { worker.cancel() })
            try Task.checkCancellation()
            scannedCount = scanURLs.count
            duplicateGroups = groups
            similarMatches = matches
            fileValues = values
            checksums = hashes
            selected = initialSelection
        } catch is CancellationError {
            return
        } catch { self.error = assetScanErrorDescription(error) }
        running = false
    }

    private func trashSelection() {
        guard !model.scanDeletionInProgress, !running, !selected.isEmpty else { return }
        guard mode != .duplicates || DuplicateSelection.canTrash(selected, in: duplicateGroups) else {
            error = L("每组至少保留一份")
            return
        }
        model.scanDeletionInProgress = true
        error = nil
        deletionTask = Task { @MainActor in
            defer {
                if mode == .duplicates {
                    duplicateGroups = duplicateGroups.compactMap { group in
                        let live = group.urls.filter { !removed.contains($0) }
                        guard live.count > 1 else { return nil }
                        return DuplicateFileGroup(urls: live, fileSize: group.fileSize, sha256: group.sha256)
                    }
                }
                model.scanDeletionInProgress = false
                deletionTask = nil
            }
            do {
                let urls = selected.sorted { $0.path < $1.path }
                let verification: [DuplicateFileGroup]
                if mode == .duplicates {
                    verification = duplicateGroups.filter { $0.urls.contains(where: selected.contains) }
                } else {
                    let pairs = similarMatches.filter { selected.contains($0.first) || selected.contains($0.second) }
                    let involved = Set(pairs.flatMap { [$0.first, $0.second] }).subtracting(removed)
                    verification = involved.map {
                        DuplicateFileGroup(urls: [$0], fileSize: fileValues[$0]!.st_size, sha256: checksums[$0]!)
                    }
                }
                if model.imageProcessingSource == .files {
                    defer {
                        let moved = Set(urls).subtracting(model.externalScanURLs)
                        removed.formUnion(moved)
                        selected.subtract(moved)
                    }
                    try await model.trashScannedFiles(urls, groups: verification, values: fileValues)
                    return
                }
                let required = Set(verification.flatMap(\.urls))
                let values = fileValues
                let worker = Task.detached(priority: .utility) {
                    for url in required { try Task.checkCancellation(); try validateScannedFile(at: url, against: values[url]!) }
                    try FileDuplicateStep.verify(groups: verification)
                }
                try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                try Task.checkCancellation()
                for start in stride(from: 0, to: urls.count, by: 32) {
                    let batch = Array(urls[start..<min(start + 32, urls.count)])
                    let batchURLs = Set(batch)
                    let related = Set(verification.filter { $0.urls.contains(where: batchURLs.contains) }.flatMap(\.urls)).subtracting(removed)
                    for url in related { try validateScannedFile(at: url, against: fileValues[url]!) }
                    do {
                        defer { recordRemovedFiles(batch) }
                        try model.trashScannedAssets(batch.map { (assetsByURL[$0]!, $0) })
                    }
                    await Task.yield()
                    try Task.checkCancellation()
                }
            } catch is CancellationError {
                return
            } catch { self.error = assetScanErrorDescription(error) }
        }
    }

    private func recordRemovedFiles(_ urls: [URL]) {
        let images = Set(library.images.map(\.id))
        let videos = Set(library.videos)
        for url in urls {
            let asset = assetsByURL[url]!
            let exists: Bool
            switch asset {
            case .image(let id): exists = images.contains(id)
            case .video(let video): exists = videos.contains(video)
            case .session: exists = true
            }
            if !exists {
                removed.insert(url)
                removedAssets.insert(asset)
                selected.remove(url)
            }
        }
    }
}

struct ScanProgressView: View {
    let progress: Double?
    var detail: String?

    var body: some View {
        VStack(spacing: 14) {
            Text(progress == nil ? L("正在读取文件夹…") : L("正在检测…"))
                .consoleFont(14, weight: .medium)
            if let progress {
                ProgressView(value: progress).frame(maxWidth: 320)
            } else {
                ProgressView().controlSize(.small)
            }
            if let detail {
                Text(detail).consoleFont(11).foregroundStyle(Palette.muted).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("asset-scan-running")
    }
}

struct ScanResultsHeader: View {
    let summary: String
    let count: String
    var highlight: String?
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(summary).consoleFont(12, weight: .semibold)
                    .accessibilityIdentifier("asset-scan-summary")
                if let highlight {
                    Text(highlight).consoleFont(12, weight: .medium).foregroundStyle(Palette.accent)
                }
                Spacer(minLength: 0)
                Text(count).consoleFont(11).foregroundStyle(Palette.muted).monospacedDigit()
            }
            if let detail {
                Text(detail).consoleFont(11).foregroundStyle(Palette.muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ScanResultList<Content: View>: View {
    let previewItems: () -> [URL]
    @ViewBuilder let content: (Binding<URL?>) -> Content
    @State private var previewURL: URL?
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { content($previewURL) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .processingCard()
        .quickLookPreview($previewURL, in: previewURL == nil ? [] : previewItems())
        .onChange(of: isEnabled) { if !isEnabled { previewURL = nil } }
        .onDisappear { previewURL = nil }
    }
}

struct ScanFileRow: View {
    let library: LibraryStore
    let url: URL
    let asset: CollectionAsset?
    let bytes: Int64
    @Binding var previewURL: URL?
    @Binding var selected: Bool
    var kept = false
    var keep: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Toggle(L("选择文件"), isOn: $selected).toggleStyle(.checkbox).labelsHidden()
                .accessibilityLabel(url.lastPathComponent)
                .disabled(kept)
            ScanFileContent(library: library, url: url, asset: asset, previewURL: $previewURL) {
                Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                    .consoleFont(11).monospacedDigit().foregroundStyle(Palette.muted).fixedSize()
                if let keep {
                    if kept {
                        Label(L("保留"), systemImage: "checkmark.shield")
                            .consoleFont(11, weight: .medium).foregroundStyle(Palette.accent).fixedSize()
                    } else {
                        Button(L("保留此项"), action: keep).buttonStyle(.borderless).consoleFont(11).fixedSize()
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Palette.accent.opacity(selected ? 0.08 : 0))
    }
}

func isScanImage(_ asset: CollectionAsset?) -> Bool {
    switch asset {
    case nil, .image: return true
    case .video, .session: return false
    }
}

struct ScanFileContent<Actions: View>: View {
    @ObservedObject var library: LibraryStore
    let url: URL
    let asset: CollectionAsset?
    @Binding var previewURL: URL?
    @ViewBuilder let actions: () -> Actions
    @State private var thumbnail: NSImage?
    @State private var thumbnailError: String?
    private var isImage: Bool { isScanImage(asset) }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if isImage { previewURL = previewURL == url ? nil : url }
                else { NSWorkspace.shared.open(url) }
            } label: {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().scaledToFit()
                    }
                    else { Image(systemName: isImage ? "photo" : "film").foregroundStyle(Palette.muted) }
                }.frame(width: 72, height: 54).contentShape(Rectangle())
            }.buttonStyle(.plain).help(thumbnailError ?? L("预览"))
                .accessibilityLabel(L("预览") + " " + url.lastPathComponent)
            VStack(alignment: .leading, spacing: 5) {
                Text(url.lastPathComponent).consoleFont(12, weight: .medium).lineLimit(1).truncationMode(.middle).help(url.path)
                Text(url.deletingLastPathComponent().path).consoleFont(11).foregroundStyle(Palette.muted)
                    .lineLimit(1).truncationMode(.middle).help(url.path)
                if let asset {
                    let collections = library.collections(containing: asset)
                    if !collections.isEmpty {
                        Label(collections.map(\.name).joined(separator: " · "), systemImage: "folder")
                            .consoleFont(11).foregroundStyle(Palette.accent).lineLimit(1)
                            .help(collections.map(\.name).joined(separator: "\n"))
                    }
                }
                if let thumbnailError {
                    Text(thumbnailError).consoleFont(11).foregroundStyle(Palette.warning).lineLimit(2)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            actions()
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                Image(systemName: "folder").frame(width: 26, height: 26).contentShape(Rectangle())
            }.buttonStyle(.borderless).help(L("在 Finder 中显示")).accessibilityLabel(L("在 Finder 中显示"))
        }
        .task(id: url) {
            thumbnail = nil
            thumbnailError = nil
            guard isImage else { return }
            do {
                let image = try await library.thumbnail(at: url)
                try Task.checkCancellation()
                thumbnail = image
            }
            catch is CancellationError { return }
            catch { thumbnailError = error.localizedDescription }
        }
        .onDisappear { thumbnail = nil; thumbnailError = nil }
    }
}
