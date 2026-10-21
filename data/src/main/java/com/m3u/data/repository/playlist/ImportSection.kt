package com.m3u.data.repository.playlist

/**
 * Per-section (live, vod, series) status of an Xtream import.
 *
 * Sections are downloaded one after another, then all are written in a single database
 * transaction, so every section reaches [State.DONE] together when that transaction commits.
 */
data class ImportSection(
    val name: String,
    val state: State,
    /** Items received from the server so far. */
    val count: Int = 0,
    /** Items written to the database so far. */
    val added: Int = 0,
    val downloadMillis: Long? = null,
    val addMillis: Long? = null,
) {
    enum class State { PENDING, DOWNLOADING, DOWNLOADED, ADDING, ADDED, DONE }
}

/**
 * Tracks [ImportSection]s for sections that are downloaded in the given order. Not thread-safe;
 * the import calls it from a single collector at a time.
 */
internal class ImportSectionTracker(
    names: List<String>,
    private val now: () -> Long = System::currentTimeMillis,
    private val onChanged: (List<ImportSection>) -> Unit,
) {
    private val sections = names.map { ImportSection(it, ImportSection.State.PENDING) }
        .toMutableList()
    private val startedAt = LongArray(names.size)

    fun start() {
        if (sections.isNotEmpty()) beginDownload(0)
        onChanged(sections.toList())
    }

    fun onDownloaded(name: String) {
        val index = indexOf(name) ?: return
        // A later section started, so every earlier one has finished downloading.
        for (i in 0 until index) finishDownload(i)
        if (sections[index].state == ImportSection.State.PENDING) beginDownload(index)
        val section = sections[index]
        sections[index] = section.copy(
            state = ImportSection.State.DOWNLOADING,
            count = section.count + 1,
        )
        onChanged(sections.toList())
    }

    fun onDownloadsComplete() {
        sections.indices.forEach(::finishDownload)
        onChanged(sections.toList())
    }

    fun onAdded(counts: Map<String, Int>) {
        counts.forEach { (name, added) ->
            val index = indexOf(name) ?: return@forEach
            val section = sections[index]
            if (section.state == ImportSection.State.DOWNLOADED) startedAt[index] = now()
            val total = section.added + added
            sections[index] = section.copy(
                state = if (total >= section.count) ImportSection.State.ADDED
                else ImportSection.State.ADDING,
                added = total,
                addMillis = if (total >= section.count) now() - startedAt[index] else null,
            )
        }
        onChanged(sections.toList())
    }

    fun onCommitted() {
        sections.indices.forEach { i ->
            val section = sections[i]
            sections[i] = section.copy(
                state = ImportSection.State.DONE,
                // Sections with nothing to add never passed through ADDING.
                addMillis = section.addMillis ?: 0L,
            )
        }
        onChanged(sections.toList())
    }

    private fun finishDownload(index: Int) {
        val section = sections[index]
        when (section.state) {
            ImportSection.State.PENDING -> sections[index] = section.copy(
                state = ImportSection.State.DOWNLOADED,
                downloadMillis = 0L,
            )
            ImportSection.State.DOWNLOADING -> sections[index] = section.copy(
                state = ImportSection.State.DOWNLOADED,
                downloadMillis = now() - startedAt[index],
            )
            else -> return
        }
        // The next request starts as soon as this one ends.
        if (index + 1 < sections.size && sections[index + 1].state == ImportSection.State.PENDING) {
            beginDownload(index + 1)
        }
    }

    private fun beginDownload(index: Int) {
        startedAt[index] = now()
        sections[index] = sections[index].copy(state = ImportSection.State.DOWNLOADING)
    }

    private fun indexOf(name: String): Int? =
        sections.indexOfFirst { it.name == name }.takeIf { it >= 0 }
}
