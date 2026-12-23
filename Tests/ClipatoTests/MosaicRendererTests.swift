import AppKit
import XCTest
@testable import Clipato

@MainActor
final class MosaicRendererTests: XCTestCase {
    private func source(alpha: UInt8 = 255, coloredRows: Bool = false) throws -> CGImage {
        try image { x, y in
            let value = (x + y).isMultiple(of: 2) ? alpha : 0
            if !coloredRows { return (value, value, value, alpha) }
            return y < 32 ? (value, 0, 0, alpha) : (0, 0, value, alpha)
        }
    }

    private func image(_ rgba: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) throws -> CGImage {
        let width = 96, height = 64
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let (r, g, b, a) = rgba(x, y)
                pixels[offset] = r
                pixels[offset + 1] = g
                pixels[offset + 2] = b
                pixels[offset + 3] = a
            }
        }
        let provider = try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData))
        return try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    private func mosaic(_ shape: MosaicShape, points: [CGPoint], width: CGFloat = 16) -> ImageAnnotation {
        ImageAnnotation(tool: .mosaic, points: points, color: .red, width: width, mosaicShape: shape)
    }

    private func pixel(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) throws -> NSColor {
        try XCTUnwrap(image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
    }

    private func equal(_ lhs: NSColor, _ rhs: NSColor, accuracy: CGFloat = 1 / 255, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(lhs.redComponent, rhs.redComponent, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(lhs.greenComponent, rhs.greenComponent, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(lhs.blueComponent, rhs.blueComponent, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(lhs.alphaComponent, rhs.alphaComponent, accuracy: 1 / 255, file: file, line: line)
    }

    private func assertOpaqueFrost(_ color: NSColor, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(color.alphaComponent, 1, file: file, line: line)
        XCTAssertGreaterThan(color.redComponent + color.greenComponent + color.blueComponent, 0, file: file, line: line)
    }

    func testOverlappingBrushAndAdjacentRectanglesExcludeAllCoveredPixelsFromSampling() throws {
        let masks = [
            mosaic(.rectangle, points: [CGPoint(x: 12, y: 20), CGPoint(x: 42, y: 44)]),
            mosaic(.rectangle, points: [CGPoint(x: 42, y: 20), CGPoint(x: 60, y: 44)]),
            mosaic(.brush, points: [CGPoint(x: 52, y: 32), CGPoint(x: 80, y: 32)], width: 24)
        ]
        func rendered(_ transparent: Bool) throws -> Data {
            let original = try image { x, y in
                let covered = (12..<80).contains(x) && (20..<44).contains(y)
                let insideRoundEnd = (80..<90).contains(x) && (28..<36).contains(y)
                if covered || insideRoundEnd {
                    return transparent ? (0, 0, 0, 0) : (255, 0, 255, 255)
                }
                return (30, 150, 80, 255)
            }
            let output = try renderAnnotatedImage(original, annotations: masks)
            return try XCTUnwrap(output.dataProvider?.data) as Data
        }
        XCTAssertEqual(try rendered(true), try rendered(false))
    }

    func testGlassTakesOnSurroundingColorsWithASoftTransition() throws {
        let original = try image { _, y in y < 32 ? (255, 0, 0, 255) : (0, 0, 255, 255) }
        let mask = mosaic(.rectangle, points: [CGPoint(x: 16, y: 8), CGPoint(x: 80, y: 56)])
        let output = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, annotations: [mask]))
        let top = try pixel(output, 48, 12), bottom = try pixel(output, 48, 51)
        XCTAssertGreaterThan(top.redComponent, top.blueComponent)
        XCTAssertGreaterThan(bottom.blueComponent, bottom.redComponent)
        equal(try pixel(output, 48, 31), try pixel(output, 48, 32), accuracy: 0.1)
    }

    func testSamplingStopsAtCropBoundaryEvenWhenNoSurroundingPixelsRemain() throws {
        let crop = CGRect(x: 16, y: 8, width: 64, height: 48)
        for end in [CGPoint(x: 30, y: 24), CGPoint(x: 64, y: 48)] {
            let mask = mosaic(.rectangle, points: [.zero, end])
            func rendered(_ red: Bool) throws -> Data {
                let original = try image { x, y in
                    let insideCrop = (16..<80).contains(x) && (8..<56).contains(y)
                    let covered = x < 16 + Int(end.x) && y < 8 + Int(end.y)
                    if insideCrop && !covered { return (50, 100, 75, 255) }
                    return red ? (255, 0, 0, 255) : (0, 0, 255, 255)
                }
                let output = try renderAnnotatedImage(original, crop: crop, annotations: [mask])
                assertOpaqueFrost(try pixel(NSBitmapImageRep(cgImage: output), 0, 0))
                return try XCTUnwrap(output.dataProvider?.data) as Data
            }
            XCTAssertEqual(try rendered(true), try rendered(false))
        }
    }

    func testRectangleFullyReplacesEveryTouchedPixelRegardlessOfSourceColorAndAlpha() throws {
        let annotation = mosaic(.rectangle, points: [CGPoint(x: 79.1, y: 55.1), CGPoint(x: 16.9, y: 8.9)])
        for original in try [source(), source(alpha: 128, coloredRows: true)] {
            let originalBytes = try XCTUnwrap(original.dataProvider?.data) as Data
            let rendered = try renderAnnotatedImage(original, annotations: [annotation])
            let actual = NSBitmapImageRep(cgImage: rendered), before = NSBitmapImageRep(cgImage: original)
            for y in 0..<64 {
                for x in 0..<96 {
                    let color = try pixel(actual, x, y)
                    if (16..<80).contains(x) && (8..<56).contains(y) {
                        assertOpaqueFrost(color)
                    } else {
                        equal(color, try pixel(before, x, y))
                    }
                }
            }
            XCTAssertEqual(try XCTUnwrap(original.dataProvider?.data) as Data, originalBytes)
        }
    }

    func testBrushMasksRoundEndsAndSeparateStrokesWithoutJoiningThem() throws {
        let original = try source(alpha: 128)
        let first = mosaic(.brush, points: [CGPoint(x: 16, y: 16), CGPoint(x: 64, y: 16)], width: 12)
        let second = mosaic(.brush, points: [CGPoint(x: 32, y: 48), CGPoint(x: 80, y: 48)], width: 12)
        let actual = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, annotations: [first, second]))
        let before = NSBitmapImageRep(cgImage: original)
        for point in [CGPoint(x: 12, y: 16), CGPoint(x: 40, y: 16), CGPoint(x: 68, y: 16), CGPoint(x: 48, y: 48)] {
            assertOpaqueFrost(try pixel(actual, Int(point.x), Int(point.y)))
        }
        for point in [CGPoint(x: 10, y: 10), CGPoint(x: 48, y: 32), CGPoint(x: 90, y: 48)] {
            equal(try pixel(actual, Int(point.x), Int(point.y)), try pixel(before, Int(point.x), Int(point.y)))
        }
    }

    func testSubpixelRectangleCoversItsPixelWithoutExpandingIntoNeighbors() throws {
        let original = try source(alpha: 0)
        let mark = mosaic(.rectangle, points: [CGPoint(x: 8.1, y: 15.1), CGPoint(x: 8.2, y: 15.2)])
        let actual = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, annotations: [mark]))
        assertOpaqueFrost(try pixel(actual, 8, 15))
        for (x, y) in [(7, 15), (8, 14), (9, 15), (8, 16)] {
            XCTAssertEqual(try pixel(actual, x, y).alphaComponent, 0)
        }
    }

    func testStationaryBrushMakesADotAndZeroAreaRectangleDoesNothing() throws {
        let dot = mosaic(.brush, points: [CGPoint(x: 32, y: 24)], width: 16)
        XCTAssertTrue(dot.isDrawable)
        XCTAssertTrue(dot.mosaicMask.contains(CGPoint(x: 32, y: 24)))
        XCTAssertFalse(dot.mosaicMask.contains(CGPoint(x: 40, y: 32)))
        XCTAssertEqual(dot.mosaicMask.boundingBoxOfPath, CGRect(x: 24, y: 16, width: 16, height: 16))
        let original = try source(alpha: 128)
        let actual = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, annotations: [dot]))
        assertOpaqueFrost(try pixel(actual, 32, 24))
        equal(try pixel(actual, 40, 32), try pixel(NSBitmapImageRep(cgImage: original), 40, 32))
        let empty = mosaic(.rectangle, points: [CGPoint(x: 8, y: 8), CGPoint(x: 8, y: 32)])
        XCTAssertFalse(empty.isDrawable)
        let untouched = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, annotations: [empty]))
        equal(try pixel(untouched, 8, 16), try pixel(NSBitmapImageRep(cgImage: original), 8, 16))
    }

    func testMaskGeometryDoesNotMakeMosaicSelectable() {
        let rectangle = mosaic(.rectangle, points: [CGPoint(x: 40, y: 30), CGPoint(x: 10, y: 10)], width: 80)
        XCTAssertTrue(rectangle.mosaicMask.contains(CGPoint(x: 20, y: 20)))
        XCTAssertFalse(rectangle.mosaicMask.contains(CGPoint(x: 9, y: 20)))
        XCTAssertEqual(rectangle.mosaicMask.boundingBoxOfPath, CGRect(x: 10, y: 10, width: 30, height: 20))
        let brush = mosaic(.brush, points: [CGPoint(x: 20, y: 20), CGPoint(x: 60, y: 20)], width: 12)
        XCTAssertEqual(brush.mosaicMask.boundingBoxOfPath, CGRect(x: 14, y: 14, width: 52, height: 12))
        XCTAssertTrue(brush.mosaicMask.contains(CGPoint(x: 40, y: 20)))
        XCTAssertFalse(brush.mosaicMask.contains(CGPoint(x: 40, y: 30)))
        for annotation in [rectangle, brush] {
            XCTAssertFalse(annotation.hitTest(CGPoint(x: 20, y: 20), tolerance: 40, textBounds: .null))
            XCTAssertTrue(annotation.selectionBounds(textBounds: .null).isNull)
        }
    }

    func testCropLocalPixelsPreserveTopAndBottomOrientation() throws {
        let original = try source(coloredRows: true)
        let crop = CGRect(x: 16, y: 8, width: 64, height: 48)
        let annotation = mosaic(.rectangle, points: [.zero, CGPoint(x: 12, y: 20)])
        let actual = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, crop: crop, annotations: [annotation]))
        XCTAssertEqual(actual.pixelsWide, 64)
        XCTAssertEqual(actual.pixelsHigh, 48)
        assertOpaqueFrost(try pixel(actual, 4, 8))
        XCTAssertGreaterThan(try pixel(actual, 4, 40).blueComponent, 0.9)
        let before = NSBitmapImageRep(cgImage: original)
        for y in [8, 40] {
            equal(try pixel(actual, 20, y), try pixel(before, 20 + Int(crop.minX), y + Int(crop.minY)))
        }
    }

    func testSavedPNGContainsFlattenedRedactionOverTextAndTransparentPixels() throws {
        let original = try source(alpha: 0)
        let text = ImageAnnotation(tool: .text, points: [CGPoint(x: 8, y: 8)], color: .red, width: 0,
                                   text: "1234", fontSize: 14, textWidth: 70)
        let mask = mosaic(.rectangle, points: [CGPoint(x: 4, y: 4), CGPoint(x: 84, y: 40)])
        let output = try renderAnnotatedImage(original, annotations: [text, mask])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try LibraryStore.writePNG(output, to: url)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        let saved = NSBitmapImageRep(cgImage: try LibraryStore.readImage(at: url))
        let withoutText = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, annotations: [mask]))
        for y in 4..<40 {
            for x in 4..<84 {
                let color = try pixel(saved, x, y)
                assertOpaqueFrost(color)
                equal(color, try pixel(withoutText, x, y))
            }
        }
        XCTAssertEqual(try pixel(saved, 84, 40).alphaComponent, 0)
    }

    func testHalfScalePreviewAndFullResolutionExportUseTheSameRedactedArea() throws {
        let original = try source(alpha: 128, coloredRows: true)
        let annotation = mosaic(.rectangle, points: [CGPoint(x: 16, y: 8), CGPoint(x: 80, y: 56)])
        let exported = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, annotations: [annotation]))
        let context = try XCTUnwrap(CGContext(data: nil, width: 48, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .none
        context.draw(original, in: CGRect(x: 0, y: 0, width: 48, height: 32))
        context.translateBy(x: 0, y: 32)
        context.scaleBy(x: 0.5, y: -0.5)
        context.setAlpha(0.5)
        drawAnnotations([annotation], in: context, image: original)
        let preview = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        for (x, y) in [(8, 4), (24, 20), (39, 27)] {
            let color = try pixel(preview, x, y)
            assertOpaqueFrost(color)
            equal(color, try pixel(exported, x * 2, y * 2), accuracy: 0.08)
        }
        for (x, y) in [(7, 4), (8, 3), (40, 27), (39, 28)] {
            XCTAssertEqual(try pixel(preview, x, y).alphaComponent, 128 / 255, accuracy: 1 / 255)
        }
    }

    func testDiagonalBrushHasNoPartiallyTransparentEdgePixels() throws {
        let original = try source(alpha: 0)
        let annotation = mosaic(.brush, points: [CGPoint(x: 16, y: 12), CGPoint(x: 72, y: 44)], width: 11)
        let actual = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, annotations: [annotation]))
        assertOpaqueFrost(try pixel(actual, 44, 28))
        XCTAssertEqual(try pixel(actual, 44, 38).alphaComponent, 0)
        for y in 0..<actual.pixelsHigh {
            for x in 0..<actual.pixelsWide {
                let color = try pixel(actual, x, y)
                if color.alphaComponent != 0 { assertOpaqueFrost(color) }
            }
        }
    }

    func testOverlappingMosaicsUndoAndRedoRestoreRenderedPixels() throws {
        let original = try source()
        let lower = mosaic(.rectangle, points: [CGPoint(x: 8, y: 8), CGPoint(x: 56, y: 48)])
        let upper = mosaic(.brush, points: [CGPoint(x: 48, y: 24), CGPoint(x: 80, y: 24)], width: 24)
        var annotations = [lower]
        let addition = AnnotationChange.add(upper)
        addition.apply(to: &annotations)
        let before = try renderAnnotatedImage(original, annotations: annotations)
        addition.undo(in: &annotations)
        let undone = NSBitmapImageRep(cgImage: try renderAnnotatedImage(original, annotations: annotations))
        equal(try pixel(undone, 72, 24), try pixel(NSBitmapImageRep(cgImage: original), 72, 24))
        addition.apply(to: &annotations)
        let restored = try renderAnnotatedImage(original, annotations: annotations)
        XCTAssertEqual(try XCTUnwrap(before.dataProvider?.data) as Data, try XCTUnwrap(restored.dataProvider?.data) as Data)
        addition.undo(in: &annotations)
        XCTAssertEqual(annotations, [lower])
    }
}
