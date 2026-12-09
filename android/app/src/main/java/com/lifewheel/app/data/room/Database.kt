package com.lifewheel.app.data.room

import android.content.Context
import androidx.room.ColumnInfo
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.Insert
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Transaction
import androidx.room.Upsert
import com.lifewheel.app.backup.AreaRecord
import com.lifewheel.app.backup.CheckInRecord
import com.lifewheel.app.backup.ItemRecord
import com.lifewheel.app.backup.LibraryData

@Entity(tableName = "areas", indices = [Index("parent_id")])
data class AreaEntity(
    @PrimaryKey val id: String,
    @ColumnInfo(name = "parent_id") val parentId: String?,
    val name: String,
    @ColumnInfo(name = "sort_order") val sortOrder: Int,
    @ColumnInfo(name = "default_importance") val defaultImportance: Int,
    @ColumnInfo(name = "archived_at") val archivedAt: String?,
    @ColumnInfo(name = "created_at") val createdAt: String,
    @ColumnInfo(name = "updated_at") val updatedAt: String,
) {
    fun toRecord() = AreaRecord(id, parentId, name, sortOrder, defaultImportance, archivedAt, createdAt, updatedAt)

    companion object {
        fun of(a: AreaRecord) = AreaEntity(a.id, a.parentId, a.name, a.sortOrder, a.defaultImportance, a.archivedAt, a.createdAt, a.updatedAt)
    }
}

@Entity(tableName = "check_ins")
data class CheckInEntity(
    @PrimaryKey val id: String,
    /** Calendar date "YYYY-MM-DD". */
    @ColumnInfo(name = "check_date") val date: String,
    val reflection: String,
    @ColumnInfo(name = "created_at") val createdAt: String,
    @ColumnInfo(name = "updated_at") val updatedAt: String,
)

/** One item of a check-in; [position] keeps the stored order so export round-trips exactly. */
@Entity(
    tableName = "check_in_items",
    primaryKeys = ["check_in_id", "position"],
    foreignKeys = [ForeignKey(CheckInEntity::class, ["id"], ["check_in_id"], onDelete = ForeignKey.CASCADE)],
)
data class ItemEntity(
    @ColumnInfo(name = "check_in_id") val checkInId: String,
    val position: Int,
    @ColumnInfo(name = "area_id") val areaId: String,
    val score: Int?,
    val importance: Int,
    val note: String?,
)

/** Small key/value table (last export time). Erased with everything else. */
@Entity(tableName = "meta")
data class MetaEntity(@PrimaryKey val key: String, val value: String)

@Dao
abstract class LifeWheelDao {
    @Query("SELECT * FROM areas")
    abstract suspend fun areas(): List<AreaEntity>

    @Query("SELECT * FROM check_ins")
    abstract suspend fun checkIns(): List<CheckInEntity>

    @Query("SELECT * FROM check_in_items ORDER BY check_in_id, position")
    abstract suspend fun items(): List<ItemEntity>

    @Query("SELECT * FROM check_ins WHERE id = :id")
    abstract suspend fun checkIn(id: String): CheckInEntity?

    @Query("SELECT * FROM check_in_items WHERE check_in_id = :id ORDER BY position")
    abstract suspend fun itemsOf(id: String): List<ItemEntity>

    @Insert
    abstract suspend fun insertAreas(rows: List<AreaEntity>)

    @Insert
    abstract suspend fun insertCheckIns(rows: List<CheckInEntity>)

    @Insert
    abstract suspend fun insertItems(rows: List<ItemEntity>)

    @Upsert
    abstract suspend fun upsertCheckIn(row: CheckInEntity)

    @Query("DELETE FROM check_in_items WHERE check_in_id = :id")
    abstract suspend fun deleteItemsOf(id: String)

    @Query("DELETE FROM check_ins WHERE id = :id")
    abstract suspend fun deleteCheckInRow(id: String)

    @Query("UPDATE areas SET name = :name, updated_at = :now WHERE id = :id")
    abstract suspend fun rename(id: String, name: String, now: String)

    @Query("UPDATE areas SET sort_order = :order, updated_at = :now WHERE id = :id")
    abstract suspend fun setSortOrder(id: String, order: Int, now: String)

    @Query("UPDATE areas SET archived_at = :archivedAt, updated_at = :now WHERE id IN (:ids)")
    abstract suspend fun setArchivedAt(ids: List<String>, archivedAt: String?, now: String)

    @Query("SELECT value FROM meta WHERE `key` = :key")
    abstract suspend fun meta(key: String): String?

    @Upsert
    abstract suspend fun putMeta(row: MetaEntity)

    @Query("DELETE FROM areas")
    abstract suspend fun deleteAllAreas()

    @Query("DELETE FROM check_in_items")
    abstract suspend fun deleteAllItems()

    @Query("DELETE FROM check_ins")
    abstract suspend fun deleteAllCheckIns()

    @Query("DELETE FROM meta")
    abstract suspend fun deleteAllMeta()

    @Transaction
    open suspend fun readAll(): LibraryData {
        val items = items().groupBy { it.checkInId }
        return LibraryData(
            areas = areas().map { it.toRecord() },
            checkIns = checkIns().map { it.toRecord(items[it.id].orEmpty()) },
        )
    }

    @Transaction
    open suspend fun readCheckIn(id: String): CheckInRecord? = checkIn(id)?.toRecord(itemsOf(id))

    /** Insert or replace one check-in with its items. */
    @Transaction
    open suspend fun putCheckIn(c: CheckInRecord) {
        upsertCheckIn(CheckInEntity(c.id, c.date, c.reflection, c.createdAt, c.updatedAt))
        deleteItemsOf(c.id)
        insertItems(c.items.mapIndexed { i, it -> ItemEntity(c.id, i, it.areaId, it.score, it.importance, it.note) })
    }

    @Transaction
    open suspend fun deleteCheckIn(id: String): CheckInRecord? {
        val old = readCheckIn(id) ?: return null
        deleteItemsOf(id)
        deleteCheckInRow(id)
        return old
    }

    @Transaction
    open suspend fun setSortOrders(orders: Map<String, Int>, now: String) {
        for ((id, order) in orders) setSortOrder(id, order, now)
    }

    /** Archives [id] and every not-yet-archived area below it; returns the ids it changed. */
    @Transaction
    open suspend fun archiveBranch(id: String, now: String): List<String> {
        val all = areas()
        val branch = mutableSetOf(id)
        var grew = true
        while (grew) {
            grew = false
            for (a in all) if (a.parentId in branch && branch.add(a.id)) grew = true
        }
        val changed = all.filter { it.id in branch && it.archivedAt == null }.map { it.id }
        if (changed.isNotEmpty()) setArchivedAt(changed, now, now)
        return changed
    }

    @Transaction
    open suspend fun eraseAll() {
        deleteAllItems()
        deleteAllCheckIns()
        deleteAllAreas()
        deleteAllMeta()
    }

    /** Import: replaces all areas and check-ins in one transaction (keeps meta such as the last export time). */
    @Transaction
    open suspend fun replaceAll(data: LibraryData) {
        deleteAllItems()
        deleteAllCheckIns()
        deleteAllAreas()
        insertAreas(data.areas.map { AreaEntity.of(it) })
        insertCheckIns(data.checkIns.map { CheckInEntity(it.id, it.date, it.reflection, it.createdAt, it.updatedAt) })
        insertItems(data.checkIns.flatMap { c ->
            c.items.mapIndexed { i, it -> ItemEntity(c.id, i, it.areaId, it.score, it.importance, it.note) }
        })
    }
}

private fun CheckInEntity.toRecord(items: List<ItemEntity>) = CheckInRecord(
    id = id,
    date = date,
    reflection = reflection,
    createdAt = createdAt,
    updatedAt = updatedAt,
    items = items.sortedBy { it.position }.map { ItemRecord(it.areaId, it.score, it.importance, it.note) },
)

@Database(entities = [AreaEntity::class, CheckInEntity::class, ItemEntity::class, MetaEntity::class], version = 1, exportSchema = true)
abstract class LifeWheelDatabase : RoomDatabase() {
    abstract fun dao(): LifeWheelDao

    companion object {
        /** File name under the app's databases/ directory; included in Auto Backup (see res/xml backup rules). */
        const val FILE_NAME = "life-wheel.db"

        fun open(context: Context): LifeWheelDatabase =
            Room.databaseBuilder(context.applicationContext, LifeWheelDatabase::class.java, FILE_NAME).build()
    }
}
