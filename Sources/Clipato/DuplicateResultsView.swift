import ClipatoCore
import SwiftUI

struct DuplicateResultsView: View {
    let library: LibraryStore
    let groups: [DuplicateFileGroup]
    let assets: [URL: CollectionAsset]
    let scannedCount: Int
    let removedCount: Int
    @Binding var selected: Set<URL>

    var previewURLs: [URL] {
        groups.flatMap { group in group.urls.filter { isScanImage(assets[$0]) } }
    }

    private var extraSize: String {
        let bytes = groups.reduce(Int64(0)) { $0 + Int64($1.urls.count - 1) * $1.fileSize }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScanResultsHeader(summary: L("\(groups.count) 组重复文件"),
                              count: removedCount > 0 ? L("已移入废纸篓 \(removedCount) 项") : L("已检测 \(scannedCount) 项"),
                              highlight: groups.isEmpty ? nil : L("副本共 \(extraSize)"))
                .help(L("按文件大小、头尾信息及完整 SHA-256 检查，只有字节完全相同才归为重复。"))
            if groups.isEmpty {
                ProcessingEmptyState(symbol: "checkmark.circle",
                                     title: removedCount == 0 ? L("未发现重复文件") : L("清理完成"))
            } else {
                DuplicateSelectionBar(groups: groups, selected: $selected)
                ScanResultList(previewItems: { previewURLs }) { previewURL in
                    ForEach(Array(groups.enumerated()), id: \.element.sha256) { index, group in
                        let kept = group.urls.filter { !selected.contains($0) }
                        HStack(spacing: 10) {
                            Text(L("第 \(index + 1) 组 · 完全相同")).consoleFont(12, weight: .semibold)
                            Text(L("\(group.urls.count) 项")).consoleFont(11).foregroundStyle(Palette.muted)
                            Spacer()
                            Text("SHA-256 · \(group.sha256.prefix(10))…")
                                .consoleFont(10, design: .monospaced).foregroundStyle(Palette.muted)
                                .help(group.sha256)
                                .contextMenu {
                                    Button(L("复制") + " SHA-256") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(group.sha256, forType: .string)
                                    }
                                }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Palette.accent.opacity(0.05))
                        ForEach(group.urls, id: \.self) { url in
                            ScanFileRow(library: library, url: url, asset: assets[url], bytes: group.fileSize,
                                        previewURL: previewURL, selected: Binding(get: { selected.contains(url) }, set: { checked in
                                            if checked { selected.insert(url) } else { selected.remove(url) }
                                        }), kept: kept.count == 1 && kept.first == url, keep: {
                                            var updated = selected
                                            updated.formUnion(group.urls)
                                            updated.remove(url)
                                            selected = updated
                                        })
                                .overlay(alignment: .bottom) { if url != group.urls.last { Divider() } }
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("asset-scan-results")
    }
}

private struct DuplicateSelectionBar: View {
    let groups: [DuplicateFileGroup]
    @Binding var selected: Set<URL>
    @State private var rule = DuplicateSelection.Rule.contains
    @State private var query = ""
    @State private var noMatches = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                copiesButton.fixedSize()
                Divider().frame(height: 18)
                matchingControls
            }
            VStack(alignment: .leading, spacing: 8) {
                copiesButton
                matchingControls
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: rule) { noMatches = false }
        .onChange(of: query) { noMatches = false }
        .onChange(of: selected) { if !selected.isEmpty { noMatches = false } }
        if noMatches {
            Label(L("没有匹配的图片"), systemImage: "info.circle")
                .consoleFont(11).foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var copiesButton: some View {
        Button {
            selected = DuplicateSelection.matching(in: groups, rule: .copies, query: "")
        } label: {
            Label(L("勾选重复副本"), systemImage: "checkmark.square.stack")
        }
        .buttonStyle(QuietButtonStyle())
        .help(L("优先保留文件名不带括号的第一项，勾选其余副本。移入废纸篓前仍需确认。"))
    }

    private var matchingControls: some View {
        HStack(spacing: 8) {
            Picker(L("批量选择"), selection: $rule) {
                Text(L("文件名包含")).tag(DuplicateSelection.Rule.contains)
                Text(L("文件名后缀")).tag(DuplicateSelection.Rule.suffix)
                Text(L("扩展名")).tag(DuplicateSelection.Rule.fileExtension)
            }
            .pickerStyle(.menu).labelsHidden().fixedSize()
            .accessibilityLabel(L("批量选择"))
            TextField(rule == .fileExtension ? "jpg" : L("输入关键词"), text: $query)
                .labelsHidden().textFieldStyle(.roundedBorder).frame(minWidth: 100, maxWidth: 260)
                .environment(\.isFocusEffectEnabled, true)
                .onSubmit { if hasQuery { selectMatches() } }
            Button(L("勾选匹配项"), action: selectMatches)
                .buttonStyle(QuietButtonStyle()).fixedSize().disabled(!hasQuery)
        }.controlSize(.large).consoleFont(12)
    }

    private var hasQuery: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func selectMatches() {
        selected = DuplicateSelection.matching(in: groups, rule: rule, query: query)
        noMatches = selected.isEmpty
    }
}
