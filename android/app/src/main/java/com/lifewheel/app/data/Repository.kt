package com.lifewheel.app.data

import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import kotlinx.coroutines.flow.StateFlow

/** Everything the app loads at once: all areas (archived included) and all check-ins. */
data class Snapshot(val areas: List<Area>, val checkIns: List<CheckIn>)

/** One row of `p_items` for `save_check_in`. */
data class SaveItem(val areaId: String, val score: Int?, val importance: Int, val note: String?)

/** Data calls from spec section 2. One Supabase implementation, one in-memory demo implementation. */
interface LifeWheelRepository {
    suspend fun load(): Snapshot

    /** Create (id = null) or replace a check-in. Returns its id. */
    suspend fun saveCheckIn(id: String?, date: String, reflection: String, items: List<SaveItem>): String

    suspend fun deleteCheckIn(id: String)

    /** Insert an area with default importance 3. */
    suspend fun addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int = 3): Area

    suspend fun renameArea(id: String, name: String)

    /** Update sort_order of the given areas (used to swap two siblings). */
    suspend fun setSortOrders(orders: Map<String, Int>)

    /** Archive or restore an area and its whole branch. */
    suspend fun setAreaArchived(id: String, archived: Boolean)
}

sealed interface AuthState {
    data object Loading : AuthState
    data object SignedOut : AuthState
    data class SignedIn(val email: String, val provider: String) : AuthState
}

sealed interface SignUpResult {
    data object SignedIn : SignUpResult
    data object CheckEmail : SignUpResult
}

/** Authentication calls (spec section 7). */
interface AuthGateway {
    val state: StateFlow<AuthState>

    /** True after a password-recovery link opened the app: ask for a new password. */
    val recovery: StateFlow<Boolean>

    /** False when the Supabase URL / key are missing. */
    val configured: Boolean

    suspend fun signInWithPassword(email: String, password: String)
    suspend fun signUp(email: String, password: String): SignUpResult
    suspend fun sendEmailCode(email: String)
    suspend fun verifyEmailCode(email: String, code: String)
    suspend fun sendPasswordReset(email: String)
    suspend fun updatePassword(password: String)
    suspend fun signInWithApple()
    suspend fun signOut()
    suspend fun deleteAccount()
    fun clearRecovery()
}

/** Starter areas ("Start with suggested areas"), spec section 4. */
object StarterAreas {
    data class Node(val name: String, val importance: Int, val kids: List<Node> = emptyList())

    val tree = listOf(
        Node("Health & body", 5, listOf(Node("Sleep", 5), Node("Movement", 4), Node("Food", 3))),
        Node("Work & career", 4),
        Node("Money", 3),
        Node("Partner & love", 4),
        Node("Family & friends", 4),
        Node("Fun & play", 2),
        Node("Growth & learning", 3),
        Node("Home & surroundings", 2),
    )

    suspend fun create(repo: LifeWheelRepository, startOrder: Int = 0) {
        suspend fun add(nodes: List<Node>, parentId: String?, base: Int) {
            nodes.forEachIndexed { i, n ->
                val a = repo.addArea(n.name, parentId, base + i, n.importance)
                add(n.kids, a.id, 0)
            }
        }
        add(tree, null, startOrder)
    }
}
