import Darwin
import Foundation

enum GIFCompressionExport {
    // Open handles keep the exact preview and original identities alive if the editor closes during saving.
    static func copy(preview: FileHandle, original: FileHandle, originalURL: URL, output: URL) throws {
        try Task.checkCancellation()
        let access = output.startAccessingSecurityScopedResource()
        defer { if access { output.stopAccessingSecurityScopedResource() } }
        let resolvedOutput = output.resolvingSymlinksInPath().standardizedFileURL
        guard resolvedOutput != originalURL.resolvingSymlinksInPath().standardizedFileURL else {
            throw protectedSource()
        }
        var originalInfo = stat()
        guard fstat(original.fileDescriptor, &originalInfo) == 0 else { throw posixError(originalURL) }
        var targetInfo = stat()
        if lstat(output.path, &targetInfo) == 0 {
            guard targetInfo.st_mode & S_IFMT == S_IFREG else {
                throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSFilePathErrorKey: output.path])
            }
            guard targetInfo.st_dev != originalInfo.st_dev || targetInfo.st_ino != originalInfo.st_ino else {
                throw protectedSource()
            }
        } else if errno != ENOENT { throw posixError(output) }

        let temporary = output.deletingLastPathComponent().appendingPathComponent(".clipato-gif-\(UUID()).partial")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw posixError(temporary) }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            guard fcopyfile(preview.fileDescriptor, descriptor, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else {
                throw posixError(temporary)
            }
            try file.close()
            try Task.checkCancellation()
            guard rename(temporary.path, output.path) == 0 else { throw posixError(output) }
        } catch {
            let failure = error
            do { try FileManager.default.removeItem(at: temporary) }
            catch {
                throw NSError(domain: "Clipato", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "\(failure.localizedDescription)\n\(error.localizedDescription)",
                    NSUnderlyingErrorKey: failure
                ])
            }
            throw failure
        }
    }

    private static func protectedSource() -> NSError {
        NSError(domain: "Clipato", code: 1, userInfo: [
            NSLocalizedDescriptionKey: L("转换结果请另存为副本，不能覆盖源文件。")
        ])
    }

    private static func posixError(_ url: URL) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
    }
}
