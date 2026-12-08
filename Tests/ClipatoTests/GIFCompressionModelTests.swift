import AppKit
import ClipatoCore
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Clipato

@MainActor
final class GIFCompressionModelTests: XCTestCase {
    func testParameterChangesPublishOnlyTheLatestCompleteGIFAndHideRemovesItsTemporaryFile() async throws {
        let source = try makeGIF()
        let model = GIFCompressionModel(sourceURL: source)
        addTeardownBlock { await model.cancelAndWait() }
        model.options.maximumDimension = 16
        model.setActive(true)
        try await waitForCompletion(model)
        let initial = try XCTUnwrap(model.outputURL)
        XCTAssertEqual(try GIFCompressionStep.inspect(at: initial).width, 16)

        model.options.maximumDimension = 8
        XCTAssertNil(model.outputURL)
        XCTAssertFalse(model.canSave)
        model.options.maximumDimension = 12
        model.options.frameRate = 10
        try await waitForCompletion(model)

        let output = try XCTUnwrap(model.outputURL)
        XCTAssertEqual(try GIFCompressionStep.inspect(at: output).width, 12)
        XCTAssertEqual(model.resultInfo?.width, 12)
        XCTAssertEqual(model.resultInfo?.duration, model.sourceInfo?.duration)
        XCTAssertEqual(model.resultBytes, try Data(contentsOf: output).count)
        XCTAssertFalse(FileManager.default.fileExists(atPath: initial.path))
        model.setActive(false)
        XCTAssertNil(model.outputURL)
        await model.cancelAndWait()
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.deletingLastPathComponent().path))
        XCTAssertNil(model.sourceImage)

        model.setActive(true)
        try await waitForCompletion(model)
        XCTAssertEqual(model.resultInfo?.width, 12)
        XCTAssertNotEqual(model.outputURL, output)
        await model.cancelAndWait()
    }

    func testCancelDuringDebounceDoesNotProduceAnOutputAndRepeatedCloseIsSafe() async throws {
        let model = GIFCompressionModel(sourceURL: try makeGIF())
        addTeardownBlock { await model.cancelAndWait() }
        model.setActive(true)
        model.cancel()
        async let first: Void = model.cancelAndWait()
        async let second: Void = model.cancelAndWait()
        _ = await (first, second)
        XCTAssertTrue(model.isCancelled)
        XCTAssertFalse(model.isProcessing)
        XCTAssertFalse(model.canSave)
        XCTAssertNil(model.outputURL)
        XCTAssertNil(model.resultImage)
        XCTAssertNil(model.errorMessage)
    }

    func testReplacingTheSourceRefreshesOriginalMetadataAndFileSizeBeforeTheNextPreview() async throws {
        let source = try makeGIF()
        let model = GIFCompressionModel(sourceURL: source)
        addTeardownBlock { await model.cancelAndWait() }
        model.options.maximumDimension = 16
        model.setActive(true)
        try await waitForCompletion(model)
        let replacement = try Data(contentsOf: XCTUnwrap(model.outputURL))
        XCTAssertEqual(model.sourceInfo?.width, 32)

        try replacement.write(to: source, options: .atomic)
        model.retry()
        try await waitForCompletion(model)

        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.sourceInfo?.width, 16)
        XCTAssertEqual(model.sourceBytes, replacement.count)
        XCTAssertEqual(model.resultInfo?.duration, model.sourceInfo?.duration)
    }

    func testUnreadableGIFReportsAnErrorWithoutPublishingASuccessfulPreview() async throws {
        let source = try makeGIF()
        try Data("GIF89a incomplete".utf8).write(to: source)
        let model = GIFCompressionModel(sourceURL: source)
        addTeardownBlock { await model.cancelAndWait() }
        model.setActive(true)
        try await waitForCompletion(model)

        XCTAssertFalse(try XCTUnwrap(model.errorMessage).isEmpty)
        XCTAssertFalse(model.canSave)
        XCTAssertNil(model.outputURL)
        XCTAssertNil(model.resultInfo)
        await model.cancelAndWait()
    }

    private func waitForCompletion(_ model: GIFCompressionModel) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while model.isProcessing, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.isProcessing, "GIF processing did not finish")
    }

    private func makeGIF() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato.GIFCompressionModelTests.\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("source.gif")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, 6, nil))
        for index in 0..<6 {
            let context = try XCTUnwrap(CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8, bytesPerRow: 128,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(red: Double(index) / 6, green: 0.5, blue: 0.8, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 16))
            CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()),
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }
}
