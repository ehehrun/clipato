import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import Clipato
import ClipatoCore

final class DuplicateImageDiscoveryTests: XCTestCase {
    func testMixedSourcesHonorRecursionAndKeepTheFirstOccurrenceAcrossOverlappingFolders() throws {
        let root = try temporaryDirectory()
        let album = root.appendingPathComponent("album", isDirectory: true)
        let nested = album.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let second = try write("b.png", in: album)
        let first = try write("a.png", in: album)
        let third = try write("img.webp", in: nested)
        let other = try write("other.JPG", in: root)
        let sources = [second, album, nested, root, other, album]

        XCTAssertEqual(try DuplicateImageDiscovery.files(in: [album], recursive: false, excluding: []), [first, second])
        for recursive in [true, false] {
            let inputs = try DuplicateImageDiscovery.files(in: sources, recursive: recursive, excluding: [])
            XCTAssertEqual(inputs, [second, first, third, other])
            XCTAssertEqual(try FileDuplicateStep.execute(urls: inputs).map(\.urls), [inputs])
        }
    }

    func testPickerAndFolderScanIncludeModernFormatsWithoutRequiringImageIODecoding() throws {
        let root = try temporaryDirectory()
        let names = ["jpg", "jpeg", "PNG", "apng", "gif", "tiff", "bmp", "HEIC", "heif", "avif", "webp", "jxl",
                     "svg", "psd", "ico", "exr", "dng", "arw", "cr2", "cr3", "nef", "rw2", "raf"]
        let inputs = try names.map { try write("sample.\($0)", in: root) }
        for name in ["notes.txt", "photo.png.txt", "clip.mov", "clip.mp4", "thumb.db", "sample"] {
            _ = try write(name, in: root)
        }
        let types = DuplicateImageDiscovery.allowedContentTypes
        XCTAssertTrue(types.contains(.folder))
        for ext in names {
            let type = try XCTUnwrap(UTType(filenameExtension: ext.lowercased()))
            XCTAssertTrue(types.contains { type.conforms(to: $0) }, ext)
        }
        XCTAssertEqual(Set(try DuplicateImageDiscovery.files(in: [root], recursive: true, excluding: [])), Set(inputs))
        XCTAssertEqual(try DuplicateImageDiscovery.files(in: inputs, recursive: false, excluding: []), inputs)
    }

    func testRecursiveSearchSkipsPackagesHiddenEntriesSymbolicLinksAndManagedSubtrees() throws {
        let root = try temporaryDirectory()
        let managed = root.appendingPathComponent("Managed", isDirectory: true)
        for path in ["Managed/Images", ".hidden", "Bundle.app/Contents/Resources", "Managed Copy"] {
            let directory = root.appendingPathComponent(path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            _ = try write("photo.jpg", in: directory)
        }
        let visible = root.appendingPathComponent("Managed Copy/photo.jpg")
        _ = try write(".secret.png", in: root)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("cycle"), withDestinationURL: root)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked.png"), withDestinationURL: visible)

        XCTAssertEqual(try DuplicateImageDiscovery.files(in: [root], recursive: true, excluding: [managed]), [visible])
        for direct in [managed, managed.appendingPathComponent("Images/photo.jpg")] {
            XCTAssertThrowsError(try DuplicateImageDiscovery.files(in: [direct], recursive: true, excluding: [managed])) {
                XCTAssertEqual($0.localizedDescription, L("保管箱中的图片请从「截图保管箱」选择。"))
            }
        }
    }

    func testMissingSourceOrCancellationDoesNotPublishPartialResults() async throws {
        let root = try temporaryDirectory()
        let first = try write("first.jpeg", in: root)
        let missing = root.appendingPathComponent("no-file.jpeg")
        XCTAssertThrowsError(try DuplicateImageDiscovery.files(in: [first, missing], recursive: true, excluding: []))
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try DuplicateImageDiscovery.files(in: [root], recursive: true, excluding: [])
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled search must not return a file list.")
        } catch is CancellationError {}
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato.Discovery.\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func write(_ filename: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(filename)
        try Data("matching bytes".utf8).write(to: url)
        return url
    }
}
