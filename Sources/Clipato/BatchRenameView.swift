import SwiftUI

struct BatchRenameView: View {
    @ObservedObject var model: AppModel
    let library: LibraryStore
    @Environment(\.consoleFontScale) private var fontScale
    @State private var rule = BatchRenameRule()
    @State private var urls: [URL] = []
    @State private var filenames: [String] = []
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                rules
                preview
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            footer.processingFooter()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background).foregroundStyle(Palette.foreground).tint(Palette.accent)
        .environment(\.locale, LanguageSettings.shared.locale)
        .focusEffectDisabled()
        .accessibilityIdentifier("batch-rename-page")
        .onAppear(perform: updatePreview)
        .onChange(of: rule) { _, _ in updatePreview() }
    }

    private var rules: some View {
        let scale = max(1, fontScale)
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 14) {
                    prefixField.frame(minWidth: 180 * scale)
                    numberingFields.frame(width: 380 * scale)
                }
                VStack(alignment: .leading, spacing: 14) {
                    prefixField
                    numberingFields
                }
            }
            .consoleFont(12)
            .controlSize(.large)
            .textFieldStyle(.roundedBorder)
            .environment(\.isFocusEffectEnabled, true)
            Text(L("按当前列表顺序递增命名，保留原扩展名。"))
                .consoleFont(11).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !model.externalRenameURLs.isEmpty {
                Label(L("将直接重命名外部原文件，不会导入保管箱。"), systemImage: "exclamationmark.triangle.fill")
                    .consoleFont(11, weight: .medium).foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .processingCard()
    }

    private var prefixField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("前缀")).consoleFont(11, weight: .medium).foregroundStyle(Palette.muted)
            TextField(L("前缀"), text: $rule.prefix)
                .accessibilityIdentifier("batch-rename-prefix")
        }
    }

    private var numberingFields: some View {
        HStack(alignment: .bottom, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("起始数字")).consoleFont(11, weight: .medium).foregroundStyle(Palette.muted)
                TextField(L("起始数字"), value: $rule.start, format: .number.grouping(.never))
                    .accessibilityIdentifier("batch-rename-start")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("递增步长")).consoleFont(11, weight: .medium).foregroundStyle(Palette.muted)
                TextField(L("递增步长"), value: $rule.increment, format: .number.grouping(.never))
                    .accessibilityIdentifier("batch-rename-increment")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("数字位数")).consoleFont(11, weight: .medium).foregroundStyle(Palette.muted)
                Picker(L("数字位数"), selection: $rule.digits) {
                    Text("1").tag(0)
                    Text("01").tag(2)
                    Text("001").tag(3)
                    Text("0001").tag(4)
                    Text("000001").tag(6)
                }
                .pickerStyle(.menu).labelsHidden()
                .accessibilityIdentifier("batch-rename-digits")
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                HStack(spacing: 8) {
                    Text(L("原名称"))
                    Text(L("\(urls.count) 项")).consoleFont(11).monospacedDigit().foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(L("新名称")).frame(maxWidth: .infinity, alignment: .leading)
            }
            .consoleFont(12, weight: .semibold)
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(urls.indices, id: \.self) { index in
                        let filename = filenames.indices.contains(index) ? filenames[index] : "—"
                        HStack(spacing: 14) {
                            Text(urls[index].lastPathComponent).foregroundStyle(Palette.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .help(urls[index].lastPathComponent)
                            Text(filename)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .help(filename)
                        }
                        .consoleFont(12).lineLimit(1).truncationMode(.middle)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .accessibilityElement(children: .combine)
                        Divider().padding(.horizontal, 14)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .processingCard()
        .accessibilityIdentifier("batch-rename-preview")
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                errorMessage
                Spacer(minLength: 0)
                actions.fixedSize()
            }
            VStack(alignment: .leading, spacing: 12) {
                errorMessage
                HStack {
                    Spacer(minLength: 0)
                    actions
                }
            }
        }
    }

    @ViewBuilder private var errorMessage: some View {
        if let error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .consoleFont(11).foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if model.batchRenameAssets.allSatisfy({ if case .image = $0 { return true }; return false }) {
                Button(L("返回上一步")) { model.returnToImageProcessingInput() }
                    .buttonStyle(QuietButtonStyle())
                    .accessibilityIdentifier("batch-rename-back")
            } else {
                Button(L("取消")) { model.dismissImageProcessing() }
                    .buttonStyle(QuietButtonStyle())
            }
            Button(L("应用命名"), action: apply)
                .buttonStyle(AccentButtonStyle()).keyboardShortcut(.defaultAction)
                .disabled(filenames.count != urls.count || urls.isEmpty)
                .accessibilityIdentifier("batch-rename-apply")
        }
    }

    private func updatePreview() {
        do {
            urls = try model.batchRenameSourceURLs()
            filenames = try rule.filenames(for: urls)
            error = nil
        } catch {
            filenames = []
            self.error = error.localizedDescription
        }
    }

    private func apply() {
        do { try model.batchRename(rule: rule) }
        catch { self.error = error.localizedDescription }
    }
}
