import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import ClipatoCore

final class GIFCompressionTests: XCTestCase {
    func testCompressionReducesFramesAndDimensionsButPreservesDurationAndFiniteLoopCount() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("source.gif")
        let output = directory.appendingPathComponent("compressed.gif")
        let frames = (0..<20).map { Frame(width: 128, height: 96, delay: 5, pixels: Array(repeating: UInt8($0 % 2 + 1), count: 128 * 96)) }
        let original = gif(width: 128, height: 96, frames: frames, loopCount: 3).data
        try original.write(to: source)

        let result = try GIFCompressionStep.execute(source: source, output: output,
            options: .init(maximumDimension: 64, frameRate: 5))

        XCTAssertEqual(result.width, 64)
        XCTAssertEqual(result.height, 48)
        XCTAssertEqual(result.frameCount, 5)
        XCTAssertEqual(result.duration, 1, accuracy: 0.000_001)
        XCTAssertEqual(result.loopCount, 3)
        let encoded = try GIFCompressionStep.inspect(at: output)
        XCTAssertEqual(encoded, result)
        XCTAssertLessThan(try Data(contentsOf: output).count, original.count)
        XCTAssertEqual(try Data(contentsOf: source), original)
        XCTAssertEqual(try delays(at: output), [0.2, 0.2, 0.2, 0.2, 0.2])
        var repeatExtension = Data([0x21, 0xFF, 11])
        repeatExtension.append(Data("NETSCAPE2.0".utf8))
        repeatExtension.append(contentsOf: [3, 1, 3, 0, 0])
        XCTAssertNotNil(original.range(of: repeatExtension))
        XCTAssertNotNil(try Data(contentsOf: output).range(of: repeatExtension))
        XCTAssertEqual(try playbackLoopCount(at: source), 4)
        XCTAssertEqual(try playbackLoopCount(at: output), 4)
    }

    func testSingleFrameGIFWithoutLoopMetadataKeepsItsCanvasAndDuration() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("single.gif")
        let output = directory.appendingPathComponent("result.gif")
        let frame = Frame(width: 3, height: 2, delay: 7, pixels: [1, 0, 0, 0, 0, 2])
        try gif(width: 3, height: 2, frames: [frame], loopCount: nil).data.write(to: source)

        let result = try GIFCompressionStep.execute(source: source, output: output,
            options: .init(maximumDimension: 960, frameRate: 30))

        XCTAssertEqual(result.width, 3)
        XCTAssertEqual(result.height, 2)
        XCTAssertEqual(result.frameCount, 1)
        XCTAssertEqual(result.duration, 0.07, accuracy: 0.000_001)
        XCTAssertNil(result.loopCount)
        XCTAssertEqual(try delays(at: output), [0.07])
        XCTAssertEqual(try pixels(at: source, frame: 0), try pixels(at: output, frame: 0))
    }

    func testVariableFrameDelaysKeepTheirFullTimelineWhenSampling() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("variable.gif")
        let output = directory.appendingPathComponent("sampled.gif")
        let times = [3, 7, 20, 5, 10, 15]
        let frames = times.enumerated().map { index, delay in
            Frame(width: 8, height: 6, delay: delay, pixels: Array(repeating: UInt8(index % 2 + 1), count: 48))
        }
        try gif(width: 8, height: 6, frames: frames, loopCount: 0).data.write(to: source)

        let result = try GIFCompressionStep.execute(source: source, output: output,
            options: .init(maximumDimension: 8, frameRate: 5))

        XCTAssertEqual(result.frameCount, 3)
        XCTAssertEqual(result.duration, 0.6, accuracy: 0.000_001)
        XCTAssertEqual(try delays(at: output).reduce(0, +), 0.6, accuracy: 0.000_001)
        XCTAssertEqual(try GIFCompressionStep.inspect(at: output).loopCount, 0)
    }

    func testLowFrameRateInputIsNotUpscaledOrGivenAdditionalFrames() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("small.gif")
        let output = directory.appendingPathComponent("result.gif")
        let frames = [20, 30, 40].map { Frame(width: 17, height: 11, delay: $0, pixels: Array(repeating: 1, count: 187)) }
        try gif(width: 17, height: 11, frames: frames, loopCount: nil).data.write(to: source)

        let result = try GIFCompressionStep.execute(source: source, output: output,
            options: .init(maximumDimension: 960, frameRate: 30))

        XCTAssertEqual(result.width, 17)
        XCTAssertEqual(result.height, 11)
        XCTAssertEqual(result.frameCount, 3)
        XCTAssertNil(result.loopCount)
        XCTAssertEqual(try delays(at: output), [0.2, 0.3, 0.4])
        XCTAssertEqual(try GIFCompressionStep.inspect(at: output), result)
    }

    func testHighFrameRateQuantizationDoesNotCreateZeroDurationFramesOrLoseTheTail() throws {
        let directory = try directory()
        for (rate, count) in [(80, 4), (99, 100)] {
            let source = directory.appendingPathComponent("source-\(rate).gif")
            let output = directory.appendingPathComponent("result-\(rate).gif")
            let frames = (0..<count).map { Frame(width: 3, height: 1, delay: 1, pixels: [UInt8($0 % 2 + 1), 0, 0]) }
            try gif(width: 3, height: 1, frames: frames, loopCount: 0).data.write(to: source)

            let result = try GIFCompressionStep.execute(source: source, output: output,
                options: .init(maximumDimension: 3, frameRate: rate))

            let encoded = try GIFCompressionStep.inspect(at: output)
            XCTAssertEqual(encoded, result)
            XCTAssertEqual(encoded.duration, Double(count) / 100, accuracy: 0.000_001)
            XCTAssertLessThanOrEqual(encoded.frameCount, count)
            XCTAssertTrue(try delays(at: output).allSatisfy { $0 > 0 })
        }
    }

    func testTransparentPixelsClearThePreviousFrameInsteadOfLeavingItsImageBehind() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("transparent.gif")
        let output = directory.appendingPathComponent("result.gif")
        let frames = [
            Frame(width: 3, height: 1, delay: 20, pixels: [1, 0, 0]),
            Frame(width: 3, height: 1, delay: 20, pixels: [0, 0, 2])
        ]
        try gif(width: 3, height: 1, frames: frames, loopCount: 0).data.write(to: source)

        _ = try GIFCompressionStep.execute(source: source, output: output,
            options: .init(maximumDimension: 3, frameRate: 30))

        let first = try pixels(at: output, frame: 0)
        let second = try pixels(at: output, frame: 1)
        XCTAssertEqual(first[3], 255)
        XCTAssertEqual(first[7], 0)
        XCTAssertEqual(first[11], 0)
        XCTAssertEqual(second[3], 0)
        XCTAssertEqual(second[7], 0)
        XCTAssertEqual(second[11], 255)
    }

    func testSubrectangleFramesKeepTheirCompositedCanvas() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("subrectangles.gif")
        let output = directory.appendingPathComponent("result.gif")
        let frames = [
            Frame(width: 3, height: 2, delay: 20, pixels: [1, 1, 1, 1, 1, 1], disposal: 1),
            Frame(width: 1, height: 1, delay: 20, pixels: [2], x: 1, disposal: 1),
            Frame(width: 1, height: 1, delay: 20, pixels: [2], x: 2, y: 1, disposal: 1)
        ]
        try gif(width: 3, height: 2, frames: frames, loopCount: 0).data.write(to: source)

        let result = try GIFCompressionStep.execute(source: source, output: output,
            options: .init(maximumDimension: 3, frameRate: 30))

        XCTAssertEqual(result.width, 3)
        XCTAssertEqual(result.height, 2)
        for frame in 0..<3 {
            XCTAssertEqual(try pixels(at: output, frame: frame), try pixels(at: source, frame: frame))
        }
    }

    func testDamagedLaterFrameAndTruncatedFileAreRejectedWithoutPublishingOutput() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("damaged.gif")
        let output = directory.appendingPathComponent("result.gif")
        let frame = Frame(width: 8, height: 6, delay: 5, pixels: Array(repeating: 1, count: 48))
        let fixture = gif(width: 8, height: 6, frames: [frame, frame, frame, frame], loopCount: 0)
        var damaged = fixture.data
        damaged[fixture.lzwOffsets[2]] = 0xFF
        try damaged.write(to: source)

        XCTAssertThrowsError(try GIFCompressionStep.execute(source: source, output: output,
            options: .init(maximumDimension: 8, frameRate: 1)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["damaged.gif"])

        try Data(fixture.data.dropLast(12)).write(to: source)
        XCTAssertThrowsError(try GIFCompressionStep.inspect(at: source))
        XCTAssertThrowsError(try GIFCompressionStep.execute(source: source, output: output))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testExistingOutputAndOriginalInputCannotBeOverwritten() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("source.gif")
        let output = directory.appendingPathComponent("existing.gif")
        let original = gif(width: 3, height: 1, frames: [Frame(width: 3, height: 1, delay: 10, pixels: [1, 0, 2])], loopCount: nil).data
        try original.write(to: source)
        let existing = Data("existing output".utf8)
        try existing.write(to: output)

        XCTAssertThrowsError(try GIFCompressionStep.execute(source: source, output: output))
        XCTAssertEqual(try Data(contentsOf: output), existing)
        XCTAssertThrowsError(try GIFCompressionStep.execute(source: source, output: source))
        XCTAssertEqual(try Data(contentsOf: source), original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(), ["existing.gif", "source.gif"])
    }

    func testCancellationDuringCompressionRemovesPartialOutput() async throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("source.gif")
        let output = directory.appendingPathComponent("result.gif")
        let frame = Frame(width: 32, height: 24, delay: 5, pixels: Array(repeating: 1, count: 768))
        try gif(width: 32, height: 24, frames: Array(repeating: frame, count: 20), loopCount: 0).data.write(to: source)
        let task = Task.detached {
            try GIFCompressionStep.execute(source: source, output: output) { value in
                if value >= 0.2 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["source.gif"])
    }

    func testExactCanvasKeepsAspectRatioTransparencyAndDoesNotUpscaleSmallFrames() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("canvas-source.gif")
        let output = directory.appendingPathComponent("canvas-result.gif")
        let frame = Frame(width: 8, height: 4, delay: 25, pixels: Array(repeating: 1, count: 32))
        try gif(width: 8, height: 4, frames: [frame], loopCount: 2).data.write(to: source)

        let result = try GIFCompressionStep.execute(source: source, output: output,
            options: .init(width: 16, height: 16))

        XCTAssertEqual(result.width, 16)
        XCTAssertEqual(result.height, 16)
        XCTAssertEqual(result.duration, 0.25, accuracy: 0.000_001)
        XCTAssertEqual(result.loopCount, 2)
        let rgba = try pixels(at: output, frame: 0)
        XCTAssertEqual(stride(from: 3, to: rgba.count, by: 4).filter { rgba[$0] != 0 }.count, 32)
        XCTAssertEqual(rgba[3], 0)
        XCTAssertEqual(rgba[(8 * 16 + 8) * 4 + 3], 255)
    }

    func testColorCountAndDitheringChangeActualEncodedPixels() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("gradient.gif")
        let low = directory.appendingPathComponent("low.gif")
        let dithered = directory.appendingPathComponent("dithered.gif")
        let image = try gradient(width: 64, height: 48, seed: 0)
        let info = GIFCompressionInfo(width: 64, height: 48, frameCount: 1, duration: 0.2, loopCount: 0)
        _ = try GIFCompressionStep.execute(sourceInfo: info, output: source, readFrame: { _ in image })

        _ = try GIFCompressionStep.execute(source: source, output: low, options: .init(colorCount: 32))
        _ = try GIFCompressionStep.execute(source: source, output: dithered, options: .init(colorCount: 32, dither: true))

        func colors(_ rgba: [UInt8]) -> Set<UInt32> {
            Set(stride(from: 0, to: rgba.count, by: 4).map { offset in
                let red = UInt32(rgba[offset]) << 24
                let green = UInt32(rgba[offset + 1]) << 16
                let blue = UInt32(rgba[offset + 2]) << 8
                let alpha = UInt32(rgba[offset + 3])
                return red | green | blue | alpha
            })
        }
        let originalPixels = try pixels(at: source, frame: 0)
        let lowPixels = try pixels(at: low, frame: 0)
        let ditheredPixels = try pixels(at: dithered, frame: 0)
        XCTAssertGreaterThan(colors(originalPixels).count, 32)
        XCTAssertLessThanOrEqual(colors(lowPixels).count, 32)
        XCTAssertLessThanOrEqual(colors(ditheredPixels).count, 32)
        XCTAssertNotEqual(lowPixels, ditheredPixels)
        XCTAssertEqual(try GIFCompressionStep.inspect(at: low).duration, info.duration, accuracy: 0.000_001)
        XCTAssertEqual(try GIFCompressionStep.inspect(at: dithered).loopCount, 0)
    }

    func testTargetSizeIsVerifiedAgainstActualBytesWithoutChangingCanvasOrDuration() throws {
        let directory = try directory()
        let source = directory.appendingPathComponent("movie.gif")
        let output = directory.appendingPathComponent("target.gif")
        let info = GIFCompressionInfo(width: 64, height: 48, frameCount: 20, duration: 1, loopCount: 3)
        let options = GIFCompressionOptions(maximumDimension: 64, frameRate: 20)
        _ = try GIFCompressionStep.execute(sourceInfo: info, output: source, options: options,
            readFrame: { try self.gradient(width: 64, height: 48, seed: Int(($0 * 100).rounded())) })
        let target = try Data(contentsOf: source).count / 2
        var targetOptions = options
        targetOptions.targetBytes = target

        let result = try GIFCompressionStep.execute(source: source, output: output, options: targetOptions)

        XCTAssertLessThanOrEqual(try Data(contentsOf: output).count, target)
        XCTAssertEqual(result.width, info.width)
        XCTAssertEqual(result.height, info.height)
        XCTAssertEqual(result.duration, info.duration, accuracy: 0.000_001)
        XCTAssertEqual(result.loopCount, info.loopCount)
        XCTAssertEqual(try GIFCompressionStep.inspect(at: output), result)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: directory.path).contains { $0.hasSuffix("partial.gif") })
    }

    func testUnreachableTargetHasBoundedAttemptsAndDoesNotPublishAnOversizedFile() throws {
        let directory = try directory()
        let output = directory.appendingPathComponent("impossible.gif")
        let info = GIFCompressionInfo(width: 32, height: 24, frameCount: 30, duration: 1, loopCount: 0)
        let image = try gradient(width: 32, height: 24, seed: 0)
        var attempts = 0
        XCTAssertThrowsError(try GIFCompressionStep.execute(sourceInfo: info, output: output,
            options: .init(frameRate: 30, width: 32, height: 24, targetBytes: 1), readFrame: { time in
                if time == 0 { attempts += 1 }
                return image
            })) { error in
                guard let failure = error as? GIFCompressionError,
                      case .targetSizeUnreachable(let target, let minimum) = failure else {
                    return XCTFail("Expected a measured target-size failure, got \(error)")
                }
                XCTAssertEqual(target, 1)
                XCTAssertGreaterThan(minimum, target)
            }
        XCTAssertGreaterThan(attempts, 1)
        XCTAssertLessThanOrEqual(attempts, 8)
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    func testFrameReaderKeepsFractionalDurationAndNeverReadsPastItsEnd() throws {
        let directory = try directory()
        let output = directory.appendingPathComponent("reader.gif")
        let image = try gradient(width: 12, height: 8, seed: 0)
        let info = GIFCompressionInfo(width: 12, height: 8, frameCount: 12, duration: 0.37, loopCount: 0)
        var times = [Double]()
        let result = try GIFCompressionStep.execute(sourceInfo: info, output: output,
            options: .init(frameRate: 5), readFrame: { time in
                times.append(time)
                return image
            })
        XCTAssertEqual(times.count, 2)
        XCTAssertEqual(times.first, 0)
        XCTAssertTrue(times.allSatisfy { $0 >= 0 && $0 < info.duration })
        XCTAssertEqual(result.duration, info.duration, accuracy: 0.000_001)
        XCTAssertEqual(try delays(at: output).reduce(0, +), info.duration, accuracy: 0.000_001)
        XCTAssertEqual(result.frameCount, 2)
    }

    func testInvalidCanvasPaletteAndBudgetAreRejectedBeforeReadingFrames() throws {
        let directory = try directory()
        let image = try gradient(width: 12, height: 8, seed: 0)
        let info = GIFCompressionInfo(width: 12, height: 8, frameCount: 1, duration: 1, loopCount: nil)
        let invalid = [GIFCompressionOptions(width: 320), .init(width: 0, height: 240),
                       .init(width: 32768, height: 32768), .init(colorCount: 255), .init(targetBytes: 0)]
        for (index, options) in invalid.enumerated() {
            var read = false
            let output = directory.appendingPathComponent("invalid-\(index).gif")
            XCTAssertThrowsError(try GIFCompressionStep.execute(sourceInfo: info, output: output, options: options, readFrame: { _ in
                read = true
                return image
            })) { error in XCTAssertEqual(error as? GIFCompressionError, .invalidSettings) }
            XCTAssertFalse(read)
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        }
    }

    private func gradient(width: Int, height: Int, seed: Int) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                bytes[offset] = UInt8(truncatingIfNeeded: x * 5 + y * 3 + seed * 13)
                bytes[offset + 1] = UInt8(truncatingIfNeeded: x * 3 + y * 7 + seed * 29)
                bytes[offset + 2] = UInt8(truncatingIfNeeded: x * 11 + y * 5 + seed * 17)
                bytes[offset + 3] = 255
            }
        }
        return try XCTUnwrap(context.makeImage())
    }

    private struct Frame {
        let width: Int
        let height: Int
        let delay: Int
        let pixels: [UInt8]
        var x = 0
        var y = 0
        var disposal = 2
    }

    // Clear before each pixel keeps the fixture's LZW codes at 3 bits, independently of ImageIO's encoder.
    private func gif(width: Int, height: Int, frames: [Frame], loopCount: Int?) -> (data: Data, lzwOffsets: [Int]) {
        var data = Data("GIF89a".utf8)
        func word(_ value: Int) { data.append(contentsOf: [UInt8(value & 255), UInt8(value >> 8)]) }
        word(width)
        word(height)
        data.append(contentsOf: [0xF1, 0, 0, 0, 0, 0, 255, 0, 0, 0, 0, 255, 255, 255, 255])
        if let loopCount {
            data.append(contentsOf: [0x21, 0xFF, 11])
            data.append(Data("NETSCAPE2.0".utf8))
            data.append(contentsOf: [3, 1])
            word(loopCount)
            data.append(0)
        }
        var offsets = [Int]()
        for frame in frames {
            precondition(frame.pixels.count == frame.width * frame.height)
            data.append(contentsOf: [0x21, 0xF9, 4, UInt8(frame.disposal << 2 | 1)])
            word(frame.delay)
            data.append(contentsOf: [0, 0, 0x2C])
            word(frame.x)
            word(frame.y)
            word(frame.width)
            word(frame.height)
            data.append(0)
            offsets.append(data.count)
            data.append(2)
            var compressed = Data()
            var bits: UInt32 = 0
            var bitCount = 0
            func code(_ value: UInt8) {
                bits |= UInt32(value) << bitCount
                bitCount += 3
                while bitCount >= 8 {
                    compressed.append(UInt8(bits & 255))
                    bits >>= 8
                    bitCount -= 8
                }
            }
            for pixel in frame.pixels { code(4); code(pixel) }
            code(5)
            if bitCount > 0 { compressed.append(UInt8(bits & 255)) }
            var cursor = 0
            while cursor < compressed.count {
                let length = min(255, compressed.count - cursor)
                data.append(UInt8(length))
                data.append(compressed.subdata(in: cursor..<(cursor + length)))
                cursor += length
            }
            data.append(0)
        }
        data.append(0x3B)
        return (data, offsets)
    }

    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GIFCompressionTests-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func delays(at url: URL) throws -> [Double] {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try (0..<CGImageSourceGetCount(source)).map { index in
            let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any])
            let gif = try XCTUnwrap(properties[kCGImagePropertyGIFDictionary] as? [CFString: Any])
            return try XCTUnwrap(gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
        }
    }

    private func playbackLoopCount(at url: URL) throws -> Int {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyProperties(source, nil) as? [CFString: Any])
        let gif = try XCTUnwrap(properties[kCGImagePropertyGIFDictionary] as? [CFString: Any])
        return try XCTUnwrap(gif[kCGImagePropertyGIFLoopCount] as? Int)
    }

    private func pixels(at url: URL, frame: Int) throws -> [UInt8] {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, frame, nil))
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4))
    }
}
