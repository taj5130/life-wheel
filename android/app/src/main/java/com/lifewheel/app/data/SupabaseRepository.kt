package com.lifewheel.app.data

import com.lifewheel.app.scoring.Area
import com.lifewheel.app.scoring.CheckIn
import com.lifewheel.app.scoring.Item
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

@Serializable
data class AreaRow(
    val id: String,
    @SerialName("parent_id") val parentId: String? = null,
    val name: String,
    @SerialName("sort_order") val sortOrder: Int = 0,
    @SerialName("default_importance") val defaultImportance: Int = 3,
    @SerialName("archived_at") val archivedAt: String? = null,
) {
    fun toArea() = Area(id, parentId, name, sortOrder, defaultImportance, archivedAt != null)
}

@Serializable
data class NewAreaRow(
    val name: String,
    @SerialName("parent_id") val parentId: String?,
    @SerialName("sort_order") val sortOrder: Int,
    @SerialName("default_importance") val defaultImportance: Int,
)

@Serializable
data class CheckInItemRow(
    @SerialName("area_id") val areaId: String,
    val score: Int? = null,
    val importance: Int,
    val note: String? = null,
)

@Serializable
data class CheckInRow(
    val id: String,
    @SerialName("check_date") val checkDate: String,
    val reflection: String = "",
    @SerialName("created_at") val createdAt: String,
    @SerialName("check_in_items") val items: List<CheckInItemRow> = emptyList(),
) {
    // check_date is a calendar date ("YYYY-MM-DD"); it is never converted through UTC.
    fun toCheckIn() = CheckIn(
        id = id,
        date = checkDate.take(10),
        createdAt = createdAt,
        reflection = reflection,
        items = items.associate { it.areaId to Item(it.score?.toDouble(), it.importance, it.note) },
    )
}

/** Spec section 2 calls against Supabase. Row level security scopes everything to the signed-in user. */
class SupabaseRepository(private val client: SupabaseClient) : LifeWheelRepository {

    override suspend fun load(): Snapshot {
        val areas = client.from("areas").select().decodeList<AreaRow>().map { it.toArea() }
        val checkIns = client.from("check_ins")
            .select(Columns.raw("*,check_in_items(*)")) {
                order("check_date", Order.ASCENDING)
                order("created_at", Order.ASCENDING)
            }
            .decodeList<CheckInRow>()
            .map { it.toCheckIn() }
        return Snapshot(areas, checkIns)
    }

    override suspend fun saveCheckIn(id: String?, date: String, reflection: String, items: List<SaveItem>): String {
        val params = buildJsonObject {
            put("p_id", id?.let { JsonPrimitive(it) } ?: JsonNull)
            put("p_date", date)
            put("p_reflection", reflection)
            put("p_items", buildJsonArray {
                for (it in items) add(buildJsonObject {
                    put("area_id", it.areaId)
                    put("score", it.score?.let { s -> JsonPrimitive(s) } ?: JsonNull)
                    put("importance", it.importance)
                    put("note", it.note?.takeIf { n -> n.isNotBlank() }?.let { n -> JsonPrimitive(n) } ?: JsonNull)
                })
            })
        }
        val result = client.postgrest.rpc("save_check_in", params)
        return kotlinx.serialization.json.Json.parseToJsonElement(result.data).jsonPrimitive.content
    }

    override suspend fun deleteCheckIn(id: String) {
        client.from("check_ins").delete { filter { eq("id", id) } }
    }

    override suspend fun addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int): Area =
        client.from("areas")
            .insert(NewAreaRow(name.trim(), parentId, sortOrder, defaultImportance)) { select() }
            .decodeSingle<AreaRow>()
            .toArea()

    override suspend fun renameArea(id: String, name: String) {
        client.from("areas").update({ set("name", name.trim()) }) { filter { eq("id", id) } }
    }

    override suspend fun setSortOrders(orders: Map<String, Int>) {
        for ((id, order) in orders) {
            client.from("areas").update({ set("sort_order", order) }) { filter { eq("id", id) } }
        }
    }

    override suspend fun setAreaArchived(id: String, archived: Boolean) {
        client.postgrest.rpc("set_area_archived", buildJsonObject {
            put("p_id", id)
            put("p_archived", archived)
        })
    }
}
