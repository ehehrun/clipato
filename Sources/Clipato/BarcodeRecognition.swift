import ClipatoCore
import Foundation
import Vision

enum BarcodeRecognition {
    static func observations(in url: URL) async throws -> [VNBarcodeObservation] {
        let request = VNDetectBarcodesRequest()
        request.preferBackgroundProcessing = true
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let observations = try autoreleasepool {
                    let image = try ImageFormatStep.readImage(at: url)
                    try Task.checkCancellation()
                    try VNImageRequestHandler(cgImage: image, orientation: .up, options: [:]).perform([request])
                    guard let observations = request.results else { throw RecognitionError.missingResults }
                    return observations
                }
                try Task.checkCancellation()
                return observations
            } catch {
                try Task.checkCancellation()
                throw NSError(domain: "Clipato", code: 1, userInfo: [
                    NSFilePathErrorKey: url.path,
                    NSUnderlyingErrorKey: error,
                    NSLocalizedDescriptionKey: L("无法识别图片：\(url.lastPathComponent)\n\(imageProcessingErrorDescription(error))")
                ])
            }
        } onCancel: {
            request.cancel()
        }
    }

    static func matchingImages(in urls: [URL], progress: @Sendable (Int, Int) -> Void = { _, _ in }) async throws
        -> (matches: [URL], failures: [(url: URL, error: Error)]) {
        var matches: [URL] = []
        var failures: [(url: URL, error: Error)] = []
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            do {
                let detected = try await observations(in: url)
                if !detected.isEmpty { matches.append(url) }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failures.append((url, error))
            }
            try Task.checkCancellation()
            progress(index + 1, urls.count)
        }
        try Task.checkCancellation()
        return (matches, failures)
    }

    private enum RecognitionError: LocalizedError {
        case missingResults

        var errorDescription: String? { L("二维码或条形码识别未返回结果。") }
    }
}
