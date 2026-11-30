import Foundation
import XCTest
@testable import Clipato

@MainActor
final class SystemAudioEntryTests: XCTestCase {
    func testMCPRequiresAnExplicitSystemAudioOptIn() throws {
        let record = try XCTUnwrap(MCPAppTools.definitions.first { $0["name"] as? String == "record" })
        let schema = try XCTUnwrap(record["inputSchema"] as? [String: Any])
        let properties = try XCTUnwrap(schema["properties"] as? [String: [String: Any]])
        let audio = try XCTUnwrap(properties["capturesSystemAudio"])
        XCTAssertEqual(audio["type"] as? String, "boolean")
        XCTAssertEqual(audio["default"] as? Bool, false)
        XCTAssertFalse(try XCTUnwrap(schema["required"] as? [String]).contains("capturesSystemAudio"))
        XCTAssertFalse(properties.keys.contains("microphone"))
    }

    func testCLIUsesTheSameSystemVersionAndFormatPolicyAsTheRecorder() throws {
        XCTAssertEqual(try ClipatoCLI.recordingFrameRate(mode: .video, fps: nil, threshold: nil, maxDimension: 1920), 30)
        for mode in [RecordingMode.keyframes, .gif] {
            XCTAssertThrowsError(try ClipatoCLI.recordingFrameRate(mode: mode, fps: nil, threshold: nil,
                maxDimension: 1280, capturesSystemAudio: true)) { error in
                XCTAssertEqual(error.localizedDescription, KeyframeRecordingError.systemAudioRequiresVideo.localizedDescription)
            }
        }
        if KeyframeRecorder.supportsSystemAudio {
            XCTAssertEqual(try ClipatoCLI.recordingFrameRate(mode: .video, fps: nil, threshold: nil,
                maxDimension: 1920, capturesSystemAudio: true), 30)
        } else {
            XCTAssertThrowsError(try ClipatoCLI.recordingFrameRate(mode: .video, fps: nil, threshold: nil,
                maxDimension: 1920, capturesSystemAudio: true)) { error in
                XCTAssertEqual(error.localizedDescription, KeyframeRecordingError.systemAudioRequiresNewerSystem.localizedDescription)
            }
        }
    }

    func testApplicationPackagingDoesNotRequestMicrophoneAccess() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let info = try dictionary(at: root.appendingPathComponent("Resources/Info.plist"))
        let entitlements = try dictionary(at: root.appendingPathComponent("Resources/Clipato-AppStore.entitlements"))
        XCTAssertNil(info["NSMicrophoneUsageDescription"])
        XCTAssertNil(entitlements["com.apple.security.device.audio-input"])
        XCTAssertNotNil(info["NSScreenCaptureUsageDescription"])
    }

    private func dictionary(at url: URL) throws -> [String: Any] {
        try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    }
}
