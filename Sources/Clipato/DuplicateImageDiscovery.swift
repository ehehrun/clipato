import Foundation
import UniformTypeIdentifiers

func isManagedProcessingPath(_ path: String, roots: Set<String>) -> Bool {
    var current = path[...]
    while let separator = current.lastIndex(of: "/") {
        if roots.contains(String(current)) { return true }
        current = current[..<separator]
    }
    return roots.contains("/")
}

enum DuplicateImageDiscovery {
    // Byte comparison can include camera and design formats even when ImageIO has no decoder.
    private static let extensions: Set<String> = [
        "jpg", "jpeg", "jpe", "jfif", "jp2", "j2k", "jpx", "jxl", "jxr", "png", "apng", "gif",
        "heic", "heif", "heics", "heifs", "hif", "avif", "avifs", "webp", "tif", "tiff", "bmp", "dib",
        "svg", "svgz", "ico", "icns", "psd", "psb", "tga", "exr", "hdr", "qoi", "dds",
        "raw", "dng", "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf", "sr2", "raf", "orf",
        "rw2", "pef", "rwl", "3fr", "iiq", "x3f", "srw", "erf", "mos", "mrw", "dcr", "kdc"
    ]

    static let allowedContentTypes: [UTType] = [.image, .folder] + extensions.sorted()
        .compactMap { UTType(filenameExtension: $0) }.filter { !$0.conforms(to: .image) }

    static func isImage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return extensions.contains(ext) || UTType(filenameExtension: ext)?.conforms(to: .image) == true
    }

    static func files(in sources: [URL], recursive: Bool, excluding directories: [URL]) throws -> [URL] {
        var excluded: Set<String> = []
        for directory in Set(directories) {
            try Task.checkCancellation()
            excluded.insert(directory.resolvingSymlinksInPath().standardizedFileURL.path)
        }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
                                          .isAliasFileKey, .isPackageKey, .isHiddenKey]
        var seen: Set<URL> = []
        var files: [URL] = []
        for source in sources {
            guard source.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme, userInfo: [NSURLErrorKey: source]) }
            var pending = [source]
            while let url = pending.popLast() {
                try Task.checkCancellation()
                let values = try url.resourceValues(forKeys: keys)
                if values.isSymbolicLink == true || values.isAliasFile == true || values.isHidden == true || values.isPackage == true {
                    continue
                }
                if url == source, isManagedProcessingPath(url.resolvingSymlinksInPath().standardizedFileURL.path, roots: excluded) {
                    throw NSError(domain: "Clipato", code: 1, userInfo: [
                        NSLocalizedDescriptionKey: L("保管箱中的图片请从「截图保管箱」选择。")
                    ])
                }
                if values.isDirectory == true {
                    guard recursive || url == source, seen.insert(url.standardizedFileURL).inserted,
                          !excluded.contains(url.resolvingSymlinksInPath().standardizedFileURL.path) else { continue }
                    let children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys),
                                                                             options: .skipsHiddenFiles)
                    // Preserve the selected path when enumeration rewrites /var to /private/var.
                    let ordered = children.sorted { $0.path > $1.path }
                    if let first = ordered.first, first.deletingLastPathComponent().path != url.path {
                        pending.append(contentsOf: ordered.map { url.appendingPathComponent($0.lastPathComponent, isDirectory: $0.hasDirectoryPath) })
                    } else {
                        pending.append(contentsOf: ordered)
                    }
                } else if values.isRegularFile == true {
                    guard isImage(url), seen.insert(url.standardizedFileURL).inserted else { continue }
                    files.append(url)
                }
            }
        }
        return files
    }
}
