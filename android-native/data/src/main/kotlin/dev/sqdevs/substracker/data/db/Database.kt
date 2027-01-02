package dev.sqdevs.substracker.data.db

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

@Entity(tableName = "profiles")
data class ProfileEntity(
    @PrimaryKey val id: String,
    val name: String,
    val baseUrl: String,
    val username: String,
    val lastSyncedAt: String? = null,
)

@Entity(tableName = "cache_snapshots", primaryKeys = ["serverId", "kind"])
data class CacheEntity(
    val serverId: String,
    val kind: String,
    val json: String,
    val updatedAt: Long,
)

@Entity(tableName = "icon_outbox")
data class IconOutboxEntity(
    @PrimaryKey val id: String,
    val serverId: String,
    val subscriptionId: String,
    val expectedRevision: Int,
    val mutationId: String,
    val iconJson: String,
    val createdAt: Long,
    val attempts: Int = 0,
    val lastError: String? = null,
)

@Entity(tableName = "reminder_ledger")
data class ReminderLedgerEntity(
    @PrimaryKey val key: String,
    val serverId: String,
    val subscriptionId: String,
    val ruleId: String,
    val scheduledAt: Long,
    val requestedAt: Long,
    val firedAt: Long? = null,
    val planVersion: Int = 1,
)

@Entity(tableName = "write_journal")
data class WriteJournalEntity(
    @PrimaryKey val mutationId: String,
    val serverId: String,
    val resource: String,
    val operation: String,
    val targetId: String,
    val payloadJson: String,
    val state: String,
    val createdAt: Long,
    val resolvedAt: Long? = null,
)

@Entity(tableName = "migration_runs")
data class MigrationRunEntity(
    @PrimaryKey val id: String,
    val source: String,
    val state: String,
    val profileCount: Int = 0,
    val subscriptionCount: Int = 0,
    val notes: String = "",
    val startedAt: Long,
    val finishedAt: Long? = null,
)

@Entity(tableName = "history_cache", primaryKeys = ["serverId", "state", "subscriptionId"])
data class HistoryCacheEntity(
    val serverId: String,
    val state: String,
    val subscriptionId: String,
    val json: String,
    val cursor: String? = null,
    val updatedAt: Long,
)

@Dao
interface SubsDao {
    @Query("SELECT * FROM profiles ORDER BY rowid ASC")
    fun profilesFlow(): Flow<List<ProfileEntity>>

    @Query("SELECT * FROM profiles ORDER BY rowid ASC")
    suspend fun profiles(): List<ProfileEntity>

    @Query("SELECT * FROM profiles WHERE id = :id")
    suspend fun profile(id: String): ProfileEntity?

    @Upsert
    suspend fun upsertProfile(profile: ProfileEntity)

    @Query("DELETE FROM profiles WHERE id = :id")
    suspend fun deleteProfile(id: String)

    @Query("DELETE FROM cache_snapshots WHERE serverId = :serverId")
    suspend fun clearCache(serverId: String)

    @Query("DELETE FROM icon_outbox WHERE serverId = :serverId")
    suspend fun clearIconOutbox(serverId: String)

    @Query("DELETE FROM reminder_ledger WHERE serverId = :serverId")
    suspend fun clearReminderLedger(serverId: String)

    @Query("DELETE FROM history_cache WHERE serverId = :serverId")
    suspend fun clearHistory(serverId: String)

    @Upsert
    suspend fun putCache(entity: CacheEntity)

    @Query("SELECT * FROM cache_snapshots WHERE serverId = :serverId AND kind = :kind")
    suspend fun cache(serverId: String, kind: String): CacheEntity?

    @Upsert
    suspend fun putIconOutbox(entity: IconOutboxEntity)

    @Query("SELECT * FROM icon_outbox WHERE serverId = :serverId ORDER BY createdAt ASC")
    suspend fun iconOutbox(serverId: String): List<IconOutboxEntity>

    @Query("SELECT DISTINCT serverId FROM icon_outbox")
    suspend fun iconOutboxServerIds(): List<String>

    @Query("DELETE FROM icon_outbox WHERE serverId = :serverId AND subscriptionId = :subscriptionId")
    suspend fun deleteIconOutboxForSubscription(serverId: String, subscriptionId: String)

    @Query("UPDATE icon_outbox SET attempts = attempts + 1, lastError = :error WHERE id = :id")
    suspend fun markIconOutboxAttempt(id: String, error: String)

    @Query("DELETE FROM icon_outbox WHERE id = :id")
    suspend fun deleteIconOutbox(id: String)

    @Upsert
    suspend fun putReminderLedger(entity: ReminderLedgerEntity)

    @Query("SELECT * FROM reminder_ledger WHERE serverId = :serverId ORDER BY scheduledAt ASC")
    suspend fun reminderLedger(serverId: String): List<ReminderLedgerEntity>

    @Query("SELECT * FROM reminder_ledger WHERE key = :key")
    suspend fun reminderLedgerEntry(key: String): ReminderLedgerEntity?

    /** Atomically claims an occurrence: firedAt = -1 while in-flight, stale claims can be reclaimed. */
    @Query("UPDATE reminder_ledger SET firedAt = -1, requestedAt = :now WHERE key = :key AND (firedAt IS NULL OR (firedAt = -1 AND requestedAt < :staleBefore))")
    suspend fun claimReminderLedger(key: String, now: Long, staleBefore: Long): Int

    @Query("UPDATE reminder_ledger SET firedAt = :firedAt WHERE key = :key AND firedAt = -1")
    suspend fun completeReminderLedger(key: String, firedAt: Long): Int

    @Query("UPDATE reminder_ledger SET firedAt = NULL WHERE key = :key AND firedAt = -1")
    suspend fun releaseReminderLedger(key: String)

    /** Interval rules track the last planned occurrence time separately from per-occurrence dedupe keys. */
    @Query("UPDATE reminder_ledger SET firedAt = CASE WHEN firedAt IS NULL OR firedAt < :value THEN :value ELSE firedAt END WHERE key = :key")
    suspend fun bumpReminderInterval(key: String, value: Long)

    @Upsert
    suspend fun putWriteJournal(entity: WriteJournalEntity)

    @Query("SELECT * FROM write_journal WHERE serverId = :serverId ORDER BY createdAt ASC")
    suspend fun writeJournal(serverId: String): List<WriteJournalEntity>

    @Upsert
    suspend fun putMigrationRun(entity: MigrationRunEntity)

    @Query("SELECT * FROM migration_runs ORDER BY startedAt DESC LIMIT 1")
    suspend fun latestMigration(): MigrationRunEntity?

    @Upsert
    suspend fun putHistory(entry: HistoryCacheEntity)

    @Query("SELECT * FROM history_cache WHERE serverId = :serverId AND state = :state ORDER BY updatedAt DESC")
    suspend fun history(serverId: String, state: String): List<HistoryCacheEntity>
}

@Database(
    entities = [
        ProfileEntity::class, CacheEntity::class, IconOutboxEntity::class,
        ReminderLedgerEntity::class, WriteJournalEntity::class, MigrationRunEntity::class,
        HistoryCacheEntity::class,
    ],
    version = 1,
    exportSchema = false,
)
abstract class SubsDatabase : RoomDatabase() {
    abstract fun dao(): SubsDao

    companion object {
        @Volatile private var INSTANCE: SubsDatabase? = null
        fun get(context: Context): SubsDatabase = INSTANCE ?: synchronized(this) {
            INSTANCE ?: Room.databaseBuilder(context.applicationContext, SubsDatabase::class.java, "substracker-native.db")
                .build().also { INSTANCE = it }
        }
    }
}
