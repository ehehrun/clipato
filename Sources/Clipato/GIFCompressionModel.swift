import AppKit
import ClipatoCore
import Combine
import Foundation

@MainActor
final class GIFCompressionModel: ObservableObject {
    let sourceURL: URL
    let isMovie: Bool
    @Published var options = GIFCompressionOptions() {
        didSet { if options != oldValue { requestPreview(generateOutput: !isMovie) } }
    }
    @Published var startTime: Double = 0 {
        didSet { if startTime != oldValue { requestPreview(generateOutput: false) } }
    }
    @Published var endTime: Double? {
        didSet { if endTime != oldValue { requestPreview(generateOutput: false) } }
    }
    @Published private(set) var sourceInfo: GIFCompressionInfo?
    @Published private(set) var sourceBytes: Int?
    @Published private(set) var sourceImage: NSImage?
    @Published private(set) var resultInfo: GIFCompressionInfo?
    @Published private(set) var resultBytes: Int?
    @Published private(set) var resultImage: NSImage?
    @Published private(set) var outputURL: URL?
    @Published private(set) var isProcessing = false
    @Published private(set) var isCancelled = false
    @Published private(set) var progress = 0.0
    @Published private(set) var errorMessage: String?

    private typealias WorkerResult = (sourceInfo: GIFCompressionInfo, sourceBytes: Int, sourceImage: NSImage,
                                     info: GIFCompressionInfo, bytes: Int, image: NSImage,
                                     directory: URL, output: URL)
    private var runner: Task<Void, Never>?
    private var worker: Task<WorkerResult?, Error>?
    private var isActive = false
    private var pending = false
    private var pendingEncoding = false
    private var revision: UInt64 = 0
    private var resultDirectory: URL?
    private var resultOptions: GIFCompressionOptions?
    private var accessingSource = false

    var canSave: Bool {
        guard !isProcessing, !isCancelled, errorMessage == nil, resultOptions == options,
              outputURL != nil, let resultBytes else { return false }
        if let target = options.targetBytes { return resultBytes <= target }
        return true
    }

    init(sourceURL: URL, isMovie: Bool = false) {
        self.sourceURL = sourceURL
        self.isMovie = isMovie
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if active {
            requestPreview(generateOutput: !isMovie)
        } else {
            cancel()
            sourceImage = nil
            do { try clearResult() }
            catch { errorMessage = imageProcessingErrorDescription(error) }
            if runner == nil { releaseSourceAccess() }
        }
    }

    func retry() {
        requestPreview(generateOutput: true)
    }

    func cancel() {
        revision &+= 1
        pending = false
        worker?.cancel()
        isProcessing = false
        isCancelled = true
    }

    func cancelAndWait() async {
        setActive(false)
        await runner?.value
        do { try clearResult() }
        catch { errorMessage = imageProcessingErrorDescription(error) }
        releaseSourceAccess()
    }

    private func requestPreview(generateOutput: Bool) {
        guard isActive else { return }
        revision &+= 1
        pending = generateOutput || sourceInfo == nil || sourceImage == nil
        pendingEncoding = generateOutput
        worker?.cancel()
        isCancelled = false
        errorMessage = nil
        progress = 0
        do { try clearResult() }
        catch {
            pending = false
            isProcessing = false
            errorMessage = imageProcessingErrorDescription(error)
            return
        }
        isProcessing = pending
        guard pending else { return }
        guard runner == nil else { return }
        runner = Task { [weak self] in await self?.processRequests() }
    }

    private func processRequests() async {
        defer {
            worker = nil
            runner = nil
            isProcessing = false
            if !isActive { releaseSourceAccess() }
        }
        while isActive, pending {
            pending = false
            let revision = revision
            let generateOutput = pendingEncoding
            do {
                try await Task.sleep(for: .milliseconds(300))
                guard isActive, revision == self.revision else { continue }
                if !accessingSource { accessingSource = sourceURL.startAccessingSecurityScopedResource() }
                let source = sourceURL
                let options = options
                let isMovie = isMovie
                let startTime = startTime
                let endTime = endTime
                let publishSource: @MainActor @Sendable (GIFCompressionInfo, Int, NSImage) -> Void = { [weak self] info, bytes, image in
                    guard let self, self.isActive, self.revision == revision else { return }
                    self.sourceInfo = info
                    self.sourceBytes = bytes
                    self.sourceImage = image
                }
                let reportProgress: @Sendable (Double) -> Void = { [weak self] value in
                    guard let self else { return }
                    Task { @MainActor in
                        guard self.isActive, self.revision == revision else { return }
                        self.progress = value
                    }
                }
                let task = Task.detached(priority: .utility) { () async throws -> WorkerResult? in
                    try Task.checkCancellation()
                    let originalInfo: GIFCompressionInfo
                    let originalImage: NSImage
                    let originalBytes: Int
                    if isMovie {
                        originalInfo = try await GIFMovieConversion.inspect(source: source)
                        let poster = try await GIFMovieConversion.poster(source: source)
                        originalImage = NSImage(cgImage: poster, size: NSSize(width: poster.width, height: poster.height))
                        let file = try FileHandle(forReadingFrom: source)
                        originalBytes = Int(try file.seekToEnd())
                        try file.close()
                    } else {
                        originalInfo = try GIFCompressionStep.inspect(at: source)
                        let data = try Data(contentsOf: source, options: .mappedIfSafe)
                        guard let image = NSImage(data: data) else {
                            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: source.path])
                        }
                        originalImage = image
                        originalBytes = data.count
                    }
                    try Task.checkCancellation()
                    await publishSource(originalInfo, originalBytes, originalImage)
                    guard generateOutput else { return nil }
                    let directory = FileManager.default.temporaryDirectory
                        .appendingPathComponent("Clipato-GIFCompression-\(UUID())", isDirectory: true)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                    let output = directory.appendingPathComponent("preview.gif")
                    do {
                        let info: GIFCompressionInfo
                        if isMovie {
                            info = try await GIFMovieConversion.execute(source: source, output: output, options: options,
                                startTime: startTime, endTime: endTime, progress: reportProgress)
                        } else {
                            info = try GIFCompressionStep.execute(source: source, output: output, options: options,
                                progress: reportProgress)
                        }
                        let data = try Data(contentsOf: output, options: .mappedIfSafe)
                        guard let image = NSImage(data: data) else {
                            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: output.path])
                        }
                        try Task.checkCancellation()
                        return (originalInfo, originalBytes, originalImage, info, data.count, image, directory, output)
                    } catch {
                        do { try FileManager.default.removeItem(at: directory) }
                        catch let cleanupError { throw KeyframeRecordingError.multipleFailures(error, cleanupError) }
                        throw error
                    }
                }
                worker = task
                let result = try await task.value
                worker = nil
                guard let result else { continue }
                guard isActive, revision == self.revision else {
                    try FileManager.default.removeItem(at: result.directory)
                    continue
                }
                sourceInfo = result.sourceInfo
                sourceBytes = result.sourceBytes
                sourceImage = result.sourceImage
                resultInfo = result.info
                resultBytes = result.bytes
                resultImage = result.image
                resultDirectory = result.directory
                resultOptions = options
                outputURL = result.output
                progress = 1
            } catch is CancellationError {
            } catch {
                if isActive, revision == self.revision { errorMessage = imageProcessingErrorDescription(error) }
            }
        }
    }

    private func clearResult() throws {
        outputURL = nil
        resultInfo = nil
        resultBytes = nil
        resultImage = nil
        resultOptions = nil
        if let resultDirectory {
            try FileManager.default.removeItem(at: resultDirectory)
            self.resultDirectory = nil
        }
    }

    private func releaseSourceAccess() {
        if accessingSource {
            sourceURL.stopAccessingSecurityScopedResource()
            accessingSource = false
        }
    }
}
