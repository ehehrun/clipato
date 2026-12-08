@preconcurrency import AVFoundation
import ClipatoCore
import Foundation

enum GIFMovieConversion {
    static func inspect(source: URL, startTime: Double = 0, endTime: Double? = nil) async throws -> GIFCompressionInfo {
        try await input(source: source, startTime: startTime, endTime: endTime).info
    }

    static func poster(source: URL, time: Double = 0, maximumDimension: Int = 960) async throws -> CGImage {
        guard (1...ImageResizeStep.maximumDimension).contains(maximumDimension) else {
            throw GIFCompressionError.invalidSettings
        }
        let input = try await input(source: source, startTime: time, endTime: nil)
        let generator = AVAssetImageGenerator(asset: input.asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maximumDimension, height: maximumDimension)
        let image: CGImage
        do {
            image = try await withTaskCancellationHandler(operation: {
                try Task.checkCancellation()
                return try await generator.image(at: CMTime(seconds: input.start, preferredTimescale: 60_000)).image
            }, onCancel: { generator.cancelAllCGImageGeneration() })
        } catch {
            try Task.checkCancellation()
            throw error
        }
        try Task.checkCancellation()
        return image
    }

    static func execute(source: URL, output: URL, options: GIFCompressionOptions = .init(),
                        startTime: Double = 0, endTime: Double? = nil,
                        progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> GIFCompressionInfo {
        try Task.checkCancellation()
        try options.validate()
        guard source.resolvingSymlinksInPath().standardizedFileURL != output.resolvingSymlinksInPath().standardizedFileURL else {
            throw GIFMovieConversionError.outputIsSource
        }
        let input = try await input(source: source, startTime: startTime, endTime: endTime)
        let task = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            let generator = AVAssetImageGenerator(asset: input.asset)
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            generator.maximumSize = CGSize(width: options.width ?? options.maximumDimension,
                                           height: options.height ?? options.maximumDimension)
            return try GIFCompressionStep.execute(sourceInfo: input.info, output: output, options: options, readFrame: { time in
                try Task.checkCancellation()
                let image = try generator.copyCGImage(at: CMTime(seconds: input.start + time, preferredTimescale: 60_000),
                                                     actualTime: nil)
                try Task.checkCancellation()
                return image
            }, progress: progress)
        }
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }

    private static func input(source: URL, startTime: Double, endTime: Double?) async throws
        -> (asset: AVURLAsset, info: GIFCompressionInfo, start: Double) {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: source)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        var video: AVAssetTrack?
        for track in tracks {
            if try await track.load(.isEnabled) { video = track; break }
        }
        guard let video else { throw GIFMovieConversionError.noVideo }
        let (size, transform, range, frameRate) = try await video.load(.naturalSize, .preferredTransform, .timeRange, .nominalFrameRate)
        try Task.checkCancellation()
        let displayed = CGRect(origin: .zero, size: size).applying(transform).standardized
        let duration = CMTimeGetSeconds(range.duration)
        let trackStart = CMTimeGetSeconds(range.start)
        guard displayed.width.isFinite, displayed.height.isFinite,
              (1...CGFloat(ImageResizeStep.maximumDimension)).contains(displayed.width),
              (1...CGFloat(ImageResizeStep.maximumDimension)).contains(displayed.height),
              duration.isFinite, duration > 0, trackStart.isFinite, trackStart >= 0,
              frameRate.isFinite, frameRate > 0 else { throw GIFMovieConversionError.invalidVideo }
        let end = endTime ?? duration
        guard startTime.isFinite, end.isFinite, startTime >= 0, end > startTime, end <= duration,
              end - startTime >= 0.01, (end - startTime) * Double(frameRate) < Double(Int.max) else {
            throw GIFMovieConversionError.invalidRange
        }
        return (asset, GIFCompressionInfo(width: Int(displayed.width.rounded(.up)), height: Int(displayed.height.rounded(.up)),
            frameCount: Int(((end - startTime) * Double(frameRate)).rounded(.up)), duration: end - startTime,
            loopCount: 0), trackStart + startTime)
    }
}

enum GIFMovieConversionError: Error, LocalizedError {
    case noVideo, invalidVideo, invalidRange, outputIsSource

    var errorDescription: String? {
        switch self {
        case .noVideo: return L("所选文件没有可读取的视频画面。")
        case .invalidVideo: return L("视频尺寸、时长或帧率无效，无法转换为 GIF。")
        case .invalidRange: return L("请选择视频时长内至少 0.01 秒的片段。")
        case .outputIsSource: return L("GIF 转换结果不能覆盖原视频。")
        }
    }
}
