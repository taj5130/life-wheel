package com.lifewheel.app.data

import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.scoring.Item
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.time.Instant
import java.util.UUID

/** In-memory data for the DEMO build flag and the screenshot tests. Nothing leaves the device. */
class DemoRepository(seed: Snapshot = DemoData.snapshot()) : LifeWheelRepository {
    private val lock = Any()
    private val areas = seed.areas.toMutableList()
    private val checkIns = seed.checkIns.toMutableList()

    override suspend fun load(): Snapshot = synchronized(lock) { Snapshot(areas.toList(), checkIns.toList()) }

    override suspend fun saveCheckIn(id: String?, date: String, reflection: String, items: List<SaveItem>): String =
        synchronized(lock) {
            val map = items.associate { it.areaId to Item(it.score?.toDouble(), it.importance, it.note?.trim()?.ifEmpty { null }) }
            if (id == null) {
                val newId = UUID.randomUUID().toString()
                checkIns += CheckIn(newId, date, Instant.now().toString(), reflection, map)
                newId
            } else {
                val i = checkIns.indexOfFirst { it.id == id }
                require(i >= 0) { "check-in not found" }
                checkIns[i] = checkIns[i].copy(date = date, reflection = reflection, items = map)
                id
            }
        }

    override suspend fun deleteCheckIn(id: String) {
        synchronized(lock) { checkIns.removeAll { it.id == id } }
    }

    override suspend fun addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int): Area =
        synchronized(lock) {
            val a = Area(UUID.randomUUID().toString(), parentId, name.trim(), sortOrder, defaultImportance)
            areas += a
            a
        }

    override suspend fun renameArea(id: String, name: String) {
        synchronized(lock) { areas.replaceAll { if (it.id == id) it.copy(name = name.trim()) else it } }
    }

    override suspend fun setSortOrders(orders: Map<String, Int>) {
        synchronized(lock) { areas.replaceAll { a -> orders[a.id]?.let { a.copy(sortOrder = it) } ?: a } }
    }

    override suspend fun setAreaArchived(id: String, archived: Boolean) {
        synchronized(lock) {
            val branch = mutableSetOf(id)
            var grew = true
            while (grew) {
                grew = false
                for (a in areas) if (a.parentId in branch && branch.add(a.id)) grew = true
            }
            areas.replaceAll { if (it.id in branch) it.copy(archived = archived) else it }
        }
    }
}

class DemoAuth(signedIn: Boolean = true) : AuthGateway {
    private val _state = MutableStateFlow<AuthState>(if (signedIn) DEMO_USER else AuthState.SignedOut)
    override val state: StateFlow<AuthState> = _state.asStateFlow()
    private val _recovery = MutableStateFlow(false)
    override val recovery: StateFlow<Boolean> = _recovery.asStateFlow()
    override val configured: Boolean = true

    override suspend fun signInWithPassword(email: String, password: String) { _state.value = AuthState.SignedIn(email, "email") }
    override suspend fun signUp(email: String, password: String): SignUpResult {
        _state.value = AuthState.SignedIn(email, "email")
        return SignUpResult.SignedIn
    }
    override suspend fun sendEmailCode(email: String) {}
    override suspend fun verifyEmailCode(email: String, code: String) {
        if (code.length != 6) throw IllegalArgumentException("That code is wrong or has expired.")
        _state.value = AuthState.SignedIn(email, "email")
    }
    override suspend fun sendPasswordReset(email: String) {}
    override suspend fun updatePassword(password: String) { _recovery.value = false }
    override suspend fun signInWithApple() { _state.value = AuthState.SignedIn("demo@privaterelay.appleid.com", "apple") }
    fun signInWithGoogle() { _state.value = AuthState.SignedIn("demo@gmail.com", "google") }
    override suspend fun signOut() { _state.value = AuthState.SignedOut }
    override suspend fun deleteAccount() { _state.value = AuthState.SignedOut }
    override fun clearRecovery() { _recovery.value = false }

    companion object {
        val DEMO_USER = AuthState.SignedIn("demo@lifewheel.app", "demo")
    }
}

/** Starter areas with Sleep split into two sub-areas, and four check-ins with shifting importance. */
object DemoData {
    fun areas(): List<Area> = listOf(
        Area("health", null, "Health & body", 0, 5),
        Area("sleep", "health", "Sleep", 0, 5),
        Area("bed", "sleep", "Consistent bedtime", 0, 3),
        Area("quality", "sleep", "Sleep quality", 1, 4),
        Area("move", "health", "Movement", 1, 4),
        Area("food", "health", "Food", 2, 3),
        Area("work", null, "Work & career", 1, 4),
        Area("money", null, "Money", 2, 3),
        Area("love", null, "Partner & love", 3, 4),
        Area("fam", null, "Family & friends", 4, 4),
        Area("fun", null, "Fun & play", 5, 2),
        Area("learn", null, "Growth & learning", 6, 3),
        Area("home", null, "Home & surroundings", 7, 2),
    )

    private val order = listOf("health", "work", "money", "love", "fam", "fun", "learn", "home")
    private val leafOrder = listOf("bed", "quality", "move", "food", "work", "money", "love", "fam", "fun", "learn", "home")

    private fun checkIn(
        id: String,
        date: String,
        top: List<Int>,
        sub: List<Int>, // importance of sleep, bed, quality, move, food
        scores: List<Int>, // in leafOrder
        reflection: String,
        notes: Map<String, String> = emptyMap(),
    ): CheckIn {
        val items = mutableMapOf<String, Item>()
        order.forEachIndexed { i, id2 -> items[id2] = Item(null, top[i], notes[id2]) }
        listOf("sleep", "bed", "quality", "move", "food").forEachIndexed { i, id2 -> items[id2] = Item(null, sub[i]) }
        leafOrder.forEachIndexed { i, id2 ->
            val old = items[id2]!!
            items[id2] = old.copy(score = scores[i].toDouble())
        }
        return CheckIn(id, date, date + "T19:30:00Z", reflection, items)
    }

    fun checkIns(): List<CheckIn> = listOf(
        checkIn(
            "demo-1", "2026-09-16",
            top = listOf(4, 5, 3, 3, 4, 2, 3, 2), sub = listOf(5, 3, 4, 4, 3),
            scores = listOf(3, 5, 5, 6, 6, 4, 6, 7, 3, 5, 6),
            reflection = "Busy quarter. Work is eating the evenings and I'm going to bed late most nights.",
            notes = mapOf("work" to "Launch crunch until October."),
        ),
        checkIn(
            "demo-2", "2026-10-14",
            top = listOf(5, 4, 3, 4, 4, 2, 3, 2), sub = listOf(5, 3, 4, 4, 3),
            scores = listOf(4, 5, 6, 6, 6, 5, 5, 7, 4, 6, 6),
            reflection = "Started walking at lunch. Launch is done.",
            notes = mapOf("health" to "Walking 3x a week."),
        ),
        checkIn(
            "demo-3", "2026-11-11",
            top = listOf(5, 4, 3, 4, 4, 2, 3, 2), sub = listOf(5, 4, 4, 4, 3),
            scores = listOf(4, 6, 7, 6, 7, 5, 5, 6, 6, 7, 7),
            reflection = "Good month overall. Weekends with friends again.",
        ),
        checkIn(
            "demo-4", "2026-12-03",
            top = listOf(5, 3, 3, 5, 4, 1, 3, 2), sub = listOf(5, 4, 4, 4, 3),
            scores = listOf(3, 6, 7, 6, 7, 5, 4, 6, 9, 7, 7),
            reflection = "We barely talk at dinner. Phones away after 9, and a proper date night before the next check-in.",
            notes = mapOf("love" to "Both tired, short with each other.", "health" to "Bedtime slipping past midnight."),
        ),
    )

    fun snapshot() = Snapshot(areas(), checkIns())
}
