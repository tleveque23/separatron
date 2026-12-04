import AppKit

/// The app's language: the Mac's, or one chosen in Settings > General.
/// Saved as this app's AppleLanguages, like System Settings > Language & Region
/// > Applications. It applies at the next launch.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case french = "fr"

    var id: String { rawValue }

    /// Each language in its own words, so people find theirs.
    var title: String {
        switch self {
        case .system: String(localized: "System Default")
        case .english: "English"
        case .french: "Français"
        }
    }

    /// The choice saved for this app, not the Mac's list.
    static var saved: AppLanguage {
        let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        let first = (domain?["AppleLanguages"] as? [String])?.first ?? ""
        return allCases.first { $0 != .system && first.hasPrefix($0.rawValue) } ?? .system
    }

    /// The language the app started with.
    static let atLaunch = saved

    func save() {
        if self == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([rawValue], forKey: "AppleLanguages")
        }
    }

    /// Quits and opens the app again, so it loads the new language.
    static func relaunch() {
        let reopen = Process()
        reopen.executableURL = URL(fileURLWithPath: "/bin/sh")
        reopen.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? reopen.run()
        NSApp.terminate(nil)
    }
}
