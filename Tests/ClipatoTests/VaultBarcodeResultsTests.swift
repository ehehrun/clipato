import AppKit
import XCTest
@testable import Clipato

@MainActor
final class VaultBarcodeResultsTests: XCTestCase {
    func testReturningResultsClearsOldFiltersAndSelectsOnlyMatchesWithoutChangingStoredImages() throws {
        let (model, defaults) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let first = try addImage(to: library, named: "first.png")
        let second = try addImage(to: library, named: "second.png")
        let third = try addImage(to: library, named: "third.png")
        let collection = try library.createCollection(name: "Collected")
        try library.addToCollection(collection.id, assets: [.image(first.id)])
        let originalImages = try LibraryDatabase(root: library.root).images()
        let originalBytes = try originalImages.map { try Data(contentsOf: library.imageURL($0)) }
        model.query = "a name that excludes every result"
        defaults.set(CollectionFilter.unfiled.rawValue, forKey: "vaultCollectionFilter")
        model.selected = [second.id]
        model.prepareAssetScan([.image(third.id), .image(first.id), .image(second.id)], mode: .barcodes)

        model.showBarcodeResultsInVault([first.id, third.id])

        XCTAssertEqual(model.section, .images)
        XCTAssertEqual(model.vaultBarcodeFilterIDs, [first.id, third.id])
        XCTAssertEqual(model.selected, [first.id, third.id])
        XCTAssertEqual(model.query, "")
        XCTAssertEqual(defaults.string(forKey: "vaultCollectionFilter"), CollectionFilter.all.rawValue)
        XCTAssertNil(model.imageProcessingRoute)
        XCTAssertNil(model.imageProcessingSource)
        XCTAssertTrue(model.scanAssets.isEmpty)
        XCTAssertEqual(try LibraryDatabase(root: library.root).images(), originalImages)
        XCTAssertEqual(try originalImages.map { try Data(contentsOf: library.imageURL($0)) }, originalBytes)
        XCTAssertEqual(library.assets(in: collection.id), [.image(first.id)])
    }

    func testResultsCannotSelectImagesOutsideTheScanOrImagesDeletedSinceTheScanStarted() throws {
        let (model, _) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let first = try addImage(to: library, named: "first.png")
        let deleted = try addImage(to: library, named: "deleted.png")
        let outside = try addImage(to: library, named: "outside.png")
        model.prepareAssetScan([.image(first.id), .image(deleted.id)], mode: .barcodes)
        try LibraryDatabase(root: library.root).delete(deleted.id)
        try library.reloadImages()

        model.showBarcodeResultsInVault([first.id, deleted.id, outside.id, UUID()])

        XCTAssertEqual(model.vaultBarcodeFilterIDs, [first.id])
        XCTAssertEqual(model.selected, [first.id])
        XCTAssertEqual(Set(library.images.map(\.id)), [first.id, outside.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.imageURL(outside).path))
    }

    func testNoMatchesIsAnActiveEmptyFilterInsteadOfShowingEveryImage() throws {
        let (model, _) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let first = try addImage(to: library, named: "first.png")
        let second = try addImage(to: library, named: "second.png")
        model.selected = [first.id, second.id]
        model.prepareAssetScan([.image(first.id), .image(second.id)], mode: .barcodes)

        model.showBarcodeResultsInVault([])

        XCTAssertNotNil(model.vaultBarcodeFilterIDs)
        XCTAssertEqual(model.vaultBarcodeFilterIDs, [])
        XCTAssertTrue(model.selected.isEmpty)
        XCTAssertEqual(model.section, .images)
        XCTAssertTrue(matchingVaultImages(library.images, query: "", collectionFilter: .all,
                                         tagFilter: .all, collectionMembers: library.collectionMembers,
                                         barcodeFilterIDs: model.vaultBarcodeFilterIDs).isEmpty)
        XCTAssertEqual(Set(library.images.map(\.id)), [first.id, second.id])
    }

    func testExternalResultsCannotBeTurnedIntoVaultSelectionsOrImported() throws {
        let (model, _) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let image = try addImage(to: library, named: "vault.png")
        let externalDirectory = try temporaryDirectory()
        let externalURL = externalDirectory.appendingPathComponent("external.png")
        try FileManager.default.copyItem(at: library.imageURL(image), to: externalURL)
        let original = try Data(contentsOf: externalURL)
        model.selected = [image.id]
        try model.prepareExternalImages([externalURL], for: .scan(.barcodes))

        model.showBarcodeResultsInVault([image.id])

        XCTAssertNil(model.vaultBarcodeFilterIDs)
        XCTAssertEqual(model.section, .imageProcessing)
        XCTAssertEqual(model.imageProcessingRoute, .scanResults)
        XCTAssertEqual(model.imageProcessingSource, .files)
        XCTAssertEqual(model.externalScanURLs, [externalURL])
        XCTAssertEqual(model.selected, [image.id])
        XCTAssertEqual(library.images, [image])
        XCTAssertEqual(try Data(contentsOf: externalURL), original)
    }

    func testOtherScanModesCannotPublishBarcodeResults() throws {
        let (model, _) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let first = try addImage(to: library, named: "first.png")
        let second = try addImage(to: library, named: "second.png")
        for mode in [AssetScanMode.duplicates, .similarImages] {
            model.prepareAssetScan([.image(first.id), .image(second.id)], mode: mode)

            model.showBarcodeResultsInVault([first.id])

            XCTAssertNil(model.vaultBarcodeFilterIDs)
            XCTAssertEqual(model.section, .imageProcessing)
            XCTAssertEqual(model.scanMode, mode)
            XCTAssertEqual(model.scanAssets, [.image(first.id), .image(second.id)])
        }
    }

    func testClearingTheFilterRestoresTheLibraryWithoutLosingTheCurrentSelection() throws {
        let (model, _) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let first = try addImage(to: library, named: "first.png")
        let second = try addImage(to: library, named: "second.png")
        model.prepareAssetScan([.image(first.id), .image(second.id)], mode: .barcodes)
        model.showBarcodeResultsInVault([first.id])

        model.clearVaultBarcodeFilter()

        XCTAssertNil(model.vaultBarcodeFilterIDs)
        XCTAssertEqual(model.selected, [first.id])
        XCTAssertEqual(matchingVaultImages(library.images, query: "", collectionFilter: .all,
                                          tagFilter: .all, collectionMembers: library.collectionMembers,
                                          barcodeFilterIDs: model.vaultBarcodeFilterIDs), library.images)
    }

    func testMatchedIDsSurviveRenameAndFilteringPreservesTheCurrentSourceOrder() throws {
        let (model, _) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let first = try addImage(to: library, named: "first.png")
        let second = try addImage(to: library, named: "second.png")
        let third = try addImage(to: library, named: "third.png")
        model.prepareAssetScan([.image(first.id), .image(second.id), .image(third.id)], mode: .barcodes)
        model.showBarcodeResultsInVault([first.id, third.id])
        try library.rename(first, to: "renamed")
        let renamed = try XCTUnwrap(library.images.first { $0.id == first.id })

        let matches = matchingVaultImages([third, second, renamed], query: "", collectionFilter: .all,
                                          tagFilter: .all, collectionMembers: library.collectionMembers,
                                          barcodeFilterIDs: model.vaultBarcodeFilterIDs)

        XCTAssertEqual(matches, [third, renamed])
        XCTAssertEqual(renamed.filename, "renamed.png")
        XCTAssertEqual(model.selected, [first.id, third.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.imageURL(renamed).path))
    }

    func testBarcodeResultsRemainAnIntersectionWithSearchTagsAndCollectionFilters() throws {
        let (model, _) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let first = try addImage(to: library, named: "match-red.png", tag: .red)
        let blue = try addImage(to: library, named: "match-blue.png", tag: .blue)
        _ = try addImage(to: library, named: "match-outside.png", tag: .red)
        let collected = try addImage(to: library, named: "match-collected.png", tag: .red)
        let collection = try library.createCollection(name: "Collected")
        try library.addToCollection(collection.id, assets: [.image(collected.id)])
        let results: Set<UUID> = [first.id, blue.id, collected.id]

        let unfiled = matchingVaultImages(library.images, query: "match", collectionFilter: .unfiled,
                                         tagFilter: .tag(.red), collectionMembers: library.collectionMembers,
                                         barcodeFilterIDs: results)
        let allCollections = matchingVaultImages(library.images, query: "match", collectionFilter: .all,
                                                 tagFilter: .tag(.red), collectionMembers: library.collectionMembers,
                                                 barcodeFilterIDs: results)
        let search = matchingVaultImages(library.images, query: "collected", collectionFilter: .all,
                                        tagFilter: .all, collectionMembers: library.collectionMembers,
                                        barcodeFilterIDs: results)

        XCTAssertEqual(unfiled.map(\.id), [first.id])
        XCTAssertEqual(Set(allCollections.map(\.id)), [first.id, collected.id])
        XCTAssertEqual(search.map(\.id), [collected.id])
    }

    private func makeModel() throws -> (AppModel, UserDefaults) {
        let name = "Clipato.VaultBarcodeResultsTests.\(UUID())"
        let directory = try temporaryDirectory()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let model = AppModel(root: directory, shortcuts: ShortcutManager(defaults: defaults), defaults: defaults)
        let library = try XCTUnwrap(model.library)
        addTeardownBlock { @MainActor in
            await model.cancelExportAndWait()
            await library.cancelStorageWorkAndWait()
            defaults.removePersistentDomain(forName: name)
        }
        return (model, defaults)
    }

    private func addImage(to library: LibraryStore, named filename: String, tag: AssetTag? = nil) throws -> VaultImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8,
            bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        return try library.addImage(XCTUnwrap(context.makeImage()), source: "截图", filename: filename, tag: tag)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato-VaultBarcodeResults-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}
