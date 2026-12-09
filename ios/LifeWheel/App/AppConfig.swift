import Foundation

/// Launch-time settings: demo mode, iCloud sync, and the backend for this launch.
enum AppConfig {
    /// True when launched with the `DEMO` argument (see the LifeWheelDemo scheme).
    static var demoRequested: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("DEMO") || args.contains("-DEMO")
    }

    /// True inside Xcode previews.
    static var isPreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }

    /// True when this build was made with iCloud sync (`ICLOUD_SYNC = YES` in Config/Local.xcconfig,
    /// which also signs the app with the iCloud entitlement). See README, "iCloud sync".
    static var iCloudBuild: Bool {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "LifeWheelICloudSync") as? String else { return false }
        return raw.trimmingCharacters(in: .whitespaces).uppercased() == "YES"
    }

    /// UserDefaults key of the "iCloud sync" switch on the Data screen (on by default).
    static let iCloudPreferenceKey = "lifewheel.iCloudSync"

    /// The person's choice for iCloud sync; read at launch, so a change takes effect on next launch.
    static var iCloudPreference: Bool {
        UserDefaults.standard.object(forKey: iCloudPreferenceKey) as? Bool ?? true
    }

    /// UserDefaults key of the time of the last export (seconds since 1970).
    static let lastExportKey = "lifewheel.lastExportAt"

    /// "1.0 (1)"
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(version) (\(build))"
    }

    /// The backend for this launch: in-memory demo data when asked for or in previews, otherwise the
    /// on-device SwiftData store, synced through CloudKit when this build and the person allow it.
    static func makeBackend() -> any Backend {
        if demoRequested || isPreview { return DemoBackend() }
        return LocalBackend(cloudKit: iCloudBuild && iCloudPreference)
    }
}
