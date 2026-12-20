@preconcurrency import AVFoundation
import ClipatoCore
import ImageIO
import XCTest
@testable import Clipato

final class GIFMovieConversionTests: XCTestCase {
    @MainActor
    func testMovieModelLoadsMetadataOnlyAndRequiresExplicitEncodingAfterEachChange() async throws {
        let source = try await movie()
        let model = GIFCompressionModel(sourceURL: source, isMovie: true)
        addTeardownBlock { await model.cancelAndWait() }
        model.setActive(true)
        try await waitForCompletion(model)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.sourceInfo?.width, 64)
        XCTAssertEqual(model.sourceInfo?.height, 48)
        XCTAssertNotNil(model.sourceImage)
        XCTAssertNotNil(model.sourceBytes)
        XCTAssertNil(model.outputURL)
        XCTAssertNil(model.resultImage)
        XCTAssertFalse(model.canSave)

        model.options = .init(frameRate: 4, width: 32, height: 24, targetBytes: 1_000_000)
        model.startTime = 0.5
        model.endTime = 1
        XCTAssertFalse(model.isProcessing)
        XCTAssertNil(model.outputURL)
        model.retry()
        try await waitForCompletion(model)
        XCTAssertNil(model.errorMessage)
        let first = try XCTUnwrap(model.outputURL)
        let info = try GIFCompressionStep.inspect(at: first)
        XCTAssertEqual(info.width, 32)
        XCTAssertEqual(info.height, 24)
        XCTAssertEqual(info.duration, 0.5, accuracy: 0.01)
        XCTAssertEqual(model.resultInfo, info)
        XCTAssertLessThanOrEqual(try XCTUnwrap(model.resultBytes), 1_000_000)
        XCTAssertTrue(model.canSave)

        model.options.colorCount = 64
        XCTAssertNil(model.outputURL)
        XCTAssertNil(model.resultImage)
        XCTAssertFalse(model.canSave)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertFalse(model.isProcessing)
        XCTAssertNil(model.outputURL)
        model.retry()
        try await waitForCompletion(model)
        XCTAssertNil(model.errorMessage)
        XCTAssertNotNil(model.outputURL)
        XCTAssertTrue(model.canSave)
        XCTAssertNotEqual(model.outputURL, first)
    }

    @MainActor
    func testMovieModelRejectsInvalidRangeAndCancellationLeavesNoPreview() async throws {
        let model = GIFCompressionModel(sourceURL: try await movie(), isMovie: true)
        addTeardownBlock { await model.cancelAndWait() }
        model.setActive(true)
        try await waitForCompletion(model)
        model.startTime = 0.8
        model.endTime = 0.2
        model.retry()
        try await waitForCompletion(model)
        XCTAssertFalse(try XCTUnwrap(model.errorMessage).isEmpty)
        XCTAssertNil(model.outputURL)
        XCTAssertNil(model.resultInfo)
        XCTAssertFalse(model.canSave)

        model.startTime = 0
        model.endTime = 1
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.outputURL)
        model.retry()
        model.cancel()
        await model.cancelAndWait()
        XCTAssertTrue(model.isCancelled)
        XCTAssertFalse(model.isProcessing)
        XCTAssertNil(model.outputURL)
        XCTAssertNil(model.resultImage)
        XCTAssertFalse(model.canSave)
    }

    @MainActor
    func testExternalMovieRoutesToManualGIFEditorWithoutImportingTheVideo() async throws {
        let source = try await movie()
        let original = try Data(contentsOf: source)
        let model = try await appModel()
        let library = try XCTUnwrap(model.library)

        model.selectImageProcessingSource(.gifCompression)
        XCTAssertTrue(model.addProcessingSources([source]))
        XCTAssertFalse(model.addProcessingSources([source.deletingLastPathComponent()]))
        try await model.startProcessingInputs()

        XCTAssertEqual(model.section, .imageProcessing)
        XCTAssertEqual(model.imageProcessingRoute, .gifCompression)
        XCTAssertEqual(model.imageProcessingSource, .files)
        let compression = try XCTUnwrap(model.gifCompression)
        XCTAssertTrue(compression.isMovie)
        XCTAssertEqual(compression.sourceURL, source)
        XCTAssertNil(compression.outputURL)
        XCTAssertTrue(library.images.isEmpty)
        XCTAssertTrue(library.videos.isEmpty)
        XCTAssertEqual(try Data(contentsOf: source), original)
        model.returnToImageProcessingInput()
        XCTAssertEqual(model.imageProcessingRoute, .sourceSelection(.gifCompression))
        XCTAssertEqual(model.processingInputs, [source])
        XCTAssertNil(model.gifCompression)
        await model.cancelExportAndWait()
    }

    func testMovieCreatesExactCanvasWithoutChangingTheOriginal() async throws {
        let source = try await movie()
        let original = try Data(contentsOf: source)
        let output = source.deletingLastPathComponent().appendingPathComponent("converted.gif")
        let input = try await GIFMovieConversion.inspect(source: source)
        XCTAssertEqual(input.width, 64)
        XCTAssertEqual(input.height, 48)
        XCTAssertEqual(input.duration, 1, accuracy: 0.001)
        let result = try await GIFMovieConversion.execute(source: source, output: output,
            options: .init(frameRate: 4, width: 32, height: 24, targetBytes: 1_000_000))

        XCTAssertEqual(result.width, 32)
        XCTAssertEqual(result.height, 24)
        XCTAssertEqual(result.duration, 1, accuracy: 0.01)
        XCTAssertEqual(result.loopCount, 0)
        XCTAssertEqual(result.frameCount, 4)
        XCTAssertEqual(try GIFCompressionStep.inspect(at: output), result)
        XCTAssertEqual(try Data(contentsOf: source), original)
        XCTAssertLessThanOrEqual(try Data(contentsOf: output).count, 1_000_000)
        try assertNoPartialFiles(beside: source)
    }

    func testSelectedTimeRangeExtractsItsOwnSceneAndPreservesDuration() async throws {
        let source = try await movie()
        let output = source.deletingLastPathComponent().appendingPathComponent("clip.gif")
        let result = try await GIFMovieConversion.execute(source: source, output: output,
            options: .init(frameRate: 4, width: 32, height: 24), startTime: 0.5, endTime: 1)

        XCTAssertEqual(result.duration, 0.5, accuracy: 0.01)
        XCTAssertEqual(result.frameCount, 2)
        let image = try firstFrame(output)
        let pixel = try rgba(image, x: image.width / 2, y: image.height / 2)
        XCTAssertGreaterThan(pixel.2, 200)
        XCTAssertLessThan(pixel.0, 60)
        let poster = try await GIFMovieConversion.poster(source: source, time: 0, maximumDimension: 32)
        let originalScene = try rgba(poster, x: poster.width / 2, y: poster.height / 2)
        XCTAssertGreaterThan(originalScene.0, 200)
        XCTAssertLessThan(originalScene.2, 60)
    }

    func testPreferredTransformIsAppliedBeforeSizingAndDoesNotIntroducePadding() async throws {
        let source = try await movie(rotated: true)
        let info = try await GIFMovieConversion.inspect(source: source)
        XCTAssertEqual(info.width, 48)
        XCTAssertEqual(info.height, 64)
        let poster = try await GIFMovieConversion.poster(source: source, maximumDimension: 32)
        XCTAssertEqual(poster.width, 24)
        XCTAssertEqual(poster.height, 32)
        let output = source.deletingLastPathComponent().appendingPathComponent("portrait.gif")
        let result = try await GIFMovieConversion.execute(source: source, output: output,
            options: .init(maximumDimension: 32, frameRate: 4))
        XCTAssertEqual(result.width, 24)
        XCTAssertEqual(result.height, 32)
        XCTAssertGreaterThan(try rgba(firstFrame(output), x: 1, y: 1).3, 240)
    }

    func testInvalidSettingsAndTimeRangesNeverPublishAnOutput() async throws {
        let source = try await movie()
        let output = source.deletingLastPathComponent().appendingPathComponent("invalid.gif")
        do {
            _ = try await GIFMovieConversion.execute(source: source, output: output, options: .init(width: -1, height: 24))
            XCTFail("Invalid dimensions were accepted")
        } catch { XCTAssertEqual(error as? GIFCompressionError, .invalidSettings) }
        let ranges: [(Double, Double?)] = [(-0.1, nil), (0, 2), (1, 1), (0.3, 0.305), (.nan, nil)]
        for (start, end) in ranges {
            do {
                _ = try await GIFMovieConversion.execute(source: source, output: output, startTime: start, endTime: end)
                XCTFail("Invalid time range was accepted")
            } catch {
                guard case GIFMovieConversionError.invalidRange = error else {
                    XCTFail("Unexpected error: \(error)")
                    continue
                }
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        try assertNoPartialFiles(beside: source)
    }

    func testOccupiedOutputAndOriginalVideoAreProtected() async throws {
        let source = try await movie()
        let original = try Data(contentsOf: source)
        let output = source.deletingLastPathComponent().appendingPathComponent("existing.gif")
        let existing = Data("A previous user export".utf8)
        try existing.write(to: output)
        do {
            _ = try await GIFMovieConversion.execute(source: source, output: output)
            XCTFail("An existing output was overwritten")
        } catch { XCTAssertEqual(try Data(contentsOf: output), existing) }
        do {
            _ = try await GIFMovieConversion.execute(source: source, output: source)
            XCTFail("The source video was overwritten")
        } catch {
            guard case GIFMovieConversionError.outputIsSource = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
        XCTAssertEqual(try Data(contentsOf: source), original)
        try assertNoPartialFiles(beside: source)
    }

    func testUnreachableByteBudgetDoesNotPublishAnOversizedResult() async throws {
        let source = try await movie()
        let output = source.deletingLastPathComponent().appendingPathComponent("too-small.gif")
        do {
            _ = try await GIFMovieConversion.execute(source: source, output: output,
                options: .init(frameRate: 4, width: 32, height: 24, targetBytes: 1))
            XCTFail("A one-byte GIF target was reported as successful")
        } catch {
            guard case GIFCompressionError.targetSizeUnreachable(let target, let minimum) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(target, 1)
            XCTAssertGreaterThan(minimum, target)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        try assertNoPartialFiles(beside: source)
    }

    func testCancellationRemovesTheIncompleteOutput() async throws {
        let source = try await movie()
        let output = source.deletingLastPathComponent().appendingPathComponent("cancelled.gif")
        let started = expectation(description: "Conversion worker started")
        let resume = DispatchSemaphore(value: 0)
        defer { resume.signal() }
        let task = Task {
            try await GIFMovieConversion.execute(source: source, output: output, options: .init(frameRate: 4)) { value in
                if value == 0 {
                    started.fulfill()
                    resume.wait()
                }
            }
        }
        await fulfillment(of: [started], timeout: 5)
        task.cancel()
        resume.signal()
        do { _ = try await task.value; XCTFail("Cancelled conversion succeeded") }
        catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        try assertNoPartialFiles(beside: source)
    }

    @MainActor
    private func waitForCompletion(_ model: GIFCompressionModel) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while model.isProcessing, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.isProcessing, "Movie GIF processing did not finish")
    }

    @MainActor
    private func appModel() async throws -> AppModel {
        let name = "Clipato.GIFMovieConversionRouteTests.\(UUID())"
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

    private func movie(rotated: Bool = false) async throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato.GIFMovieConversionTests.\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("source.mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 48
        ])
        input.expectsMediaDataInRealTime = false
        if rotated { input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 48, ty: 0) }
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 48
        ])
        XCTAssertTrue(writer.canAdd(input))
        writer.add(input)
        guard writer.startWriting() else { throw try XCTUnwrap(writer.error) }
        writer.startSession(atSourceTime: .zero)
        defer { if writer.status == .writing { writer.cancelWriting() } }
        for index in 0..<4 {
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while !input.isReadyForMoreMediaData, writer.status == .writing, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            guard input.isReadyForMoreMediaData else {
                if let error = writer.error { throw error }
                throw CocoaError(.fileWriteUnknown)
            }
            var pixels: CVPixelBuffer?
            let status = CVPixelBufferCreate(kCFAllocatorDefault, 64, 48, kCVPixelFormatType_32BGRA,
                [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary,
                &pixels)
            XCTAssertEqual(status, kCVReturnSuccess)
            let buffer = try XCTUnwrap(pixels)
            CVPixelBufferLockBaseAddress(buffer, [])
            let context = try XCTUnwrap(CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: 64, height: 48,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue))
            context.setFillColor(index < 2 ? CGColor(red: 1, green: 0, blue: 0, alpha: 1) : CGColor(red: 0, green: 0, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: 4)))
        }
        writer.endSession(atSourceTime: CMTime(seconds: 1, preferredTimescale: 600))
        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        XCTAssertEqual(writer.status, .completed)
        if let error = writer.error { throw error }
        return url
    }

    private func firstFrame(_ url: URL) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func rgba(_ image: CGImage, x: Int, y: Int) throws -> (UInt8, UInt8, UInt8, UInt8) {
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let offset = (y * image.width + x) * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
    }

    private func assertNoPartialFiles(beside source: URL) throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: source.deletingLastPathComponent().path)
        XCTAssertFalse(files.contains { $0.contains("partial") })
    }
}
