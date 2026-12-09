import Foundation
import LifeWheelCore

/// The signed-in user, as the app needs it.
struct AuthUser: Equatable, Sendable {
    let id: String
    let email: String?
    /// "email", "apple", "google", or "demo".
    let provider: String
}

enum SignUpResult: Sendable {
    case signedIn
    /// Supabase requires the address to be confirmed first.
    case confirmEmail
}

struct LoadedData: Sendable {
    /// All areas, including archived ones (the tree filters them).
    var areas: [Area]
    var checkIns: [CheckIn]
}

/// Authentication. Implemented by `SupabaseBackend` and `DemoBackend`.
protocol AuthBackend: AnyObject, Sendable {
    var isDemo: Bool { get }
    /// Emits the current user (or nil) now and on every change.
    func authUpdates() -> AsyncStream<AuthUser?>
    func signInWithApple(idToken: String, rawNonce: String) async throws
    func signInWithGoogle() async throws
    func signIn(email: String, password: String) async throws
    func signUp(email: String, password: String) async throws -> SignUpResult
    func sendPasswordReset(email: String) async throws
    func sendEmailCode(email: String) async throws
    func verifyEmailCode(email: String, code: String) async throws
    func updatePassword(_ password: String) async throws
    /// Completes an auth redirect (`lifewheel://auth-callback?...`).
    func handleOpenURL(_ url: URL) async throws
    func signOut() async throws
    /// `rpc('delete_my_account')`, then sign out.
    func deleteAccount() async throws
}

/// The data calls of spec section 2. Implemented by `SupabaseBackend` and `DemoBackend`.
protocol DataRepository: AnyObject, Sendable {
    func loadAll() async throws -> LoadedData
    /// `save_check_in`; `id == nil` creates a check-in. Returns its id.
    func saveCheckIn(id: String?, date: String, reflection: String, items: [SaveItem]) async throws -> String
    func deleteCheckIn(id: String) async throws
    func addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int) async throws -> Area
    func renameArea(id: String, name: String) async throws
    func setSortOrder(id: String, sortOrder: Int) async throws
    /// `set_area_archived`: archives or restores the whole branch.
    func setArchived(id: String, archived: Bool) async throws
}

typealias Backend = AuthBackend & DataRepository

/// Errors shown to people in plain words.
enum FriendlyError {
    static func message(_ error: Error, fallback: String) -> String {
        let text = String(describing: error).lowercased()
        if text.contains("otp") && (text.contains("expired") || text.contains("invalid")) || text.contains("token has expired") {
            return "That code is wrong or has expired."
        }
        if text.contains("invalid login credentials") { return "That email and password don't match." }
        if text.contains("user already registered") { return "There is already an account with that email. Sign in instead." }
        if text.contains("password should be") || text.contains("weak password") || text.contains("weak_password") {
            return "Choose a longer password (at least 6 characters)."
        }
        if text.contains("email not confirmed") { return "Confirm your email first: check your inbox for the link." }
        if text.contains("rate limit") || text.contains("over_email_send_rate_limit") || text.contains("429") {
            return "Too many attempts. Wait a minute and try again."
        }
        if let urlError = error as? URLError, urlError.code == .notConnectedToInternet {
            return "You're offline. Check your connection and try again."
        }
        return fallback
    }

    /// True when the person cancelled a system sign-in sheet.
    static func isCancellation(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == "com.apple.AuthenticationServices.WebAuthenticationSession" && ns.code == 1 { return true }
        if ns.domain == "com.apple.AuthenticationServices.AuthorizationError" && ns.code == 1001 { return true }
        return error is CancellationError
    }
}
