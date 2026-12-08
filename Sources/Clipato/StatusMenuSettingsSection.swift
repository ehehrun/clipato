import SwiftUI
import AppKit

struct StatusMenuSettingsSection: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var settings: StatusMenuSettings
    @ObservedObject private var shortcuts: ShortcutManager
    @ObservedObject private var recorder: KeyframeRecorder
    @ObservedObject private var screenshots: ScreenshotController

    init(model: AppModel) {
        self.model = model
        settings = model.statusMenuSettings
        shortcuts = model.shortcuts
        recorder = model.recorder
        screenshots = model.screenshots
    }

    var body: some View {
        let visibleEntries = Set(settings.order.filter { $0.isMenuVisible(in: model) })
        Section(L("状态栏菜单")) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("选择菜单中显示的功能，拖动手柄或使用箭头调整顺序。修改立即生效并自动保存，隐藏菜单项不影响快捷键。"))
                    .consoleFont(11).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                StatusMenuOrderList(settings: settings, visibleEntries: visibleEntries) { entry in
                    menuRow(entry)
                }
                .frame(maxWidth: .infinity)
                .frame(height: StatusMenuOrderListView.height(for: settings.order.count))
                HStack(alignment: .top, spacing: 12) {
                    Text(L("「控制台」和「退出」始终显示，也可以调整顺序。"))
                        .consoleFont(11).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(L("恢复默认")) { settings.reset() }
                        .buttonStyle(QuietButtonStyle()).fixedSize()
                        .accessibilityIdentifier("status-menu-reset")
                }
            }
            .padding(.vertical, 4)
            .onAppear { model.refreshRecentImageAvailability() }
        }
    }

    private func menuRow(_ entry: StatusMenuEntry) -> some View {
        let index = settings.order.firstIndex(of: entry)!
        return HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .frame(width: 26, height: 30)
                .help(L("拖动调整菜单顺序"))
                .accessibilityLabel(L("拖动调整菜单顺序") + " · " + entry.title)
            Toggle(entry.title, isOn: Binding(get: { settings.isVisible(entry) }, set: { settings.setVisible($0, for: entry) }))
                .labelsHidden().toggleStyle(.checkbox)
                .disabled(entry.isRequired)
                .accessibilityIdentifier("status-menu-visible-" + entry.id)
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold)).frame(width: 12)
                .opacity(entry.isChecked(in: model) ? 1 : 0).accessibilityHidden(true)
            Text(entry.menuTitle(for: model))
                .font(.system(size: NSFont.menuFont(ofSize: 0).pointSize))
                .foregroundStyle(Color(nsColor: entry.isEnabled(in: model) ? .labelColor : .disabledControlTextColor))
                .lineLimit(1).truncationMode(.middle)
                .opacity(entry.isMenuVisible(in: model) ? 1 : 0.45)
            if entry.isRequired {
                Image(systemName: "lock.fill")
                    .consoleFont(10).foregroundStyle(Palette.muted)
                    .help(L("此菜单项始终显示，仍可调整顺序。"))
                    .accessibilityLabel(L("此菜单项始终显示，仍可调整顺序。"))
            }
            Spacer(minLength: 8)
            Button { settings.move(entry, to: index - 1) } label: {
                Image(systemName: "chevron.up").frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.borderless).disabled(index == 0)
            .help(L("上移")).accessibilityLabel(L("上移") + " · " + entry.title)
            .accessibilityIdentifier("status-menu-up-" + entry.id)
            Button { settings.move(entry, to: index + 1) } label: {
                Image(systemName: "chevron.down").frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.borderless).disabled(index == settings.order.count - 1)
            .help(L("下移")).accessibilityLabel(L("下移") + " · " + entry.title)
            .accessibilityIdentifier("status-menu-down-" + entry.id)
        }
        .padding(.trailing, 4).padding(.vertical, 2)
        .background(Color(nsColor: .controlBackgroundColor))
        .accessibilityIdentifier("status-menu-row-" + entry.id)
    }

}
