import Combine
import Foundation

enum StatusMenuEntry: String, CaseIterable, Identifiable {
    case captureRegion, fixedCapture, captureDisplay, pinLatest, togglePinnedMousePassthrough
    case toggleRecording, toggleGIFRecording, pauseRecording
    case shortcutSettings, toggleShortcuts
    case clearOperationHistory
    case console, quit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .captureRegion: return L("截取区域")
        case .fixedCapture: return L("固定区域连续截图")
        case .captureDisplay: return L("截取当前屏幕")
        case .pinLatest: return L("贴出最近图片")
        case .togglePinnedMousePassthrough: return L("贴图鼠标穿透")
        case .toggleRecording: return L("区域录屏")
        case .toggleGIFRecording: return L("录制 GIF")
        case .pauseRecording: return L("暂停录屏")
        case .shortcutSettings: return L("快捷键设置…")
        case .toggleShortcuts: return L("禁用快捷键")
        case .clearOperationHistory: return L("清空操作历史")
        case .console: return L("控制台")
        case .quit: return L("退出 Clipato")
        }
    }

    var isRequired: Bool { self == .console || self == .quit }

    @MainActor
    func menuTitle(for model: AppModel) -> String {
        let title: String
        switch self {
        case .toggleRecording:
            title = model.recorder.isRecording ? L("停止并保存录屏")
                : model.selectingRecordingRegion ? L("正在框选录屏区域…") : self.title
        case .toggleGIFRecording:
            title = model.recorder.isRecording && model.recorder.mode == .gif ? L("停止并生成 GIF") : self.title
        case .fixedCapture:
            title = model.fixedCaptureRegion == nil ? self.title : L("固定区域再截一张")
        case .pauseRecording:
            title = model.recorder.isPaused ? L("继续录屏") : self.title
        default:
            title = self.title
        }
        if let action = ShortcutAction(rawValue: rawValue), let shortcut = model.shortcuts.bindings[action] {
            return "\(title)    \(shortcut.displayName)"
        }
        return title
    }

    @MainActor
    func isMenuVisible(in model: AppModel) -> Bool {
        model.statusMenuSettings.isVisible(self) && (self != .pauseRecording || model.recorder.isRecording)
    }

    @MainActor
    func isChecked(in model: AppModel) -> Bool {
        switch self {
        case .toggleShortcuts: return !model.shortcuts.isEnabled
        case .togglePinnedMousePassthrough: return model.screenshots.pinnedMousePassthrough
        default: return false
        }
    }

    @MainActor
    func isEnabled(in model: AppModel) -> Bool {
        switch self {
        case .captureRegion, .captureDisplay:
            return !model.clearingLibraryData && !model.capturing && !model.recordingBusy && model.fixedCaptureRegion == nil
        case .fixedCapture:
            return model.canCaptureFixedRegion
        case .pinLatest:
            return !model.clearingLibraryData && model.canPinLatestImage
        case .togglePinnedMousePassthrough:
            return model.screenshots.hasPinnedImages
        case .toggleRecording:
            return !model.clearingLibraryData && !model.recordingBusy && model.fixedCaptureRegion == nil
        case .toggleGIFRecording:
            return !model.clearingLibraryData && !model.recordingBusy && !model.capturing
                && model.fixedCaptureRegion == nil && (!model.recorder.isRecording || model.recorder.mode == .gif)
        case .pauseRecording:
            return model.recorder.isRecording && !model.recordingBusy
        default:
            return true
        }
    }

    var group: Int {
        switch self {
        case .captureRegion, .fixedCapture, .captureDisplay, .pinLatest, .togglePinnedMousePassthrough: return 0
        case .toggleRecording, .toggleGIFRecording, .pauseRecording: return 1
        case .shortcutSettings, .toggleShortcuts: return 2
        case .clearOperationHistory: return 3
        case .console, .quit: return 4
        }
    }
}

@MainActor
final class StatusMenuSettings: ObservableObject {
    @Published private(set) var order: [StatusMenuEntry]
    @Published private(set) var hiddenItems: Set<StatusMenuEntry>
    private let defaults: UserDefaults
    private static let orderKey = "statusMenuOrder"
    private static let hiddenItemsKey = "statusMenuHiddenItems"

    var visibleItems: [StatusMenuEntry] { order.filter(isVisible) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var seen: Set<StatusMenuEntry> = []
        let saved = defaults.stringArray(forKey: Self.orderKey) ?? []
        let existing = saved.compactMap(StatusMenuEntry.init(rawValue:)).filter { seen.insert($0).inserted }
        // New commands join the end without moving an existing user's menu items.
        order = existing + StatusMenuEntry.allCases.filter { !seen.contains($0) }
        hiddenItems = Set((defaults.stringArray(forKey: Self.hiddenItemsKey) ?? [])
            .compactMap(StatusMenuEntry.init(rawValue:)).filter { !$0.isRequired })
    }

    func isVisible(_ entry: StatusMenuEntry) -> Bool { !hiddenItems.contains(entry) }

    func setVisible(_ visible: Bool, for entry: StatusMenuEntry) {
        guard !entry.isRequired, isVisible(entry) != visible else { return }
        if visible { hiddenItems.remove(entry) }
        else { hiddenItems.insert(entry) }
        defaults.set(hiddenItems.map(\.rawValue).sorted(), forKey: Self.hiddenItemsKey)
    }

    func move(_ entry: StatusMenuEntry, to index: Int) {
        precondition(order.indices.contains(index))
        let source = order.firstIndex(of: entry)!
        guard source != index else { return }
        var updated = order
        updated.remove(at: source)
        updated.insert(entry, at: index)
        order = updated
        defaults.set(updated.map(\.rawValue), forKey: Self.orderKey)
    }

    func reset() {
        order = StatusMenuEntry.allCases
        hiddenItems = []
        defaults.removeObject(forKey: Self.orderKey)
        defaults.removeObject(forKey: Self.hiddenItemsKey)
    }
}
