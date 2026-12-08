import AppKit

enum SavePanelDirectory {
    private static let key = "savePanel.lastDirectory"
    private static let inputKey = "openPanel.lastDirectory"

    static func lastDirectory(defaults: UserDefaults = .standard) -> URL? {
        defaults.url(forKey: key)
    }

    static func rememberFile(_ url: URL, defaults: UserDefaults = .standard) {
        rememberDirectory(url.deletingLastPathComponent(), defaults: defaults)
    }

    static func rememberDirectory(_ url: URL, defaults: UserDefaults = .standard) {
        defaults.set(url, forKey: key)
    }

    static func lastInputDirectory(defaults: UserDefaults = .standard) -> URL? {
        defaults.url(forKey: inputKey)
    }

    @MainActor
    static func runModal(_ panel: NSSavePanel, defaults: UserDefaults = .standard,
                         initialDirectory: URL? = nil) -> NSApplication.ModalResponse {
        present(panel, defaults: defaults, directoryKey: key, initialDirectory: initialDirectory)
    }

    @MainActor
    static func runOpenModal(_ panel: NSOpenPanel, defaults: UserDefaults = .standard) -> NSApplication.ModalResponse {
        let response = present(panel, defaults: defaults, directoryKey: inputKey, initialDirectory: nil)
        if response == .OK, let file = panel.urls.first {
            defaults.set(file.deletingLastPathComponent(), forKey: inputKey)
        }
        return response
    }

    @MainActor
    private static func present(_ panel: NSSavePanel, defaults: UserDefaults, directoryKey: String,
                                initialDirectory: URL?) -> NSApplication.ModalResponse {
        panel.identifier = NSUserInterfaceItemIdentifier(directoryKey)
        if let directory = defaults.url(forKey: directoryKey) ?? initialDirectory {
            panel.directoryURL = directory
        }
        let navigation = Navigation(defaults: defaults, key: directoryKey)
        panel.delegate = navigation
        defer {
            panel.delegate = nil
            withExtendedLifetime(navigation) {}
        }
        return panel.runModal()
    }

    @MainActor
    final class Navigation: NSObject, NSOpenSavePanelDelegate {
        private let defaults: UserDefaults
        private let key: String

        init(defaults: UserDefaults, key: String) {
            self.defaults = defaults
            self.key = key
            super.init()
        }

        func panel(_ sender: Any, didChangeToDirectoryURL url: URL?) {
            guard let url, url.isFileURL else { return }
            defaults.set(url, forKey: key)
        }
    }
}
