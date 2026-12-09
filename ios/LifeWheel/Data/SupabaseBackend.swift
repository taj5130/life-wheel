import Foundation
import LifeWheelCore
import Supabase

/// Supabase implementation of auth and data (spec sections 2 and 7).
/// Written against supabase-swift 2.55.8 (pinned in project.yml).
final class SupabaseBackend: Backend, @unchecked Sendable {
    let client: SupabaseClient
    let isDemo = false

    init(url: URL, anonKey: String) {
        client = SupabaseClient(
            supabaseURL: url,
            supabaseKey: anonKey,
            options: SupabaseClientOptions(
                // Default storage on Apple platforms is the Keychain, so sessions persist across launches.
                auth: SupabaseClientOptions.AuthOptions(
                    redirectToURL: AppConfig.redirectURL,
                    flowType: .pkce,
                    emitLocalSessionAsInitialSession: true
                )
            )
        )
    }

    // MARK: Auth

    func authUpdates() -> AsyncStream<AuthUser?> {
        let changes = client.auth.authStateChanges
        return AsyncStream { continuation in
            let task = Task {
                for await change in changes {
                    continuation.yield(change.session.map(Self.user(from:)))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func user(from session: Session) -> AuthUser {
        let provider = session.user.appMetadata["provider"]?.stringValue ?? "email"
        return AuthUser(id: session.user.id.uuidString, email: session.user.email, provider: provider)
    }

    func signInWithApple(idToken: String, rawNonce: String) async throws {
        _ = try await client.auth.signInWithIdToken(
            credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: rawNonce)
        )
    }

    func signInWithGoogle() async throws {
        // Opens Supabase's Google OAuth page in an ASWebAuthenticationSession and exchanges the
        // PKCE code from lifewheel://auth-callback for a session.
        _ = try await client.auth.signInWithOAuth(provider: .google, redirectTo: AppConfig.redirectURL)
    }

    func signIn(email: String, password: String) async throws {
        _ = try await client.auth.signIn(email: email, password: password)
    }

    func signUp(email: String, password: String) async throws -> SignUpResult {
        let response = try await client.auth.signUp(email: email, password: password, redirectTo: AppConfig.redirectURL)
        switch response {
        case .session: return .signedIn
        case .user: return .confirmEmail
        }
    }

    func sendPasswordReset(email: String) async throws {
        try await client.auth.resetPasswordForEmail(email, redirectTo: AppConfig.redirectURL)
    }

    func sendEmailCode(email: String) async throws {
        try await client.auth.signInWithOTP(email: email, redirectTo: AppConfig.redirectURL, shouldCreateUser: true)
    }

    func verifyEmailCode(email: String, code: String) async throws {
        _ = try await client.auth.verifyOTP(email: email, token: code, type: .email)
    }

    func updatePassword(_ password: String) async throws {
        _ = try await client.auth.update(user: UserAttributes(password: password))
    }

    func handleOpenURL(_ url: URL) async throws {
        _ = try await client.auth.session(from: url)
    }

    func signOut() async throws {
        try await client.auth.signOut()
    }

    func deleteAccount() async throws {
        try await client.rpc("delete_my_account").execute()
        // The user no longer exists; drop the local session (signOut ignores 401/403/404).
        try? await client.auth.signOut(scope: .local)
    }

    // MARK: Data

    func loadAll() async throws -> LoadedData {
        let areaRows: [AreaRow] = try await client
            .from("areas")
            .select()
            .execute()
            .value
        let checkInRows: [CheckInRow] = try await client
            .from("check_ins")
            .select("*,check_in_items(*)")
            .order("check_date")
            .order("created_at")
            .execute()
            .value
        return LoadedData(areas: areaRows.map(\.area), checkIns: checkInRows.map(\.checkIn))
    }

    func saveCheckIn(id: String?, date: String, reflection: String, items: [SaveItem]) async throws -> String {
        let params = SaveCheckInParams(
            p_id: id,
            p_date: date,
            p_reflection: reflection,
            p_items: items.map { ItemParam(area_id: $0.areaId, score: $0.score, importance: $0.importance, note: $0.note) }
        )
        let newId: String = try await client.rpc("save_check_in", params: params).execute().value
        return newId
    }

    func deleteCheckIn(id: String) async throws {
        try await client.from("check_ins").delete(returning: .minimal).eq("id", value: id).execute()
    }

    func addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int) async throws -> Area {
        let row: AreaRow = try await client
            .from("areas")
            .insert(NewAreaRow(name: name, parent_id: parentId, sort_order: sortOrder, default_importance: defaultImportance),
                    returning: .representation)
            .select()
            .single()
            .execute()
            .value
        return row.area
    }

    func renameArea(id: String, name: String) async throws {
        try await client.from("areas").update(["name": name], returning: .minimal).eq("id", value: id).execute()
    }

    func setSortOrder(id: String, sortOrder: Int) async throws {
        try await client.from("areas").update(["sort_order": sortOrder], returning: .minimal).eq("id", value: id).execute()
    }

    func setArchived(id: String, archived: Bool) async throws {
        try await client.rpc("set_area_archived", params: ArchiveParams(p_id: id, p_archived: archived)).execute()
    }
}

// MARK: - Rows and parameters (snake_case to match the schema; user_id is never sent)

private struct AreaRow: Decodable {
    let id: String
    let parent_id: String?
    let name: String
    let sort_order: Int
    let default_importance: Int
    let archived_at: String?

    var area: Area {
        Area(id: id, parentId: parent_id, name: name, sortOrder: sort_order,
             defaultImportance: default_importance, archived: archived_at != nil)
    }
}

private struct CheckInRow: Decodable {
    let id: String
    let check_date: String
    let reflection: String?
    let created_at: String
    let check_in_items: [ItemRow]?

    var checkIn: CheckIn {
        var items: [String: CheckInItem] = [:]
        for i in check_in_items ?? [] {
            items[i.area_id] = CheckInItem(score: i.score.map(Double.init), importance: i.importance, note: i.note)
        }
        // check_date is a Postgres date ("2026-10-28"): kept as a string, never converted through UTC.
        return CheckIn(id: id, date: String(check_date.prefix(10)), createdAt: created_at, reflection: reflection ?? "", items: items)
    }
}

private struct ItemRow: Decodable {
    let area_id: String
    let score: Int?
    let importance: Int
    let note: String?
}

private struct NewAreaRow: Encodable {
    let name: String
    let parent_id: String?
    let sort_order: Int
    let default_importance: Int

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(parent_id, forKey: .parent_id) // explicit null for top-level areas
        try c.encode(sort_order, forKey: .sort_order)
        try c.encode(default_importance, forKey: .default_importance)
    }

    enum CodingKeys: String, CodingKey { case name, parent_id, sort_order, default_importance }
}

private struct ItemParam: Encodable {
    let area_id: String
    let score: Int?
    let importance: Int
    let note: String?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(area_id, forKey: .area_id)
        try c.encode(score, forKey: .score)
        try c.encode(importance, forKey: .importance)
        try c.encode(note, forKey: .note)
    }

    enum CodingKeys: String, CodingKey { case area_id, score, importance, note }
}

private struct SaveCheckInParams: Encodable {
    let p_id: String?
    let p_date: String
    let p_reflection: String
    let p_items: [ItemParam]

    // PostgREST matches functions by argument names, so p_id must be sent even when null.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id)
        try c.encode(p_date, forKey: .p_date)
        try c.encode(p_reflection, forKey: .p_reflection)
        try c.encode(p_items, forKey: .p_items)
    }

    enum CodingKeys: String, CodingKey { case p_id, p_date, p_reflection, p_items }
}

private struct ArchiveParams: Encodable {
    let p_id: String
    let p_archived: Bool
}
