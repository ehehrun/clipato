import CoreGraphics
import Foundation

struct FrostedRedaction {
    private let mask: CGPath
    private let bounds: CGRect
    private let texture: CGImage

    private static let margin: CGFloat = 8

    static func prepare(_ layers: [ImageAnnotation], image: CGImage, crop: CGRect?) -> [Int: FrostedRedaction] {
        var regions: [(bounds: CGRect, masks: [(Int, CGPath)])] = []
        for (index, layer) in layers.enumerated() where layer.tool == .mosaic && layer.isDrawable {
            let mask = layer.mosaicMask
            var bounds = mask.boundingBoxOfPath.integral
            var masks = [(index, mask)]
            // Merge before sampling so no edge strip can read pixels hidden by another stroke.
            while let neighbor = regions.firstIndex(where: { $0.bounds.intersects(bounds.insetBy(dx: -margin, dy: -margin)) }) {
                let region = regions.remove(at: neighbor)
                bounds = bounds.union(region.bounds)
                masks.append(contentsOf: region.masks)
            }
            regions.append((bounds, masks))
        }
        let crop = crop ?? CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var result: [Int: FrostedRedaction] = [:]
        for region in regions {
            let texture = makeTexture(image: image, crop: crop, bounds: region.bounds)
            for (index, mask) in region.masks {
                result[index] = FrostedRedaction(mask: mask, bounds: region.bounds, texture: texture)
            }
        }
        return result
    }

    private static func makeTexture(image: CGImage, crop: CGRect, bounds: CGRect) -> CGImage {
        // Only the four exterior strips enter the color field. Its cost is independent of the masked area.
        let size = 12
        let bitmap = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        bitmap.setBlendMode(.copy)
        bitmap.interpolationQuality = .high
        let pixels = bitmap.data!.assumingMemoryBound(to: SIMD4<UInt8>.self)
        var samples: [(point: SIMD2<Float>, rgba: SIMD4<Float>)] = []
        func sample(_ strip: CGRect, vertical: Bool, side: Float) {
            let rect = strip.offsetBy(dx: crop.minX, dy: crop.minY).intersection(crop)
            guard !rect.isEmpty else { return }
            let count = 6
            let band = image.cropping(to: rect)!
            // The first scanline in memory is at the top of the Quartz bitmap.
            let height = vertical ? count : 1
            bitmap.draw(band, in: CGRect(x: 0, y: size - height, width: vertical ? 1 : count, height: height))
            for i in 0..<count {
                let t = (Float(i) + 0.5) / Float(count)
                let color = SIMD4<Float>(pixels[vertical ? i * size : i]) / 255
                samples.append((vertical ? SIMD2(side, t) : SIMD2(t, side), color))
            }
        }
        sample(CGRect(x: bounds.minX, y: bounds.minY - margin, width: bounds.width, height: margin), vertical: false, side: 0)
        sample(CGRect(x: bounds.minX, y: bounds.maxY, width: bounds.width, height: margin), vertical: false, side: 1)
        sample(CGRect(x: bounds.minX - margin, y: bounds.minY, width: margin, height: bounds.height), vertical: true, side: 0)
        sample(CGRect(x: bounds.maxX, y: bounds.minY, width: margin, height: bounds.height), vertical: true, side: 1)

        // A pearl tint gives transparent images and fully covered crops the same opaque glass finish.
        let pearl = SIMD4<Float>(0.78, 0.82, 0.88, 1)
        for y in 0..<size {
            for x in 0..<size {
                let point = SIMD2<Float>(Float(x) + 0.5, Float(y) + 0.5) / Float(size)
                var sum = pearl * 0.08
                for sample in samples {
                    let delta = sample.point - point
                    let distanceSquared = (delta * delta).sum()
                    sum += sample.rgba * exp(-5 * distanceSquared)
                }
                let lighting = 0.095 * (1 - point.x - point.y)
                let color = (sum / sum.w) * 0.69 + pearl * 0.26 + lighting
                let rgb = SIMD4<UInt8>(clamping: SIMD4<Int32>((color * 255).rounded(.toNearestOrAwayFromZero)))
                pixels[y * size + x] = SIMD4(rgb.x, rgb.y, rgb.z, 255)
            }
        }
        return bitmap.makeImage()!
    }

    private static let grain: CGImage = {
        let size = 64
        let bitmap = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        let bytes = bitmap.data!.assumingMemoryBound(to: UInt8.self)
        var seed: UInt32 = 17
        for i in 0..<(size * size) {
            seed = seed &* 1664525 &+ 1013904223
            bytes[i] = UInt8(seed >> 24)
        }
        return bitmap.makeImage()!
    }()

    func draw(in context: CGContext) {
        context.saveGState()
        context.setShouldAntialias(false)
        context.addPath(mask)
        context.clip()
        context.translateBy(x: 0, y: bounds.minY + bounds.maxY)
        context.scaleBy(x: 1, y: -1)
        // Replace color and alpha first. Grain blends only with the synthesized texture.
        context.setBlendMode(.copy)
        context.setAlpha(1)
        context.interpolationQuality = .high
        context.draw(texture, in: bounds)
        context.setBlendMode(.normal)
        context.setAlpha(0.035)
        context.interpolationQuality = .none
        context.draw(Self.grain, in: CGRect(x: 0, y: 0, width: Self.grain.width, height: Self.grain.height), byTiling: true)
        context.restoreGState()
    }
}
