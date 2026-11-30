import AVFoundation
import AudioToolbox
import CoreMedia
import XCTest
@testable import Clipato

final class VideoSystemAudioTests: XCTestCase {
    func testSystemAudioProducesAACStereoAndDecodableSoundAlongsideH264() async throws {
        let directory = try temporaryDirectory()
        let writer = try makeWriter(in: directory, capturesAudio: true)
        let video = try recordingSample(at: 100, color: (0, 255, 0))
        writer.queue.sync { writer.append(video) }
        try appendAudio(writer, at: 100, count: 12_000, planar: true)
        try await Task.sleep(for: .milliseconds(30))
        try appendAudio(writer, at: 100.25, count: 12_000, planar: false)

        let count = try await writer.finish(duration: 0.5).get()

        XCTAssertGreaterThan(count, 0)
        let asset = AVURLAsset(url: directory.appendingPathComponent("recording.mp4"))
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(videoTracks.count, 1)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        XCTAssertEqual(tracks.count, 1)
        let descriptions = try await track.load(.formatDescriptions)
        let description = try XCTUnwrap(descriptions.first)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(description), kAudioFormatMPEG4AAC)
        let format = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(description))
        XCTAssertEqual(format.pointee.mSampleRate, 48_000)
        XCTAssertEqual(format.pointee.mChannelsPerFrame, 2)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(CMTimeGetSeconds(duration), 0.5, accuracy: 0.001)
        let decoded = try decodeAudio(asset, track: track)
        XCTAssertFalse(decoded.isEmpty)
        XCTAssertGreaterThan(rms(decoded, channel: 0, between: 0.05...0.45), 0.1)
        XCTAssertGreaterThan(rms(decoded, channel: 1, between: 0.05...0.45), 0.1)
    }

    func testAudioDisabledByDefaultIgnoresAudioSamplesAndLeavesVideoSilent() async throws {
        let directory = try temporaryDirectory()
        let writer = try makeWriter(in: directory, capturesAudio: false)
        let video = try recordingSample(at: 100, color: (0, 255, 0))
        writer.queue.sync {
            writer.append(video)
            writer.appendAudio(video)
        }

        _ = try await writer.finish(duration: 1).get()

        let asset = AVURLAsset(url: directory.appendingPathComponent("recording.mp4"))
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertTrue(tracks.isEmpty)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(CMTimeGetSeconds(duration), 1, accuracy: 0.001)
    }

    func testEnabledAudioWithNoDeliveredSamplesStillCompletesTheVideo() async throws {
        let directory = try temporaryDirectory()
        let writer = try makeWriter(in: directory, capturesAudio: true)
        let video = try recordingSample(at: 100, color: (0, 255, 0))
        writer.queue.sync { writer.append(video) }

        _ = try await writer.finish(duration: 1).get()

        let asset = AVURLAsset(url: directory.appendingPathComponent("recording.mp4"))
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(CMTimeGetSeconds(duration), 1, accuracy: 0.001)
    }

    func testStaticScreenKeepsContinuousAudioInterleavedAndRetainsADelayedVisualChange() async throws {
        let directory = try temporaryDirectory()
        let writer = try makeWriter(in: directory, capturesAudio: true)
        let video = try recordingSample(at: 100, color: (0, 255, 0))
        writer.queue.sync { writer.append(video) }
        for index in 0..<150 {
            try appendAudio(writer, at: 100 + Double(index * 1024) / 48_000, count: 1024, planar: true)
            if index == 130 {
                // Audio has already advanced the static picture past this delayed display timestamp.
                let changed = try recordingSample(at: 102.55, color: (255, 0, 0))
                writer.queue.sync { writer.append(changed) }
            }
            try await Task.sleep(for: .milliseconds(21))
        }

        _ = try await writer.finish(duration: 3.2).get()

        let asset = AVURLAsset(url: directory.appendingPathComponent("recording.mp4"))
        let duration = try await asset.load(.duration)
        XCTAssertEqual(CMTimeGetSeconds(duration), 3.2, accuracy: 0.001)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let decoded = try decodeAudio(asset, track: XCTUnwrap(audio.first))
        XCTAssertGreaterThan(rms(decoded, channel: 0, between: 0.1...3), 0.1)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: try XCTUnwrap(videoTracks.first),
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var blue: UInt8?
        while let frame = output.copyNextSampleBuffer() {
            let pixels = try XCTUnwrap(CMSampleBufferGetImageBuffer(frame))
            CVPixelBufferLockBaseAddress(pixels, .readOnly)
            blue = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixels)).assumingMemoryBound(to: UInt8.self)[0]
            CVPixelBufferUnlockBaseAddress(pixels, .readOnly)
        }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertGreaterThan(try XCTUnwrap(blue), 230)
    }

    func testPauseAndStopClipPCMAtSampleBoundariesWithoutThePauseGap() async throws {
        let directory = try temporaryDirectory()
        let writer = try makeWriter(in: directory, capturesAudio: true)
        let video = try recordingSample(at: 100, color: (0, 255, 0))
        writer.queue.sync { writer.append(video) }
        try appendAudio(writer, at: 99.95, count: 7_200, amplitude: 0.2, planar: true)
        try await Task.sleep(for: .milliseconds(30))
        try appendAudio(writer, at: 100.1, count: 7_200, amplitude: 0.2, planar: false)
        writer.queue.sync { writer.pause(at: time(100.2)) }
        try appendAudio(writer, at: 105, count: 4_800, amplitude: 1, planar: true)
        await writer.resume(at: time(110))
        try appendAudio(writer, at: 109.7, count: 4_800, amplitude: 1, planar: true)
        try await Task.sleep(for: .milliseconds(30))
        try appendAudio(writer, at: 109.95, count: 7_200, amplitude: 0.6, planar: true)
        try await Task.sleep(for: .milliseconds(30))
        try appendAudio(writer, at: 110.1, count: 7_200, amplitude: 0.6, planar: false)
        let later = try recordingSample(at: 110.1, color: (255, 0, 0))
        writer.queue.sync { writer.append(later) }

        _ = try await writer.finish(duration: 0.4).get()

        let asset = AVURLAsset(url: directory.appendingPathComponent("recording.mp4"))
        let duration = try await asset.load(.duration)
        XCTAssertEqual(CMTimeGetSeconds(duration), 0.4, accuracy: 0.001)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        let range = try await track.load(.timeRange)
        XCTAssertLessThanOrEqual(CMTimeGetSeconds(range.end), 0.401)
        let decoded = try decodeAudio(asset, track: track)
        let first = rms(decoded, channel: 0, between: 0.05...0.15)
        let resumed = rms(decoded, channel: 0, between: 0.25...0.35)
        XCTAssertGreaterThan(first, 0.05)
        XCTAssertGreaterThan(resumed, first * 2)
        XCTAssertLessThan(try XCTUnwrap(decoded.last).time, 0.45)
    }

    func testInvalidAudioReportsTheFailureAndDoesNotPublishACompletedFile() async throws {
        let directory = try temporaryDirectory()
        let delivered = expectation(description: "Invalid audio is reported")
        let writer = try VideoRecordingWriter(directory: directory, started: time(100), sampleRate: 30,
            width: 64, height: 48, onFrame: { _ in }, onFailure: { error, alreadyStopped in
                XCTAssertFalse(alreadyStopped)
                XCTAssertEqual(error.localizedDescription, L("系统声音数据无效，无法继续录制。"))
                delivered.fulfill()
            }, capturesSystemAudio: true)
        let video = try recordingSample(at: 100, color: (0, 255, 0))
        writer.queue.sync {
            writer.append(video)
            writer.appendAudio(video)
        }

        let result = await writer.finish(duration: 1)

        XCTAssertThrowsError(try result.get()) { error in
            XCTAssertEqual(error.localizedDescription, L("系统声音数据无效，无法继续录制。"))
        }
        await fulfillment(of: [delivered], timeout: 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("recording.mp4").path))
    }

    private func makeWriter(in directory: URL, capturesAudio: Bool) throws -> VideoRecordingWriter {
        try VideoRecordingWriter(directory: directory, started: time(100), sampleRate: 30, width: 64, height: 48,
            onFrame: { _ in }, onFailure: { error, _ in XCTFail(error.localizedDescription) }, capturesSystemAudio: capturesAudio)
    }

    private func appendAudio(_ writer: VideoRecordingWriter, at seconds: Double, count: Int,
                             amplitude: Double = 0.4, planar: Bool) throws {
        let buffer = try systemAudioSample(at: seconds, count: count, amplitude: amplitude, planar: planar)
        writer.queue.sync { writer.appendAudio(buffer) }
    }

    private struct DecodedSample {
        let time: Double
        let left: Float
        let right: Float
    }

    private func decodeAudio(_ asset: AVAsset, track: AVAssetTrack) throws -> [DecodedSample] {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading(), "\(String(describing: reader.error))")
        var samples: [DecodedSample] = []
        while let buffer = output.copyNextSampleBuffer() {
            let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(buffer))
            var values = [Float](repeating: 0, count: buffer.numSamples * 2)
            let status = values.withUnsafeMutableBytes { bytes in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count, destination: bytes.baseAddress!)
            }
            XCTAssertEqual(status, noErr)
            let start = CMTimeGetSeconds(buffer.presentationTimeStamp)
            for index in 0..<buffer.numSamples {
                samples.append(DecodedSample(time: start + Double(index) / 48_000, left: values[index * 2], right: values[index * 2 + 1]))
            }
        }
        XCTAssertEqual(reader.status, .completed, "\(String(describing: reader.error))")
        return samples
    }

    private func rms(_ samples: [DecodedSample], channel: Int, between range: ClosedRange<Double>) -> Double {
        let selected = samples.filter { range.contains($0.time) }
        XCTAssertFalse(selected.isEmpty)
        let sum = selected.reduce(0.0) { value, sample in
            let amplitude = Double(channel == 0 ? sample.left : sample.right)
            return value + amplitude * amplitude
        }
        return sqrt(sum / Double(selected.count))
    }

    private func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 48_000) }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Clipato-system-audio-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}

func systemAudioSample(at seconds: Double, count: Int, amplitude: Double, planar: Bool) throws -> CMSampleBuffer {
    let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: !planar))
    let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
    pcm.frameLength = AVAudioFrameCount(count)
    let channels = try XCTUnwrap(pcm.floatChannelData)
    let left = channels[0]
    let right = planar ? channels[1] : left.advanced(by: 1)
    for index in 0..<count {
        left[index * pcm.stride] = Float(sin(2 * .pi * 440 * Double(index) / 48_000) * amplitude)
        right[index * pcm.stride] = Float(sin(2 * .pi * 880 * Double(index) / 48_000) * amplitude)
    }
    var description: CMAudioFormatDescription?
    XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: format.streamDescription,
        layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description), noErr)
    var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 48_000), decodeTimeStamp: .invalid)
    var buffer: CMSampleBuffer?
    var frameSize = 8
    let audioDescription = try XCTUnwrap(description)
    let status = withUnsafePointer(to: &frameSize) { frameSize in
        CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: audioDescription, sampleCount: count,
            sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: planar ? 0 : 1,
            sampleSizeArray: planar ? nil : frameSize, sampleBufferOut: &buffer)
    }
    XCTAssertEqual(status, noErr)
    let result = try XCTUnwrap(buffer)
    XCTAssertEqual(CMSampleBufferSetDataBufferFromAudioBufferList(result, blockBufferAllocator: kCFAllocatorDefault,
        blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: pcm.audioBufferList), noErr)
    XCTAssertEqual(CMSampleBufferSetDataReady(result), noErr)
    return result
}
