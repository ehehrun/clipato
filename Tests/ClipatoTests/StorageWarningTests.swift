import Foundation
import XCTest
@testable import Clipato

@MainActor
final class StorageWarningTests: XCTestCase {
    func testIgnoringClearsTheActiveErrorWithoutChangingUsageOrTheIndex() async throws {
        let directory = try temporaryDirectory()
        let defaults = try makeDefaults()
        let library = try makeLibrary(in: directory, defaults: defaults)
        let image = try addFile(to: library)
        try FileManager.default.removeItem(at: library.imageURL(image))
        await library.refreshStorageUsage()
        let usage = try XCTUnwrap(library.storageUsage)
        XCTAssertNotNil(library.storageUsageError)
        XCTAssertFalse(usage.isComplete)

        library.ignoreStorageUsageError()

        XCTAssertNil(library.storageUsageError)
        XCTAssertEqual(library.storageUsage, usage)
        XCTAssertEqual(try LibraryDatabase(root: library.root).images(), [image])
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.imageURL(image).path))
    }

    func testIgnoredErrorStaysClearedAfterAnotherScanAndReopeningTheLibrary() async throws {
        let directory = try temporaryDirectory()
        let defaults = try makeDefaults()
        let library = try makeLibrary(in: directory, defaults: defaults)
        let image = try addFile(to: library)
        try FileManager.default.removeItem(at: library.imageURL(image))
        await library.refreshStorageUsage()
        XCTAssertNotNil(library.storageUsageError)
        library.ignoreStorageUsageError()

        await library.refreshStorageUsage()
        XCTAssertNil(library.storageUsageError)
        XCTAssertEqual(library.storageUsage?.isComplete, false)

        let reopened = try makeLibrary(in: directory, defaults: defaults)
        await reopened.refreshStorageUsage()
        XCTAssertNil(reopened.storageUsageError)
        XCTAssertEqual(reopened.storageUsage?.isComplete, false)
        XCTAssertEqual(reopened.images, [image])
    }

    func testADifferentMissingFileIsReportedAfterIgnoringThePreviousError() async throws {
        let directory = try temporaryDirectory()
        let defaults = try makeDefaults()
        let library = try makeLibrary(in: directory, defaults: defaults)
        let first = try addFile(to: library)
        let second = try addFile(to: library)
        try FileManager.default.removeItem(at: library.imageURL(first))
        await library.refreshStorageUsage()
        let originalError = try XCTUnwrap(library.storageUsageError)
        library.ignoreStorageUsageError()

        try FileManager.default.removeItem(at: library.imageURL(second))
        await library.refreshStorageUsage()

        let newError = try XCTUnwrap(library.storageUsageError)
        XCTAssertNotEqual(newError, originalError)
        XCTAssertTrue(newError.contains(library.imageURL(second).path))
        XCTAssertEqual(library.storageUsage?.unavailablePaths.count, 2)
    }

    func testRecoveryAllowsTheSameMissingFileToBeReportedAgain() async throws {
        let directory = try temporaryDirectory()
        let defaults = try makeDefaults()
        let library = try makeLibrary(in: directory, defaults: defaults)
        let image = try addFile(to: library)
        let url = library.imageURL(image)
        try FileManager.default.removeItem(at: url)
        await library.refreshStorageUsage()
        let originalError = try XCTUnwrap(library.storageUsageError)
        library.ignoreStorageUsageError()

        try Data(repeating: 1, count: 100).write(to: url)
        await library.refreshStorageUsage()
        XCTAssertNil(library.storageUsageError)
        XCTAssertEqual(library.storageUsage?.isComplete, true)

        try FileManager.default.removeItem(at: url)
        await library.refreshStorageUsage()
        XCTAssertEqual(library.storageUsageError, originalError)
        XCTAssertEqual(library.storageUsage?.isComplete, false)
    }

    func testMeasuringWithoutEnforcingQuotaDoesNotForgetAnIgnoredQuotaWarning() async throws {
        let directory = try temporaryDirectory()
        let defaults = try makeDefaults()
        let library = try makeLibrary(in: directory, defaults: defaults)
        let image = try addFile(to: library)
        try library.updateStoragePolicy(.init(maximumBytes: 1, automaticallyRemoveOldestImages: false))
        await library.refreshStorageUsage()
        XCTAssertEqual(library.storageUsage?.isComplete, true)
        XCTAssertEqual(library.storageUsage?.mediaBytes, 100)
        XCTAssertNotNil(library.storageUsageError)
        library.ignoreStorageUsageError()

        await library.refreshStorageUsage(enforceQuota: false)
        XCTAssertNil(library.storageUsageError)
        await library.refreshStorageUsage()

        XCTAssertNil(library.storageUsageError)
        XCTAssertEqual(library.storageUsage?.isComplete, true)
        XCTAssertEqual(library.images, [image])
    }

    func testIgnoringAnIncompleteScanDoesNotAllowAutomaticCleanup() async throws {
        let directory = try temporaryDirectory()
        let defaults = try makeDefaults()
        let library = try makeLibrary(in: directory, defaults: defaults)
        let existing = try addFile(to: library)
        let missing = try addFile(to: library)
        try FileManager.default.removeItem(at: library.imageURL(missing))
        try library.updateStoragePolicy(.init(maximumBytes: 1, automaticallyRemoveOldestImages: true,
                                             protectTaggedImages: false, protectCollectedImages: false, keepRecentDays: 0))
        await library.refreshStorageUsage()
        XCTAssertNotNil(library.storageUsageError)
        library.ignoreStorageUsageError()

        await library.refreshStorageUsage()

        XCTAssertNil(library.storageUsageError)
        XCTAssertEqual(library.storageUsage?.isComplete, false)
        XCTAssertEqual(library.storageUsage?.imageBytes, 100)
        XCTAssertEqual(Set(library.images.map(\.id)), [existing.id, missing.id])
        XCTAssertEqual(try Data(contentsOf: library.imageURL(existing)).count, 100)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("Trash").path).isEmpty)
    }

    private func makeLibrary(in directory: URL, defaults: UserDefaults) throws -> LibraryStore {
        let root = directory.appendingPathComponent("Vault")
        let trash = directory.appendingPathComponent("Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        return try LibraryStore(root: root, defaults: defaults, trashImageDirectory: { source in
            let destination = trash.appendingPathComponent(source.lastPathComponent)
            try FileManager.default.moveItem(at: source, to: destination)
            return destination
        }, requiresStorageAuthorization: false)
    }

    private func addFile(to library: LibraryStore) throws -> VaultImage {
        let image = VaultImage(id: UUID(), filename: "image.png", createdAt: Date(timeIntervalSince1970: 1_000_000),
                               width: 2, height: 2, source: "截图")
        let url = library.imageURL(image)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: false)
        try Data(repeating: 1, count: 100).write(to: url)
        try LibraryDatabase(root: library.root).insert(image)
        try library.reloadImages()
        return image
    }

    private func makeDefaults() throws -> UserDefaults {
        let name = "Clipato.StorageWarningTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato-StorageWarning-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}
