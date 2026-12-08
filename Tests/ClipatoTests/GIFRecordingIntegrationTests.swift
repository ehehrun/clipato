import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Clipato

@MainActor
final class GIFRecordingIntegrationTests: XCTestCase {
    func testCompletionKeepsAnimatedGIFInVaultAndCopiesTheSameBytesAndFileURL() async throws {
        let (model, defaults, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let directory = try model.prepareGIFRecording()
        let input = directory.appendingPathComponent("recording.gif")
        try writeGIF(to: input)
        let bytes = try Data(contentsOf: input)
        model.recordingRegion = RecordingRegion(displayID: 42, rect: CGRect(x: 10, y: 20, width: 8, height: 6))
        var completions: [(String, CGDirectDisplayID?)] = []
        var completionFiles: [URL?] = []
        var directoryExistedWhenPublished: [Bool] = []
        let subscription = model.recordingCompletion.sink {
            completions.append(($0.message, $0.displayID))
            completionFiles.append($0.fileURL)
            directoryExistedWhenPublished.append(FileManager.default.fileExists(atPath: directory.path))
        }
        defer { subscription.cancel() }

        try model.finishGIFRecording(at: input, pasteboard: pasteboard)

        let item = try XCTUnwrap(library.images.first)
        let output = library.imageURL(item)
        XCTAssertEqual(item.filename, "GIF-001.gif")
        XCTAssertEqual(item.source, "GIF 录制")
        XCTAssertEqual(item.width, 8)
        XCTAssertEqual(item.height, 6)
        XCTAssertEqual(model.section, .images)
        XCTAssertEqual(model.selected, [item.id])
        XCTAssertEqual(model.notice, L("GIF 已保存到保管箱，并复制到剪贴板"))
        XCTAssertEqual(completions.count, 1)
        XCTAssertEqual(completions.first?.0, model.notice)
        XCTAssertEqual(completions.first?.1, 42)
        XCTAssertEqual(completionFiles, [output])
        XCTAssertEqual(model.noticeFileURL, output)
        XCTAssertEqual(directoryExistedWhenPublished, [false])
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), 2)
        XCTAssertEqual(try library.recentImage(), item)
        XCTAssertEqual(try Data(contentsOf: output), bytes)
        XCTAssertEqual(pasteboard.data(forType: gifType), bytes)
        XCTAssertEqual(pasteboard.string(forType: .fileURL), output.absoluteString)
        let clipboardItems = try XCTUnwrap(pasteboard.pasteboardItems)
        XCTAssertEqual(clipboardItems.count, 1)
        let clipboardItem = try XCTUnwrap(clipboardItems.first)
        XCTAssertEqual(clipboardItem.types.first, .fileURL)
        XCTAssertTrue(clipboardItem.types.contains(gifType))
        for type in [UTType.jpeg, .png, .tiff] {
            XCTAssertFalse(clipboardItem.types.contains(NSPasteboard.PasteboardType(type.identifier)))
        }
        let fileURLs = try XCTUnwrap(pasteboard.readObjects(forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]) as? [URL])
        XCTAssertEqual(fileURLs, [output])
        let copiedSource = try XCTUnwrap(CGImageSourceCreateWithData(try XCTUnwrap(pasteboard.data(forType: gifType)) as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(copiedSource) as String?, UTType.gif.identifier)
        XCTAssertEqual(CGImageSourceGetCount(copiedSource), 2)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 1, nil))
        await library.cancelStorageWorkAndWait()
        let reopened = try LibraryStore(root: library.root, defaults: defaults, enforceStorageQuota: false)
        addTeardownBlock { await reopened.cancelStorageWorkAndWait() }
        XCTAssertEqual(try reopened.recentImage(), item)
        XCTAssertEqual(try Data(contentsOf: reopened.imageURL(item)), bytes)
    }

    func testGIFExactlyTwentyMillionBytesCanStillEnterClipboard() throws {
        let (model, _, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let input = try model.prepareGIFRecording().appendingPathComponent("recording.gif")
        try writeGIF(to: input, byteCount: 20_000_000)
        let bytes = try Data(contentsOf: input)

        try model.finishGIFRecording(at: input, pasteboard: pasteboard)

        let output = library.imageURL(try XCTUnwrap(library.images.first))
        XCTAssertEqual(bytes.count, 20_000_000)
        XCTAssertEqual(pasteboard.data(forType: gifType), bytes)
        XCTAssertEqual(pasteboard.string(forType: .fileURL), output.absoluteString)
        XCTAssertEqual(model.notice, L("GIF 已保存到保管箱，并复制到剪贴板"))
        XCTAssertEqual(model.noticeFileURL, output)
    }

    func testOversizedGIFKeepsVaultAnimationAndExistingClipboardAndPublishesRevealAction() throws {
        let (model, defaults, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let directory = try model.prepareGIFRecording()
        let input = directory.appendingPathComponent("recording.gif")
        try writeGIF(to: input, byteCount: 20_000_001)
        let bytes = try Data(contentsOf: input)
        pasteboard.setString("keep clipboard", forType: .string)
        let changeCount = pasteboard.changeCount
        var completions: [String] = []
        var completionFiles: [URL?] = []
        let subscription = model.recordingCompletion.sink {
            completions.append($0.message)
            completionFiles.append($0.fileURL)
        }
        defer { subscription.cancel() }

        try model.finishGIFRecording(at: input, pasteboard: pasteboard)

        let image = try XCTUnwrap(library.images.first)
        let output = library.imageURL(image)
        XCTAssertEqual(image.filename, "GIF-001.gif")
        XCTAssertEqual(image.source, "GIF 录制")
        XCTAssertEqual(try Data(contentsOf: output), bytes)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.gif.identifier)
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 1, nil))
        XCTAssertEqual(pasteboard.changeCount, changeCount)
        XCTAssertEqual(pasteboard.string(forType: .string), "keep clipboard")
        XCTAssertNil(pasteboard.data(forType: gifType))
        XCTAssertEqual(model.notice, L("GIF 超过 \(20) MB，未复制到剪贴板，请在保管箱查看。"))
        XCTAssertEqual(completions, [L("GIF 超过 \(20) MB，未复制到剪贴板，请在保管箱查看。")])
        XCTAssertEqual(completionFiles, [output])
        XCTAssertEqual(model.noticeFileURL, output)
        XCTAssertEqual(model.selected, [image.id])
        XCTAssertEqual(try library.recentImage(), image)
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), 2)
        XCTAssertNil(model.pendingPrivateGIFURL)
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testOversizedPrivateGIFRequiresManualSaveAndPreservesItForRetryWithoutImportingToVault() throws {
        let (model, defaults, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let previous = try library.addImage(pixels(gray: 0.5), source: "截图")
        model.selected = [previous.id]
        model.section = .recordings
        model.privacyMode = true
        let index = try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults)
        let directory = try model.prepareGIFRecording()
        let input = directory.appendingPathComponent("recording.gif")
        try writeGIF(to: input, byteCount: 20_000_001)
        let bytes = try Data(contentsOf: input)
        pasteboard.setString("keep private clipboard", forType: .string)
        let changeCount = pasteboard.changeCount

        try model.finishGIFRecording(at: input, pasteboard: pasteboard)

        XCTAssertEqual(model.pendingPrivateGIFURL, input)
        XCTAssertEqual(model.gifRecordingDirectory, directory)
        XCTAssertEqual(try Data(contentsOf: input), bytes)
        XCTAssertEqual(library.images, [previous])
        XCTAssertEqual(try library.recentImage(), previous)
        XCTAssertEqual(model.selected, [previous.id])
        XCTAssertEqual(model.section, .recordings)
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), index)
        XCTAssertEqual(pasteboard.changeCount, changeCount)
        XCTAssertEqual(pasteboard.string(forType: .string), "keep private clipboard")
        XCTAssertNil(model.noticeFileURL)
        XCTAssertThrowsError(try model.prepareGIFRecording())
        XCTAssertEqual(model.pendingPrivateGIFURL, input)
        XCTAssertEqual(model.gifRecordingDirectory, directory)

        let unsafeOutput = directory.appendingPathComponent("would-be-deleted.gif")
        XCTAssertThrowsError(try model.savePrivateGIF(to: unsafeOutput))
        XCTAssertFalse(FileManager.default.fileExists(atPath: unsafeOutput.path))
        XCTAssertEqual(model.pendingPrivateGIFURL, input)
        let missingOutput = directory.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString, isDirectory: true).appendingPathComponent("missing.gif")
        XCTAssertThrowsError(try model.savePrivateGIF(to: missingOutput))
        XCTAssertEqual(model.pendingPrivateGIFURL, input)
        XCTAssertEqual(try Data(contentsOf: input), bytes)

        let outputDirectory = directory.deletingLastPathComponent()
            .appendingPathComponent("Clipato.PrivateGIFSave.\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: outputDirectory) }
        let output = outputDirectory.appendingPathComponent("saved.gif")
        try model.savePrivateGIF(to: output)

        XCTAssertEqual(try Data(contentsOf: output), bytes)
        XCTAssertEqual(model.notice, L("GIF 已另存，未保存到保管箱"))
        XCTAssertEqual(model.noticeFileURL, output)
        XCTAssertNil(model.pendingPrivateGIFURL)
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertEqual(library.images, [previous])
        XCTAssertEqual(try library.recentImage(), previous)
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), index)
        XCTAssertEqual(pasteboard.changeCount, changeCount)
        XCTAssertEqual(pasteboard.string(forType: .string), "keep private clipboard")
    }

    func testCancellingOversizedPrivateGIFDeletesItsTemporaryFileWithoutChangingClipboardOrVault() throws {
        let (model, defaults, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        model.privacyMode = true
        let index = try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults)
        let directory = try model.prepareGIFRecording()
        let input = directory.appendingPathComponent("recording.gif")
        try writeGIF(to: input, byteCount: 20_000_001)
        pasteboard.setString("keep clipboard", forType: .string)
        let changeCount = pasteboard.changeCount

        try model.finishGIFRecording(at: input, pasteboard: pasteboard)
        XCTAssertEqual(model.pendingPrivateGIFURL, input)
        XCTAssertTrue(FileManager.default.fileExists(atPath: input.path))
        try model.discardGIFRecording()

        XCTAssertNil(model.pendingPrivateGIFURL)
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertTrue(library.images.isEmpty)
        XCTAssertNil(try library.recentImage())
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), index)
        XCTAssertEqual(pasteboard.changeCount, changeCount)
        XCTAssertEqual(pasteboard.string(forType: .string), "keep clipboard")
    }

    func testClipboardLimitDefaultsToTwentyPersistsAndRejectsInvalidChanges() async throws {
        let (model, defaults, _) = try makeModel()
        let library = try XCTUnwrap(model.library)
        XCTAssertEqual(model.gifClipboardLimitMB, 20)

        try model.setGIFClipboardLimitMB(2)

        XCTAssertEqual(model.gifClipboardLimitMB, 2)
        XCTAssertEqual(defaults.integer(forKey: "gifClipboardLimitMB"), 2)
        await library.cancelStorageWorkAndWait()
        let reopened = AppModel(root: library.root, shortcuts: ShortcutManager(defaults: defaults), defaults: defaults)
        let reopenedLibrary = try XCTUnwrap(reopened.library)
        addTeardownBlock { await reopenedLibrary.cancelStorageWorkAndWait() }
        XCTAssertEqual(reopened.gifClipboardLimitMB, 2)

        for invalid in [0, -1, 1025, Int.max] {
            XCTAssertThrowsError(try model.setGIFClipboardLimitMB(invalid))
            XCTAssertEqual(model.gifClipboardLimitMB, 2)
            XCTAssertEqual(defaults.integer(forKey: "gifClipboardLimitMB"), 2)
        }
        try model.setGIFClipboardLimitMB(1024)
        XCTAssertEqual(model.gifClipboardLimitMB, 1024)
        XCTAssertEqual(defaults.integer(forKey: "gifClipboardLimitMB"), 1024)
    }

    func testCustomClipboardLimitUsesActualGIFSizeAndChangesApplyToTheNextCompletion() throws {
        let (model, _, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        try model.setGIFClipboardLimitMB(1)
        let exact = try model.prepareGIFRecording().appendingPathComponent("recording.gif")
        try writeGIF(to: exact, byteCount: 1_000_000)
        let exactBytes = try Data(contentsOf: exact)

        try model.finishGIFRecording(at: exact, pasteboard: pasteboard)

        XCTAssertEqual(pasteboard.data(forType: gifType), exactBytes)
        XCTAssertEqual(model.notice, L("GIF 已保存到保管箱，并复制到剪贴板"))
        pasteboard.clearContents()
        pasteboard.setString("keep custom-limit clipboard", forType: .string)
        let changeCount = pasteboard.changeCount
        let oversized = try model.prepareGIFRecording().appendingPathComponent("recording.gif")
        try writeGIF(to: oversized, byteCount: 1_000_001)
        let oversizedBytes = try Data(contentsOf: oversized)

        try model.finishGIFRecording(at: oversized, pasteboard: pasteboard)

        let retained = library.imageURL(try XCTUnwrap(library.images.first))
        XCTAssertEqual(try Data(contentsOf: retained), oversizedBytes)
        XCTAssertEqual(pasteboard.changeCount, changeCount)
        XCTAssertEqual(pasteboard.string(forType: .string), "keep custom-limit clipboard")
        XCTAssertNil(pasteboard.data(forType: gifType))
        XCTAssertEqual(model.notice, L("GIF 超过 \(1) MB，未复制到剪贴板，请在保管箱查看。"))
        XCTAssertEqual(model.noticeFileURL, retained)

        try model.setGIFClipboardLimitMB(2)
        let largerLimitInput = try model.prepareGIFRecording().appendingPathComponent("recording.gif")
        try oversizedBytes.write(to: largerLimitInput)
        try model.finishGIFRecording(at: largerLimitInput, pasteboard: pasteboard)

        let copied = library.imageURL(try XCTUnwrap(library.images.first))
        XCTAssertEqual(pasteboard.data(forType: gifType), oversizedBytes)
        XCTAssertEqual(pasteboard.string(forType: .fileURL), copied.absoluteString)
        XCTAssertEqual(try Data(contentsOf: retained), oversizedBytes)
        XCTAssertEqual(model.notice, L("GIF 已保存到保管箱，并复制到剪贴板"))
        let animation = try XCTUnwrap(CGImageSourceCreateWithData(oversizedBytes as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(animation), 2)
    }

    func testCustomPrivateClipboardLimitReportsItsValueAndKeepsManualSavePrivate() throws {
        let (model, defaults, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        model.privacyMode = true
        try model.setGIFClipboardLimitMB(1)
        let index = try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults)
        let input = try model.prepareGIFRecording().appendingPathComponent("recording.gif")
        try writeGIF(to: input, byteCount: 1_000_001)
        let bytes = try Data(contentsOf: input)
        pasteboard.setString("keep private custom-limit clipboard", forType: .string)
        let changeCount = pasteboard.changeCount

        try model.finishGIFRecording(at: input, pasteboard: pasteboard)

        XCTAssertEqual(model.pendingPrivateGIFURL, input)
        XCTAssertEqual(model.notice, L("GIF 超过 \(1) MB，未复制到剪贴板；隐私模式不保存到保管箱，请手动另存。"))
        XCTAssertTrue(library.images.isEmpty)
        XCTAssertNil(try library.recentImage())
        XCTAssertEqual(pasteboard.changeCount, changeCount)
        XCTAssertEqual(pasteboard.string(forType: .string), "keep private custom-limit clipboard")
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), index)

        let output = library.root.appendingPathComponent("private-custom-limit.gif")
        try model.savePrivateGIF(to: output)

        XCTAssertEqual(try Data(contentsOf: output), bytes)
        XCTAssertNil(model.pendingPrivateGIFURL)
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: input.path))
        XCTAssertTrue(library.images.isEmpty)
        XCTAssertNil(try library.recentImage())
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), index)
        XCTAssertEqual(pasteboard.changeCount, changeCount)
        XCTAssertEqual(model.notice, L("GIF 已另存，未保存到保管箱"))
        XCTAssertEqual(model.noticeFileURL, output)
    }

    func testUnreadableRecordingPreservesVaultHistoryAndClipboardAndCleansItsTemporaryDirectory() throws {
        let (model, _, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let original = try library.addImage(pixels(gray: 0.5), source: "截图")
        let directory = try model.prepareGIFRecording()
        let input = directory.appendingPathComponent("recording.gif")
        try Data("not a GIF".utf8).write(to: input)
        pasteboard.setString("keep clipboard", forType: .string)
        let files = try FileManager.default.subpathsOfDirectory(atPath: library.screenshotDirectory.path).sorted()
        var completions = 0
        let subscription = model.recordingCompletion.sink { _ in completions += 1 }
        defer { subscription.cancel() }

        XCTAssertThrowsError(try model.finishGIFRecording(at: input, pasteboard: pasteboard))

        XCTAssertEqual(library.images, [original])
        XCTAssertEqual(try library.recentImage(), original)
        XCTAssertEqual(pasteboard.string(forType: .string), "keep clipboard")
        XCTAssertEqual(completions, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: library.screenshotDirectory.path).sorted(), files)
    }

    func testPrivacyModeCopiesGIFWithoutSavingMediaHistoryNamesOrSelection() throws {
        let (model, defaults, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let original = try library.addImage(pixels(gray: 0.5), source: "截图")
        let originalBytes = try Data(contentsOf: library.imageURL(original))
        model.selected = [original.id]
        model.section = .recordings
        model.privacyMode = true
        let images = try FileManager.default.subpathsOfDirectory(atPath: library.screenshotDirectory.path).sorted()
        let recordings = try FileManager.default.subpathsOfDirectory(atPath: library.recordingDirectory.path).sorted()
        let index = try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults)
        let directory = try model.prepareGIFRecording()
        XCTAssertFalse(directory.standardizedFileURL.path.hasPrefix(library.root.standardizedFileURL.path + "/"))
        let input = directory.appendingPathComponent("recording.gif")
        try writeGIF(to: input)
        let bytes = try Data(contentsOf: input)
        pasteboard.setString("file:///prior.gif", forType: .fileURL)
        var completions: [String] = []
        var completionFiles: [URL?] = []
        var directoryExistedWhenPublished: [Bool] = []
        let subscription = model.recordingCompletion.sink {
            completions.append($0.message)
            completionFiles.append($0.fileURL)
            directoryExistedWhenPublished.append(FileManager.default.fileExists(atPath: directory.path))
        }
        defer { subscription.cancel() }

        try model.finishGIFRecording(at: input, pasteboard: pasteboard)

        XCTAssertEqual(library.images, [original])
        XCTAssertEqual(try library.recentImage(), original)
        XCTAssertEqual(try Data(contentsOf: library.imageURL(original)), originalBytes)
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: library.screenshotDirectory.path).sorted(), images)
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: library.recordingDirectory.path).sorted(), recordings)
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), index)
        XCTAssertEqual(model.selected, [original.id])
        XCTAssertEqual(model.section, .recordings)
        XCTAssertEqual(pasteboard.data(forType: gifType), bytes)
        XCTAssertNil(pasteboard.string(forType: .fileURL))
        XCTAssertEqual(model.notice, L("GIF 已复制到剪贴板，未保存到保管箱"))
        XCTAssertEqual(completions, [L("GIF 已复制到剪贴板，未保存到保管箱")])
        XCTAssertEqual(completionFiles, [nil])
        XCTAssertNil(model.noticeFileURL)
        XCTAssertEqual(directoryExistedWhenPublished, [false])
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        let copied = try XCTUnwrap(pasteboard.data(forType: gifType))
        let decoded = try XCTUnwrap(CGImageSourceCreateWithData(copied as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(decoded), 2)
        XCTAssertNotNil(CGImageSourceCreateImageAtIndex(decoded, 1, nil))
    }

    func testPrivateGIFWorksWithoutAnAvailableVault() throws {
        let (model, defaults, pasteboard) = try makeModel()
        model.privacyMode = true
        model.library = nil
        let directory = try model.prepareGIFRecording()
        let input = directory.appendingPathComponent("recording.gif")
        try writeGIF(to: input)
        let bytes = try Data(contentsOf: input)

        try model.finishGIFRecording(at: input, pasteboard: pasteboard)

        XCTAssertEqual(pasteboard.data(forType: gifType), bytes)
        XCTAssertNil(pasteboard.string(forType: .fileURL))
        XCTAssertNil(model.library)
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), 1)
    }

    func testEnablingThenDisablingPrivacyDuringARecordingKeepsThatGIFPrivateAndResetsForTheNextSession() throws {
        let (model, defaults, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let first = try model.prepareGIFRecording()
        let firstInput = first.appendingPathComponent("recording.gif")
        try writeGIF(to: firstInput)
        let privateBytes = try Data(contentsOf: firstInput)
        model.privacyMode = true
        model.privacyMode = false

        try model.finishGIFRecording(at: firstInput, pasteboard: pasteboard)

        XCTAssertTrue(library.images.isEmpty)
        XCTAssertNil(try library.recentImage())
        XCTAssertEqual(pasteboard.data(forType: gifType), privateBytes)
        XCTAssertNil(pasteboard.string(forType: .fileURL))
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))

        let second = try model.prepareGIFRecording()
        XCTAssertNotEqual(first, second)
        let secondInput = second.appendingPathComponent("recording.gif")
        try writeGIF(to: secondInput)
        try model.finishGIFRecording(at: secondInput, pasteboard: pasteboard)

        let saved = try XCTUnwrap(library.images.first)
        XCTAssertEqual(saved.filename, "GIF-001.gif")
        XCTAssertEqual(try library.recentImage(), saved)
        XCTAssertEqual(pasteboard.string(forType: .fileURL), library.imageURL(saved).absoluteString)
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: second.path))
    }

    func testTurningOffPrivacyBeforeFinishingDoesNotPersistAPrivateSession() throws {
        let (model, defaults, pasteboard) = try makeModel()
        let library = try XCTUnwrap(model.library)
        model.privacyMode = true
        let directory = try model.prepareGIFRecording()
        let input = directory.appendingPathComponent("recording.gif")
        try writeGIF(to: input)
        model.privacyMode = false

        try model.finishGIFRecording(at: input, pasteboard: pasteboard)

        XCTAssertTrue(library.images.isEmpty)
        XCTAssertNil(try library.recentImage())
        XCTAssertNil(pasteboard.string(forType: .fileURL))
        XCTAssertNotNil(pasteboard.data(forType: gifType))
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testDiscardingAnUnfinishedGIFRemovesItsWorkingDirectoryWithoutChangingTheVaultOrNamingCounter() throws {
        let (model, defaults, _) = try makeModel()
        let library = try XCTUnwrap(model.library)
        let original = try library.addImage(pixels(gray: 0.5), source: "截图")
        let directory = try model.prepareGIFRecording()
        try Data("incomplete GIF".utf8).write(to: directory.appendingPathComponent(".recording.partial.gif"))

        try model.discardGIFRecording()
        try model.discardGIFRecording()

        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertEqual(library.images, [original])
        XCTAssertEqual(try library.recentImage(), original)
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), 1)
    }

    func testMissingPrivateOutputCleansTheOwnedDirectoryAndDoesNotReportSuccessOrChangeTheClipboard() throws {
        let (model, defaults, pasteboard) = try makeModel()
        model.privacyMode = true
        let library = try XCTUnwrap(model.library)
        let directory = try model.prepareGIFRecording()
        let input = directory.appendingPathComponent("recording.gif")
        try Data("incomplete GIF".utf8).write(to: directory.appendingPathComponent(".recording.partial.gif"))
        pasteboard.setString("keep clipboard", forType: .string)
        var completions = 0
        let subscription = model.recordingCompletion.sink { _ in completions += 1 }
        defer { subscription.cancel() }

        XCTAssertThrowsError(try model.finishGIFRecording(at: input, pasteboard: pasteboard))

        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertNil(model.gifRecordingDirectory)
        XCTAssertEqual(pasteboard.string(forType: .string), "keep clipboard")
        XCTAssertEqual(completions, 0)
        XCTAssertTrue(library.images.isEmpty)
        XCTAssertEqual(try CaptureFileNaming.nextIndex(for: .recording, defaults: defaults), 1)
    }

    func testAReplacementNoticeAndDismissalClearThePreviousSavedFileAction() throws {
        let (model, _, pasteboard) = try makeModel()
        let first = try model.prepareGIFRecording().appendingPathComponent("recording.gif")
        try writeGIF(to: first)
        try model.finishGIFRecording(at: first, pasteboard: pasteboard)
        XCTAssertNotNil(model.noticeFileURL)

        model.notice = L("已继续录屏")

        XCTAssertNil(model.noticeFileURL)
        let second = try model.prepareGIFRecording().appendingPathComponent("recording.gif")
        try writeGIF(to: second)
        try model.finishGIFRecording(at: second, pasteboard: pasteboard)
        XCTAssertNotNil(model.noticeFileURL)

        model.notice = nil

        XCTAssertNil(model.noticeFileURL)
    }

    private var gifType: NSPasteboard.PasteboardType { NSPasteboard.PasteboardType(UTType.gif.identifier) }

    private func makeModel() throws -> (AppModel, UserDefaults, NSPasteboard) {
        let name = "Clipato.GIFRecordingIntegrationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        try CaptureFileNaming.save(screenshot: "Capture-{index}", recording: "GIF-{index}", defaults: defaults)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let model = AppModel(root: root, shortcuts: ShortcutManager(defaults: defaults), defaults: defaults)
        XCTAssertNil(model.errorMessage)
        let library = try XCTUnwrap(model.library)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(name))
        addTeardownBlock { @MainActor in
            try model.discardGIFRecording()
            await library.cancelStorageWorkAndWait()
            pasteboard.releaseGlobally()
            defaults.removePersistentDomain(forName: name)
            try FileManager.default.removeItem(at: root)
        }
        return (model, defaults, pasteboard)
    }

    private func writeGIF(to url: URL, byteCount: Int? = nil) throws {
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, 2, nil))
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for gray in [CGFloat(0), 1] {
            CGImageDestinationAddImage(destination, try pixels(gray: gray), [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 0.1]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        if let byteCount {
            let original = try Data(contentsOf: url)
            XCTAssertEqual(original.last, 0x3B)
            var padded = Data(original.dropLast())
            padded.reserveCapacity(byteCount)
            padded.append(contentsOf: [0x21, 0xFE])
            let payload = Data(repeating: 0, count: 255)
            var remaining = byteCount - original.count - 3
            XCTAssertGreaterThan(remaining, 1)
            while remaining > 0 {
                var blockSize = min(256, remaining)
                if remaining - blockSize == 1 { blockSize -= 1 }
                padded.append(UInt8(blockSize - 1))
                padded.append(payload.prefix(blockSize - 1))
                remaining -= blockSize
            }
            padded.append(contentsOf: [0, 0x3B])
            XCTAssertEqual(padded.count, byteCount)
            try padded.write(to: url)
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.gif.identifier)
            XCTAssertEqual(CGImageSourceGetStatus(source), .statusComplete)
            XCTAssertEqual(CGImageSourceGetCount(source), 2)
        }
    }

    private func pixels(gray: CGFloat) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 32,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: gray, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 6))
        return try XCTUnwrap(context.makeImage())
    }
}
