import SwiftUI

struct BarcodeFilterView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryStore
    let assets: [CollectionAsset]
    let externalURLs: [URL]
    @State private var matches: [URL] = []
    @State private var completed = 0
    @State private var running = true
    @State private var generation = 0
    @State private var error: String?
    @State private var failures: [(url: URL, error: Error)] = []
    @State private var contentsURL: URL?
    @State private var matchedIDs: Set<UUID> = []
    @State private var removedImages: [UUID: VaultImage] = [:]

    private var isActive: Bool { model.section == .imageProcessing }
    private var total: Int { assets.count - removedImages.count + externalURLs.count }
    private var failedImages: [VaultImage] {
        let failedURLs = Set(failures.map(\.url))
        let scope = Set(assets.compactMap { if case .image(let id) = $0 { return id }; return nil })
        return library.images.filter { scope.contains($0.id) && failedURLs.contains(library.imageURL($0)) }
    }

    var body: some View {
        let count = L("已检测 \(completed) / \(total) 张")
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                if running {
                    ScanProgressView(progress: total == 0 ? 0 : Double(completed) / Double(total), detail: count)
                } else if matches.isEmpty && (error != nil || !failures.isEmpty) {
                    ProcessingEmptyState(symbol: "exclamationmark.triangle", title: L("检测未完成"),
                                         detail: count, color: Palette.warning)
                } else {
                    ScanResultsHeader(summary: L("找到 \(matches.count) 张含码图片"), count: count,
                                      detail: L("仅显示含有二维码或条形码的图片；动图只检测首帧。"))
                    if matches.isEmpty {
                        ProcessingEmptyState(symbol: "barcode.viewfinder", title: L("未发现二维码或条形码"),
                                             detail: L("已扫描的图片中没有识别到二维码或条形码。"))
                    } else {
                        ScanResultList(previewItems: { matches }) { previewURL in
                            ForEach(matches, id: \.self) { url in
                                ScanFileContent(library: library, url: url, asset: nil, previewURL: previewURL) {
                                    Button(L("查看内容")) { contentsURL = url }
                                        .buttonStyle(QuietButtonStyle()).fixedSize()
                                }
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .overlay(alignment: .bottom) { if url != matches.last { Divider() } }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 24).padding(.vertical, 16)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .consoleFont(12).foregroundStyle(Palette.warning).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.bottom, 14)
            }
            if !failures.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    DisclosureGroup {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(failures.enumerated()), id: \.offset) { _, failure in
                                    Text(verbatim: failure.error.localizedDescription)
                                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }.frame(maxHeight: 120)
                    } label: {
                        Label(L("\(failures.count) 张图片识别失败"), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Palette.warning)
                    }
                    .disclosureGroupStyle(FullRowDisclosureGroupStyle())
                    if failures.count < total {
                        Text(L("其余图片已完成检测；失败文件未计入识别结果。"))
                            .consoleFont(11).foregroundStyle(Palette.muted)
                    }
                    if model.imageProcessingSource == .vault {
                        MissingImageRecordsButton(library: library, images: failedImages) { removed in
                            recordRemovedImages(removed)
                            model.notice = L("已移除 \(removed.count) 条失效记录，磁盘文件未改动。")
                        }
                    }
                }
                .consoleFont(12).padding(.horizontal, 24).padding(.bottom, 14)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    navigation.fixedSize()
                    vaultButton.fixedSize()
                }
                VStack(alignment: .trailing, spacing: 8) {
                    navigation
                    vaultButton
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .processingFooter()
        }
        .background(Palette.background).foregroundStyle(Palette.foreground).tint(Palette.accent)
        .environment(\.locale, LanguageSettings.shared.locale).focusEffectDisabled()
        .accessibilityIdentifier("barcode-filter-results")
        .task(id: generation) { if isActive { await scan() } }
        .onChange(of: isActive) { _, _ in if running { generation += 1 } }
        .onChange(of: library.images) { previous, current in
            let remaining = Set(current.map(\.id))
            recordRemovedImages(previous.filter { !remaining.contains($0.id) })
        }
        .sheet(isPresented: Binding(get: { contentsURL != nil }, set: { if !$0 { contentsURL = nil } })) {
            if let contentsURL {
                BarcodeContentsView(url: contentsURL, onClose: { self.contentsURL = nil })
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            Button(running ? L("取消") : L("返回上一步"), action: model.returnToImageProcessingInput)
            if !running {
                Button(L("重新检测")) { generation += 1 }
            }
        }
        .buttonStyle(QuietButtonStyle())
    }

    @ViewBuilder private var vaultButton: some View {
        if !running, model.imageProcessingSource == .vault {
            Button(L("在保管箱中显示并选中")) { model.showBarcodeResultsInVault(matchedIDs) }
                .buttonStyle(AccentButtonStyle())
                .disabled(error != nil || (matches.isEmpty && !failures.isEmpty))
        }
    }

    private func scan() async {
        running = true
        matches = []
        completed = 0
        error = nil
        failures = []
        matchedIDs = []
        let generation = generation
        do {
            let images = Dictionary(uniqueKeysWithValues: library.images.map { ($0.id, $0) })
            var urls = externalURLs
            var imageIDsByURL: [URL: Set<UUID>] = [:]
            for asset in assets {
                if case .image(let id) = asset, removedImages[id] != nil { continue }
                guard case .image(let id) = asset, let image = images[id] else { throw CollectionError.missingAsset }
                let url = library.imageURL(image)
                urls.append(url)
                imageIDsByURL[url, default: []].insert(id)
            }
            let scanURLs = urls
            let worker = Task.detached(priority: .utility) {
                try await BarcodeRecognition.matchingImages(in: scanURLs) { completed, total in
                    if completed == total || completed % max(1, total / 100) == 0 {
                        Task { @MainActor in
                            guard self.generation == generation, self.isActive, self.running else { return }
                            self.completed = min(self.total, max(self.completed, completed))
                        }
                    }
                }
            }
            let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
            try Task.checkCancellation()
            let removedURLs = Set(removedImages.values.map(library.imageURL))
            matches = result.matches.filter { !removedURLs.contains($0) }
            failures = result.failures.filter { !removedURLs.contains($0.url) }
            completed = min(scanURLs.count, total)
            matchedIDs = matches.reduce(into: Set<UUID>()) { ids, url in
                ids.formUnion(imageIDsByURL[url, default: []])
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
        if self.generation == generation { running = false }
    }

    private func recordRemovedImages(_ images: [VaultImage]) {
        let scope = Set(assets.compactMap { if case .image(let id) = $0 { return id }; return nil })
        let removed = images.filter { scope.contains($0.id) }
        guard !removed.isEmpty else { return }
        for image in removed { removedImages[image.id] = image }
        let urls = Set(removed.map(library.imageURL))
        matches.removeAll { urls.contains($0) }
        failures.removeAll { urls.contains($0.url) }
        matchedIDs.subtract(removed.map(\.id))
        model.selected.subtract(removed.map(\.id))
        completed = min(completed, total)
    }
}
