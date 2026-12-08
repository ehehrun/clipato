import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Clipato

final class GIFCompressionExportTests: XCTestCase {
    func testOpenPreviewCanBeSavedExactlyAfterItsTemporaryPathIsRemoved() throws {
        let root = try directory()
        let originalURL = try fixture(in: root, name: "original.gif", seed: 20)
        let previewURL = try fixture(in: root, name: "preview.gif", seed: 160)
        let expected = try Data(contentsOf: previewURL)
        let originalBytes = try Data(contentsOf: originalURL)
        let original = try readHandle(originalURL)
        let preview = try readHandle(previewURL)
        try FileManager.default.removeItem(at: previewURL)
        let output = root.appendingPathComponent("saved.gif")

        try GIFCompressionExport.copy(preview: preview, original: original, originalURL: originalURL, output: output)

        XCTAssertEqual(try Data(contentsOf: output), expected)
        XCTAssertEqual(try Data(contentsOf: originalURL), originalBytes)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(source), UTType.gif.identifier as CFString)
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: previewURL.path))
        try assertNoPartial(in: root)
    }

    func testSelectedExistingRegularOutputIsReplacedWithoutChangingTheOriginal() throws {
        let root = try directory()
        let originalURL = try fixture(in: root, name: "original.gif", seed: 30)
        let previewURL = try fixture(in: root, name: "preview.gif", seed: 170)
        let output = try fixture(in: root, name: "previous-export.gif", seed: 70)
        let expected = try Data(contentsOf: previewURL)
        let originalBytes = try Data(contentsOf: originalURL)
        XCTAssertNotEqual(try Data(contentsOf: output), expected)

        try GIFCompressionExport.copy(preview: readHandle(previewURL), original: readHandle(originalURL),
            originalURL: originalURL, output: output)

        XCTAssertEqual(try Data(contentsOf: output), expected)
        XCTAssertEqual(try Data(contentsOf: originalURL), originalBytes)
        try assertNoPartial(in: root)
    }

    func testOriginalPathCannotBeSelectedAsTheOutput() throws {
        let root = try directory()
        let originalURL = try fixture(in: root, name: "original.gif", seed: 40)
        let previewURL = try fixture(in: root, name: "preview.gif", seed: 180)
        let expected = try Data(contentsOf: originalURL)

        XCTAssertThrowsError(try GIFCompressionExport.copy(preview: readHandle(previewURL), original: readHandle(originalURL),
            originalURL: originalURL, output: originalURL)) { error in
            XCTAssertEqual((error as NSError).domain, "Clipato")
        }

        XCTAssertEqual(try Data(contentsOf: originalURL), expected)
        try assertNoPartial(in: root)
    }

    func testHardLinkToTheOriginalIsRejectedEvenWhenItsNameDiffers() throws {
        let root = try directory()
        let originalURL = try fixture(in: root, name: "original.gif", seed: 50)
        let previewURL = try fixture(in: root, name: "preview.gif", seed: 190)
        let linkedOutput = root.appendingPathComponent("another-name.gif")
        try FileManager.default.linkItem(at: originalURL, to: linkedOutput)
        let expected = try Data(contentsOf: originalURL)

        XCTAssertThrowsError(try GIFCompressionExport.copy(preview: readHandle(previewURL), original: readHandle(originalURL),
            originalURL: originalURL, output: linkedOutput)) { error in
            XCTAssertEqual((error as NSError).domain, "Clipato")
        }

        XCTAssertEqual(try Data(contentsOf: originalURL), expected)
        XCTAssertEqual(try Data(contentsOf: linkedOutput), expected)
        try assertNoPartial(in: root)
    }

    func testSymbolicLinkOutputsAreRejectedWithoutReplacingTheLinksOrTheirTargets() throws {
        let root = try directory()
        let originalURL = try fixture(in: root, name: "original.gif", seed: 60)
        let previewURL = try fixture(in: root, name: "preview.gif", seed: 200)
        let otherURL = try fixture(in: root, name: "other.gif", seed: 90)
        for (index, target) in [originalURL, otherURL].enumerated() {
            let expected = try Data(contentsOf: target)
            let output = root.appendingPathComponent("link-\(index).gif")
            try FileManager.default.createSymbolicLink(at: output, withDestinationURL: target)

            XCTAssertThrowsError(try GIFCompressionExport.copy(preview: readHandle(previewURL), original: readHandle(originalURL),
                originalURL: originalURL, output: output))

            XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: output.path), target.path)
            XCTAssertEqual(try Data(contentsOf: target), expected)
        }
        try assertNoPartial(in: root)
    }

    func testCopyFailureRemovesThePartialAndPreservesTheExistingOutput() throws {
        let root = try directory()
        let originalURL = try fixture(in: root, name: "original.gif", seed: 70)
        let previewURL = try fixture(in: root, name: "preview.gif", seed: 210)
        let output = try fixture(in: root, name: "existing.gif", seed: 100)
        let originalBytes = try Data(contentsOf: originalURL)
        let outputBytes = try Data(contentsOf: output)
        let unreadablePreview = try FileHandle(forWritingTo: previewURL)
        addTeardownBlock { try unreadablePreview.close() }

        XCTAssertThrowsError(try GIFCompressionExport.copy(preview: unreadablePreview, original: readHandle(originalURL),
            originalURL: originalURL, output: output)) { error in
            XCTAssertEqual((error as NSError).domain, NSPOSIXErrorDomain)
        }

        XCTAssertEqual(try Data(contentsOf: output), outputBytes)
        XCTAssertEqual(try Data(contentsOf: originalURL), originalBytes)
        try assertNoPartial(in: root)
    }

    func testCancelledSaveDoesNotReplaceTheExistingOutputOrCreateAPartial() async throws {
        let root = try directory()
        let originalURL = try fixture(in: root, name: "original.gif", seed: 80)
        let previewURL = try fixture(in: root, name: "preview.gif", seed: 220)
        let output = try fixture(in: root, name: "existing.gif", seed: 110)
        let originalBytes = try Data(contentsOf: originalURL)
        let outputBytes = try Data(contentsOf: output)
        let original = try readHandle(originalURL)
        let preview = try readHandle(previewURL)
        let worker = Task {
            withUnsafeCurrentTask { $0!.cancel() }
            try GIFCompressionExport.copy(preview: preview, original: original, originalURL: originalURL, output: output)
        }

        do {
            try await worker.value
            XCTFail("A cancelled save must not publish the preview.")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }

        XCTAssertEqual(try Data(contentsOf: output), outputBytes)
        XCTAssertEqual(try Data(contentsOf: originalURL), originalBytes)
        try assertNoPartial(in: root)
    }

    func testUnwritableOutputDirectoryReportsTheFilesystemError() throws {
        guard geteuid() != 0 else { throw XCTSkip("Root bypasses directory write permissions.") }
        let root = try directory()
        let originalURL = try fixture(in: root, name: "original.gif", seed: 90)
        let previewURL = try fixture(in: root, name: "preview.gif", seed: 230)
        let destination = root.appendingPathComponent("read-only", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let output = try fixture(in: destination, name: "existing.gif", seed: 120)
        let expected = try Data(contentsOf: output)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: destination.path)
        addTeardownBlock {
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: destination.path)
        }

        XCTAssertThrowsError(try GIFCompressionExport.copy(preview: readHandle(previewURL), original: readHandle(originalURL),
            originalURL: originalURL, output: output)) { error in
            let error = error as NSError
            XCTAssertEqual(error.domain, NSPOSIXErrorDomain)
            XCTAssertEqual(error.code, Int(EACCES))
        }

        XCTAssertEqual(try Data(contentsOf: output), expected)
        try assertNoPartial(in: destination)
    }

    private func directory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato.GIFCompressionExportTests.\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func readHandle(_ url: URL) throws -> FileHandle {
        let handle = try FileHandle(forReadingFrom: url)
        addTeardownBlock { try handle.close() }
        return handle
    }

    private func fixture(in directory: URL, name: String, seed: UInt8) throws -> URL {
        let url = directory.appendingPathComponent(name)
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil))
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for offset in [UInt8(0), 10] {
            let pixels = Data((0..<4).flatMap { _ in [seed + offset, UInt8(30), UInt8(255) - seed, UInt8(255)] })
            let provider = try XCTUnwrap(CGDataProvider(data: pixels as CFData))
            let image = try XCTUnwrap(CGImage(width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            CGImageDestinationAddImage(destination, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        try Data(referencing: data).write(to: url, options: .withoutOverwriting)
        return url
    }

    private func assertNoPartial(in directory: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        let partials = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix(".clipato-gif-") && $0.hasSuffix(".partial") }
        XCTAssertTrue(partials.isEmpty, "Unfinished GIF exports must be removed: \(partials)", file: file, line: line)
    }
}
