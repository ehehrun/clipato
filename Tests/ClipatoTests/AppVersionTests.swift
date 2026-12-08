import Foundation
import XCTest
@testable import Clipato

final class AppVersionTests: XCTestCase {
    func testAppInfoVersionTakesPrecedenceOverResourceVersion() throws {
        let app = try makeApp()
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleShortVersionString": "9.9.9",
            "CFBundleVersion": "999",
        ], format: .xml, options: 0)
        try data.write(to: resourceDirectory(in: app).appendingPathComponent("Version.plist"))

        let metadata = AppVersion.Metadata(appBundle: try XCTUnwrap(Bundle(url: app)))

        XCTAssertEqual(metadata.CFBundleShortVersionString, "7.8.9")
        XCTAssertEqual(metadata.CFBundleVersion, "456")
    }

    func testAppInfoWorksWithoutAResourceVersionFile() throws {
        let app = try makeApp()
        let resources = try XCTUnwrap(Bundle(url: app.appendingPathComponent("Contents/Resources/Clipato_Clipato.bundle")))
        XCTAssertNil(resources.url(forResource: "Version", withExtension: "plist"))

        let metadata = AppVersion.Metadata(appBundle: try XCTUnwrap(Bundle(url: app)))

        XCTAssertEqual(metadata.CFBundleShortVersionString, "7.8.9")
        XCTAssertEqual(metadata.CFBundleVersion, "456")
    }

    func testAppInfoDoesNotDecodeACorruptResourceVersionFile() throws {
        let app = try makeApp()
        let versionFile = resourceDirectory(in: app).appendingPathComponent("Version.plist")
        try Data("not a property list".utf8).write(to: versionFile)
        XCTAssertThrowsError(try PropertyListSerialization.propertyList(from: Data(contentsOf: versionFile), format: nil))

        let metadata = AppVersion.Metadata(appBundle: try XCTUnwrap(Bundle(url: app)))

        XCTAssertEqual(metadata.CFBundleShortVersionString, "7.8.9")
        XCTAssertEqual(metadata.CFBundleVersion, "456")
    }

    func testFirstVersionReadAfterMovingTheAppUsesInfoAlreadyLoadedByTheSystem() throws {
        let app = try makeApp()
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleShortVersionString": "7.8.9",
            "CFBundleVersion": "456",
        ], format: .xml, options: 0)
        try data.write(to: resourceDirectory(in: app).appendingPathComponent("Version.plist"))
        let bundle = try XCTUnwrap(Bundle(url: app))
        XCTAssertNotNil(bundle.bundleIdentifier)
        let resources = try XCTUnwrap(Bundle(url: app.appendingPathComponent("Contents/Resources/Clipato_Clipato.bundle")))
        let oldVersionFile = try XCTUnwrap(resources.url(forResource: "Version", withExtension: "plist"))
        let destinationDirectory = app.deletingLastPathComponent().appendingPathComponent("Other Folder", isDirectory: true)
        try FileManager.default.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: app, to: destinationDirectory.appendingPathComponent("Clipato.app"))

        XCTAssertThrowsError(try Data(contentsOf: oldVersionFile)) { error in
            let original = error as NSError
            XCTAssertEqual(original.domain, NSCocoaErrorDomain)
            XCTAssertEqual(original.code, NSFileReadNoSuchFileError)
        }
        let metadata = AppVersion.Metadata(appBundle: bundle)

        XCTAssertEqual(metadata.CFBundleShortVersionString, "7.8.9")
        XCTAssertEqual(metadata.CFBundleVersion, "456")
    }

    func testPackagedVersionMatchesTheRunningSwiftPMVersion() throws {
        let resource = try XCTUnwrap(LanguageSettings.resourceBundle.url(forResource: "Version", withExtension: "plist"))
        let data = try Data(contentsOf: resource)
        let dictionary = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])

        XCTAssertEqual(AppVersion.number, try XCTUnwrap(dictionary["CFBundleShortVersionString"]))
        XCTAssertEqual(AppVersion.build, try XCTUnwrap(dictionary["CFBundleVersion"]))
    }

    private func makeApp() throws -> URL {
        let name = "Clipato.AppVersionTests.\(UUID())"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        let app = directory.appendingPathComponent("Clipato.app", isDirectory: true)
        try FileManager.default.createDirectory(at: resourceDirectory(in: app), withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let info: [String: String] = [
            "CFBundleIdentifier": "dev.clipato.tests.\(name)",
            "CFBundleName": "Clipato",
            "CFBundlePackageType": "APPL",
            "CFBundleExecutable": "Clipato",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleShortVersionString": "7.8.9",
            "CFBundleVersion": "456",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        let resourceInfo: [String: String] = [
            "CFBundleIdentifier": "dev.clipato.tests.\(name).resources",
            "CFBundleName": "Clipato_Clipato",
            "CFBundlePackageType": "BNDL",
            "CFBundleInfoDictionaryVersion": "6.0",
        ]
        try PropertyListSerialization.data(fromPropertyList: resourceInfo, format: .xml, options: 0)
            .write(to: resourceDirectory(in: app).deletingLastPathComponent().appendingPathComponent("Info.plist"))
        return app
    }

    private func resourceDirectory(in app: URL) -> URL {
        app.appendingPathComponent("Contents/Resources/Clipato_Clipato.bundle/Contents/Resources", isDirectory: true)
    }
}
