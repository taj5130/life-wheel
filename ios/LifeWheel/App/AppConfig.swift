import Foundation

/// Reads the Supabase settings that Config/Secrets.xcconfig puts into Info.plist,
/// and decides whether the app runs against Supabase or the in-memory demo.
enum AppConfig {
    static let redirectURL = URL(string: "lifewheel://auth-callback")!

    /// True when launched with the `DEMO` argument (see the LifeWheelDemo scheme).
    static var demoRequested: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("DEMO") || args.contains("-DEMO")
    }

    /// True inside Xcode previews.
    static var isPreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }

    static var supabaseURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "SupabaseURL") as? String else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // An unexpanded "$(SUPABASE_URL)" or a URL cut short by the xcconfig "//" pitfall is unusable.
        guard !s.isEmpty, !s.contains("$("), let url = URL(string: s), let host = url.host, !host.isEmpty,
              url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }

    static var supabaseAnonKey: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "SupabaseAnonKey") as? String else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty || s.contains("$(") ? nil : s
    }

    /// The backend for this launch: demo when asked for, in previews, or when Secrets are empty.
    static func makeBackend() -> any Backend {
        if demoRequested || isPreview { return DemoBackend() }
        guard let url = supabaseURL, let key = supabaseAnonKey else { return DemoBackend() }
        return SupabaseBackend(url: url, anonKey: key)
    }
}
