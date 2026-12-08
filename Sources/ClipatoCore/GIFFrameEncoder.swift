import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

final class GIFFrameEncoder {
    private let output: URL
    private let file: FileHandle
    private let width: Int
    private let height: Int
    private let colorCount: Int
    private let dither: Bool
    private var closed = false
    private var frameCount = 0

    init(output: URL, width: Int, height: Int, loopCount: Int?, colorCount: Int, dither: Bool) throws {
        self.output = output
        self.width = width
        self.height = height
        self.colorCount = colorCount
        self.dither = dither
        let descriptor = open(output.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw Self.posixError(at: output) }
        file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do { try file.write(contentsOf: Self.header(width: width, height: height, loopCount: loopCount)) }
        catch {
            _ = unlink(output.path)
            throw error
        }
    }

    deinit {
        if !closed { _ = unlink(output.path) }
    }

    func append(_ image: CGImage, durationCentiseconds: Int) throws {
        try Task.checkCancellation()
        guard !closed, durationCentiseconds > 0 else { throw GIFCompressionError.encodingFailed }
        let canvas = try canvas(for: image)
        let encodedImage = colorCount == 256 && !dither ? canvas : try GIFPalette.quantize(canvas, colors: colorCount, dither: dither)
        let block = try Self.imageBlock(encodedImage)
        var remaining = durationCentiseconds
        while remaining > 0 {
            try Task.checkCancellation()
            let delay = min(remaining, 65535)
            var bytes = Data([0x21, 0xF9, 4, 0x08 | block.transparentFlag,
                              UInt8(delay & 255), UInt8(delay >> 8), block.transparentIndex, 0])
            bytes.append(block.bytes)
            try file.write(contentsOf: bytes)
            remaining -= delay
            frameCount += 1
        }
    }

    func finish() throws -> Int {
        try Task.checkCancellation()
        guard !closed, frameCount > 0 else { throw GIFCompressionError.encodingFailed }
        try file.write(contentsOf: Data([0x3B]))
        try file.close()
        closed = true
        return frameCount
    }

    private func canvas(for image: CGImage) throws -> CGImage {
        if image.width == width, image.height == height { return image }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw GIFCompressionError.encodingFailed
        }
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        let scale = min(1, Double(width) / Double(image.width), Double(height) / Double(image.height))
        let imageWidth = max(1, (Double(image.width) * scale).rounded(.down))
        let imageHeight = max(1, (Double(image.height) * scale).rounded(.down))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: ((Double(width) - imageWidth) / 2).rounded(.down),
                                      y: ((Double(height) - imageHeight) / 2).rounded(.down),
                                      width: imageWidth, height: imageHeight))
        guard let canvas = context.makeImage() else { throw GIFCompressionError.encodingFailed }
        return canvas
    }

    private static func header(width: Int, height: Int, loopCount: Int?) -> Data {
        var data = Data("GIF89a".utf8)
        data.append(contentsOf: [UInt8(width & 255), UInt8(width >> 8), UInt8(height & 255), UInt8(height >> 8), 0x70, 0, 0])
        if let loopCount {
            data.append(contentsOf: [0x21, 0xFF, 11])
            data.append(Data("NETSCAPE2.0".utf8))
            data.append(contentsOf: [3, 1, UInt8(loopCount & 255), UInt8(loopCount >> 8), 0])
        }
        return data
    }

    private static func imageBlock(_ image: CGImage) throws -> (bytes: Data, transparentFlag: UInt8, transparentIndex: UInt8) {
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(buffer, UTType.gif.identifier as CFString, 1, nil) else {
            throw GIFCompressionError.encodingFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw GIFCompressionError.encodingFailed }
        let data = Data(referencing: buffer)
        guard data.count >= 13 else { throw GIFCompressionError.encodingFailed }
        let globalBits = data[10] & 7
        let globalCount = data[10] & 0x80 == 0 ? 0 : 3 << (Int(globalBits) + 1)
        guard data.count >= 13 + globalCount else { throw GIFCompressionError.encodingFailed }
        let globalPalette = data.subdata(in: 13..<(13 + globalCount))
        var cursor = 13 + globalCount
        var transparentFlag: UInt8 = 0
        var transparentIndex: UInt8 = 0
        func skipBlocks() throws {
            while cursor < data.count {
                let count = Int(data[cursor])
                cursor += 1
                guard count <= data.count - cursor else { throw GIFCompressionError.encodingFailed }
                cursor += count
                if count == 0 { return }
            }
            throw GIFCompressionError.encodingFailed
        }
        while cursor < data.count {
            switch data[cursor] {
            case 0x21:
                guard data.count - cursor >= 2 else { throw GIFCompressionError.encodingFailed }
                if data[cursor + 1] == 0xF9 {
                    guard data.count - cursor >= 8, data[cursor + 2] == 4, data[cursor + 7] == 0 else {
                        throw GIFCompressionError.encodingFailed
                    }
                    transparentFlag = data[cursor + 3] & 1
                    transparentIndex = data[cursor + 6]
                }
                cursor += 2
                try skipBlocks()
            case 0x2C:
                guard data.count - cursor >= 10 else { throw GIFCompressionError.encodingFailed }
                let descriptor = cursor
                let packed = data[cursor + 9]
                cursor += 10
                let local = packed & 0x80 != 0
                let paletteBits = local ? packed & 7 : globalBits
                let paletteCount = 3 << (Int(paletteBits) + 1)
                let palette: Data
                if local {
                    guard data.count - cursor >= paletteCount else { throw GIFCompressionError.encodingFailed }
                    palette = data.subdata(in: cursor..<(cursor + paletteCount))
                    cursor += paletteCount
                } else {
                    guard globalPalette.count == paletteCount else { throw GIFCompressionError.encodingFailed }
                    palette = globalPalette
                }
                let compressedStart = cursor
                guard cursor < data.count, (2...8).contains(data[cursor]) else { throw GIFCompressionError.encodingFailed }
                cursor += 1
                try skipBlocks()
                var block = data.subdata(in: descriptor..<(descriptor + 10))
                block[9] = 0x80 | (packed & 0x40) | paletteBits
                block.append(palette)
                block.append(data.subdata(in: compressedStart..<cursor))
                return (block, transparentFlag, transparentIndex)
            default: throw GIFCompressionError.encodingFailed
            }
        }
        throw GIFCompressionError.encodingFailed
    }

    private static func posixError(at url: URL) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }
}
