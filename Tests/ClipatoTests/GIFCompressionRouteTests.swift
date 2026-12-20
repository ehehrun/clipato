import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Clipato

@MainActor
final class GIFCompressionRouteTests: XCTestCase {
    func testGIFEntryRequiresSourceChoiceAndVaultPickerClearsPreviousMultipleSelection() async throws {
        let model = try await makeModel()
        model.selected = [UUID(), UUID()]

        model.selectImageProcessingSource(.gifCompression)

        XCTAssertEqual(model.imageProcessingRoute, .sourceSelection(.gifCompression))
        XCTAssertNil(model.gifCompression)
        model.chooseVaultImageProcessing(.gifCompression)
        XCTAssertEqual(model.imageProcessingRoute, .gifSelection)
        XCTAssertEqual(model.imageProcessingSource, .vault)
        XCTAssertTrue(model.selected.isEmpty)
    }

    func testExternalGIFUsesAnimatedEditorWithoutImportingOrChangingSourceAndCanReturnToInput() async throws {
        let model = try await makeModel()
        let library = try XCTUnwrap(model.library)
        let url = try makeGIF(in: library.root)
        let original = try Data(contentsOf: url)

        try model.prepareExternalImages([url], for: .gifCompression)

        XCTAssertEqual(model.section, .imageProcessing)
        XCTAssertEqual(model.imageProcessingRoute, .gifCompression)
        XCTAssertEqual(model.imageProcessingSource, .files)
        XCTAssertEqual(model.gifCompression?.sourceURL, url)
        XCTAssertNil(model.batchExportMode)
        XCTAssertTrue(model.batchExportImages.isEmpty)
        XCTAssertTrue(library.images.isEmpty)
        XCTAssertEqual(try Data(contentsOf: url), original)
        model.returnToImageProcessingInput()
        XCTAssertEqual(model.imageProcessingRoute, .sourceSelection(.gifCompression))
        XCTAssertNil(model.gifCompression)
        await model.cancelExportAndWait()
    }

    func testExistingCompressActionRoutesGIFToAnimatedEditorForVaultAndExternalSources() async throws {
        let model = try await makeModel()
        let library = try XCTUnwrap(model.library)
        let url = try makeGIF(in: library.root)
        let image = try XCTUnwrap(library.importImages([url]).first)
        model.selected = []

        model.prepareImageExport([image], mode: .files, tool: .compress)

        XCTAssertEqual(model.imageProcessingRoute, .gifCompression)
        XCTAssertEqual(model.imageProcessingSource, .vault)
        XCTAssertEqual(model.gifCompression?.sourceURL, library.imageURL(image))
        XCTAssertNil(model.batchExportMode)
        model.returnToImageProcessingInput()
        XCTAssertEqual(model.imageProcessingRoute, .gifSelection)
        await model.cancelExportAndWait()
        model.dismissImageProcessing()
        try model.prepareExternalImages([url], for: .tool(.compress))
        XCTAssertEqual(model.imageProcessingRoute, .gifCompression)
        XCTAssertEqual(model.imageProcessingSource, .files)
        XCTAssertNil(model.batchExportMode)
    }

    func testCompressingFolderWithOneGIFReturnsToTheOriginalFolderPicker() async throws {
        let model = try await makeModel()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        let gif = try makeGIF(in: folder)
        model.selectImageProcessing(.compress)
        model.addProcessingSources([folder])
        try await model.startProcessingInputs()
        XCTAssertEqual(model.imageProcessingRoute, .gifCompression)
        XCTAssertEqual(model.gifCompression?.sourceURL, gif)
        model.returnToImageProcessingInput()
        XCTAssertEqual(model.imageProcessingRoute, .sourceSelection(.tool(.compress)))
        XCTAssertEqual(model.processingInputs, [folder])
        await model.cancelExportAndWait()
    }

    func testInvalidAndMultipleGIFInputsDoNotReplaceTheCurrentSourceChoice() async throws {
        let model = try await makeModel()
        let library = try XCTUnwrap(model.library)
        let first = try makeGIF(in: library.root)
        let second = library.root.appendingPathComponent("second.gif")
        try FileManager.default.copyItem(at: first, to: second)
        let broken = library.root.appendingPathComponent("broken.gif")
        try Data("GIF89a broken".utf8).write(to: broken)
        model.selectImageProcessingSource(.gifCompression)

        XCTAssertThrowsError(try model.prepareExternalImages([first, second], for: .gifCompression))
        XCTAssertThrowsError(try model.prepareExternalImages([broken], for: .gifCompression))

        XCTAssertEqual(model.imageProcessingRoute, .sourceSelection(.gifCompression))
        XCTAssertNil(model.gifCompression)
        XCTAssertNil(model.batchExportMode)
        XCTAssertTrue(library.images.isEmpty)
        XCTAssertThrowsError(try model.prepareExternalImages([first, second], for: .tool(.compress)))
        XCTAssertEqual(model.imageProcessingRoute, .sourceSelection(.gifCompression))
    }

    private func makeModel() async throws -> AppModel {
        let name = "Clipato.GIFCompressionRouteTests.\(UUID())"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let model = AppModel(root: root, shortcuts: ShortcutManager(defaults: defaults), defaults: defaults)
        let library = try XCTUnwrap(model.library)
        await library.cancelStorageWorkAndWait()
        addTeardownBlock {
            await model.cancelExportAndWait()
            await library.cancelStorageWorkAndWait()
            try XCTUnwrap(UserDefaults(suiteName: name)).removePersistentDomain(forName: name)
            try FileManager.default.removeItem(at: root)
        }
        return model
    }

    private func makeGIF(in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent("animation.gif")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, 3, nil))
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for component in [0.2, 0.5, 0.8] {
            let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(red: component, green: 0.4, blue: 0.6, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()),
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }
}
