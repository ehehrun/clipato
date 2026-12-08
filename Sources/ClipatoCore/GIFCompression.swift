import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct GIFCompressionOptions: Equatable, Sendable {
    public var maximumDimension: Int
    public var frameRate: Int
    public var width: Int?
    public var height: Int?
    public var colorCount: Int
    public var dither: Bool
    public var targetBytes: Int?

    public init(maximumDimension: Int = 960, frameRate: Int = 15, width: Int? = nil, height: Int? = nil,
                colorCount: Int = 256, dither: Bool = false, targetBytes: Int? = nil) {
        self.maximumDimension = maximumDimension
        self.frameRate = frameRate
        self.width = width
        self.height = height
        self.colorCount = colorCount
        self.dither = dither
        self.targetBytes = targetBytes
    }

    public func validate() throws {
        guard (1...ImageResizeStep.maximumDimension).contains(maximumDimension), (1...100).contains(frameRate),
              [32, 64, 128, 256].contains(colorCount), targetBytes == nil || targetBytes! > 0 else {
            throw GIFCompressionError.invalidSettings
        }
        switch (width, height) {
        case (nil, nil): break
        case (.some(let width), .some(let height)):
            guard (1...ImageResizeStep.maximumDimension).contains(width),
                  (1...ImageResizeStep.maximumDimension).contains(height),
                  width * height <= ImageResizeStep.maximumPixels else { throw GIFCompressionError.invalidSettings }
        default: throw GIFCompressionError.invalidSettings
        }
    }
}

public struct GIFCompressionInfo: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let frameCount: Int
    public let duration: Double
    public let loopCount: Int?

    public init(width: Int, height: Int, frameCount: Int, duration: Double, loopCount: Int?) {
        self.width = width
        self.height = height
        self.frameCount = frameCount
        self.duration = duration
        self.loopCount = loopCount
    }
}

public enum GIFCompressionError: Error, LocalizedError, Equatable, Sendable {
    case invalidSettings
    case unreadableGIF(URL)
    case invalidFrame(Int)
    case encodingFailed
    case targetSizeUnreachable(targetBytes: Int, minimumBytes: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidSettings: return "GIF dimensions must be from 1 to 32768 pixels, the frame rate from 1 to 100, and colors 32, 64, 128 or 256."
        case .unreadableGIF(let url): return "Cannot read a complete GIF: \(url.path)"
        case .invalidFrame(let index): return "Cannot decode GIF frame \(index + 1)."
        case .encodingFailed: return "Cannot encode the compressed GIF."
        case .targetSizeUnreachable(let targetBytes, let minimumBytes):
            return "The GIF could not fit within \(targetBytes) bytes. The smallest measured result was \(minimumBytes) bytes; reduce its dimensions or duration."
        }
    }
}

public enum GIFCompressionStep {
    public static func inspect(at url: URL) throws -> GIFCompressionInfo {
        let input = try readInput(at: url)
        return input.info
    }

    public static func execute(source: URL, output: URL, options: GIFCompressionOptions = .init(),
                               progress: @escaping @Sendable (Double) -> Void = { _ in }) throws -> GIFCompressionInfo {
        try options.validate()
        let input = try readInput(at: source)
        let size = dimensions(source: input.info, options: options)
        let scale = min(1, Double(size.width) / Double(input.info.width), Double(size.height) / Double(input.info.height))
        let thumbnailDimension = max(1, Int((Double(max(input.info.width, input.info.height)) * scale).rounded(.up)))
        return try encode(output: output, options: options, progress: progress) { candidate, temporary, report in
            let frames = sampledFrames(delays: input.delays, frameRate: candidate.frameRate)
            let encoder = try GIFFrameEncoder(output: temporary, width: size.width, height: size.height,
                loopCount: input.info.loopCount, colorCount: candidate.colorCount, dither: candidate.dither)
            var selected = 0
            var reportedPercent = -1
            for index in 0..<input.info.frameCount {
                try Task.checkCancellation()
                try autoreleasepool {
                    defer { CGImageSourceRemoveCacheAtIndex(input.source, index) }
                    // Decode skipped GIF frames too: later frames can depend on their disposal/compositing.
                    guard let image = CGImageSourceCreateThumbnailAtIndex(input.source, index, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: thumbnailDimension,
                        kCGImageSourceShouldCache: false,
                        kCGImageSourceShouldCacheImmediately: true
                    ] as CFDictionary), CGImageSourceGetStatusAtIndex(input.source, index) == .statusComplete else {
                        throw GIFCompressionError.invalidFrame(index)
                    }
                    guard selected < frames.count, frames[selected].index == index else { return }
                    try encoder.append(image, durationCentiseconds: frames[selected].duration)
                    selected += 1
                }
                let percent = (index + 1) * 100 / input.info.frameCount
                if percent > reportedPercent {
                    reportedPercent = percent
                    report(Double(percent) / 100)
                }
            }
            let count = try encoder.finish()
            return GIFCompressionInfo(width: size.width, height: size.height, frameCount: count,
                                      duration: input.info.duration, loopCount: input.info.loopCount)
        }
    }

    // The reader supplies one composited, correctly oriented frame at a relative time in seconds.
    public static func execute(sourceInfo: GIFCompressionInfo, output: URL, options: GIFCompressionOptions = .init(),
                               readFrame: (Double) throws -> CGImage,
                               progress: @escaping @Sendable (Double) -> Void = { _ in }) throws -> GIFCompressionInfo {
        try options.validate()
        guard (1...ImageResizeStep.maximumDimension).contains(sourceInfo.width),
              (1...ImageResizeStep.maximumDimension).contains(sourceInfo.height),
              sourceInfo.width * sourceInfo.height <= ImageResizeStep.maximumPixels,
              sourceInfo.frameCount > 0, sourceInfo.duration.isFinite, sourceInfo.duration > 0,
              sourceInfo.duration * 100 < Double(Int.max),
              sourceInfo.loopCount == nil || (0...65535).contains(sourceInfo.loopCount!) else {
            throw GIFCompressionError.invalidSettings
        }
        let size = dimensions(source: sourceInfo, options: options)
        let total = max(1, Int((sourceInfo.duration * 100).rounded()))
        return try encode(output: output, options: options, progress: progress) { candidate, temporary, report in
            let desired = min(Double(total), (Double(total) * Double(candidate.frameRate) / 100).rounded(.up))
            let count = min(sourceInfo.frameCount, max(1, Int(desired)))
            let encoder = try GIFFrameEncoder(output: temporary, width: size.width, height: size.height,
                loopCount: sourceInfo.loopCount, colorCount: candidate.colorCount, dither: candidate.dither)
            for index in 0..<count {
                try Task.checkCancellation()
                let start = Int(Double(index) * Double(total) / Double(count))
                let end = Int(Double(index + 1) * Double(total) / Double(count))
                try autoreleasepool {
                    let image = try readFrame(Double(start) / 100)
                    try encoder.append(image, durationCentiseconds: end - start)
                }
                report(Double(index + 1) / Double(count))
            }
            let encodedCount = try encoder.finish()
            return GIFCompressionInfo(width: size.width, height: size.height, frameCount: encodedCount,
                                      duration: Double(total) / 100, loopCount: sourceInfo.loopCount)
        }
    }

    private static func dimensions(source: GIFCompressionInfo, options: GIFCompressionOptions) -> (width: Int, height: Int) {
        if let width = options.width, let height = options.height { return (width, height) }
        let scale = min(1, Double(options.maximumDimension) / Double(max(source.width, source.height)))
        return (max(1, Int((Double(source.width) * scale).rounded(.down))),
                max(1, Int((Double(source.height) * scale).rounded(.down))))
    }

    private static func encode(output: URL, options: GIFCompressionOptions, progress: @escaping @Sendable (Double) -> Void,
                               write: (GIFCompressionOptions, URL, (Double) -> Void) throws -> GIFCompressionInfo) throws -> GIFCompressionInfo {
        try Task.checkCancellation()
        var existing = stat()
        if lstat(output.path, &existing) == 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(EEXIST), userInfo: [NSFilePathErrorKey: output.path]) }
        if errno != ENOENT { throw posixError(at: output) }
        let attempts = candidates(for: options)
        var smallest = Int.max
        progress(0)
        for (index, candidate) in attempts.enumerated() {
            try Task.checkCancellation()
            let temporary = output.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).partial.gif")
            defer { _ = unlink(temporary.path) }
            let info = try write(candidate, temporary) { value in
                progress((Double(index) + value) / Double(attempts.count))
            }
            try Task.checkCancellation()
            let attributes = try FileManager.default.attributesOfItem(atPath: temporary.path)
            let bytes = (attributes[.size] as! NSNumber).intValue
            smallest = min(smallest, bytes)
            if let target = options.targetBytes, bytes > target { continue }
            guard renamex_np(temporary.path, output.path, UInt32(RENAME_EXCL)) == 0 else { throw posixError(at: output) }
            progress(1)
            return info
        }
        throw GIFCompressionError.targetSizeUnreachable(targetBytes: options.targetBytes!, minimumBytes: smallest)
    }

    private static func candidates(for options: GIFCompressionOptions) -> [GIFCompressionOptions] {
        guard options.targetBytes != nil else { return [options] }
        var result = [GIFCompressionOptions]()
        func add(colors: Int, rate: Int) {
            var candidate = options
            candidate.colorCount = colors
            candidate.frameRate = rate
            if !result.contains(candidate) { result.append(candidate) }
        }
        for colors in [256, 128, 64, 32] where colors <= options.colorCount { add(colors: colors, rate: options.frameRate) }
        let half = max(1, options.frameRate / 2)
        add(colors: min(64, options.colorCount), rate: half)
        add(colors: 32, rate: half)
        add(colors: 32, rate: max(1, options.frameRate / 4))
        add(colors: 32, rate: 1)
        return result
    }

    private static func readInput(at url: URL) throws -> (source: CGImageSource, info: GIFCompressionInfo, delays: [Int]) {
        try Task.checkCancellation()
        let header = try readHeader(at: url)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(source) == UTType.gif.identifier as CFString,
              CGImageSourceGetStatus(source) == .statusComplete,
              header.width > 0, header.height > 0,
              header.width <= ImageResizeStep.maximumDimension, header.height <= ImageResizeStep.maximumDimension,
              header.width * header.height <= ImageResizeStep.maximumPixels else { throw GIFCompressionError.unreadableGIF(url) }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { throw GIFCompressionError.unreadableGIF(url) }
        var delays = [Int]()
        delays.reserveCapacity(count)
        for index in 0..<count {
            try Task.checkCancellation()
            let delay = try autoreleasepool { () throws -> Int in
                guard let frame = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                      CGImageSourceGetStatusAtIndex(source, index) == .statusComplete else {
                    throw GIFCompressionError.invalidFrame(index)
                }
                let properties = frame[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                let seconds: Double
                if let raw = properties?[kCGImagePropertyGIFUnclampedDelayTime] as? Double, raw > 0 {
                    seconds = raw
                } else if let playback = properties?[kCGImagePropertyGIFDelayTime] as? Double, playback > 0 {
                    seconds = playback
                } else {
                    // GIF permits frames without a delay; use ImageIO's 100 ms playback interval.
                    seconds = 0.1
                }
                guard seconds.isFinite, seconds <= 655.35 else { throw GIFCompressionError.invalidFrame(index) }
                return max(1, Int((seconds * 100).rounded()))
            }
            delays.append(delay)
        }
        return (source, GIFCompressionInfo(width: header.width, height: header.height, frameCount: count,
            duration: Double(delays.reduce(0, +)) / 100, loopCount: header.loopCount), delays)
    }

    private static func readHeader(at url: URL) throws -> (width: Int, height: Int, loopCount: Int?) {
        let file = try FileHandle(forReadingFrom: url)
        let size = try file.seekToEnd()
        try file.seek(toOffset: 0)
        var position: UInt64 = 0
        func read(_ count: Int) throws -> Data {
            guard UInt64(count) <= size - position,
                  let bytes = try file.read(upToCount: count), bytes.count == count else {
                throw GIFCompressionError.unreadableGIF(url)
            }
            position += UInt64(count)
            return bytes
        }
        func skip(_ count: Int) throws {
            guard UInt64(count) <= size - position else { throw GIFCompressionError.unreadableGIF(url) }
            position += UInt64(count)
            try file.seek(toOffset: position)
        }
        var loopCount: Int?
        func subblocks(inspectingLoop: Bool = false) throws {
            while true {
                try Task.checkCancellation()
                let count = Int(try read(1)[0])
                if count == 0 { return }
                if inspectingLoop, count == 3 {
                    let block = try read(3)
                    if block[0] == 1 { loopCount = Int(block[1]) | Int(block[2]) << 8 }
                } else { try skip(count) }
            }
        }
        // The logical screen and NETSCAPE repeat count are format fields. ImageIO omits
        // global properties for some single-frame GIFs and reports finite loops as total plays.
        let header = try read(13)
        guard header.prefix(6) == Data("GIF87a".utf8) || header.prefix(6) == Data("GIF89a".utf8) else {
            throw GIFCompressionError.unreadableGIF(url)
        }
        let width = Int(header[6]) | Int(header[7]) << 8
        let height = Int(header[8]) | Int(header[9]) << 8
        if header[10] & 0x80 != 0 { try skip(3 << (Int(header[10] & 7) + 1)) }
        while position < size {
            try Task.checkCancellation()
            switch try read(1)[0] {
            case 0x21:
                let label = try read(1)[0]
                if label == 0xFF {
                    let count = Int(try read(1)[0])
                    guard count == 11 else { throw GIFCompressionError.unreadableGIF(url) }
                    let identifier = try read(count)
                    let looping = identifier == Data("NETSCAPE2.0".utf8) || identifier == Data("ANIMEXTS1.0".utf8)
                    try subblocks(inspectingLoop: looping)
                } else { try subblocks() }
            case 0x2C:
                let descriptor = try read(9)
                if descriptor[8] & 0x80 != 0 { try skip(3 << (Int(descriptor[8] & 7) + 1)) }
                guard (2...8).contains(Int(try read(1)[0])) else { throw GIFCompressionError.unreadableGIF(url) }
                try subblocks()
            case 0x3B:
                guard position == size else { throw GIFCompressionError.unreadableGIF(url) }
                try file.close()
                return (width, height, loopCount)
            default: throw GIFCompressionError.unreadableGIF(url)
            }
        }
        throw GIFCompressionError.unreadableGIF(url)
    }

    private static func sampledFrames(delays: [Int], frameRate: Int) -> [(index: Int, duration: Int)] {
        let total = delays.reduce(0, +)
        if Double(delays.count) <= Double(total) * Double(frameRate) / 100 {
            return delays.enumerated().map { ($0.offset, $0.element) }
        }
        var starts = [(index: Int, start: Int)]()
        var start = 0
        for (index, delay) in delays.enumerated() {
            let sample = (Double(start) * Double(frameRate) / 100).rounded(.up)
            let sampleTime = sample * 100 / Double(frameRate)
            if sampleTime < Double(start + delay) {
                starts.append((index, Int(sampleTime.rounded(.down))))
            }
            start += delay
        }
        return starts.enumerated().map { offset, frame in
            let end = offset + 1 < starts.count ? starts[offset + 1].start : total
            return (frame.index, end - frame.start)
        }
    }

    private static func posixError(at url: URL) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }
}
