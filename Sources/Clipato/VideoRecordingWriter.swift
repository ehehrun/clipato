import AVFoundation
import AudioToolbox
import Darwin
@preconcurrency import ScreenCaptureKit

final class VideoRecordingWriter: NSObject, RecordingWriter, @unchecked Sendable {
    let queue = DispatchQueue(label: "Clipato.video", qos: .userInitiated)
    let directory: URL

    private let writer: AVAssetWriter
    private let filename: String
    private let input: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput?
    private var timeline: RecordingTimeline
    private weak var activeStream: SCStream?
    private var preparingStream = false
    private var initialSnapshot = true
    private var resumeFrame: CMSampleBuffer?
    private let width: Int
    private let height: Int
    private let onFrame: (Int) -> Void
    private let onFailure: (Error, Bool) -> Void
    private var frameCount = 0
    private var lastTime = CMTime.invalid
    private var lastNotification = CMTime.invalid
    private var pendingFrame: CMSampleBuffer?
    private var deferredResumeFrame: (buffer: CMSampleBuffer, time: CMTime)?
    private var pendingAudio: [CMSampleBuffer] = []
    private var queuedAudioSamples = 0
    private var lastAudioEnd = CMTime.invalid
    private var lastCapturedVideoTime = CMTime.invalid
    private var audioFormat: CMAudioFormatDescription?
    private var failure: Error?
    private var finished = false

    init(
        directory: URL, started: CMTime, sampleRate: Double, width: Int, height: Int,
        onFrame: @escaping (Int) -> Void, onFailure: @escaping (Error, Bool) -> Void,
        filename: String = "recording.mp4", capturesSystemAudio: Bool = false
    ) throws {
        guard !filename.hasPrefix("."), !filename.contains("/"), !filename.contains(":"),
              filename.rangeOfCharacter(from: .controlCharacters) == nil,
              URL(fileURLWithPath: filename).pathExtension.lowercased() == "mp4", filename.utf8.count <= 255 else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSFilePathErrorKey: filename])
        }
        self.directory = directory
        self.filename = filename
        self.timeline = RecordingTimeline(started: started)
        self.width = width
        self.height = height
        self.onFrame = onFrame
        self.onFailure = onFailure
        guard (2...4096).contains(width), (2...4096).contains(height),
              width.isMultiple(of: 2), height.isMultiple(of: 2), [15.0, 30.0, 60.0].contains(sampleRate) else {
            throw KeyframeRecordingError.invalidVideoSettings
        }
        writer = try AVAssetWriter(outputURL: directory.appendingPathComponent(".recording.partial.mp4"), fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(1_000_000, min(30_000_000, width * height * 5)),
                AVVideoExpectedSourceFrameRateKey: sampleRate,
                AVVideoMaxKeyFrameIntervalDurationKey: 2,
                AVVideoAllowFrameReorderingKey: false,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ])
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { throw VideoRecordingError.unsupportedFormat }
        writer.add(input)
        if capturesSystemAudio {
            let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 128_000,
            ])
            audio.expectsMediaDataInRealTime = true
            guard writer.canAdd(audio) else { throw VideoRecordingError.unsupportedAudioFormat }
            writer.add(audio)
            audioInput = audio
        } else {
            audioInput = nil
        }
        guard writer.startWriting() else { throw writer.error ?? VideoRecordingError.encodingFailed }
        writer.startSession(atSourceTime: .zero)
        super.init()
    }

    func prepareStream(_ stream: SCStream) async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                activeStream = stream
                preparingStream = timeline.isPaused
                initialSnapshot = true
                resumeFrame = nil
                continuation.resume()
            }
        }
    }

    func pause() async -> CMTime {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let time = CMClockGetTime(CMClockGetHostTimeClock())
                pause(at: time)
                continuation.resume(returning: time)
            }
        }
    }

    func pause(at time: CMTime) {
        dispatchPrecondition(condition: .onQueue(queue))
        let end = timeline.elapsed(at: time)
        timeline.pause(at: time)
        resumeFrame = nil
        preparingStream = false
        do {
            try trimPendingAudio(endingAt: end)
            _ = try drainPendingAudio()
        } catch {
            if failure == nil {
                failure = error
                onFailure(error, false)
            }
        }
    }

    func resume(at time: CMTime) async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                timeline.resume(at: time)
                preparingStream = false
                if let resumeFrame { append(resumeFrame, initialSnapshot: true) }
                resumeFrame = nil
                continuation.resume()
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard stream === activeStream else { return }
        if type == .audio {
            appendAudio(sampleBuffer)
            return
        }
        guard type == .screen else { return }
        if timeline.isPaused {
            if preparingStream,
               let info = (CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
               info[.status] as? Int == SCFrameStatus.complete.rawValue {
                resumeFrame = sampleBuffer
            }
            return
        }
        append(sampleBuffer, initialSnapshot: initialSnapshot)
    }

    func appendAudio(_ sampleBuffer: CMSampleBuffer) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard audioInput != nil, !finished, failure == nil, let segmentStart = timeline.activeSegmentStart else { return }
        autoreleasepool {
            do {
                guard writer.status == .writing else { throw writer.error ?? VideoRecordingError.audioEncodingFailed }
                guard sampleBuffer.isValid, CMSampleBufferDataIsReady(sampleBuffer),
                      let description = CMSampleBufferGetFormatDescription(sampleBuffer),
                      CMFormatDescriptionGetMediaType(description) == kCMMediaType_Audio,
                      let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
                      format.mFormatID == kAudioFormatLinearPCM, format.mSampleRate == 48_000,
                      format.mChannelsPerFrame == 2, format.mBitsPerChannel == 32,
                      format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                      format.mFormatFlags & kAudioFormatFlagIsPacked != 0,
                      sampleBuffer.numSamples > 0, sampleBuffer.presentationTimeStamp.isNumeric else {
                    throw VideoRecordingError.invalidAudioSample
                }
                let originalStart = sampleBuffer.presentationTimeStamp
                var offset = max(0, Int(CMTimeConvertScale(segmentStart - originalStart, timescale: 48_000, method: .roundTowardPositiveInfinity).value))
                if lastAudioEnd.isValid, let time = timeline.frameTime(at: originalStart + CMTime(value: Int64(offset), timescale: 48_000)) {
                    offset += max(0, Int(CMTimeConvertScale(lastAudioEnd - time, timescale: 48_000, method: .roundTowardPositiveInfinity).value))
                }
                guard offset < sampleBuffer.numSamples else { return }
                let hostTime = originalStart + CMTime(value: Int64(offset), timescale: 48_000)
                guard let start = timeline.frameTime(at: hostTime) else { return }
                try advanceVideoForAudio(at: start)
                _ = try drainPendingAudio()
                let count = sampleBuffer.numSamples - offset
                // Half a second absorbs mux/encoder startup backpressure without an unbounded audio queue.
                guard queuedAudioSamples + count <= 24_000 else { throw VideoRecordingError.audioBackpressure }
                pendingAudio.append(try interleavedAudio(sampleBuffer, offset: offset, at: start, format: format))
                queuedAudioSamples += count
                lastAudioEnd = start + CMTime(value: Int64(count), timescale: 48_000)
            } catch {
                failure = error
                onFailure(error, false)
            }
        }
    }

    // Keep one pending image; encoder backpressure drops new frames instead of building a queue.
    func append(_ sampleBuffer: CMSampleBuffer, initialSnapshot: Bool = false) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !finished, failure == nil, !timeline.isPaused else { return }
        autoreleasepool {
            do {
                guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                      let info = attachments.first, let status = info[.status] as? Int else {
                    throw KeyframeRecordingError.invalidFrame
                }
                guard status == SCFrameStatus.complete.rawValue else { return }
                guard sampleBuffer.isValid, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
                      CVPixelBufferGetWidth(pixelBuffer) == width, CVPixelBufferGetHeight(pixelBuffer) == height,
                      let displayTime = info[.displayTime] as? NSNumber else {
                    throw KeyframeRecordingError.invalidFrame
                }
                guard writer.status == .writing else { throw writer.error ?? VideoRecordingError.encodingFailed }
                let hostTime = CMClockMakeHostTimeFromSystemUnits(displayTime.uint64Value)
                guard let frameTime = timeline.frameTime(at: hostTime, initialSnapshot: initialSnapshot) else { return }
                self.initialSnapshot = false
                let time = frameCount == 0 ? CMTime.zero : frameTime
                if audioInput != nil {
                    guard !lastCapturedVideoTime.isValid || time > lastCapturedVideoTime else { return }
                    lastCapturedVideoTime = time
                    if lastTime.isValid, time <= lastTime, pendingFrame != nil {
                        // A static-image heartbeat may lead a delayed screen callback; retain its newer pixels.
                        pendingFrame = sampleBuffer
                        return
                    }
                }
                guard !lastTime.isValid || time > lastTime else { return }
                if let deferredResumeFrame, time <= deferredResumeFrame.time { return }
                if !(try drainResumeFrame()) || (pendingFrame != nil && !input.isReadyForMoreMediaData) {
                    // Keep the latest resumed snapshot even when its static screen emits no later frame.
                    if initialSnapshot { deferredResumeFrame = (sampleBuffer, time) }
                    return
                }
                if pendingFrame != nil { try appendPendingFrame(endingAt: time) }
                retainPendingFrame(sampleBuffer, at: time)
            } catch {
                failure = error
                onFailure(error, false)
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { [self] in
            guard !finished, stream === activeStream else { return }
            if failure == nil {
                failure = error
                onFailure(error, true)
            }
        }
    }

    func finish(duration: TimeInterval) async -> Result<Int, Error> {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                finished = true
                guard frameCount > 0 else {
                    writer.cancelWriting()
                    continuation.resume(returning: .failure(failure ?? KeyframeRecordingError.noFrames))
                    return
                }
                finishWhenReady(duration: duration, deadline: .now() + 10, continuation: continuation)
            }
        }
    }

    private func finishWhenReady(duration: TimeInterval, deadline: DispatchTime, continuation: CheckedContinuation<Result<Int, Error>, Never>) {
        do {
            guard writer.status == .writing else { throw writer.error ?? VideoRecordingError.encodingFailed }
            guard duration.isFinite, duration > 0 else { throw VideoRecordingError.invalidDuration }
            let end = CMTime(seconds: duration, preferredTimescale: 1_000_000_000)
            guard end > lastTime else { throw VideoRecordingError.invalidDuration }
            try trimPendingAudio(endingAt: end)
            _ = try drainPendingAudio()
            guard try drainResumeFrame(), input.isReadyForMoreMediaData else {
                guard .now() < deadline else { throw VideoRecordingError.encoderStalled }
                queue.asyncAfter(deadline: .now() + .milliseconds(10)) { [self] in
                    finishWhenReady(duration: duration, deadline: deadline, continuation: continuation)
                }
                return
            }
            guard end > lastTime else { throw VideoRecordingError.invalidDuration }
            // One retained frame has a known duration at stop, including a fully static tail.
            try appendPendingFrame(endingAt: end)
            input.markAsFinished()
            finishAudioWhenReady(endingAt: end, deadline: deadline, continuation: continuation)
        } catch {
            writer.cancelWriting()
            continuation.resume(returning: .failure(combinedFailure(error)))
        }
    }

    private func finishAudioWhenReady(endingAt end: CMTime, deadline: DispatchTime, continuation: CheckedContinuation<Result<Int, Error>, Never>) {
        do {
            guard writer.status == .writing else { throw writer.error ?? VideoRecordingError.audioEncodingFailed }
            try trimPendingAudio(endingAt: end)
            guard try drainPendingAudio() else {
                guard .now() < deadline else { throw VideoRecordingError.audioBackpressure }
                queue.asyncAfter(deadline: .now() + .milliseconds(10)) { [self] in
                    finishAudioWhenReady(endingAt: end, deadline: deadline, continuation: continuation)
                }
                return
            }
            audioInput?.markAsFinished()
            writer.endSession(atSourceTime: end)
            writer.finishWriting { [self] in
                queue.async { [self] in
                    do {
                        guard writer.status == .completed else { throw writer.error ?? VideoRecordingError.encodingFailed }
                        if let failure {
                            continuation.resume(returning: .failure(failure))
                            return
                        }
                        let target = directory.appendingPathComponent(filename)
                        let renameError = writer.outputURL.path.withCString { source in
                            target.path.withCString { destination in
                                renamex_np(source, destination, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
                            }
                        }
                        guard renameError == 0 else {
                            throw NSError(domain: NSPOSIXErrorDomain, code: Int(renameError), userInfo: [NSFilePathErrorKey: target.path])
                        }
                        continuation.resume(returning: .success(frameCount))
                    } catch {
                        continuation.resume(returning: .failure(combinedFailure(error)))
                    }
                }
            }
        } catch {
            writer.cancelWriting()
            continuation.resume(returning: .failure(combinedFailure(error)))
        }
    }

    private func drainPendingAudio() throws -> Bool {
        guard let audioInput else { return true }
        while let first = pendingAudio.first {
            guard audioInput.isReadyForMoreMediaData else { return false }
            guard audioInput.append(first) else { throw writer.error ?? VideoRecordingError.audioEncodingFailed }
            queuedAudioSamples -= first.numSamples
            pendingAudio.removeFirst()
        }
        return true
    }

    private func trimPendingAudio(endingAt end: CMTime) throws {
        while let last = pendingAudio.last, last.presentationTimeStamp >= end {
            queuedAudioSamples -= last.numSamples
            pendingAudio.removeLast()
        }
        if let last = pendingAudio.last {
            let count = min(last.numSamples, max(0,
                Int(CMTimeConvertScale(end - last.presentationTimeStamp, timescale: 48_000, method: .roundTowardNegativeInfinity).value)))
            if count == 0 {
                queuedAudioSamples -= last.numSamples
                pendingAudio.removeLast()
            } else if count < last.numSamples {
                var trimmed: CMSampleBuffer?
                let status = CMSampleBufferCopySampleBufferForRange(allocator: kCFAllocatorDefault, sampleBuffer: last,
                    sampleRange: CFRange(location: 0, length: count), sampleBufferOut: &trimmed)
                guard status == noErr, let trimmed else { throw VideoRecordingError.audioSample(status) }
                pendingAudio[pendingAudio.count - 1] = trimmed
                queuedAudioSamples -= last.numSamples - count
            }
        }
        if lastAudioEnd.isValid, lastAudioEnd > end { lastAudioEnd = end }
    }

    private func advanceVideoForAudio(at time: CMTime) throws {
        guard pendingFrame != nil, CMTimeGetSeconds(time - lastTime) >= 0.25 else { return }
        guard try drainResumeFrame(), input.isReadyForMoreMediaData, let snapshot = pendingFrame else { return }
        guard time > lastTime else { return }
        // Static screens emit no new complete frame. Advance the retained image so AAC does not
        // block behind a video track that otherwise receives nothing until recording stops.
        try appendPendingFrame(endingAt: time)
        retainPendingFrame(snapshot, at: time)
    }

    private func interleavedAudio(_ sampleBuffer: CMSampleBuffer, offset: Int, at time: CMTime,
                                  format: AudioStreamBasicDescription) throws -> CMSampleBuffer {
        var listSize = 0
        let sizeStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sampleBuffer, bufferListSizeNeededOut: &listSize,
            bufferListOut: nil, bufferListSize: 0, blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil)
        guard sizeStatus == noErr else { throw VideoRecordingError.audioSample(sizeStatus) }
        let storage = UnsafeMutableRawPointer.allocate(byteCount: listSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { storage.deallocate() }
        let list = storage.assumingMemoryBound(to: AudioBufferList.self)
        var retained: CMBlockBuffer?
        let listStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sampleBuffer, bufferListSizeNeededOut: nil,
            bufferListOut: list, bufferListSize: listSize, blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault, flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &retained)
        guard listStatus == noErr else { throw VideoRecordingError.audioSample(listStatus) }
        defer { withExtendedLifetime(retained) {} }
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        let planar = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        guard buffers.count == (planar ? 2 : 1), format.mBytesPerFrame == (planar ? 4 : 8),
              buffers.allSatisfy({ $0.mData != nil && Int($0.mDataByteSize) >= sampleBuffer.numSamples * Int(format.mBytesPerFrame) }) else {
            throw VideoRecordingError.invalidAudioSample
        }
        let count = sampleBuffer.numSamples - offset
        var block: CMBlockBuffer?
        let blockStatus = CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: count * 8,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: count * 8,
            flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard blockStatus == kCMBlockBufferNoErr, let block else { throw VideoRecordingError.audioSample(blockStatus) }
        var destination: UnsafeMutablePointer<Int8>?
        let pointerStatus = CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: &destination)
        guard pointerStatus == kCMBlockBufferNoErr, let destination else { throw VideoRecordingError.audioSample(pointerStatus) }
        if planar {
            let output = UnsafeMutableRawPointer(destination).assumingMemoryBound(to: Float.self)
            let left = buffers[0].mData!.assumingMemoryBound(to: Float.self)
            let right = buffers[1].mData!.assumingMemoryBound(to: Float.self)
            for index in 0..<count {
                output[index * 2] = left[index + offset]
                output[index * 2 + 1] = right[index + offset]
            }
        } else {
            memcpy(destination, buffers[0].mData!.advanced(by: offset * 8), count * 8)
        }
        if audioFormat == nil {
            var interleaved = format
            interleaved.mFormatFlags &= ~kAudioFormatFlagIsNonInterleaved
            interleaved.mBytesPerFrame = 8
            interleaved.mBytesPerPacket = 8
            var description: CMAudioFormatDescription?
            let status = CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &interleaved,
                layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description)
            guard status == noErr, let description else { throw VideoRecordingError.audioSample(status) }
            audioFormat = description
        }
        var result: CMSampleBuffer?
        let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: block,
            formatDescription: audioFormat!, sampleCount: count, presentationTimeStamp: time, packetDescriptions: nil, sampleBufferOut: &result)
        guard status == noErr, let result else { throw VideoRecordingError.audioSample(status) }
        return result
    }

    private func drainResumeFrame() throws -> Bool {
        guard let deferredResumeFrame else { return true }
        guard input.isReadyForMoreMediaData else { return false }
        try appendPendingFrame(endingAt: deferredResumeFrame.time)
        retainPendingFrame(deferredResumeFrame.buffer, at: deferredResumeFrame.time)
        self.deferredResumeFrame = nil
        return true
    }

    private func retainPendingFrame(_ sampleBuffer: CMSampleBuffer, at time: CMTime) {
        pendingFrame = sampleBuffer
        lastTime = time
        frameCount += 1
        if !lastNotification.isValid || CMTimeGetSeconds(time - lastNotification) >= 0.25 {
            lastNotification = time
            onFrame(frameCount)
        }
    }

    private func appendPendingFrame(endingAt end: CMTime) throws {
        guard let pendingFrame else { throw KeyframeRecordingError.noFrames }
        var timing = CMSampleTimingInfo(duration: end - lastTime, presentationTimeStamp: lastTime, decodeTimeStamp: .invalid)
        var retimed: CMSampleBuffer?
        let result = CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: pendingFrame,
            sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &retimed)
        guard result == noErr, let retimed else { throw VideoRecordingError.sampleTiming(result) }
        guard input.append(retimed) else { throw writer.error ?? VideoRecordingError.encodingFailed }
        self.pendingFrame = nil
    }

    private func combinedFailure(_ error: Error) -> Error {
        if let failure { return KeyframeRecordingError.multipleFailures(failure, error) }
        return error
    }
}

private enum VideoRecordingError: LocalizedError {
    case unsupportedFormat
    case encodingFailed
    case encoderStalled
    case sampleTiming(OSStatus)
    case invalidDuration
    case unsupportedAudioFormat
    case invalidAudioSample
    case audioEncodingFailed
    case audioBackpressure
    case audioSample(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return L("当前系统不支持此尺寸的 H.264 视频编码。")
        case .encodingFailed: return L("H.264 编码器无法继续写入视频。")
        case .encoderStalled: return L("视频编码器超过 10 秒未能完成待写入画面，录制未完成。")
        case .sampleTiming(let status): return L("无法设置视频画面时间（CoreMedia \(status)）。")
        case .invalidDuration: return L("视频结束时间早于最后一帧，无法保存完整录制。")
        case .unsupportedAudioFormat: return L("当前系统不支持 AAC 系统声音编码。")
        case .invalidAudioSample: return L("系统声音数据无效，无法继续录制。")
        case .audioEncodingFailed: return L("AAC 编码器无法继续写入系统声音。")
        case .audioBackpressure: return L("系统声音编码器未能及时处理音频，录制未完成。")
        case .audioSample(let status): return L("无法处理系统声音数据（CoreMedia \(status)）。")
        }
    }
}
