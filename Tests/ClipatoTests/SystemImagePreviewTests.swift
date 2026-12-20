import AppKit
import ClipatoCore
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Clipato

@MainActor
final class SystemImagePreviewTests: XCTestCase {
    func testDuplicateResultsPassOriginalAnimatedFilesToQuickLookInScanOrder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let library = try LibraryStore(root: root.appendingPathComponent("Library"), enforceStorageQuota: false)
        let copy = root.appendingPathComponent("Z (1).gif")
        let original = root.appendingPathComponent("A.gif")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(original as CFURL, UTType.gif.identifier as CFString, 2, nil))
        let context = try XCTUnwrap(CGContext(data: nil, width: 12, height: 8, bitsPerComponent: 8, bytesPerRow: 48,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for gray: CGFloat in [0, 1] {
            context.setFillColor(CGColor(gray: gray, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 12, height: 8))
            CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        try FileManager.default.copyItem(at: original, to: copy)
        let video = root.appendingPathComponent("video.mp4")
        let other = root.appendingPathComponent("video-copy.mp4")
        for url in [video, other] { try Data("video".utf8).write(to: url) }
        let groups = try FileDuplicateStep.execute(urls: [video, copy, original, other])
        let results = DuplicateResultsView(library: library, groups: groups,
                                           assets: [video: .video(video), other: .video(other)],
                                           scannedCount: 4, removedCount: 0, selected: .constant([copy]))
        XCTAssertEqual(results.previewURLs, [copy, original])
        for url in results.previewURLs {
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            XCTAssertEqual(CGImageSourceGetCount(source), 2)
        }
    }

    func testSimilarPreviewOmitsRemovedFilesAndRepeatedCandidatesWithoutReordering() {
        let a = URL(fileURLWithPath: "/A/photo.png")
        let b = URL(fileURLWithPath: "/B/photo.png")
        let c = URL(fileURLWithPath: "/C/photo.png")
        let matches = [
            ImageSimilarityMatch(first: c, second: a, kind: .similar, score: 0.99),
            ImageSimilarityMatch(first: a, second: b, kind: .firstContainsSecond, score: 0.95)
        ]
        XCTAssertEqual(AssetScanView.similarPreviewURLs(in: matches, excluding: []), [c, a, b])
        XCTAssertEqual(AssetScanView.similarPreviewURLs(in: matches, excluding: [a]), [c, b])
        XCTAssertTrue(AssetScanView.similarPreviewURLs(in: matches, excluding: [a, b, c]).isEmpty)
    }
}
