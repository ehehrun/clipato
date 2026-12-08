import CSQLite
import CoreGraphics
import Darwin
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Clipato

@MainActor
final class MissingImageRecordsTests: XCTestCase {
    func testRemovingAMissingRecordKeepsTheRenamedFileDirectoryAndOtherFiles() async throws {
        let library = try makeLibrary()
        let missing = try addImage(to: library, filename: "recording.gif")
        let existing = try addImage(to: library)
        let oldURL = library.imageURL(missing)
        let renamed = oldURL.deletingLastPathComponent().appendingPathComponent("cantinstall.gif")
        let original = try Data(contentsOf: oldURL)
        try FileManager.default.moveItem(at: oldURL, to: renamed)
        let sidecar = renamed.deletingLastPathComponent().appendingPathComponent("notes.txt")
        let notes = Data("Keep this file".utf8)
        try notes.write(to: sidecar)

        let candidates = try await library.missingImageRecords(in: [missing, existing])
        XCTAssertEqual(candidates, [missing])
        let removed = try await library.removeMissingImageRecords(candidates)

        XCTAssertEqual(removed, [missing])
        XCTAssertEqual(library.images, [existing])
        XCTAssertEqual(try LibraryDatabase(root: library.root).images(), [existing])
        XCTAssertEqual(try Data(contentsOf: renamed), original)
        XCTAssertEqual(try Data(contentsOf: sidecar), notes)
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.imageURL(existing).path))
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: renamed.deletingLastPathComponent().path)),
                       ["cantinstall.gif", "notes.txt"])
    }

    func testRemovingARecordClearsItsCollectionMembershipAndRecentHistoryOnly() async throws {
        let library = try makeLibrary()
        let missing = try addImage(to: library)
        let existing = try addImage(to: library)
        let collection = try library.createCollection(name: "References")
        try library.addToCollection(collection.id, assets: [.image(missing.id), .image(existing.id)])
        try library.rememberImage(missing.id)
        try FileManager.default.removeItem(at: library.imageURL(missing))

        _ = try await library.removeMissingImageRecords([missing])

        XCTAssertNil(try library.recentImage())
        XCTAssertEqual(library.assets(in: collection.id), [.image(existing.id)])
        XCTAssertEqual(library.collectionMembers[collection.id], [.image(existing.id)])
        XCTAssertEqual(library.collections.map(\.id), [collection.id])
        XCTAssertEqual(try LibraryDatabase(root: library.root).images(), [existing])
    }

    func testAnUnavailableParentDirectoryIsNotConsideredAConfirmedMissingFile() async throws {
        let library = try makeLibrary()
        let image = try addImage(to: library)
        let directory = library.imageURL(image).deletingLastPathComponent()
        let moved = directory.appendingPathExtension("offline")
        try FileManager.default.moveItem(at: directory, to: moved)

        let candidates = try await library.missingImageRecords(in: [image])
        let removed = try await library.removeMissingImageRecords([image])
        XCTAssertTrue(candidates.isEmpty)
        XCTAssertTrue(removed.isEmpty)

        XCTAssertEqual(library.images, [image])
        XCTAssertEqual(try LibraryDatabase(root: library.root).images(), [image])
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved.appendingPathComponent(image.filename).path))
    }

    func testExistingEmptyCorruptAndDanglingSymlinkEntriesKeepTheirRecords() async throws {
        let library = try makeLibrary()
        let empty = try addImage(to: library)
        let corrupt = try addImage(to: library)
        let symlink = try addImage(to: library)
        try Data().write(to: library.imageURL(empty))
        let corruptData = Data("not an image".utf8)
        try corruptData.write(to: library.imageURL(corrupt))
        let symlinkURL = library.imageURL(symlink)
        try FileManager.default.removeItem(at: symlinkURL)
        let missingTarget = symlinkURL.deletingLastPathComponent().appendingPathComponent("target.png")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: missingTarget)
        let originals = library.images

        let candidates = try await library.missingImageRecords(in: originals)
        let removed = try await library.removeMissingImageRecords(originals)
        XCTAssertTrue(candidates.isEmpty)
        XCTAssertTrue(removed.isEmpty)

        XCTAssertEqual(library.images, originals)
        XCTAssertEqual(try Data(contentsOf: library.imageURL(empty)), Data())
        XCTAssertEqual(try Data(contentsOf: library.imageURL(corrupt)), corruptData)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: symlinkURL.path), missingTarget.path)
    }

    func testRestoringTheFileAfterConfirmationKeepsItsRecord() async throws {
        let library = try makeLibrary()
        let image = try addImage(to: library)
        let url = library.imageURL(image)
        let bytes = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        let candidates = try await library.missingImageRecords(in: [image])
        XCTAssertEqual(candidates, [image])
        try bytes.write(to: url)

        let removed = try await library.removeMissingImageRecords(candidates)

        XCTAssertTrue(removed.isEmpty)
        XCTAssertEqual(library.images, [image])
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        XCTAssertEqual(library.storageUsage?.isComplete, true)
    }

    func testChangingTheIndexedPathAfterConfirmationKeepsTheCurrentRecord() async throws {
        let library = try makeLibrary()
        let image = try addImage(to: library)
        try FileManager.default.removeItem(at: library.imageURL(image))
        let candidates = try await library.missingImageRecords(in: [image])
        XCTAssertEqual(candidates, [image])
        try LibraryDatabase(root: library.root).rename(image.id, to: "updated.png")

        let removed = try await library.removeMissingImageRecords(candidates)

        XCTAssertTrue(removed.isEmpty)
        let updated = try XCTUnwrap(library.images.first)
        XCTAssertEqual(updated.id, image.id)
        XCTAssertEqual(updated.filename, "updated.png")
        XCTAssertEqual(try LibraryDatabase(root: library.root).images(), [updated])
    }

    func testARejectedDeleteRollsBackTheEntireBatchIncludingRelationships() async throws {
        let library = try makeLibrary()
        let first = try addImage(to: library)
        let rejected = try addImage(to: library)
        let collection = try library.createCollection(name: "References")
        let members: Set<CollectionAsset> = [.image(first.id), .image(rejected.id)]
        try library.addToCollection(collection.id, assets: members)
        try library.rememberImage(first.id)
        for image in [first, rejected] { try FileManager.default.removeItem(at: library.imageURL(image)) }
        try execute("""
            CREATE TRIGGER reject_missing_delete BEFORE DELETE ON images
            WHEN OLD.id = '\(rejected.id.uuidString)' BEGIN SELECT RAISE(ABORT, 'keep missing record'); END
            """, in: library)

        do {
            _ = try await library.removeMissingImageRecords([first, rejected])
            XCTFail("A rejected row must roll back all index removals.")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("keep missing record"))
        }

        XCTAssertEqual(Set(library.images.map(\.id)), [first.id, rejected.id])
        XCTAssertEqual(Set(try LibraryDatabase(root: library.root).images().map(\.id)), [first.id, rejected.id])
        XCTAssertEqual(library.assets(in: collection.id), members)
        XCTAssertEqual(try library.recentImage()?.id, first.id)
    }

    func testCancellationWhileWaitingForTheIndexLockDoesNotRemoveRecords() async throws {
        let library = try makeLibrary()
        let image = try addImage(to: library)
        try FileManager.default.removeItem(at: library.imageURL(image))
        let descriptor = open(library.root.appendingPathComponent(".images.lock").path, O_RDWR)
        XCTAssertGreaterThanOrEqual(descriptor, 0)
        defer { XCTAssertEqual(close(descriptor), 0) }
        XCTAssertEqual(flock(descriptor, LOCK_EX | LOCK_NB), 0)
        let operation = Task { try await library.removeMissingImageRecords([image]) }
        try await Task.sleep(for: .milliseconds(50))
        operation.cancel()
        do {
            _ = try await operation.value
            XCTFail("Cancellation while waiting for the lock must stop the removal.")
        } catch is CancellationError {
        }
        XCTAssertEqual(flock(descriptor, LOCK_UN), 0)

        XCTAssertEqual(try LibraryDatabase(root: library.root).images(), [image])
        XCTAssertEqual(library.images, [image])
    }

    func testUnreadableParentDirectoryKeepsItsRecord() async throws {
        guard geteuid() != 0 else { throw XCTSkip("Root bypasses Unix directory read permissions.") }
        let library = try makeLibrary()
        let image = try addImage(to: library)
        let directory = library.imageURL(image).deletingLastPathComponent()
        try FileManager.default.removeItem(at: library.imageURL(image))
        XCTAssertEqual(chmod(directory.path, 0), 0)
        defer { XCTAssertEqual(chmod(directory.path, 0o700), 0) }

        let candidates = try await library.missingImageRecords(in: [image])
        let removed = try await library.removeMissingImageRecords([image])
        XCTAssertTrue(candidates.isEmpty)
        XCTAssertTrue(removed.isEmpty)
        XCTAssertEqual(try LibraryDatabase(root: library.root).images(), [image])
    }

    func testReopeningAndScanningAfterRemovalNoLongerIncludesTheStalePath() async throws {
        let library = try makeLibrary()
        let missing = try addImage(to: library)
        let existing = try addImage(to: library)
        try FileManager.default.removeItem(at: library.imageURL(missing))
        await library.refreshStorageUsage(enforceQuota: false)
        XCTAssertEqual(library.storageUsage?.isComplete, false)

        _ = try await library.removeMissingImageRecords([missing])
        let reopened = try LibraryStore(root: library.root, enforceStorageQuota: false, requiresStorageAuthorization: false)
        await reopened.refreshStorageUsage(enforceQuota: false)
        let urls = reopened.images.map(reopened.imageURL)
        let result = try await BarcodeRecognition.matchingImages(in: urls)

        XCTAssertEqual(reopened.images, [existing])
        XCTAssertEqual(reopened.storageUsage?.isComplete, true)
        XCTAssertNil(reopened.storageUsageError)
        XCTAssertFalse(urls.contains(library.imageURL(missing)))
        XCTAssertTrue(result.matches.isEmpty)
        XCTAssertTrue(result.failures.isEmpty)
        await reopened.cancelStorageWorkAndWait()
    }

    func testRemovingARecordDoesNotRunOptedInAutomaticMediaDeletion() async throws {
        let library = try makeLibrary(enforceStorageQuota: true)
        let missing = try addImage(to: library)
        let existing = try addImage(to: library)
        let url = library.imageURL(existing)
        let original = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: library.imageURL(missing))
        try library.updateStoragePolicy(.init(maximumBytes: 1, automaticallyRemoveOldestImages: true,
                                             protectTaggedImages: false, protectCollectedImages: false, keepRecentDays: 0))

        let removed = try await library.removeMissingImageRecords([missing])

        XCTAssertEqual(removed, [missing])
        XCTAssertEqual(library.images, [existing])
        XCTAssertEqual(try Data(contentsOf: url), original)
        XCTAssertEqual(library.storageUsage?.isComplete, true)
        XCTAssertEqual(library.storageUsage?.mediaBytes, Int64(original.count))
        XCTAssertNil(library.storageUsageError)
        XCTAssertFalse(library.hasPendingStorageWork)
    }

    func testAnUnauthorizedExternalDirectoryCannotBeInspectedOrRemoved() async throws {
        let library = try makeLibrary()
        let external = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato-Unapproved-\(UUID())")
        try FileManager.default.createDirectory(at: external, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: external) }
        let image = VaultImage(id: UUID(), filename: "original.png", createdAt: Date(timeIntervalSince1970: 1_000_000),
                               width: 8, height: 8, source: "导入", directory: external)
        let renamed = external.appendingPathComponent("renamed.png")
        let original = Data("Keep the unapproved external file".utf8)
        try original.write(to: renamed)
        try LibraryDatabase(root: library.root).insert(image)
        let authorizedLibrary = try LibraryStore(root: library.root, enforceStorageQuota: false,
                                                requiresStorageAuthorization: true)
        addTeardownBlock { @MainActor in await authorizedLibrary.cancelStorageWorkAndWait() }
        let originalRows = try LibraryDatabase(root: library.root).images()

        do {
            _ = try await authorizedLibrary.missingImageRecords(in: [image])
            XCTFail("An external path without a bookmark must not be inspected.")
        } catch {
            guard case StorageLocationError.authorizationRequired(let url) = error else {
                return XCTFail("Unexpected inspection error: \(error)")
            }
            XCTAssertEqual(url, external.appendingPathComponent(image.filename))
        }
        do {
            _ = try await authorizedLibrary.removeMissingImageRecords([image])
            XCTFail("OS readability must not substitute for the library's saved authorization.")
        } catch {
            guard case StorageLocationError.authorizationRequired(let url) = error else {
                return XCTFail("Unexpected removal error: \(error)")
            }
            XCTAssertEqual(url, external.appendingPathComponent(image.filename))
        }

        XCTAssertEqual(try LibraryDatabase(root: library.root).images(), originalRows)
        XCTAssertEqual(authorizedLibrary.images, originalRows)
        XCTAssertEqual(try Data(contentsOf: renamed), original)
    }

    private func makeLibrary(enforceStorageQuota: Bool = false) throws -> LibraryStore {
        let name = "Clipato.MissingImageRecordsTests.\(UUID())"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let library = try LibraryStore(root: directory, defaults: defaults, enforceStorageQuota: enforceStorageQuota,
                                       trashImageDirectory: { _ in throw CocoaError(.fileWriteNoPermission) },
                                       requiresStorageAuthorization: false)
        addTeardownBlock { @MainActor in
            await library.cancelStorageWorkAndWait()
            defaults.removePersistentDomain(forName: name)
            try FileManager.default.removeItem(at: directory)
        }
        return library
    }

    private func addImage(to library: LibraryStore, filename: String = "image.png") throws -> VaultImage {
        let image = VaultImage(id: UUID(), filename: filename, createdAt: Date(timeIntervalSince1970: 1_000_000),
                               width: 8, height: 8, source: "导入")
        let url = library.imageURL(image)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: false)
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        try LibraryDatabase(root: library.root).insert(image)
        try library.reloadImages()
        return image
    }

    private func execute(_ sql: String, in library: LibraryStore) throws {
        var connection: OpaquePointer?
        XCTAssertEqual(sqlite3_open(library.root.appendingPathComponent("library.sqlite").path, &connection), SQLITE_OK)
        let database = try XCTUnwrap(connection)
        defer { XCTAssertEqual(sqlite3_close(database), SQLITE_OK) }
        XCTAssertEqual(sqlite3_exec(database, sql, nil, nil, nil), SQLITE_OK)
    }
}
