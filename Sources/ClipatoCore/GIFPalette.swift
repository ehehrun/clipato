import CoreGraphics
import Foundation

// A bounded RGB histogram and median-cut palette avoid retaining decoded animation frames.
enum GIFPalette {
    private struct Color {
        let red: Int
        let green: Int
        let blue: Int
        let count: Int
    }

    private struct Box {
        var colors: [Color]
        let population: Int
        let redRange: Int
        let greenRange: Int
        let blueRange: Int

        init(_ colors: [Color]) {
            self.colors = colors
            var total = 0
            var minimumRed = 255, minimumGreen = 255, minimumBlue = 255
            var maximumRed = 0, maximumGreen = 0, maximumBlue = 0
            for color in colors {
                total += color.count
                minimumRed = min(minimumRed, color.red)
                minimumGreen = min(minimumGreen, color.green)
                minimumBlue = min(minimumBlue, color.blue)
                maximumRed = max(maximumRed, color.red)
                maximumGreen = max(maximumGreen, color.green)
                maximumBlue = max(maximumBlue, color.blue)
            }
            population = total
            redRange = maximumRed - minimumRed
            greenRange = maximumGreen - minimumGreen
            blueRange = maximumBlue - minimumBlue
        }

        var score: Int { colors.count > 1 ? max(redRange, greenRange, blueRange) * population : -1 }
    }

    static func quantize(_ image: CGImage, colors count: Int, dither: Bool) throws -> CGImage {
        let width = image.width
        let height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { throw GIFCompressionError.encodingFailed }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        let bins = 32768
        var counts = [Int](repeating: 0, count: bins)
        var reds = [Int](repeating: 0, count: bins)
        var greens = [Int](repeating: 0, count: bins)
        var blues = [Int](repeating: 0, count: bins)
        var transparent = false
        for y in 0..<height {
            try Task.checkCancellation()
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let alpha = Int(pixels[offset + 3])
                if alpha < 128 {
                    transparent = true
                    continue
                }
                let red = min(255, Int(pixels[offset]) * 255 / alpha)
                let green = min(255, Int(pixels[offset + 1]) * 255 / alpha)
                let blue = min(255, Int(pixels[offset + 2]) * 255 / alpha)
                let bin = key(red, green, blue)
                counts[bin] += 1
                reds[bin] += red
                greens[bin] += green
                blues[bin] += blue
            }
        }
        var samples = [Color]()
        for bin in 0..<bins where counts[bin] > 0 {
            samples.append(Color(red: reds[bin] / counts[bin], green: greens[bin] / counts[bin],
                                 blue: blues[bin] / counts[bin], count: counts[bin]))
        }
        if samples.isEmpty {
            memset(pixels, 0, width * height * 4)
            guard let clear = context.makeImage() else { throw GIFCompressionError.encodingFailed }
            return clear
        }
        let palette = try palette(samples, count: count - (transparent ? 1 : 0))
        var lookup = [Int16](repeating: -1, count: bins)
        let matrix = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        let step = 255 / pow(Double(palette.count), 1.0 / 3)
        for y in 0..<height {
            try Task.checkCancellation()
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let alpha = Int(pixels[offset + 3])
                if alpha < 128 {
                    pixels[offset] = 0
                    pixels[offset + 1] = 0
                    pixels[offset + 2] = 0
                    pixels[offset + 3] = 0
                    continue
                }
                let adjustment = dither ? Int(((Double(matrix[(y & 3) * 4 + (x & 3)]) - 7.5) / 16 * step).rounded()) : 0
                let red = min(255, max(0, Int(pixels[offset]) * 255 / alpha + adjustment))
                let green = min(255, max(0, Int(pixels[offset + 1]) * 255 / alpha + adjustment))
                let blue = min(255, max(0, Int(pixels[offset + 2]) * 255 / alpha + adjustment))
                let bin = key(red, green, blue)
                let selected: Int
                if lookup[bin] >= 0 { selected = Int(lookup[bin]) }
                else {
                    selected = closest(red, green, blue, in: palette)
                    lookup[bin] = Int16(selected)
                }
                pixels[offset] = UInt8(palette[selected].red)
                pixels[offset + 1] = UInt8(palette[selected].green)
                pixels[offset + 2] = UInt8(palette[selected].blue)
                pixels[offset + 3] = 255
            }
        }
        guard let result = context.makeImage() else { throw GIFCompressionError.encodingFailed }
        return result
    }

    private static func key(_ red: Int, _ green: Int, _ blue: Int) -> Int {
        ((red >> 3) << 10) | ((green >> 3) << 5) | (blue >> 3)
    }

    private static func palette(_ colors: [Color], count: Int) throws -> [Color] {
        if colors.count <= count { return colors }
        var boxes = [Box(colors)]
        while boxes.count < count {
            try Task.checkCancellation()
            guard let index = boxes.indices.max(by: { boxes[$0].score < boxes[$1].score }),
                  boxes[index].colors.count > 1 else { break }
            var box = boxes.remove(at: index)
            if box.redRange >= box.greenRange, box.redRange >= box.blueRange {
                box.colors.sort { $0.red < $1.red }
            } else if box.greenRange >= box.blueRange {
                box.colors.sort { $0.green < $1.green }
            } else { box.colors.sort { $0.blue < $1.blue } }
            var population = 0
            var split = 1
            for index in 0..<(box.colors.count - 1) {
                population += box.colors[index].count
                split = index + 1
                if population * 2 >= box.population { break }
            }
            boxes.append(Box(Array(box.colors[..<split])))
            boxes.append(Box(Array(box.colors[split...])))
        }
        return boxes.map { box in
            var red = 0
            var green = 0
            var blue = 0
            for color in box.colors {
                red += color.red * color.count
                green += color.green * color.count
                blue += color.blue * color.count
            }
            return Color(red: red / box.population, green: green / box.population,
                         blue: blue / box.population, count: box.population)
        }
    }

    private static func closest(_ red: Int, _ green: Int, _ blue: Int, in palette: [Color]) -> Int {
        var selected = 0
        var bestDistance = Int.max
        for index in palette.indices {
            let r = red - palette[index].red
            let g = green - palette[index].green
            let b = blue - palette[index].blue
            let distance = 3 * r * r + 4 * g * g + 2 * b * b
            if distance < bestDistance {
                bestDistance = distance
                selected = index
            }
        }
        return selected
    }
}
