import SwiftUI

struct MissingImageRecordsButton: View {
    @ObservedObject var library: LibraryStore
    let images: [VaultImage]
    let onRemoved: ([VaultImage]) -> Void
    @State private var candidates: [VaultImage] = []
    @State private var confirmedImages: [VaultImage] = []
    @State private var confirmRemoval = false
    @State private var removing = false
    @State private var error: String?
    @State private var notice: String?
    @State private var removalTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !candidates.isEmpty {
                Button(removing ? L("处理中…") : L("忽略并移除失效记录")) {
                    confirmedImages = candidates
                    confirmRemoval = true
                }
                    .buttonStyle(QuietButtonStyle()).disabled(removing)
                    .accessibilityIdentifier("remove-missing-image-records")
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .consoleFont(11).foregroundStyle(Palette.warning).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let notice {
                Text(notice).consoleFont(11).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: images) {
            candidates = []
            error = nil
            do {
                let result = try await library.missingImageRecords(in: images)
                try Task.checkCancellation()
                candidates = result
            } catch is CancellationError { return }
            catch { self.error = error.localizedDescription }
        }
        .confirmationDialog(L("移除 \(confirmedImages.count) 条失效记录？"), isPresented: $confirmRemoval,
                            titleVisibility: .visible) {
            Button(L("移除记录"), role: .destructive) { remove(confirmedImages) }
        } message: {
            Text(L("仅从保管箱移除已确认不存在的图片记录及其收藏夹关联，不删除任何磁盘文件。目录不可达或权限不足的记录会保留。"))
        }
        .onDisappear { removalTask?.cancel() }
    }

    private func remove(_ confirmed: [VaultImage]) {
        removing = true
        error = nil
        notice = nil
        removalTask = Task { @MainActor in
            defer { removing = false; removalTask = nil }
            do {
                let removed = try await library.removeMissingImageRecords(confirmed)
                candidates = []
                if removed.isEmpty {
                    notice = L("未移除记录，文件位置或目录状态已变化。")
                } else {
                    onRemoved(removed)
                }
            } catch is CancellationError { return }
            catch { self.error = error.localizedDescription }
        }
    }
}
