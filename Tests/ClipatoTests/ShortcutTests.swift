import AppKit
import Carbon
import XCTest
@testable import Clipato

@MainActor
final class ShortcutTests: XCTestCase {
    func testMenuTrackingDispatchesQueuedCaptureKeysOnceBeforeMenuCloses() throws {
        let manager = try captureShortcutManager()
        var received: [ShortcutAction] = []
        manager.start(actions: [
            .captureRegion: { received.append(.captureRegion) },
            .toggleRecording: { received.append(.toggleRecording) },
            .toggleGIFRecording: { received.append(.toggleGIFRecording) }
        ])
        XCTAssertTrue(manager.errors.isEmpty, "\(manager.errors)")
        let menu = NSMenu()
        let center = NotificationCenter.default
        center.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        center.post(name: NSMenu.didEndTrackingNotification, object: NSMenu())
        XCTAssertTrue(manager.trackingMenu === menu)

        // The three bindings register in ShortcutAction order. Only post to this process's Carbon queue.
        let foreign = try hotKeyEvent(id: 1, signature: 0x54455354)
        defer { ReleaseEvent(foreign) }
        let queue = GetMainEventQueue()
        XCTAssertEqual(PostEventToQueue(queue, foreign, EventPriority(kEventPriorityStandard)), noErr)
        // An obsolete ID ahead of the live registrations must not block the rest of the queue.
        for id: UInt32 in [42, 1, 2, 3] {
            let event = try hotKeyEvent(id: id)
            defer { ReleaseEvent(event) }
            XCTAssertEqual(PostEventToQueue(queue, event, EventPriority(kEventPriorityStandard)), noErr)
        }
        RunLoop.main.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 0.03))
        XCTAssertEqual(received, [.captureRegion, .toggleRecording, .toggleGIFRecording])
        XCTAssertEqual(RemoveEventFromQueue(queue, foreign), noErr)
        center.post(name: NSMenu.didEndTrackingNotification, object: menu)
        XCTAssertNil(manager.trackingMenu)
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.03))
        XCTAssertEqual(received.count, 3)
    }

    func testDispatcherWorksWithoutLocalMenuAndDisablingCancelsPendingAction() throws {
        let manager = try captureShortcutManager()
        var received = 0
        manager.start(actions: [.captureRegion: { received += 1 }])
        XCTAssertTrue(manager.errors.isEmpty, "\(manager.errors)")
        let event = try hotKeyEvent(id: 1)
        defer { ReleaseEvent(event) }
        for mode in [RunLoop.Mode.default, .eventTracking] {
            let previous = received
            XCTAssertEqual(SendEventToEventTarget(event, GetEventDispatcherTarget()), noErr)
            RunLoop.main.run(mode: mode, before: Date(timeIntervalSinceNow: 0.03))
            XCTAssertEqual(received, previous + 1)
        }
        XCTAssertEqual(SendEventToEventTarget(event, GetEventDispatcherTarget()), noErr)
        manager.setEnabled(false)
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.03))
        XCTAssertEqual(received, 2)
    }

    private func captureShortcutManager() throws -> ShortcutManager {
        _ = NSApplication.shared
        let defaults = isolatedDefaults()
        let modifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        let bindings: [ShortcutAction: GlobalShortcut] = [
            .captureRegion: try GlobalShortcut(keyCode: UInt32(kVK_F18), modifiers: modifiers),
            .toggleRecording: try GlobalShortcut(keyCode: UInt32(kVK_F19), modifiers: modifiers),
            .toggleGIFRecording: try GlobalShortcut(keyCode: UInt32(kVK_F20), modifiers: modifiers)
        ]
        defaults.set(try JSONEncoder().encode(bindings), forKey: "FrameVault.shortcuts")
        defaults.set(true, forKey: "FrameVault.fixedCaptureShortcutAdded")
        defaults.set(true, forKey: "FrameVault.gifRecordingShortcutMigrated")
        return ShortcutManager(defaults: defaults)
    }

    private func hotKeyEvent(id: UInt32, signature: OSType = 0x46565348) throws -> EventRef {
        var event: EventRef?
        XCTAssertEqual(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                                   GetCurrentEventTime(), 0, &event), noErr)
        let result = try XCTUnwrap(event)
        var identifier = EventHotKeyID(signature: signature, id: id)
        XCTAssertEqual(SetEventParameter(result, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                         MemoryLayout<EventHotKeyID>.size, &identifier), noErr)
        return result
    }

    func testFirstLaunchDefaultsDoNotRegisterGlobalKeys() throws {
        let defaults = isolatedDefaults()
        let manager = ShortcutManager(defaults: defaults)
        XCTAssertEqual(manager.bindings[.captureRegion]?.displayName, "F1")
        XCTAssertEqual(manager.bindings[.pinLatest]?.displayName, "F2")
        XCTAssertEqual(manager.bindings[.toggleGIFRecording]?.displayName, "F3")
        XCTAssertNil(manager.bindings[.toggleRecording])
        XCTAssertEqual(manager.bindings[.fixedCapture]?.displayName, "F4")
        XCTAssertEqual(manager.bindings[.togglePinnedMousePassthrough]?.displayName, "F5")
        XCTAssertNil(manager.bindings[.captureDisplay])
        XCTAssertNil(manager.bindings[.pauseRecording])
        XCTAssertTrue(manager.isEnabled)
        XCTAssertTrue(manager.errors.isEmpty)
        XCTAssertNil(defaults.data(forKey: "FrameVault.shortcuts"))
    }

    func testClearedBindingsStayClearedAcrossRestartIncludingEmptyDictionary() throws {
        let defaults = isolatedDefaults()
        let manager = ShortcutManager(defaults: defaults)
        try manager.setShortcut(nil, for: .captureRegion)
        let restarted = ShortcutManager(defaults: defaults)
        XCTAssertNil(restarted.bindings[.captureRegion])
        XCTAssertEqual(restarted.bindings[.pinLatest]?.displayName, "F2")
        for action in ShortcutAction.allCases { try manager.setShortcut(nil, for: action) }
        XCTAssertNotNil(defaults.data(forKey: "FrameVault.shortcuts"))
        XCTAssertTrue(ShortcutManager(defaults: defaults).bindings.isEmpty)
    }

    func testDuplicateModificationPreservesPreviousBindingAndPersistence() throws {
        let defaults = isolatedDefaults()
        let manager = ShortcutManager(defaults: defaults)
        let before = manager.bindings
        XCTAssertThrowsError(try manager.setShortcut(before[.captureRegion], for: .pinLatest)) { error in
            XCTAssertEqual(error.localizedDescription, L("\(before[.captureRegion]!.displayName) 已用于「\(ShortcutAction.captureRegion.title)」，请使用不同快捷键。"))
        }
        XCTAssertEqual(manager.bindings, before)
        XCTAssertTrue(manager.errors.isEmpty)
        XCTAssertEqual(ShortcutManager(defaults: defaults).bindings, before)
    }

    func testPersistenceKeepsOnlyNativeKeyFieldsAndRecreatesDisplayName() throws {
        let defaults = isolatedDefaults()
        let manager = ShortcutManager(defaults: defaults)
        let shortcut = try GlobalShortcut(keyCode: UInt32(kVK_F18), modifiers: UInt32(cmdKey | controlKey))
        try manager.setShortcut(shortcut, for: .captureDisplay)
        let data = try XCTUnwrap(defaults.data(forKey: "FrameVault.shortcuts"))
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("displayName"))
        XCTAssertTrue(json.contains("keyCode"))
        XCTAssertTrue(json.contains("modifiers"))
        let restarted = ShortcutManager(defaults: defaults)
        XCTAssertEqual(restarted.bindings[.captureDisplay], shortcut)
        XCTAssertEqual(restarted.bindings[.captureDisplay]?.displayName, "⌃⌘F18")
    }

    func testDisabledStateSurvivesEditingAndRestartAndRestoreDefaults() throws {
        let defaults = isolatedDefaults()
        let manager = ShortcutManager(defaults: defaults)
        manager.setEnabled(false)
        manager.beginRecording(.captureRegion)
        XCTAssertEqual(manager.recordingAction, .captureRegion)
        try manager.setShortcut(try GlobalShortcut(keyCode: UInt32(kVK_F20), modifiers: 0), for: .captureRegion)
        manager.endRecording()
        XCTAssertFalse(manager.isEnabled)
        XCTAssertNil(manager.recordingAction)
        XCTAssertEqual(ShortcutManager(defaults: defaults).bindings[.captureRegion]?.displayName, "F20")
        XCTAssertFalse(ShortcutManager(defaults: defaults).isEnabled)
        try manager.restoreDefaults()
        XCTAssertFalse(manager.isEnabled)
        XCTAssertEqual(manager.bindings[.captureRegion]?.displayName, "F1")
        XCTAssertEqual(manager.bindings[.toggleGIFRecording]?.displayName, "F3")
        XCTAssertNil(manager.bindings[.toggleRecording])
        XCTAssertEqual(manager.bindings[.togglePinnedMousePassthrough]?.displayName, "F5")
        XCTAssertNil(manager.bindings[.captureDisplay])
    }

    func testSavedBindingsDoNotAcquireOrStealTheNewPassthroughShortcut() throws {
        let defaults = isolatedDefaults()
        let original = [ShortcutAction.captureRegion: try GlobalShortcut(keyCode: UInt32(kVK_F5), modifiers: 0)]
        let data = try JSONEncoder().encode(original)
        defaults.set(data, forKey: "FrameVault.shortcuts")
        defaults.set(true, forKey: "FrameVault.fixedCaptureShortcutAdded")

        let manager = ShortcutManager(defaults: defaults)

        XCTAssertEqual(manager.bindings, original)
        XCTAssertNil(manager.bindings[.togglePinnedMousePassthrough])
        XCTAssertEqual(defaults.data(forKey: "FrameVault.shortcuts"), data)
        XCTAssertTrue(manager.errors.isEmpty)
    }

    func testPassthroughBindingCanBeCustomizedAndClearedWithoutChangingOtherBindings() throws {
        let defaults = isolatedDefaults()
        let manager = ShortcutManager(defaults: defaults)
        let previous = manager.bindings
        XCTAssertThrowsError(try manager.setShortcut(previous[.captureRegion], for: .togglePinnedMousePassthrough))
        XCTAssertEqual(manager.bindings, previous)
        let custom = try GlobalShortcut(keyCode: UInt32(kVK_F19), modifiers: UInt32(optionKey))

        try manager.setShortcut(custom, for: .togglePinnedMousePassthrough)
        XCTAssertEqual(ShortcutManager(defaults: defaults).bindings[.togglePinnedMousePassthrough], custom)
        try manager.setShortcut(nil, for: .togglePinnedMousePassthrough)
        let restarted = ShortcutManager(defaults: defaults)
        XCTAssertNil(restarted.bindings[.togglePinnedMousePassthrough])
        XCTAssertEqual(restarted.bindings, previous.filter { $0.key != .togglePinnedMousePassthrough })
    }

    func testPauseRecordingCanBeAssignedWithoutChangingExistingBindingsAndRestoresToUnbound() throws {
        let defaults = isolatedDefaults()
        let manager = ShortcutManager(defaults: defaults)
        let original = manager.bindings
        let shortcut = try GlobalShortcut(keyCode: UInt32(kVK_F16), modifiers: UInt32(controlKey))

        try manager.setShortcut(shortcut, for: .pauseRecording)

        let reopened = ShortcutManager(defaults: defaults)
        XCTAssertEqual(reopened.bindings[.pauseRecording], shortcut)
        XCTAssertEqual(reopened.bindings.filter { $0.key != .pauseRecording }, original)
        XCTAssertThrowsError(try reopened.setShortcut(shortcut, for: .toggleGIFRecording))
        XCTAssertEqual(ShortcutManager(defaults: defaults).bindings, reopened.bindings)
        try reopened.restoreDefaults()
        XCTAssertNil(reopened.bindings[.pauseRecording])
        XCTAssertEqual(reopened.bindings, original)
    }

    func testMalformedAndDuplicateStoredBindingsAreReportedWithoutDefaults() throws {
        for data in [Data("broken".utf8), try JSONEncoder().encode([
            ShortcutAction.captureRegion: GlobalShortcut(keyCode: UInt32(kVK_F1), modifiers: 0),
            ShortcutAction.pinLatest: GlobalShortcut(keyCode: UInt32(kVK_F1), modifiers: 0)
        ])] {
            let defaults = isolatedDefaults()
            defaults.set(data, forKey: "FrameVault.shortcuts")
            let manager = ShortcutManager(defaults: defaults)
            XCTAssertTrue(manager.bindings.isEmpty)
            XCTAssertEqual(manager.errors.count, ShortcutAction.allCases.count)
            XCTAssertTrue(manager.errors.values.allSatisfy { $0.hasPrefix(L("读取快捷键失败：\("")")) })
            XCTAssertEqual(defaults.data(forKey: "FrameVault.shortcuts"), data)
        }
    }

    func testFunctionEventIgnoresFnAndMapsOnlyFourPrimaryModifiers() throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [.function, .capsLock, .numericPad, .command, .option, .control, .shift],
            timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: UInt16(kVK_F4)))
        let shortcut = try GlobalShortcut.from(event: event)
        XCTAssertEqual(shortcut.modifiers, UInt32(cmdKey | optionKey | controlKey | shiftKey))
        XCTAssertEqual(shortcut.displayName, "⌃⌥⇧⌘F4")
        let bareFunction = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [.function], timestamp: 0, windowNumber: 0, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(kVK_F1)))
        XCTAssertEqual(try GlobalShortcut.from(event: bareFunction).displayName, "F1")
    }

    func testBareCharacterModifierOnlyAndInvalidCodesAreRejected() throws {
        XCTAssertThrowsError(try GlobalShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: 0))
        XCTAssertThrowsError(try GlobalShortcut(keyCode: UInt32(kVK_Command), modifiers: UInt32(cmdKey)))
        XCTAssertThrowsError(try GlobalShortcut(keyCode: 128, modifiers: UInt32(cmdKey)))
        XCTAssertThrowsError(try GlobalShortcut(keyCode: UInt32(kVK_F1), modifiers: UInt32(alphaLock)))
        let shortcut = try GlobalShortcut(keyCode: UInt32(kVK_LeftArrow), modifiers: UInt32(cmdKey))
        XCTAssertEqual(shortcut.displayName, "⌘←")
    }

    func testDecodeRevalidatesNativeFieldsAndIgnoresObsoleteDisplayLabel() throws {
        let data = Data("{\"keyCode\":122,\"modifiers\":0,\"displayName\":\"wrong\"}".utf8)
        let shortcut = try JSONDecoder().decode(GlobalShortcut.self, from: data)
        XCTAssertEqual(shortcut.displayName, "F1")
        XCTAssertEqual(shortcut, try GlobalShortcut(keyCode: UInt32(kVK_F1), modifiers: 0))
        XCTAssertThrowsError(try JSONDecoder().decode(GlobalShortcut.self,
            from: Data("{\"keyCode\":0,\"modifiers\":0}".utf8)))
    }

    func testRejectedDraftDoesNotReplaceActualRegistrationErrors() throws {
        let manager = ShortcutManager(defaults: isolatedDefaults())
        manager.beginRecording(.captureDisplay)
        XCTAssertThrowsError(try manager.setShortcut(manager.bindings[.captureRegion], for: .captureDisplay))
        XCTAssertNil(manager.errors[.captureDisplay])
        manager.endRecording()
        XCTAssertNil(manager.errors[.captureDisplay])
        XCTAssertNil(manager.bindings[.captureDisplay])

        let defaults = isolatedDefaults()
        defaults.set(Data("broken".utf8), forKey: "FrameVault.shortcuts")
        let corrupted = ShortcutManager(defaults: defaults)
        let errors = corrupted.errors
        corrupted.beginRecording(.captureRegion)
        corrupted.endRecording()
        XCTAssertEqual(corrupted.errors, errors)
    }

    func testFixedCaptureMigrationPreservesExistingBindingsAndClearedChoice() throws {
        let defaults = isolatedDefaults()
        let original = [ShortcutAction.captureRegion: try GlobalShortcut(keyCode: UInt32(kVK_F9), modifiers: 0)]
        defaults.set(try JSONEncoder().encode(original), forKey: "FrameVault.shortcuts")
        let manager = ShortcutManager(defaults: defaults)
        XCTAssertEqual(manager.bindings[.captureRegion], original[.captureRegion])
        XCTAssertEqual(manager.bindings[.fixedCapture]?.displayName, "F4")
        try manager.setShortcut(nil, for: .fixedCapture)
        XCTAssertNil(ShortcutManager(defaults: defaults).bindings[.fixedCapture])
    }

    func testFixedCaptureMigrationDoesNotStealF4FromExistingAction() throws {
        let defaults = isolatedDefaults()
        let original = [ShortcutAction.captureRegion: try GlobalShortcut(keyCode: UInt32(kVK_F4), modifiers: 0)]
        defaults.set(try JSONEncoder().encode(original), forKey: "FrameVault.shortcuts")
        XCTAssertEqual(ShortcutManager(defaults: defaults).bindings, original)
        XCTAssertTrue(ShortcutManager(defaults: defaults).errors.isEmpty)
    }

    func testGIFMigrationMovesThePreviousRecordingShortcutToF3OnceWithoutEnablingShortcuts() throws {
        let defaults = isolatedDefaults()
        let original = [
            ShortcutAction.captureRegion: try GlobalShortcut(keyCode: UInt32(kVK_F1), modifiers: 0),
            .pinLatest: try GlobalShortcut(keyCode: UInt32(kVK_F2), modifiers: 0),
            .toggleRecording: try GlobalShortcut(keyCode: UInt32(kVK_F3), modifiers: 0),
        ]
        defaults.set(try JSONEncoder().encode(original), forKey: "FrameVault.shortcuts")
        defaults.set(true, forKey: "FrameVault.fixedCaptureShortcutAdded")
        defaults.set(false, forKey: "FrameVault.shortcutsEnabled")

        let manager = ShortcutManager(defaults: defaults)

        XCTAssertNil(manager.bindings[.toggleRecording])
        XCTAssertEqual(manager.bindings[.toggleGIFRecording], original[.toggleRecording])
        XCTAssertEqual(manager.bindings[.captureRegion], original[.captureRegion])
        XCTAssertEqual(manager.bindings[.pinLatest], original[.pinLatest])
        XCTAssertFalse(manager.isEnabled)
        XCTAssertTrue(manager.errors.isEmpty)
        let stored = try JSONDecoder().decode([ShortcutAction: GlobalShortcut].self,
            from: try XCTUnwrap(defaults.data(forKey: "FrameVault.shortcuts")))
        XCTAssertEqual(stored, manager.bindings)

        let customGIF = try GlobalShortcut(keyCode: UInt32(kVK_F19), modifiers: UInt32(optionKey))
        let customRegion = try GlobalShortcut(keyCode: UInt32(kVK_F18), modifiers: UInt32(controlKey))
        try manager.setShortcut(customGIF, for: .toggleGIFRecording)
        try manager.setShortcut(customRegion, for: .toggleRecording)
        let reopened = ShortcutManager(defaults: defaults)
        XCTAssertEqual(reopened.bindings[.toggleGIFRecording], customGIF)
        XCTAssertEqual(reopened.bindings[.toggleRecording], customRegion)
        XCTAssertFalse(reopened.isEnabled)
    }

    func testGIFMigrationRemovesCustomRegionBindingWithoutReplacingAnExistingGIFBinding() throws {
        let defaults = isolatedDefaults()
        let original = [
            ShortcutAction.toggleRecording: try GlobalShortcut(keyCode: UInt32(kVK_F8), modifiers: UInt32(cmdKey)),
            .toggleGIFRecording: try GlobalShortcut(keyCode: UInt32(kVK_F12), modifiers: UInt32(optionKey)),
            .captureRegion: try GlobalShortcut(keyCode: UInt32(kVK_F1), modifiers: 0),
        ]
        defaults.set(try JSONEncoder().encode(original), forKey: "FrameVault.shortcuts")
        defaults.set(true, forKey: "FrameVault.fixedCaptureShortcutAdded")

        let manager = ShortcutManager(defaults: defaults)

        XCTAssertEqual(manager.bindings, original.filter { $0.key != .toggleRecording })
        XCTAssertEqual(ShortcutManager(defaults: defaults).bindings, manager.bindings)
        XCTAssertTrue(manager.errors.isEmpty)
    }

    func testGIFMigrationDoesNotStealF3FromAnotherAction() throws {
        let defaults = isolatedDefaults()
        let original = [
            ShortcutAction.toggleRecording: try GlobalShortcut(keyCode: UInt32(kVK_F8), modifiers: 0),
            .captureDisplay: try GlobalShortcut(keyCode: UInt32(kVK_F3), modifiers: 0),
        ]
        defaults.set(try JSONEncoder().encode(original), forKey: "FrameVault.shortcuts")
        defaults.set(true, forKey: "FrameVault.fixedCaptureShortcutAdded")

        let manager = ShortcutManager(defaults: defaults)

        XCTAssertNil(manager.bindings[.toggleRecording])
        XCTAssertNil(manager.bindings[.toggleGIFRecording])
        XCTAssertEqual(manager.bindings[.captureDisplay], original[.captureDisplay])
        XCTAssertTrue(manager.errors.isEmpty)
    }

    func testGIFMigrationPreservesEmptyAndAlreadyClearedRecordingConfigurations() throws {
        let configurations: [[ShortcutAction: GlobalShortcut]] = [[:], [
            .captureRegion: try GlobalShortcut(keyCode: UInt32(kVK_F1), modifiers: 0),
        ]]
        for original in configurations {
            let defaults = isolatedDefaults()
            let data = try JSONEncoder().encode(original)
            defaults.set(data, forKey: "FrameVault.shortcuts")
            defaults.set(true, forKey: "FrameVault.fixedCaptureShortcutAdded")

            let manager = ShortcutManager(defaults: defaults)

            XCTAssertEqual(manager.bindings, original)
            XCTAssertNil(manager.bindings[.toggleGIFRecording])
            XCTAssertEqual(defaults.data(forKey: "FrameVault.shortcuts"), data)
            XCTAssertEqual(ShortcutManager(defaults: defaults).bindings, original)
        }
    }

    func testFailedShortcutReadDoesNotPreventGIFMigrationAfterTheConfigurationIsRepaired() throws {
        let defaults = isolatedDefaults()
        defaults.set(Data("broken".utf8), forKey: "FrameVault.shortcuts")
        defaults.set(true, forKey: "FrameVault.fixedCaptureShortcutAdded")
        let corrupted = ShortcutManager(defaults: defaults)
        XCTAssertTrue(corrupted.bindings.isEmpty)
        XCTAssertFalse(defaults.bool(forKey: "FrameVault.gifRecordingShortcutMigrated"))
        let original = [ShortcutAction.toggleRecording: try GlobalShortcut(keyCode: UInt32(kVK_F3), modifiers: 0)]
        defaults.set(try JSONEncoder().encode(original), forKey: "FrameVault.shortcuts")

        let repaired = ShortcutManager(defaults: defaults)

        XCTAssertNil(repaired.bindings[.toggleRecording])
        XCTAssertEqual(repaired.bindings[.toggleGIFRecording], original[.toggleRecording])
        XCTAssertTrue(defaults.bool(forKey: "FrameVault.gifRecordingShortcutMigrated"))
        XCTAssertTrue(repaired.errors.isEmpty)
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "Clipato.ShortcutTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }
}
