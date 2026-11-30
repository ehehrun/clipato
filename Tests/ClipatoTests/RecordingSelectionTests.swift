import Foundation
import CoreGraphics
import XCTest
@testable import Clipato

@MainActor
final class RecordingSelectionTests: XCTestCase {
    func testMixedVideoAndKeyframeSelectionMovesEveryRecordingAndRemovesCollectionReferences() async throws {
        let (library, trash) = try makeLibrary()
        let first = try addVideo("first", to: library)
        let session = try addSession(to: library)
        let second = try addVideo("second", to: library)
        let assets: [CollectionAsset] = [.video(first), .session(session.id), .video(second)]
        let collection = try library.createCollection(name: "录制")
        try library.addToCollection(collection.id, assets: Set(assets))

        try RecordingView.trashRecordings(assets, library: library, exportingSessionID: nil)

        XCTAssertTrue(library.videos.isEmpty)
        XCTAssertTrue(library.sessions.isEmpty)
        XCTAssertEqual(library.collectionMembers[collection.id], [])
        XCTAssertEqual(try LibraryDatabase(root: library.root).collectionState().1[collection.id], [])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path).count, 3)
        XCTAssertEqual(try Data(contentsOf: trash.appendingPathComponent("first/recording.mp4")), Data("first".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: trash.appendingPathComponent(session.directory.lastPathComponent + "/manifest.json").path))
        await library.cancelStorageWorkAndWait()
    }

    func testExportingSessionBlocksTheWholeSelectionBeforeAnyFileIsMoved() async throws {
        let (library, trash) = try makeLibrary()
        let video = try addVideo("first", to: library)
        let session = try addSession(to: library)

        XCTAssertThrowsError(try RecordingView.trashRecordings([.video(video), .session(session.id)], library: library,
                                                               exportingSessionID: session.id)) { error in
            XCTAssertEqual(error.localizedDescription, L("所选录制正在导出，请完成或取消导出后再移入废纸篓。"))
        }

        XCTAssertEqual(library.videos, [video])
        XCTAssertEqual(library.sessions.map(\.id), [session.id])
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: trash.path).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: video.path))
        await library.cancelStorageWorkAndWait()
    }

    func testAStaleSelectionIsRejectedBeforeMovingValidEarlierItems() async throws {
        let (library, trash) = try makeLibrary()
        let video = try addVideo("first", to: library)

        XCTAssertThrowsError(try RecordingView.trashRecordings([.video(video), .session(UUID())], library: library,
                                                               exportingSessionID: nil))

        XCTAssertEqual(library.videos, [video])
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: trash.path).isEmpty)
        await library.cancelStorageWorkAndWait()
    }

    func testAFileFailureStopsTheBatchAndKeepsFailedAndLaterRecordingsAvailable() async throws {
        let (library, trash) = try makeLibrary(failingDirectory: "second")
        let first = try addVideo("first", to: library)
        let second = try addVideo("second", to: library)
        let third = try addVideo("third", to: library)
        let assets: [CollectionAsset] = [.video(first), .video(second), .video(third)]
        let collection = try library.createCollection(name: "录制")
        try library.addToCollection(collection.id, assets: Set(assets))

        XCTAssertThrowsError(try RecordingView.trashRecordings(assets, library: library, exportingSessionID: nil))

        XCTAssertEqual(Set(library.videos), [second, third])
        XCTAssertEqual(library.collectionMembers[collection.id], [.video(second), .video(third)])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: trash.path), ["first"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: third.path))
        await library.cancelStorageWorkAndWait()
    }

    private func makeLibrary(failingDirectory: String? = nil) throws -> (LibraryStore, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato-recording-selection-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let trash = directory.appendingPathComponent("Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
        let library = try LibraryStore(root: directory.appendingPathComponent("Vault"), trashImageDirectory: { source in
            if source.lastPathComponent == failingDirectory { throw CocoaError(.fileWriteNoPermission) }
            let target = trash.appendingPathComponent(source.lastPathComponent)
            try FileManager.default.moveItem(at: source, to: target)
            return target
        })
        return (library, trash)
    }

    private func addVideo(_ name: String, to library: LibraryStore) throws -> URL {
        let directory = library.root.appendingPathComponent("Sessions/" + name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let video = directory.appendingPathComponent("recording.mp4")
        try Data(name.utf8).write(to: video)
        try library.reloadSessions()
        return video
    }

    private func addSession(to library: LibraryStore) throws -> SavedSession {
        let id = UUID()
        let directory = library.root.appendingPathComponent("Sessions/" + id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let manifest = KeyframeManifest(id: id, createdAt: Date(), duration: 1, sampleRate: 1, threshold: 0.025,
            width: 2, height: 2, frames: [.init(file: "frame.png", time: 0)])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: directory.appendingPathComponent("manifest.json"))
        let context = try XCTUnwrap(CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        try LibraryStore.writePNG(try XCTUnwrap(context.makeImage()), to: directory.appendingPathComponent("frame.png"))
        try library.reloadSessions()
        return try XCTUnwrap(library.sessions.first { $0.id == id })
    }
}
