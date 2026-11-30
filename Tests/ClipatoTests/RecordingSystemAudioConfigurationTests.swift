import CoreMedia
import ScreenCaptureKit
import XCTest
@testable import Clipato

final class RecordingSystemAudioConfigurationTests: XCTestCase {
    func testProductVersionPolicyStartsAtMacOS27AndAllowsNewerVersions() {
        for version in [OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0),
                        OperatingSystemVersion(majorVersion: 26, minorVersion: 99, patchVersion: 99)] {
            XCTAssertFalse(KeyframeRecorder.supportsSystemAudio(on: version))
        }
        for version in [OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0),
                        OperatingSystemVersion(majorVersion: 27, minorVersion: 1, patchVersion: 0),
                        OperatingSystemVersion(majorVersion: 28, minorVersion: 0, patchVersion: 0)] {
            XCTAssertTrue(KeyframeRecorder.supportsSystemAudio(on: version))
        }
    }

    func testSilentRecordingDoesNotRequireTheSystemAudioProductVersion() {
        for mode in RecordingMode.allCases {
            XCTAssertNoThrow(try KeyframeRecorder.validateSystemAudio(false, mode: mode))
        }
    }

    func testSystemAudioRejectsSilentFormatsBeforeCapture() {
        for mode in [RecordingMode.keyframes, .gif] {
            XCTAssertThrowsError(try KeyframeRecorder.validateSystemAudio(true, mode: mode)) { error in
                guard case KeyframeRecordingError.systemAudioRequiresVideo = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
            }
        }
    }

    func testSystemAudioPreflightRejectsUnsupportedHostWithoutRequestingCapture() {
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27 {
            XCTAssertThrowsError(try KeyframeRecorder.validateSystemAudio(true, mode: .video)) { error in
                guard case KeyframeRecordingError.systemAudioRequiresNewerSystem = error else {
                    return XCTFail("Unexpected error: \(error)")
                }
            }
        } else {
            XCTAssertNoThrow(try KeyframeRecorder.validateSystemAudio(true, mode: .video))
        }
    }

    func testSystemAudioUsesStereo48kHzAndExcludesTheCurrentProcess() {
        let configuration = SCStreamConfiguration()

        KeyframeRecorder.configureSystemAudio(configuration, enabled: true)

        XCTAssertTrue(configuration.capturesAudio)
        XCTAssertEqual(configuration.sampleRate, 48_000)
        XCTAssertEqual(configuration.channelCount, 2)
        XCTAssertTrue(configuration.excludesCurrentProcessAudio)
        if #available(macOS 15, *) { XCTAssertFalse(configuration.captureMicrophone) }
    }

    func testDisabledSystemAudioCannotRetainAnEnabledMicrophoneOrAudioCapture() {
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        if #available(macOS 15, *) { configuration.captureMicrophone = true }

        KeyframeRecorder.configureSystemAudio(configuration, enabled: false)

        XCTAssertFalse(configuration.capturesAudio)
        XCTAssertTrue(configuration.excludesCurrentProcessAudio)
        if #available(macOS 15, *) { XCTAssertFalse(configuration.captureMicrophone) }
    }

    func testAudioSelectionDoesNotChangeVideoGeometryCadenceOrCursorCapture() {
        let configuration = SCStreamConfiguration()
        let region = CGRect(x: 120, y: 80, width: 640, height: 360)
        configuration.sourceRect = region
        configuration.width = 1280
        configuration.height = 720
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.queueDepth = 2
        configuration.showsCursor = true

        KeyframeRecorder.configureSystemAudio(configuration, enabled: true)
        KeyframeRecorder.configureSystemAudio(configuration, enabled: false)

        XCTAssertEqual(configuration.sourceRect, region)
        XCTAssertEqual(configuration.width, 1280)
        XCTAssertEqual(configuration.height, 720)
        XCTAssertEqual(configuration.minimumFrameInterval, CMTime(value: 1, timescale: 30))
        XCTAssertEqual(configuration.queueDepth, 2)
        XCTAssertTrue(configuration.showsCursor)
    }
}
