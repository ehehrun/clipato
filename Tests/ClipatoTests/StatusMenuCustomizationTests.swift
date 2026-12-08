import AppKit
import Carbon
import XCTest
@testable import Clipato

@MainActor
final class StatusMenuCustomizationTests: XCTestCase {
    func testOnlyRequiredEntriesRemainAndBothCanBeReordered() async throws {
        let model = try await model()
        let delegate = ClipatoDelegate(model: model)
        let menu = delegate.installStatusMenu()
        for entry in StatusMenuEntry.allCases { model.statusMenuSettings.setVisible(false, for: entry) }
        model.statusMenuSettings.move(.quit, to: 0)
        model.statusMenuSettings.move(.console, to: 1)

        delegate.menuWillOpen(menu)

        XCTAssertEqual(actions(menu), ["quit", "console"])
        XCTAssertEqual(menu.items.count, 2)
        XCTAssertEqual(menu.items[0].action, NSSelectorFromString("quit"))
        XCTAssertEqual(menu.items[1].action, NSSelectorFromString("showWindow"))
        XCTAssertTrue(menu.items.allSatisfy { $0.target === delegate })
    }

    func testSettingsRefreshAnInstalledMenuWithoutOpeningItOrChangingShortcuts() async throws {
        let windowCount = NSApplication.shared.windows.count
        let model = try await model()
        let delegate = ClipatoDelegate(model: model)
        let menu = delegate.installStatusMenu()
        let bindings = model.shortcuts.bindings
        let enabled = model.shortcuts.isEnabled

        model.statusMenuSettings.setVisible(false, for: .captureDisplay)
        model.statusMenuSettings.move(.console, to: 0)

        let expected = model.statusMenuSettings.visibleItems.map(\.rawValue)
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        while actions(menu) != expected, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(actions(menu), expected)
        XCTAssertEqual(model.shortcuts.bindings, bindings)
        XCTAssertEqual(model.shortcuts.isEnabled, enabled)
        XCTAssertEqual(NSApplication.shared.windows.count, windowCount)
        withExtendedLifetime(delegate) {}
    }

    func testRestoringAHiddenCommandPreservesItsCurrentShortcutAndBusyState() async throws {
        let model = try await model()
        let delegate = ClipatoDelegate(model: model)
        let menu = delegate.installStatusMenu()
        model.statusMenuSettings.setVisible(false, for: .captureRegion)
        delegate.menuWillOpen(menu)
        XCTAssertFalse(actions(menu).contains("captureRegion"))
        try model.shortcuts.setShortcut(nil, for: .captureRegion)
        model.capturing = true

        model.statusMenuSettings.setVisible(true, for: .captureRegion)
        delegate.menuWillOpen(menu)

        let item = try XCTUnwrap(menu.items.first { $0.identifier?.rawValue == "captureRegion" })
        XCTAssertEqual(item.title, L("截取区域"))
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.action, NSSelectorFromString("captureRegion"))
        model.capturing = false
        delegate.menuWillOpen(menu)
        XCTAssertTrue(item.isEnabled)
    }

    func testIdlePauseCommandDoesNotLeaveAnEmptySectionBetweenRequiredCommands() async throws {
        let model = try await model()
        let delegate = ClipatoDelegate(model: model)
        for entry in StatusMenuEntry.allCases where !entry.isRequired && entry != .pauseRecording {
            model.statusMenuSettings.setVisible(false, for: entry)
        }
        model.statusMenuSettings.move(.console, to: 0)
        model.statusMenuSettings.move(.pauseRecording, to: 1)

        let menu = delegate.installStatusMenu()

        let visible = menu.items.filter { !$0.isHidden }
        XCTAssertEqual(visible.compactMap { $0.identifier?.rawValue }, ["console", "quit"])
        XCTAssertFalse(visible.contains(where: \.isSeparatorItem))
    }

    func testPauseShortcutIsShownConsistentlyWithoutStartingARecording() async throws {
        let model = try await model()
        let delegate = ClipatoDelegate(model: model)
        let menu = delegate.installStatusMenu()
        let shortcut = try GlobalShortcut(keyCode: UInt32(kVK_F16), modifiers: 0)
        try model.shortcuts.setShortcut(shortcut, for: .pauseRecording)

        delegate.menuWillOpen(menu)

        let pause = try XCTUnwrap(menu.items.first { $0.identifier?.rawValue == "pauseRecording" })
        XCTAssertEqual(pause.title, L("暂停录屏") + "    " + shortcut.displayName)
        XCTAssertEqual(StatusMenuEntry.pauseRecording.menuTitle(for: model), pause.title)
        XCTAssertEqual(pause.action, NSSelectorFromString("toggleRecordingPause"))
        XCTAssertTrue(pause.isHidden)
        XCTAssertFalse(pause.isEnabled)
        model.toggleRecordingPause()
        XCTAssertFalse(model.recorder.isRecording)
    }

    func testEditorTitlesAndCheckmarksFollowTheSameLiveValuesAsTheInstalledMenu() async throws {
        let model = try await model()
        let delegate = ClipatoDelegate(model: model)
        let menu = delegate.installStatusMenu()
        try model.shortcuts.setShortcut(nil, for: .captureRegion)
        model.selectingRecordingRegion = true
        model.shortcuts.setEnabled(false)

        delegate.menuWillOpen(menu)

        let capture = try XCTUnwrap(menu.items.first { $0.identifier?.rawValue == "captureRegion" })
        XCTAssertEqual(capture.title, L("截取区域"))
        XCTAssertEqual(StatusMenuEntry.captureRegion.menuTitle(for: model), L("截取区域"))
        let recording = try XCTUnwrap(menu.items.first { $0.identifier?.rawValue == "toggleRecording" })
        XCTAssertEqual(recording.title, L("正在框选录屏区域…"))
        XCTAssertEqual(StatusMenuEntry.toggleRecording.menuTitle(for: model), L("正在框选录屏区域…"))
        let gif = try XCTUnwrap(menu.items.first { $0.identifier?.rawValue == "toggleGIFRecording" })
        XCTAssertEqual(gif.title, L("录制 GIF") + "    F3")
        XCTAssertEqual(StatusMenuEntry.toggleGIFRecording.menuTitle(for: model), gif.title)
        let disabled = try XCTUnwrap(menu.items.first { $0.identifier?.rawValue == "toggleShortcuts" })
        XCTAssertEqual(disabled.state, .on)
        XCTAssertTrue(StatusMenuEntry.toggleShortcuts.isChecked(in: model))
        XCTAssertFalse(StatusMenuEntry.pauseRecording.isMenuVisible(in: model))
        XCTAssertTrue(StatusMenuEntry.console.isMenuVisible(in: model))
        withExtendedLifetime(delegate) {}
    }

    func testEditorAndMenuShareDisabledStatesWithoutDisablingVisibilityControls() async throws {
        let windowCount = NSApplication.shared.windows.count
        let model = try await model()
        let delegate = ClipatoDelegate(model: model)
        let menu = delegate.installStatusMenu()
        XCTAssertFalse(model.canPinLatestImage)
        XCTAssertFalse(StatusMenuEntry.pinLatest.isEnabled(in: model))
        XCTAssertFalse(StatusMenuEntry.togglePinnedMousePassthrough.isEnabled(in: model))
        XCTAssertTrue(StatusMenuEntry.fixedCapture.isEnabled(in: model))

        model.capturing = true
        delegate.menuWillOpen(menu)
        for entry in [StatusMenuEntry.captureRegion, .captureDisplay, .toggleGIFRecording] {
            let item = try XCTUnwrap(menu.items.first { $0.identifier?.rawValue == entry.id })
            XCTAssertFalse(item.isEnabled)
            XCTAssertFalse(entry.isEnabled(in: model))
        }
        model.recordingBusy = true
        delegate.menuWillOpen(menu)
        XCTAssertFalse(StatusMenuEntry.toggleRecording.isEnabled(in: model))
        XCTAssertFalse(StatusMenuEntry.fixedCapture.isEnabled(in: model))
        XCTAssertTrue(StatusMenuEntry.console.isEnabled(in: model))
        XCTAssertTrue(StatusMenuEntry.quit.isEnabled(in: model))

        model.statusMenuSettings.setVisible(false, for: .captureRegion)
        model.statusMenuSettings.setVisible(true, for: .captureRegion)
        XCTAssertTrue(model.statusMenuSettings.isVisible(.captureRegion))
        model.capturing = false
        model.recordingBusy = false
        delegate.menuWillOpen(menu)
        let restored = try XCTUnwrap(menu.items.first { $0.identifier?.rawValue == "captureRegion" })
        XCTAssertTrue(restored.isEnabled)
        XCTAssertTrue(StatusMenuEntry.captureRegion.isEnabled(in: model))
        XCTAssertEqual(NSApplication.shared.windows.count, windowCount)
        withExtendedLifetime(delegate) {}
    }

    private func actions(_ menu: NSMenu) -> [String] { menu.items.compactMap { $0.identifier?.rawValue } }

    private func model() async throws -> AppModel {
        _ = NSApplication.shared
        let name = "Clipato.StatusMenuCustomizationTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let model = AppModel(root: root, shortcuts: ShortcutManager(defaults: defaults), defaults: defaults)
        let library = try XCTUnwrap(model.library)
        await library.cancelStorageWorkAndWait()
        addTeardownBlock {
            await library.cancelStorageWorkAndWait()
            try XCTUnwrap(UserDefaults(suiteName: name)).removePersistentDomain(forName: name)
            try FileManager.default.removeItem(at: root)
        }
        return model
    }
}
