package com.m3u.data.worker

import androidx.work.Data
import androidx.work.workDataOf
import com.m3u.data.repository.playlist.ImportSection

/**
 * Progress published by [SubscriptionWorker] through WorkManager while a playlist is imported.
 *
 * @param processed items downloaded (DOWNLOADING) or written to the database (SAVING).
 * @param total total items, known only once downloading has finished.
 */
data class SubscriptionProgress(
    val title: String,
    val phase: Phase,
    val processed: Int,
    val total: Int?,
    /** Per-section status for Xtream imports; empty for other sources. */
    val sections: List<ImportSection> = emptyList(),
) {
    enum class Phase { DOWNLOADING, SAVING }

    /** Fraction in 0..1 when the total is known, otherwise null (indeterminate). */
    val fraction: Float?
        get() = total?.takeIf { it > 0 }?.let { (processed.toFloat() / it).coerceIn(0f, 1f) }

    internal fun toData(): Data = workDataOf(
        KEY_TITLE to title,
        KEY_PHASE to phase.name,
        KEY_PROCESSED to processed,
        KEY_TOTAL to (total ?: UNKNOWN_TOTAL),
        KEY_SECTION_NAMES to sections.map { it.name }.toTypedArray(),
        KEY_SECTION_STATES to sections.map { it.state.name }.toTypedArray(),
        KEY_SECTION_COUNTS to sections.map { it.count }.toIntArray(),
        KEY_SECTION_ADDED to sections.map { it.added }.toIntArray(),
        KEY_SECTION_DOWNLOAD_MS to sections.map { it.downloadMillis ?: UNKNOWN_MS }.toLongArray(),
        KEY_SECTION_ADD_MS to sections.map { it.addMillis ?: UNKNOWN_MS }.toLongArray(),
    )

    companion object {
        private const val KEY_TITLE = "progress_title"
        private const val KEY_PHASE = "progress_phase"
        private const val KEY_PROCESSED = "progress_processed"
        private const val KEY_TOTAL = "progress_total"
        private const val UNKNOWN_TOTAL = -1
        private const val KEY_SECTION_NAMES = "progress_section_names"
        private const val KEY_SECTION_STATES = "progress_section_states"
        private const val KEY_SECTION_COUNTS = "progress_section_counts"
        private const val KEY_SECTION_ADDED = "progress_section_added"
        private const val KEY_SECTION_DOWNLOAD_MS = "progress_section_download_ms"
        private const val KEY_SECTION_ADD_MS = "progress_section_add_ms"
        private const val UNKNOWN_MS = -1L

        fun fromData(data: Data): SubscriptionProgress? {
            val phase = data.getString(KEY_PHASE)
                ?.let { name -> Phase.entries.firstOrNull { it.name == name } }
                ?: return null
            return SubscriptionProgress(
                title = data.getString(KEY_TITLE).orEmpty(),
                phase = phase,
                processed = data.getInt(KEY_PROCESSED, 0),
                total = data.getInt(KEY_TOTAL, UNKNOWN_TOTAL).takeIf { it >= 0 },
                sections = sectionsOf(data),
            )
        }

        private fun sectionsOf(data: Data): List<ImportSection> {
            val names = data.getStringArray(KEY_SECTION_NAMES) ?: return emptyList()
            val states = data.getStringArray(KEY_SECTION_STATES) ?: return emptyList()
            val counts = data.getIntArray(KEY_SECTION_COUNTS) ?: return emptyList()
            val added = data.getIntArray(KEY_SECTION_ADDED) ?: return emptyList()
            val downloadMs = data.getLongArray(KEY_SECTION_DOWNLOAD_MS) ?: return emptyList()
            val addMs = data.getLongArray(KEY_SECTION_ADD_MS) ?: return emptyList()
            return names.indices.mapNotNull { i ->
                val state = ImportSection.State.entries
                    .firstOrNull { it.name == states.getOrNull(i) }
                    ?: return@mapNotNull null
                ImportSection(
                    name = names[i],
                    state = state,
                    count = counts.getOrElse(i) { 0 },
                    added = added.getOrElse(i) { 0 },
                    downloadMillis = downloadMs.getOrElse(i) { UNKNOWN_MS }.takeIf { it >= 0 },
                    addMillis = addMs.getOrElse(i) { UNKNOWN_MS }.takeIf { it >= 0 },
                )
            }
        }
    }
}
