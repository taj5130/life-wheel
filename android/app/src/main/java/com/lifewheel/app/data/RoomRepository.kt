package com.lifewheel.app.data

import com.lifewheel.app.backup.AreaRecord
import com.lifewheel.app.backup.CheckInRecord
import com.lifewheel.app.backup.ItemRecord
import com.lifewheel.app.backup.LibraryData
import com.lifewheel.app.backup.nowTimestamp
import com.lifewheel.app.data.room.AreaEntity
import com.lifewheel.app.data.room.LifeWheelDatabase
import com.lifewheel.app.data.room.MetaEntity
import com.lifewheel.app.scoring.Area
import androidx.room.withTransaction
import java.util.UUID

/** Spec section 2 on the device, in Room (SQLite). Every operation is one transaction. */
class RoomRepository(
    private val db: LifeWheelDatabase,
    private val now: () -> String = ::nowTimestamp,
) : LifeWheelRepository {
    private val dao = db.dao()

    override suspend fun exportData(): LibraryData = dao.readAll()

    override suspend fun saveCheckIn(id: String?, date: String, reflection: String, items: List<SaveItem>): String = db.withTransaction {
        val t = now()
        val old = id?.let { dao.checkIn(it) }
        require(id == null || old != null) { "That check-in no longer exists." }
        val record = CheckInRecord(
            id = id ?: UUID.randomUUID().toString(),
            date = date,
            reflection = reflection,
            createdAt = old?.createdAt ?: t,
            updatedAt = t,
            items = items.map { ItemRecord(it.areaId, it.score, it.importance, it.note) },
        )
        dao.putCheckIn(record)
        record.id
    }

    override suspend fun deleteCheckIn(id: String): CheckInRecord? = dao.deleteCheckIn(id)

    override suspend fun restoreCheckIn(record: CheckInRecord) = dao.putCheckIn(record)

    override suspend fun addArea(name: String, parentId: String?, sortOrder: Int, defaultImportance: Int): Area {
        val t = now()
        val a = AreaRecord(UUID.randomUUID().toString(), parentId, name.trim(), sortOrder, defaultImportance, null, t, t)
        dao.insertAreas(listOf(AreaEntity.of(a)))
        return a.toArea()
    }

    override suspend fun renameArea(id: String, name: String) = dao.rename(id, name.trim(), now())

    override suspend fun setSortOrders(orders: Map<String, Int>) = dao.setSortOrders(orders, now())

    override suspend fun archiveArea(id: String): List<String> = dao.archiveBranch(id, now())

    override suspend fun unarchiveAreas(ids: List<String>) {
        if (ids.isNotEmpty()) dao.setArchivedAt(ids, null, now())
    }

    override suspend fun replaceAll(data: LibraryData) = dao.replaceAll(data)

    override suspend fun eraseAll() = dao.eraseAll()

    override suspend fun lastExportAt(): String? = dao.meta(LAST_EXPORT)

    override suspend fun setLastExportAt(timestamp: String) = dao.putMeta(MetaEntity(LAST_EXPORT, timestamp))

    private companion object {
        const val LAST_EXPORT = "lastExportAt"
    }
}
