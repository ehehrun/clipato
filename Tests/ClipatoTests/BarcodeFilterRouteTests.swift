import AppKit
import XCTest
@testable import Clipato

@MainActor
final class BarcodeFilterRouteTests: XCTestCase {
    func testBarcodeModeAcceptsOnlyImagesAndKeepsTheirSourceOrder() {
        let first = CollectionAsset.image(UUID())
        let second = CollectionAsset.image(UUID())
        let video = CollectionAsset.video(URL(fileURLWithPath: "/tmp/clip.mp4"))

        XCTAssertEqual(AssetScanMode.barcodes.eligibleAssets(in: [first, .session(UUID()), video, second]),
                       [first, second])
        XCTAssertEqual(AssetScanMode.barcodes.minimumSelectionCount, 1)
    }

    func testOneVaultImageCanBeFilteredAndReturningRestoresItsSelection() throws {
        let model = try makeModel()
        let library = try XCTUnwrap(model.library)
        let image = try addImage(to: library)
        let original = try Data(contentsOf: library.imageURL(image))

        model.chooseVaultImageProcessing(.scan(.barcodes))
        model.prepareAssetScan([.image(image.id)], mode: .barcodes)

        XCTAssertEqual(model.section, .imageProcessing)
        XCTAssertEqual(model.imageProcessingRoute, .scanResults)
        XCTAssertEqual(model.imageProcessingSource, .vault)
        XCTAssertEqual(model.scanMode, .barcodes)
        XCTAssertEqual(model.scanAssets, [.image(image.id)])
        XCTAssertTrue(model.externalScanURLs.isEmpty)

        model.returnToImageProcessingInput()

        XCTAssertEqual(model.imageProcessingRoute, .scanSelection)
        XCTAssertEqual(model.imageProcessingSource, .vault)
        XCTAssertEqual(model.scanMode, .barcodes)
        XCTAssertEqual(model.selected, [image.id])
        XCTAssertTrue(model.scanAssets.isEmpty)
        XCTAssertEqual(library.images, [image])
        XCTAssertEqual(try Data(contentsOf: library.imageURL(image)), original)
    }

    func testOneExternalImageUsesTheFileSourceWithoutImportingAndReturnsToSourceChoice() throws {
        let model = try makeModel()
        let library = try XCTUnwrap(model.library)
        let image = try addImage(to: library)
        let url = try externalCopy(of: image, in: library)
        let original = try Data(contentsOf: url)
        model.selectImageProcessingSource(.scan(.barcodes))

        try model.prepareExternalImages([url], for: .scan(.barcodes))

        XCTAssertEqual(model.section, .imageProcessing)
        XCTAssertEqual(model.imageProcessingRoute, .scanResults)
        XCTAssertEqual(model.imageProcessingSource, .files)
        XCTAssertEqual(model.scanMode, .barcodes)
        XCTAssertEqual(model.externalScanURLs, [url])
        XCTAssertTrue(model.scanAssets.isEmpty)
        XCTAssertEqual(library.images, [image])

        model.returnToImageProcessingInput()

        XCTAssertEqual(model.imageProcessingRoute, .sourceSelection(.scan(.barcodes)))
        XCTAssertNil(model.imageProcessingSource)
        XCTAssertTrue(model.externalScanURLs.isEmpty)
        XCTAssertEqual(library.images, [image])
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testEmptyAndNonImageScopesCannotStartOrReplaceAFilter() throws {
        let model = try makeModel()
        let library = try XCTUnwrap(model.library)
        let image = try addImage(to: library)
        let scopes: [[CollectionAsset]] = [[], [.video(library.root.appendingPathComponent("clip.mp4")), .session(UUID())]]
        for scope in scopes {
            model.prepareAssetScan(scope, mode: .barcodes)
            XCTAssertNil(model.imageProcessingRoute)
            XCTAssertTrue(model.scanAssets.isEmpty)
        }

        model.prepareAssetScan([.image(image.id)], mode: .barcodes)
        for scope in scopes {
            model.prepareAssetScan(scope, mode: .barcodes)
            XCTAssertEqual(model.imageProcessingRoute, .scanResults)
            XCTAssertEqual(model.scanMode, .barcodes)
            XCTAssertEqual(model.scanAssets, [.image(image.id)])
        }
    }

    func testDuplicateAndSimilarityScansStillRejectASingleImage() throws {
        let model = try makeModel()
        let library = try XCTUnwrap(model.library)
        let image = try addImage(to: library)
        let url = try externalCopy(of: image, in: library)
        let original = try Data(contentsOf: url)

        for mode in [AssetScanMode.duplicates, .similarImages] {
            model.dismissImageProcessing()
            model.prepareAssetScan([.image(image.id)], mode: mode)
            XCTAssertNil(model.imageProcessingRoute)
            XCTAssertTrue(model.scanAssets.isEmpty)

            model.selectImageProcessingSource(.scan(mode))
            XCTAssertThrowsError(try model.prepareExternalImages([url], for: .scan(mode)))
            XCTAssertEqual(model.imageProcessingRoute, .sourceSelection(.scan(mode)))
            XCTAssertNil(model.imageProcessingSource)
            XCTAssertTrue(model.externalScanURLs.isEmpty)
        }
        XCTAssertEqual(try Data(contentsOf: url), original)
        XCTAssertEqual(library.images, [image])
    }

    func testInvalidExternalInputsPreserveTheActiveRouteAndEveryExistingFile() throws {
        let model = try makeModel()
        let library = try XCTUnwrap(model.library)
        let image = try addImage(to: library)
        let validURL = try externalCopy(of: image, in: library)
        let validData = try Data(contentsOf: validURL)
        let damagedURL = validURL.deletingLastPathComponent().appendingPathComponent("damaged.png")
        let damagedData = Data("damaged image".utf8)
        try damagedData.write(to: damagedURL)
        model.prepareAssetScan([.image(image.id)], mode: .barcodes)

        for urls in [[], [validURL, damagedURL]] {
            XCTAssertThrowsError(try model.prepareExternalImages(urls, for: .scan(.barcodes)))
            XCTAssertEqual(model.imageProcessingRoute, .scanResults)
            XCTAssertEqual(model.imageProcessingSource, .vault)
            XCTAssertEqual(model.scanMode, .barcodes)
            XCTAssertEqual(model.scanAssets, [.image(image.id)])
            XCTAssertTrue(model.externalScanURLs.isEmpty)
        }
        XCTAssertEqual(try Data(contentsOf: validURL), validData)
        XCTAssertEqual(try Data(contentsOf: damagedURL), damagedData)
        XCTAssertEqual(library.images, [image])
    }

    private func makeModel() throws -> AppModel {
        let name = "Clipato.BarcodeFilterRouteTests.\(UUID().uuidString)"
        let directory = try temporaryDirectory()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let model = AppModel(root: directory, shortcuts: ShortcutManager(defaults: defaults), defaults: defaults)
        let library = try XCTUnwrap(model.library)
        addTeardownBlock { @MainActor in
            await model.cancelExportAndWait()
            await library.cancelStorageWorkAndWait()
            defaults.removePersistentDomain(forName: name)
        }
        return model
    }

    private func addImage(to library: LibraryStore) throws -> VaultImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8,
            bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return try library.addImage(XCTUnwrap(context.makeImage()), source: "截图")
    }

    private func externalCopy(of image: VaultImage, in library: LibraryStore) throws -> URL {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("external.png")
        try FileManager.default.copyItem(at: library.imageURL(image), to: url)
        return url
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato-BarcodeFilterRoute-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}
