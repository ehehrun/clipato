import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import XCTest
import os
@testable import Clipato

final class BarcodeRecognitionTests: XCTestCase {
    private let context = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])

    func testQRCodePreservesItsOriginalText() async throws {
        let payload = "  https://clipato.kodify.vip/?value=hello%20world#qr\n第二行 🙂  "
        let url = try write(qrCode(Data(payload.utf8)))

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertEqual(observations.count, 1)
        XCTAssertEqual(observations.first?.symbology, .qr)
        XCTAssertEqual(observations.first?.payloadStringValue, payload)
    }

    func testLinearBarcodeIsRecognizedAlongsideQRCodes() async throws {
        let payload = "123456789012"
        let url = try write(code128(payload))

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertEqual(observations.count, 1)
        XCTAssertEqual(observations.first?.symbology, .code128)
        XCTAssertEqual(observations.first?.payloadStringValue, payload)
    }

    func testMixedCodesRetainTheirCategoriesAndRepeatedContents() async throws {
        let qr = try qrCode(Data("same QR content".utf8))
        let url = try write(canvas(with: [qr, code128("9876543210"), qr]))

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertEqual(observations.count, 3)
        XCTAssertEqual(observations.filter { $0.symbology == .qr }.map(\.payloadStringValue),
                       ["same QR content", "same QR content"])
        XCTAssertEqual(observations.filter { $0.symbology == .code128 }.map(\.payloadStringValue), ["9876543210"])
    }

    func testBinaryQRCodeDoesNotRequireCopyableTextToMatch() async throws {
        let payload = Data([0x00, 0xFF, 0x80, 0xFE, 0x00, 0xC0, 0xAF, 0xF5, 0xFF, 0x01])
        let url = try write(qrCode(payload))

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertEqual(observations.count, 1)
        XCTAssertEqual(observations.first?.symbology, .qr)
    }

    func testBlankImageHasNoMatches() async throws {
        let image = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 500, height: 350))
        let url = try write(XCTUnwrap(context.createCGImage(image, from: image.extent)))

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertTrue(observations.isEmpty)
    }

    func testJPEGWithEXIFOrientationIsReadFromTheFile() async throws {
        let image = try canvas(with: [code128("2468013579")])
        let url = try write(image, type: .jpeg, orientation: .right)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual((properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value,
                       CGImagePropertyOrientation.right.rawValue)

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertEqual(observations.count, 1)
        XCTAssertEqual(observations.first?.symbology, .code128)
        XCTAssertEqual(observations.first?.payloadStringValue, "2468013579")
    }

    func testSingleFrameGIFRecognizesItsQRCode() async throws {
        let payload = "Clipato single-frame GIF"
        let url = try write(qrCode(Data(payload.utf8)), type: .gif)

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertEqual(observations.count, 1)
        XCTAssertEqual(observations.first?.symbology, .qr)
        XCTAssertEqual(observations.first?.payloadStringValue, payload)
    }

    func testAnimatedGIFRecognizesTheCodeInItsFirstFrame() async throws {
        let payload = "Clipato first GIF frame"
        let code = try qrCode(Data(payload.utf8))
        let url = try writeGIF(frames: [code, blankImage(width: code.width, height: code.height)])

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertEqual(observations.count, 1)
        XCTAssertEqual(observations.first?.symbology, .qr)
        XCTAssertEqual(observations.first?.payloadStringValue, payload)
    }

    func testAnimatedGIFDoesNotMatchACodeOnlyPresentInALaterFrame() async throws {
        let code = try qrCode(Data("Clipato later GIF frame".utf8))
        let url = try writeGIF(frames: [blankImage(width: code.width, height: code.height), code])

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertTrue(observations.isEmpty)
    }

    func testTIFFRecognizesItsQRCode() async throws {
        let payload = "Clipato TIFF image"
        let url = try write(qrCode(Data(payload.utf8)), type: .tiff)

        let observations = try await BarcodeRecognition.observations(in: url)

        XCTAssertEqual(observations.count, 1)
        XCTAssertEqual(observations.first?.symbology, .qr)
        XCTAssertEqual(observations.first?.payloadStringValue, payload)
    }

    func testDamagedAndMissingFilesThrowInsteadOfBeingReportedAsNoMatches() async throws {
        let directory = try temporaryDirectory()
        let damaged = directory.appendingPathComponent("damaged.png")
        let data = Data("not an image".utf8)
        try data.write(to: damaged)
        for url in [damaged, directory.appendingPathComponent("missing.png")] {
            do {
                _ = try await BarcodeRecognition.observations(in: url)
                XCTFail("An unreadable image must fail detection: \(url.lastPathComponent)")
            } catch {
                XCTAssertFalse(error is CancellationError)
                let fileError = error as NSError
                XCTAssertEqual(fileError.userInfo[NSFilePathErrorKey] as? String, url.path)
                XCTAssertNotNil(fileError.userInfo[NSUnderlyingErrorKey] as? NSError)
                XCTAssertTrue(fileError.localizedDescription.contains(url.lastPathComponent))
                XCTAssertFalse(fileError.localizedDescription.contains("zero-dimensioned"))
            }
        }
        XCTAssertEqual(try Data(contentsOf: damaged), data)
    }

    func testBatchContinuesPastUnreadableFilesAndRetainsMatchesAndFailuresInSourceOrder() async throws {
        let qrURL = try write(qrCode(Data("Clipato batch QR".utf8)))
        let blankURL = try write(blankImage(width: 400, height: 300))
        let barcodeURL = try write(code128("1234567890"))
        let directory = try temporaryDirectory()
        let missingURL = directory.appendingPathComponent("missing.png")
        let damagedURL = directory.appendingPathComponent("damaged.png")
        try Data("not an image".utf8).write(to: damagedURL)
        let existingURLs = [qrURL, blankURL, damagedURL, barcodeURL]
        let originals = try existingURLs.map { try Data(contentsOf: $0) }
        let inputs = [qrURL, missingURL, blankURL, damagedURL, barcodeURL]
        let progress = OSAllocatedUnfairLock(initialState: [(Int, Int)]())

        let result = try await BarcodeRecognition.matchingImages(in: inputs) { completed, total in
            progress.withLock { $0.append((completed, total)) }
        }

        XCTAssertEqual(result.matches, [qrURL, barcodeURL])
        XCTAssertEqual(result.failures.map { $0.url }, [missingURL, damagedURL])
        for failure in result.failures {
            let error = failure.error as NSError
            XCTAssertEqual(error.userInfo[NSFilePathErrorKey] as? String, failure.url.path)
            XCTAssertNotNil(error.userInfo[NSUnderlyingErrorKey] as? NSError)
        }
        let attempts = progress.withLock { $0 }
        XCTAssertEqual(attempts.last?.0, inputs.count)
        XCTAssertEqual(attempts.last?.1, inputs.count)
        XCTAssertTrue(attempts.allSatisfy { $0.1 == inputs.count })
        XCTAssertEqual(try existingURLs.map { try Data(contentsOf: $0) }, originals)
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingURL.path))
    }

    func testAllUnreadableInputsRemainFailuresRatherThanAnEmptySuccessfulScan() async throws {
        let directory = try temporaryDirectory()
        let missingURL = directory.appendingPathComponent("missing.png")
        let damagedURL = directory.appendingPathComponent("damaged.png")
        try Data("not an image".utf8).write(to: damagedURL)

        let result = try await BarcodeRecognition.matchingImages(in: [missingURL, damagedURL])

        XCTAssertTrue(result.matches.isEmpty)
        XCTAssertEqual(result.failures.map { $0.url }, [missingURL, damagedURL])
    }

    func testCancelledBatchThrowsInsteadOfReturningPartialMatchesOrFailures() async throws {
        let qrURL = try write(qrCode(Data("Clipato cancelled batch".utf8)))
        let blankURL = try write(blankImage(width: 400, height: 300))
        let operation = Task {
            try await BarcodeRecognition.matchingImages(in: [qrURL, blankURL]) { completed, _ in
                if completed == 1 { withUnsafeCurrentTask { $0!.cancel() } }
            }
        }

        do {
            _ = try await operation.value
            XCTFail("A cancelled batch must throw rather than publish partial results.")
        } catch is CancellationError {
        }
    }

    func testCancelledRecognitionDoesNotPublishMatches() async throws {
        let url = try write(qrCode(Data("cancelled detection".utf8)))
        let operation = Task {
            withUnsafeCurrentTask { $0!.cancel() }
            return try await BarcodeRecognition.observations(in: url)
        }

        do {
            _ = try await operation.value
            XCTFail("A cancelled recognition must not publish matches.")
        } catch is CancellationError {
        }
    }

    private func qrCode(_ payload: Data) throws -> CGImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = payload
        filter.correctionLevel = "M"
        let output = try XCTUnwrap(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        return try paddedImage(output, margin: 32)
    }

    private func code128(_ payload: String) throws -> CGImage {
        let filter = CIFilter.code128BarcodeGenerator()
        filter.message = Data(payload.utf8)
        filter.quietSpace = 20
        filter.barcodeHeight = 80
        let output = try XCTUnwrap(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 3, y: 2))
        return try paddedImage(output, margin: 32)
    }

    private func paddedImage(_ image: CIImage, margin: CGFloat) throws -> CGImage {
        let background = CIImage(color: .white).cropped(to: image.extent.insetBy(dx: -margin, dy: -margin))
        let padded = image.composited(over: background)
        return try XCTUnwrap(context.createCGImage(padded, from: padded.extent))
    }

    private func blankImage(width: Int, height: Int) throws -> CGImage {
        let image = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(context.createCGImage(image, from: image.extent))
    }

    private func canvas(with codes: [CGImage]) throws -> CGImage {
        let gap = 80
        let width = codes.reduce(gap) { $0 + $1.width + gap }
        let height = try XCTUnwrap(codes.map(\.height).max()) + gap * 2
        let canvas = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        canvas.setFillColor(CGColor(gray: 1, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        canvas.interpolationQuality = .none
        var x = gap
        for code in codes {
            canvas.draw(code, in: CGRect(x: x, y: gap, width: code.width, height: code.height))
            x += code.width + gap
        }
        return try XCTUnwrap(canvas.makeImage())
    }

    private func write(_ image: CGImage, type: UTType = .png,
                       orientation: CGImagePropertyOrientation = .up) throws -> URL {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("image.\(try XCTUnwrap(type.preferredFilenameExtension))")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        let properties: [CFString: Any] = [kCGImagePropertyOrientation: orientation.rawValue,
                                         kCGImageDestinationLossyCompressionQuality: 0.95]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func writeGIF(frames: [CGImage]) throws -> URL {
        let url = try temporaryDirectory().appendingPathComponent("animation.gif")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.gif.identifier as CFString, frames.count, nil))
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        for frame in frames {
            CGImageDestinationAddImage(destination, frame, [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]
            ] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), frames.count)
        return url
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato-BarcodeRecognition-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}
