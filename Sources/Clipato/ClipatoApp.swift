import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers

extension Notification.Name {
    static let clipatoSelectAllVisibleAssets = Notification.Name("ClipatoSelectAllVisibleAssets")
    static let clipatoPreviewSelectedImage = Notification.Name("ClipatoPreviewSelectedImage")
    static let clipatoShowCollageWorkspace = Notification.Name("ClipatoShowCollageWorkspace")
    static let clipatoShowScreenCapturePermissions = Notification.Name("ClipatoShowScreenCapturePermissions")
}

@MainActor
enum ClipatoApp {
    static func startCommandEventLoop() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        application.appearance = AppTheme.saved.appearance
        // AppKit must enter outside a dispatch callback so async capture work can use the main queue.
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue) { application.run() }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        application.appearance = AppTheme.saved.appearance
        let delegate = ClipatoDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class ClipatoDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let model: AppModel
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var subscriptions = Set<AnyCancellable>()
    private var shortcutMenuItems: [ShortcutAction: NSMenuItem] = [:]
    private var pauseRecordingItem: NSMenuItem?
    private var disableShortcutsItem: NSMenuItem?
    private var mainWindow: NSWindow?
    private var editorWindow: NSWindow?
    private var longScreenshotWindow: NSWindow?
    private var shortcutSettingsWindow: NSWindow?
    private var isPresentingError = false
    private let recordingToast = RecordingCompletionToast()

    init(model: AppModel) {
        self.model = model
        super.init()
        model.statusMenuSettings.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            guard let self, let menu = self.statusMenu else { return }
            self.populateStatusMenu(menu)
        }.store(in: &subscriptions)
        model.$canPinLatestImage.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.updateShortcutMenuItems()
        }.store(in: &subscriptions)
    }

    override convenience init() {
        self.init(model: AppModel())
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        model.$showsDockIcon.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] visible in
            guard let self else { return }
            let application = NSApplication.shared
            let policy: NSApplication.ActivationPolicy = visible ? .regular : .accessory
            guard application.activationPolicy() != policy else { return }
            if !application.setActivationPolicy(policy) {
                self.model.errorMessage = L("无法更改 Dock 图标显示状态。")
            }
        }.store(in: &subscriptions)
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.statusItem = statusItem
        statusItem.button?.image = ClipatoBrand.mark
        statusItem.button?.setAccessibilityLabel("Clipato")
        statusItem.button?.toolTip = L("Clipato · 截图与录屏")
        installStatusMenu()
        model.recordingCompletion.receive(on: RunLoop.main).sink { [weak self] completion in
            guard let self else { return }
            guard self.mainWindow?.isVisible != true || self.mainWindow?.isKeyWindow != true else { return }
            self.recordingToast.show(message: completion.message, displayID: completion.displayID, fileURL: completion.fileURL)
        }.store(in: &subscriptions)
        model.$pendingPrivateGIFURL.removeDuplicates().compactMap { $0 }.receive(on: RunLoop.main)
            .sink { [weak self] url in self?.presentPrivateGIFSave(at: url) }
            .store(in: &subscriptions)
        model.recorder.$isRecording.combineLatest(model.recorder.$isPaused).receive(on: RunLoop.main).sink { [weak self] recording, paused in
            self?.statusItem?.button?.image = recording
                ? NSImage(systemSymbolName: paused ? "pause.circle.fill" : "record.circle.fill", accessibilityDescription: nil)
                : ClipatoBrand.mark
            self?.statusItem?.button?.setAccessibilityLabel(recording ? (paused ? L("录屏已暂停") : L("正在录屏")) : "Clipato")
            self?.statusItem?.button?.contentTintColor = recording ? (paused ? .systemOrange : .systemRed) : nil
            self?.updateShortcutMenuItems()
        }.store(in: &subscriptions)
        model.shortcuts.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            self?.updateShortcutMenuItems()
            if let self { self.model.fixedCaptureOverlay.updateShortcutDescription(self.model.fixedCaptureShortcutDescription) }
        }.store(in: &subscriptions)
        model.screenshots.$pinnedMousePassthrough.combineLatest(model.screenshots.$hasPinnedImages)
            .receive(on: RunLoop.main).sink { [weak self] _, _ in
                self?.updateShortcutMenuItems()
            }.store(in: &subscriptions)
        model.$selectingRecordingRegion.receive(on: RunLoop.main).sink { [weak self] selecting in
            if selecting { self?.recordingToast.dismiss() }
            self?.updateShortcutMenuItems()
        }.store(in: &subscriptions)
        model.$recordingBusy.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.updateShortcutMenuItems()
        }.store(in: &subscriptions)
        model.$fixedCaptureRegion.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.updateShortcutMenuItems()
        }.store(in: &subscriptions)
        model.$capturing.receive(on: RunLoop.main).sink { [weak self] capturing in
            if capturing { self?.recordingToast.dismiss() }
            self?.updateShortcutMenuItems()
        }.store(in: &subscriptions)
        model.$clearingLibraryData.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.updateShortcutMenuItems()
            self?.updateRecentImageMenuItem()
        }.store(in: &subscriptions)
        model.$longScreenshot.receive(on: RunLoop.main).sink { [weak self] item in
            self?.showLongScreenshot(item)
        }.store(in: &subscriptions)
        model.$collage.receive(on: RunLoop.main).sink { [weak self] item in
            self?.showCollage(item)
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .clipatoShowCollageWorkspace, object: model)
            .receive(on: RunLoop.main).sink { [weak self] _ in
                self?.bringCollageWorkspaceForward()
            }.store(in: &subscriptions)
        model.$editing.receive(on: RunLoop.main).sink { [weak self] item in
            self?.showEditor(item)
        }.store(in: &subscriptions)
        model.$errorMessage.compactMap { $0 }.receive(on: RunLoop.main).sink { [weak self] message in
            self?.presentError(message)
        }.store(in: &subscriptions)
        model.$updateCheckState.receive(on: RunLoop.main).sink { [weak self] state in
            if case .failed(let message) = state { self?.presentUpdateFailure(message) }
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .clipatoShowScreenCapturePermissions, object: model)
            .receive(on: RunLoop.main).sink { [weak self] _ in
                self?.showConsoleWindow()
            }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .clipatoAppearanceDidChange, object: AppearanceSettings.shared)
            .receive(on: RunLoop.main).sink { [weak self] _ in
                self?.mainWindow?.backgroundColor = NSColor(Palette.background)
                self?.longScreenshotWindow?.backgroundColor = NSColor(Palette.background)
            }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .clipatoLanguageDidChange)
            .receive(on: RunLoop.main).sink { [weak self] _ in
                self?.updateLanguage()
            }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)
            .receive(on: RunLoop.main).sink { _ in
                if LanguageSettings.shared.language == .system { LanguageSettings.shared.setLanguage(.system) }
            }.store(in: &subscriptions)
        model.shortcuts.start(actions: [
            .captureRegion: { [weak model] in model?.capture(region: true) },
            .captureDisplay: { [weak model] in model?.capture(region: false) },
            .pinLatest: { [weak model] in model?.pinLatest() },
            .toggleRecording: { [weak model] in model?.toggleRecording() },
            .toggleGIFRecording: { [weak model] in model?.toggleGIFRecording() },
            .pauseRecording: { [weak model] in model?.toggleRecordingPause() },
            .fixedCapture: { [weak model] in model?.captureFixedRegion() },
            .togglePinnedMousePassthrough: { [weak model] in model?.screenshots.togglePinnedMousePassthrough() }
        ])
        updateShortcutMenuItems()
        DispatchQueue.main.async { [weak model] in
            guard let model, !model.capturing, !model.recordingBusy, !model.selectingRecordingRegion else { return }
            SelectionView.prepareInterface()
        }
    }

    @discardableResult
    func installStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusMenu = menu
        populateStatusMenu(menu)
        statusItem?.menu = menu
        return menu
    }

    private func populateStatusMenu(_ menu: NSMenu) {
        shortcutMenuItems.removeAll(keepingCapacity: true)
        pauseRecordingItem = nil
        disableShortcutsItem = nil
        menu.removeAllItems()
        var previousGroup: Int?
        for entry in model.statusMenuSettings.visibleItems {
            if let previousGroup, previousGroup != entry.group { menu.addItem(.separator()) }
            let item: NSMenuItem
            switch entry {
            case .captureRegion:
                item = add(entry.title, action: #selector(captureRegion), to: menu)
                shortcutMenuItems[.captureRegion] = item
            case .fixedCapture:
                item = add(entry.title, action: #selector(captureFixedRegion), to: menu)
                shortcutMenuItems[.fixedCapture] = item
            case .captureDisplay:
                item = add(entry.title, action: #selector(captureDisplay), to: menu)
                shortcutMenuItems[.captureDisplay] = item
            case .pinLatest:
                item = add(entry.title, action: #selector(pinLatest), to: menu)
                shortcutMenuItems[.pinLatest] = item
            case .togglePinnedMousePassthrough:
                item = add(entry.title, action: #selector(togglePinnedMousePassthrough), to: menu)
                shortcutMenuItems[.togglePinnedMousePassthrough] = item
            case .toggleRecording:
                item = add(entry.title, action: #selector(toggleRecording), to: menu)
                shortcutMenuItems[.toggleRecording] = item
            case .toggleGIFRecording:
                item = add(entry.title, action: #selector(toggleGIFRecording), to: menu)
                shortcutMenuItems[.toggleGIFRecording] = item
            case .pauseRecording:
                item = add(entry.title, action: #selector(toggleRecordingPause), to: menu)
                shortcutMenuItems[.pauseRecording] = item
                pauseRecordingItem = item
            case .shortcutSettings:
                item = add(entry.title, action: #selector(showShortcutSettings), to: menu)
            case .toggleShortcuts:
                item = add(entry.title, action: #selector(toggleShortcuts), to: menu)
                disableShortcutsItem = item
            case .clearOperationHistory:
                item = add(entry.title, action: #selector(clearOperationHistory), to: menu)
            case .console:
                item = add(entry.title, action: #selector(showWindow), to: menu)
            case .quit:
                item = add(entry.title, action: #selector(quit), to: menu)
            }
            item.identifier = NSUserInterfaceItemIdentifier(entry.rawValue)
            item.tag = entry.group
            previousGroup = entry.group
        }
        updateShortcutMenuItems()
        updateRecentImageMenuItem()
    }

    private func updateLanguage() {
        installMainMenu()
        installStatusMenu()
        updateShortcutMenuItems()
        model.fixedCaptureOverlay.updateShortcutDescription(model.fixedCaptureShortcutDescription)
        statusItem?.button?.toolTip = L("Clipato · 截图与录屏")
        statusItem?.button?.setAccessibilityLabel(model.recorder.isRecording
            ? (model.recorder.isPaused ? L("录屏已暂停") : L("正在录屏")) : "Clipato")
        editorWindow?.title = L("Clipato · 截图标注")
        longScreenshotWindow?.title = L("Clipato · 拼图工作台")
        shortcutSettingsWindow?.title = L("Clipato · 快捷键设置")
    }

    func menuWillOpen(_ menu: NSMenu) {
        let entries = menu.items.compactMap { $0.identifier?.rawValue }
        if entries != model.statusMenuSettings.visibleItems.map(\.rawValue) {
            populateStatusMenu(menu)
            return
        }
        updateShortcutMenuItems()
        updateRecentImageMenuItem()
    }

    private func updateRecentImageMenuItem() {
        guard let item = shortcutMenuItems[.pinLatest] else { return }
        model.refreshRecentImageAvailability()
        item.isEnabled = StatusMenuEntry.pinLatest.isEnabled(in: model)
    }

    private func updateShortcutMenuItems() {
        for (action, item) in shortcutMenuItems {
            let entry = StatusMenuEntry(rawValue: action.rawValue)!
            item.title = entry.menuTitle(for: model)
            item.isEnabled = entry.isEnabled(in: model)
        }
        disableShortcutsItem?.state = StatusMenuEntry.toggleShortcuts.isChecked(in: model) ? .on : .off
        shortcutMenuItems[.togglePinnedMousePassthrough]?.state = StatusMenuEntry.togglePinnedMousePassthrough.isChecked(in: model) ? .on : .off
        pauseRecordingItem?.title = StatusMenuEntry.pauseRecording.menuTitle(for: model)
        pauseRecordingItem?.isHidden = !StatusMenuEntry.pauseRecording.isMenuVisible(in: model)
        pauseRecordingItem?.isEnabled = StatusMenuEntry.pauseRecording.isEnabled(in: model)
        updateStatusMenuSeparators()
    }

    private func updateStatusMenuSeparators() {
        guard let statusMenu else { return }
        var previousGroup: Int?
        var separator: NSMenuItem?
        for item in statusMenu.items {
            if item.isSeparatorItem {
                item.isHidden = true
                if previousGroup != nil, separator == nil { separator = item }
            } else if !item.isHidden {
                separator?.isHidden = previousGroup == item.tag
                separator = nil
                previousGroup = item.tag
            }
        }
    }

    @objc func selectAll(_ sender: Any?) {
        guard canSelectAllVisibleAssets else { return }
        NotificationCenter.default.post(name: .clipatoSelectAllVisibleAssets, object: model)
    }

    private func previewSelectedImage() -> Bool {
        guard model.section == .images || model.section == .collections,
              canSelectAllVisibleAssets, !model.selected.isEmpty else { return false }
        NotificationCenter.default.post(name: .clipatoPreviewSelectedImage, object: model)
        return true
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action != #selector(selectAll(_:)) || canSelectAllVisibleAssets
    }

    private var canSelectAllVisibleAssets: Bool {
        mainWindow?.isKeyWindow == true && mainWindow?.attachedSheet == nil &&
            model.library != nil && (model.section == .images ||
                model.section == .recordings ||
                (model.section == .collections && model.selectedCollectionID != nil))
    }

    @discardableResult
    func installMainMenu() -> NSMenu {
        let menu = NSMenu()
        let appItem = NSMenuItem(title: "Clipato", action: nil, keyEquivalent: "")
        let appMenu = NSMenu(title: "Clipato")
        add(L("关于 Clipato…"), action: #selector(showAbout), to: appMenu)
        add(L("检查更新…"), action: #selector(checkForUpdates), to: appMenu)
        appMenu.addItem(.separator())
        add(L("清空操作历史"), action: #selector(clearOperationHistory), to: appMenu)
        add(L("快捷键设置…"), action: #selector(showShortcutSettings), to: appMenu)
        appMenu.addItem(.separator())
        add(L("控制台"), action: #selector(showWindow), to: appMenu)
        let quitItem = add(L("退出 Clipato"), action: #selector(quit), to: appMenu)
        quitItem.keyEquivalent = "q"
        appItem.submenu = appMenu
        menu.addItem(appItem)
        let fileItem = NSMenuItem(title: L("文件"), action: nil, keyEquivalent: "")
        let fileMenu = NSMenu(title: L("文件"))
        fileMenu.addItem(withTitle: L("关闭窗口"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        menu.addItem(fileItem)
        let editItem = NSMenuItem(title: L("编辑"), action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: L("编辑"))
        editMenu.addItem(withTitle: L("剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        // The responder chain lets active text fields select text before the console selects assets.
        editMenu.addItem(withTitle: L("全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        menu.addItem(editItem)
        NSApp.mainMenu = menu
        return menu
    }

    private func showEditor(_ item: EditingImage?) {
        guard let item else {
            editorWindow?.performClose(nil)
            return
        }
        let window: NSWindow
        if let editorWindow { window = editorWindow }
        else {
            window = EscapeClosingWindow(contentRect: CGRect(x: 0, y: 0, width: 980, height: 680))
            window.title = L("Clipato · 截图标注")
            window.contentMinSize = CGSize(width: 760, height: 520)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            editorWindow = window
        }
        window.contentView = NSHostingView(rootView: ImageEditorView(image: item.image, initialTag: item.tag, onSave: model.saveEdited, onPin: { [model] image in
            model.screenshots.pin(image: image)
        }, onClose: { [weak window] in window?.performClose(nil) }))
        window.makeKeyAndOrderFront(nil)
        NSRunningApplication.current.activate(options: [])
    }

    private func showLongScreenshot(_ item: LongScreenshotSelection?) {
        guard let item else { return }
        showCollageWorkspace(images: item.images, initialMode: .longScreenshot, tag: item.tag)
    }

    private func showCollage(_ item: CollageSelection?) {
        guard let item else { return }
        showCollageWorkspace(images: item.images, initialMode: .savedCollageMode, tag: item.tag)
    }

    private func showCollageWorkspace(images: [CGImage], initialMode: CollageWorkspaceMode, tag: AssetTag?) {
        if longScreenshotWindow != nil {
            bringCollageWorkspaceForward()
            return
        }
        let window = EscapeClosingWindow(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 760))
        window.title = L("Clipato · 拼图工作台")
        window.contentMinSize = CGSize(width: 860, height: 620)
        window.backgroundColor = NSColor(Palette.background)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: CollageView(images: images, initialMode: initialMode, initialTag: tag,
                                                                onSave: model.saveCollage, onCopy: model.copyImage,
                                                                onChange: model.markCollageChanged,
                                                                onClose: { [weak window] in window?.performClose(nil) })
            .environment(\.consoleFontScale, 1)
            .font(.system(size: 13)))
        longScreenshotWindow = window
        window.center()
        // Make the workbench main/key before activation, so the console is not the activation target.
        window.makeKeyAndOrderFront(nil)
        NSRunningApplication.current.activate(options: [])
        updateShortcutMenuItems()
    }

    private func bringCollageWorkspaceForward() {
        guard let window = longScreenshotWindow else { return }
        window.makeKeyAndOrderFront(nil)
        NSRunningApplication.current.activate(options: [])
    }

    private func presentError(_ message: String) {
        model.errorMessage = nil
        isPresentingError = true
        defer { isPresentingError = false }
        let alert = NSAlert()
        alert.messageText = L("操作未完成")
        alert.informativeText = message
        alert.addButton(withTitle: L("知道了"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func presentUpdateFailure(_ message: String) {
        isPresentingError = true
        defer { isPresentingError = false }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("无法检查更新")
        alert.informativeText = L("无法访问 GitHub 更新信息，请前往 Clipato 仓库查看最新版本并手动更新。") + "\n\n" + message
        alert.addButton(withTitle: L("前往仓库"))
        alert.addButton(withTitle: L("稍后"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { model.openUpdateRepository() }
    }

    private func presentPrivateGIFSave(at source: URL) {
        guard model.pendingPrivateGIFURL == source else { return }
        isPresentingError = true
        defer { isPresentingError = false }
        while model.pendingPrivateGIFURL == source {
            let panel = NSSavePanel()
            panel.title = L("GIF 超过剪贴板上限，请手动另存")
            panel.message = L("隐私模式不会保存到保管箱。请选择另存位置；取消后将删除本次临时录制。")
            panel.allowedContentTypes = [.gif]
            panel.nameFieldStringValue = L("录屏") + ".gif"
            panel.isExtensionHidden = false
            panel.prompt = L("保存")
            NSApp.activate(ignoringOtherApps: true)
            guard SavePanelDirectory.runModal(panel) == .OK else {
                do { try model.discardGIFRecording() }
                catch { model.errorMessage = error.localizedDescription }
                return
            }
            do {
                guard let output = panel.url else { throw CocoaError(.fileWriteInvalidFileName) }
                SavePanelDirectory.rememberFile(output)
                try model.savePrivateGIF(to: output)
                return
            } catch {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = L("GIF 另存失败")
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: L("重新选择位置"))
                alert.addButton(withTitle: L("放弃"))
                if alert.runModal() == .alertFirstButtonReturn { continue }
                do { try model.discardGIFRecording() }
                catch { model.errorMessage = error.localizedDescription }
                return
            }
        }
    }

    @discardableResult
    private func add(_ title: String, action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func showWindow() {
        showConsoleWindow()
    }

    func showConsoleWindow() {
        let window: NSWindow
        if let mainWindow { window = mainWindow }
        else {
            let console = ConsoleWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 790), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            console.onSpace = { [weak self] in
                guard let self else { return false }
                return self.previewSelectedImage()
            }
            console.onEscape = { [weak self] in self?.model.imageProcessingRoute != nil }
            window = console
            window.title = "Clipato"
            window.titleVisibility = .hidden
            window.backgroundColor = NSColor(Palette.background)
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.minSize = CGSize(width: 1020, height: 700)
            window.center()
            mainWindow = window
        }
        if !(window.contentView is NSHostingView<MainView>) {
            let content = NSHostingView(rootView: MainView(model: model))
            content.safeAreaRegions = []
            window.contentView = content
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Clipato",
            .applicationVersion: AppVersion.number,
            .version: AppVersion.build
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func checkForUpdates() {
        model.section = .general
        showWindow()
        model.checkForUpdates()
    }
    @objc private func captureRegion() { model.capture(region: true) }
    @objc private func captureFixedRegion() { model.captureFixedRegion() }
    @objc private func captureDisplay() { model.capture(region: false) }
    @objc private func pinLatest() { model.pinLatest() }
    @objc private func togglePinnedMousePassthrough() {
        model.screenshots.togglePinnedMousePassthrough()
        updateShortcutMenuItems()
    }
    @objc private func toggleRecording() { model.toggleRecording() }
    @objc private func toggleGIFRecording() { model.toggleGIFRecording() }
    @objc private func toggleRecordingPause() { model.toggleRecordingPause() }
    @objc private func toggleShortcuts() { model.shortcuts.setEnabled(!model.shortcuts.isEnabled) }
    @objc private func clearOperationHistory() {
        model.clearOperationHistory()
        updateRecentImageMenuItem()
    }
    @objc private func showShortcutSettings() {
        let window: NSWindow
        if let shortcutSettingsWindow { window = shortcutSettingsWindow }
        else {
            window = EscapeClosingWindow(contentRect: CGRect(x: 0, y: 0, width: 640, height: 500), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = L("Clipato · 快捷键设置")
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: ShortcutSettingsView(shortcuts: model.shortcuts))
            window.center()
            shortcutSettingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    @objc private func quit() { NSApp.terminate(nil) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !model.clearingLibraryData else { return false }
        if sender === longScreenshotWindow, !model.collageWorkspaceSaved {
            let alert = NSAlert()
            alert.messageText = L("关闭未保存的拼图？")
            alert.informativeText = L("当前拼图尚未导出到保管箱，关闭后会丢弃本次调整。")
            alert.addButton(withTitle: L("继续编辑"))
            alert.addButton(withTitle: L("放弃并关闭"))
            return alert.runModal() == .alertSecondButtonReturn
        }
        if sender === mainWindow {
            guard model.imageProcessingRoute == nil || !model.imageProcessingNavigationBlocked else { return false }
            sender.orderOut(nil)
            model.dismissImageExport()
            model.dismissImageProcessing()
            sender.contentView = nil
            if let library = model.library {
                Task { await library.clearThumbnails() }
            }
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === longScreenshotWindow {
            window.contentView = nil
            longScreenshotWindow = nil
            model.closeCollageWorkspace()
            updateShortcutMenuItems()
        }
        if let window = notification.object as? NSWindow, window === editorWindow {
            window.contentView = nil
            editorWindow = nil
            model.editing = nil
        }
        if let window = notification.object as? NSWindow, window === shortcutSettingsWindow {
            window.contentView = nil
            shortcutSettingsWindow = nil
            model.shortcuts.endRecording()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if model.showsDockIcon { showConsoleWindow() }
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard !isPresentingError, let library = model.library else { return }
        do {
            try library.reloadImages()
            try library.reloadSessions()
            let selected = model.selected.intersection(library.images.map(\.id))
            if selected != model.selected { model.selected = selected }
        } catch { model.errorMessage = L("保管箱刷新失败：\(error.localizedDescription)") }
    }

    func applicationDidResignActive(_ notification: Notification) {
        model.shortcuts.endRecording()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.clearingLibraryData { return .terminateCancel }
        if model.pendingPrivateGIFURL != nil { return .terminateCancel }
        if model.capturing || (model.recordingBusy && !model.selectingRecordingRegion) { return .terminateCancel }
        if model.fixedCaptureRegion != nil {
            model.cancelFixedCapture()
            if model.fixedCaptureRegion != nil { return .terminateCancel }
        }
        if let window = longScreenshotWindow {
            guard windowShouldClose(window) else { return .terminateCancel }
            window.close()
        }
        guard model.selectingRecordingRegion || model.recorder.isRecording || model.isExporting
                || model.hasPendingGIFCompression
                || model.library?.hasPendingStorageWork == true else { return .terminateNow }
        if model.recorder.isRecording { model.recordingBusy = true }
        Task {
            await model.cancelRecordingSelection()
            await model.cancelExportAndWait()
            do {
                if model.recorder.isRecording { try await model.stopRecording() }
                if model.pendingPrivateGIFURL != nil {
                    model.recordingBusy = false
                    sender.reply(toApplicationShouldTerminate: false)
                    return
                }
                await model.library?.cancelStorageWorkAndWait()
                sender.reply(toApplicationShouldTerminate: true)
            } catch {
                model.recordingBusy = false
                model.errorMessage = L("退出前保存录屏失败：\(error.localizedDescription)")
                sender.reply(toApplicationShouldTerminate: false)
            }
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        recordingToast.dismiss()
        model.screenshots.cancelSelection()
        model.recordingOverlay.hide()
        model.fixedCaptureOverlay.hide()
    }
}
