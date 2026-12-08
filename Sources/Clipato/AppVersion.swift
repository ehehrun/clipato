import Foundation

enum AppVersion {
    static let number = metadata.CFBundleShortVersionString
    static let build = metadata.CFBundleVersion
    static let buildNumber = Int(build)!
    static var displayName: String { "Clipato \(number) (\(build))" }

    struct Metadata: Decodable {
        let CFBundleShortVersionString: String
        let CFBundleVersion: String

        init(appBundle: Bundle) {
            CFBundleShortVersionString = appBundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
            CFBundleVersion = appBundle.object(forInfoDictionaryKey: "CFBundleVersion") as! String
        }
    }

    private static let metadata: Metadata = {
        if Bundle.main.bundleURL.pathExtension == "app" {
            return Metadata(appBundle: .main)
        }
        // Standalone SwiftPM executables do not have the packaged App's Info.plist.
        let url = LanguageSettings.resourceBundle.url(forResource: "Version", withExtension: "plist")!
        return try! PropertyListDecoder().decode(Metadata.self, from: Data(contentsOf: url))
    }()
}
