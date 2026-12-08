import Foundation
import XCTest
@testable import Clipato

@MainActor
final class DockVisibilitySettingsTests: XCTestCase {
    func testDockIconIsHiddenByDefaultWithoutWritingAPreference() async throws {
        let name = "Clipato.DockVisibilitySettingsTests.\(UUID())"
        let defaults = try makeDefaults(named: name)
        XCTAssertNil(defaults.object(forKey: "showsDockIcon"))

        let model = try await makeModel(defaults: defaults)

        XCTAssertFalse(model.showsDockIcon)
        XCTAssertNil(defaults.object(forKey: "showsDockIcon"))
    }

    func testEnablingAndDisablingDockIconPersistsAcrossModelInstances() async throws {
        let name = "Clipato.DockVisibilitySettingsTests.\(UUID())"
        let defaults = try makeDefaults(named: name)
        let model = try await makeModel(defaults: defaults)

        model.showsDockIcon = true

        let reopenedDefaults = try XCTUnwrap(UserDefaults(suiteName: name))
        XCTAssertEqual(reopenedDefaults.object(forKey: "showsDockIcon") as? Bool, true)
        let reopened = try await makeModel(defaults: reopenedDefaults)
        XCTAssertTrue(reopened.showsDockIcon)

        reopened.showsDockIcon = false

        let disabledDefaults = try XCTUnwrap(UserDefaults(suiteName: name))
        XCTAssertEqual(disabledDefaults.object(forKey: "showsDockIcon") as? Bool, false)
        let disabled = try await makeModel(defaults: disabledDefaults)
        XCTAssertFalse(disabled.showsDockIcon)
    }

    func testDockPreferenceIsIsolatedToTheProvidedDefaultsSuite() async throws {
        let firstDefaults = try makeDefaults(named: "Clipato.DockVisibilitySettingsTests.First.\(UUID())")
        let secondDefaults = try makeDefaults(named: "Clipato.DockVisibilitySettingsTests.Second.\(UUID())")
        let first = try await makeModel(defaults: firstDefaults)

        first.showsDockIcon = true

        let second = try await makeModel(defaults: secondDefaults)
        XCTAssertFalse(second.showsDockIcon)
        XCTAssertNil(secondDefaults.object(forKey: "showsDockIcon"))

        second.showsDockIcon = true
        first.showsDockIcon = false

        let reopenedFirst = try await makeModel(defaults: firstDefaults)
        let reopenedSecond = try await makeModel(defaults: secondDefaults)
        XCTAssertFalse(reopenedFirst.showsDockIcon)
        XCTAssertTrue(reopenedSecond.showsDockIcon)
    }

    private func makeDefaults(named name: String) throws -> UserDefaults {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func makeModel(defaults: UserDefaults) async throws -> AppModel {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("Clipato.DockVisibilitySettingsTests.\(UUID())")
        let model = AppModel(root: root, shortcuts: ShortcutManager(defaults: defaults), defaults: defaults)
        let library = try XCTUnwrap(model.library)
        await library.cancelStorageWorkAndWait()
        addTeardownBlock {
            await library.cancelStorageWorkAndWait()
            try FileManager.default.removeItem(at: root)
        }
        return model
    }
}
