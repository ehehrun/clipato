import Foundation
import XCTest
@testable import Clipato

@MainActor
final class StatusMenuSettingsTests: XCTestCase {
    func testDefaultMenuRetainsItsExistingCommandsAndOrder() throws {
        let settings = StatusMenuSettings(defaults: try defaults())

        XCTAssertEqual(settings.order.map(\.rawValue), [
            "captureRegion", "fixedCapture", "captureDisplay", "pinLatest", "togglePinnedMousePassthrough",
            "toggleRecording", "toggleGIFRecording", "pauseRecording", "shortcutSettings", "toggleShortcuts",
            "clearOperationHistory", "console", "quit",
        ])
        XCTAssertEqual(settings.visibleItems, settings.order)
        XCTAssertEqual(Set(settings.order.filter(\.isRequired)), [.console, .quit])
    }

    func testVisibilityChangesPersistWithoutChangingOrder() throws {
        let defaults = try defaults()
        let settings = StatusMenuSettings(defaults: defaults)
        let originalOrder = settings.order

        settings.setVisible(false, for: .toggleGIFRecording)
        settings.setVisible(false, for: .pauseRecording)

        let reopened = StatusMenuSettings(defaults: defaults)
        XCTAssertEqual(reopened.order, originalOrder)
        XCTAssertFalse(reopened.isVisible(.toggleGIFRecording))
        XCTAssertFalse(reopened.isVisible(.pauseRecording))
        XCTAssertTrue(reopened.isVisible(.console))
        reopened.setVisible(true, for: .toggleGIFRecording)
        XCTAssertTrue(StatusMenuSettings(defaults: defaults).isVisible(.toggleGIFRecording))
    }

    func testRequiredEntriesCannotBeHiddenThroughControlsOrStoredPreferences() throws {
        let defaults = try defaults()
        defaults.set(["console", "quit", "captureDisplay"], forKey: "statusMenuHiddenItems")
        let settings = StatusMenuSettings(defaults: defaults)

        settings.setVisible(false, for: .console)
        settings.setVisible(false, for: .quit)

        XCTAssertEqual(settings.hiddenItems, [.captureDisplay])
        XCTAssertTrue(settings.visibleItems.contains(.console))
        XCTAssertTrue(settings.visibleItems.contains(.quit))
        XCTAssertEqual(StatusMenuSettings(defaults: defaults).hiddenItems, [.captureDisplay])
    }

    func testRequiredEntriesCanMoveToAnyPositionAndRetainTheirOrderAfterRelaunch() throws {
        let defaults = try defaults()
        let settings = StatusMenuSettings(defaults: defaults)
        settings.setVisible(false, for: .captureRegion)

        settings.move(.quit, to: 0)
        settings.move(.console, to: 1)

        let reopened = StatusMenuSettings(defaults: defaults)
        XCTAssertEqual(Array(reopened.order.prefix(2)), [.quit, .console])
        XCTAssertEqual(Array(reopened.visibleItems.prefix(2)), [.quit, .console])
        XCTAssertFalse(reopened.isVisible(.captureRegion))
        XCTAssertEqual(Set(reopened.order).count, 13)
    }

    func testSavedOlderMenuRetainsItsPositionsAndIncludesNewCommandsOnce() throws {
        let defaults = try defaults()
        defaults.set(["quit", "removedCommand", "console", "quit", "captureRegion"], forKey: "statusMenuOrder")

        let settings = StatusMenuSettings(defaults: defaults)

        XCTAssertEqual(Array(settings.order.prefix(3)), [.quit, .console, .captureRegion])
        XCTAssertEqual(settings.order.count, StatusMenuEntry.allCases.count)
        XCTAssertEqual(Set(settings.order), Set(StatusMenuEntry.allCases))
        XCTAssertTrue(settings.order.contains(.toggleGIFRecording))
    }

    func testResetRestoresDefaultVisibilityAndOrderInMemoryAndStorage() throws {
        let defaults = try defaults()
        let settings = StatusMenuSettings(defaults: defaults)
        settings.move(.quit, to: 0)
        settings.setVisible(false, for: .captureDisplay)

        settings.reset()

        XCTAssertEqual(settings.order, StatusMenuEntry.allCases)
        XCTAssertTrue(settings.hiddenItems.isEmpty)
        XCTAssertEqual(settings.visibleItems, StatusMenuSettings(defaults: defaults).visibleItems)
        XCTAssertNil(defaults.object(forKey: "statusMenuOrder"))
        XCTAssertNil(defaults.object(forKey: "statusMenuHiddenItems"))
    }

    func testAppModelUsesTheProvidedPreferenceStoreForMenuCustomization() async throws {
        let defaults = try defaults()
        defaults.set(["quit", "console"], forKey: "statusMenuOrder")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato.StatusMenuSettings.\(UUID())")
        let model = AppModel(root: root, shortcuts: ShortcutManager(defaults: defaults), defaults: defaults)
        let library = try XCTUnwrap(model.library)
        addTeardownBlock {
            await library.cancelStorageWorkAndWait()
            try FileManager.default.removeItem(at: root)
        }

        XCTAssertEqual(Array(model.statusMenuSettings.order.prefix(2)), [.quit, .console])
        model.statusMenuSettings.setVisible(false, for: .pinLatest)
        XCTAssertFalse(StatusMenuSettings(defaults: defaults).isVisible(.pinLatest))
    }

    private func defaults() throws -> UserDefaults {
        let name = "Clipato.StatusMenuSettingsTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }
}
