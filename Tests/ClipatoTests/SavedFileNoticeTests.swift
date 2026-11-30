import AppKit
import ImageIO
import XCTest
@testable import Clipato

@MainActor
final class SavedFileNoticeTests: XCTestCase {
    func testSavedImageNoticesRevealTheActualNewVaultFile() throws {
        let name = "Clipato.SavedFileNoticeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let model = AppModel(root: root, shortcuts: ShortcutManager(defaults: defaults), defaults: defaults)
        let library = try XCTUnwrap(model.library)
        addTeardownBlock { @MainActor in
            await library.cancelStorageWorkAndWait()
            defaults.removePersistentDomain(forName: name)
            try FileManager.default.removeItem(at: root)
        }
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 32,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let saves: [(AppModel, CGImage) throws -> Void] = [
            { try $0.saveEdited($1, tag: .blue) },
            { try $0.saveLongScreenshot($1, tag: .green) },
            { try $0.saveCollage($1, tag: .purple, mode: .grid) },
        ]
        var outputs: Set<URL> = []
        for save in saves {
            try save(model, image)
            let item = try XCTUnwrap(library.images.first { model.selected.contains($0.id) })
            let url = try XCTUnwrap(model.noticeFileURL)
            XCTAssertEqual(url, library.imageURL(item))
            XCTAssertTrue(outputs.insert(url).inserted)
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(decoded.width, 8)
            XCTAssertEqual(decoded.height, 6)
            XCTAssertNotNil(model.notice)
        }
    }
}
