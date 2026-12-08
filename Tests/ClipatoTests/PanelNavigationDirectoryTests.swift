import Foundation
import XCTest
@testable import Clipato

@MainActor
final class PanelNavigationDirectoryTests: XCTestCase {
    func testBrowsingARealFolderPersistsWithoutConfirmingASave() throws {
        let (name, defaults) = try makeDefaults()
        let directory = try makeDirectory(named: "截图 保存 Export Folder")
        let navigation = SavePanelDirectory.Navigation(defaults: defaults, key: "savePanel.lastDirectory")

        navigation.panel(NSObject(), didChangeToDirectoryURL: directory)

        let reopened = try XCTUnwrap(UserDefaults(suiteName: name))
        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastDirectory(defaults: reopened)).path, directory.path)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    func testHomeDirectoryUsesNativeTildeStorageAndRestoresItsAbsoluteFileURL() throws {
        let (name, defaults) = try makeDefaults()
        let directory = FileManager.default.homeDirectoryForCurrentUser
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
        let navigation = SavePanelDirectory.Navigation(defaults: defaults, key: "savePanel.lastDirectory")

        navigation.panel(NSObject(), didChangeToDirectoryURL: directory)

        let stored = try XCTUnwrap(defaults.string(forKey: "savePanel.lastDirectory"))
        XCTAssertTrue(stored.hasPrefix("~"), "NSUserDefaults stores home-relative file URLs with a tilde")
        let reopened = try XCTUnwrap(UserDefaults(suiteName: name))
        let restored = try XCTUnwrap(SavePanelDirectory.lastDirectory(defaults: reopened))
        XCTAssertTrue(restored.isFileURL)
        XCTAssertEqual(restored.path, directory.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: restored.path))
    }

    func testNilAndNonFileLocationsDoNotReplaceTheLastFilesystemDirectory() throws {
        let (_, defaults) = try makeDefaults()
        let directory = try makeDirectory(named: "录屏 输出")
        let navigation = SavePanelDirectory.Navigation(defaults: defaults, key: "savePanel.lastDirectory")
        let sender = NSObject()
        navigation.panel(sender, didChangeToDirectoryURL: directory)

        navigation.panel(sender, didChangeToDirectoryURL: nil)
        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastDirectory(defaults: defaults)).path, directory.path)
        navigation.panel(sender, didChangeToDirectoryURL: try XCTUnwrap(URL(string: "https://example.invalid/")))

        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastDirectory(defaults: defaults)).path, directory.path)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    func testInputTrackersShareTheirLatestDirectoryWithoutOverwritingTheOutputDirectory() throws {
        let (name, defaults) = try makeDefaults()
        let output = try makeDirectory(named: "导出 图片")
        let firstInput = try makeDirectory(named: "来源 第一批")
        let secondInput = try makeDirectory(named: "来源 第二批 With Spaces")
        let saving = SavePanelDirectory.Navigation(defaults: defaults, key: "savePanel.lastDirectory")
        let importing = SavePanelDirectory.Navigation(defaults: defaults, key: "openPanel.lastDirectory")
        saving.panel(NSObject(), didChangeToDirectoryURL: output)
        importing.panel(NSObject(), didChangeToDirectoryURL: firstInput)

        let reopened = try XCTUnwrap(UserDefaults(suiteName: name))
        let addingImages = SavePanelDirectory.Navigation(defaults: reopened, key: "openPanel.lastDirectory")
        addingImages.panel(NSObject(), didChangeToDirectoryURL: secondInput)

        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastInputDirectory(defaults: defaults)).path, secondInput.path)
        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastInputDirectory(defaults: reopened)).path, secondInput.path)
        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastDirectory(defaults: defaults)).path, output.path)
        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastDirectory(defaults: reopened)).path, output.path)
    }

    func testLaterOutputNavigationWinsAcrossTrackersAndDefaultsInstances() throws {
        let (name, defaults) = try makeDefaults()
        let screenshotDirectory = try makeDirectory(named: "截图 导出")
        let gifDirectory = try makeDirectory(named: "GIF 压缩副本")
        let screenshot = SavePanelDirectory.Navigation(defaults: defaults, key: "savePanel.lastDirectory")
        screenshot.panel(NSObject(), didChangeToDirectoryURL: screenshotDirectory)
        let reopened = try XCTUnwrap(UserDefaults(suiteName: name))
        let gif = SavePanelDirectory.Navigation(defaults: reopened, key: "savePanel.lastDirectory")

        gif.panel(NSObject(), didChangeToDirectoryURL: gifDirectory)

        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastDirectory(defaults: defaults)).path, gifDirectory.path)
        let restarted = try XCTUnwrap(UserDefaults(suiteName: name))
        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastDirectory(defaults: restarted)).path, gifDirectory.path)
        screenshot.panel(NSObject(), didChangeToDirectoryURL: screenshotDirectory)
        XCTAssertEqual(try XCTUnwrap(SavePanelDirectory.lastDirectory(defaults: restarted)).path, screenshotDirectory.path)
        XCTAssertNil(SavePanelDirectory.lastInputDirectory(defaults: restarted))
    }

    private func makeDefaults() throws -> (String, UserDefaults) {
        let name = "Clipato.PanelNavigationDirectoryTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock {
            try XCTUnwrap(UserDefaults(suiteName: name)).removePersistentDomain(forName: name)
        }
        return (name, defaults)
    }

    private func makeDirectory(named name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato.PanelNavigationDirectoryTests.\(UUID())", isDirectory: true)
        let directory = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return directory
    }
}
