package com.m3u.smartphone.ui.material.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.m3u.data.repository.playlist.ImportSection
import com.m3u.data.worker.SubscriptionProgress
import com.m3u.i18n.R.string
import java.text.NumberFormat

/** Progress bar plus "N items" line for a running playlist import. */
@Composable
fun ImportProgressIndicator(
    progress: SubscriptionProgress,
    modifier: Modifier = Modifier,
) {
    val numberFormat = remember { NumberFormat.getIntegerInstance() }
    val text = when (progress.phase) {
        SubscriptionProgress.Phase.DOWNLOADING -> stringResource(
            string.ui_import_progress_downloading,
            numberFormat.format(progress.processed),
        )
        SubscriptionProgress.Phase.SAVING -> stringResource(
            string.ui_import_progress_saving,
            numberFormat.format(progress.processed),
            numberFormat.format(progress.total ?: progress.processed),
        )
    }
    if (progress.sections.isNotEmpty()) {
        ImportSectionRows(progress.sections, numberFormat, modifier)
        return
    }
    Column(
        verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = modifier.testTag("import-progress"),
    ) {
        val fraction = progress.fraction
        if (fraction == null) {
            LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
        } else {
            LinearProgressIndicator(
                progress = { fraction },
                modifier = Modifier.fillMaxWidth(),
            )
        }
        Text(
            text = text,
            style = MaterialTheme.typography.bodySmall,
        )
    }
}

/** One row per Xtream section: label, status text, and a bar while it is active. */
@Composable
private fun ImportSectionRows(
    sections: List<ImportSection>,
    numberFormat: NumberFormat,
    modifier: Modifier = Modifier,
) {
    Column(
        verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = modifier.testTag("import-progress-sections"),
    ) {
        sections.forEach { section ->
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = sectionLabel(section.name),
                        style = MaterialTheme.typography.labelLarge,
                        modifier = Modifier.width(56.dp),
                    )
                    Text(
                        text = sectionStatus(section, numberFormat),
                        style = MaterialTheme.typography.bodySmall,
                    )
                }
                when (section.state) {
                    ImportSection.State.DOWNLOADING ->
                        LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                    ImportSection.State.ADDING -> LinearProgressIndicator(
                        progress = {
                            if (section.count == 0) 0f
                            else (section.added.toFloat() / section.count).coerceIn(0f, 1f)
                        },
                        modifier = Modifier.fillMaxWidth(),
                    )
                    else -> Unit
                }
            }
        }
    }
}

@Composable
private fun sectionLabel(name: String): String = when (name) {
    SECTION_LIVE -> stringResource(string.ui_import_section_live)
    SECTION_VOD -> stringResource(string.ui_import_section_vod)
    SECTION_SERIES -> stringResource(string.ui_import_section_series)
    else -> name
}

@Composable
private fun sectionStatus(section: ImportSection, numberFormat: NumberFormat): String {
    val count = numberFormat.format(section.count)
    return when (section.state) {
        ImportSection.State.PENDING -> stringResource(string.ui_import_section_pending)
        ImportSection.State.DOWNLOADING ->
            stringResource(string.ui_import_section_downloading, count)
        ImportSection.State.DOWNLOADED -> stringResource(
            string.ui_import_section_downloaded,
            count,
            formatElapsed(section.downloadMillis ?: 0L),
        )
        ImportSection.State.ADDING -> stringResource(
            string.ui_import_section_adding,
            numberFormat.format(section.added),
            count,
        )
        ImportSection.State.ADDED -> stringResource(
            string.ui_import_section_added,
            count,
            formatElapsed(section.addMillis ?: 0L),
        )
        ImportSection.State.DONE -> stringResource(string.ui_import_section_done, count)
    }
}

/** "850ms", "5.2s" or "1m 12s". */
private fun formatElapsed(millis: Long): String = when {
    millis < 1_000L -> "${millis}ms"
    millis < 60_000L -> "%.1fs".format(millis / 1_000.0)
    else -> "${millis / 60_000L}m ${(millis % 60_000L) / 1_000L}s"
}

private const val SECTION_LIVE = "live"
private const val SECTION_VOD = "vod"
private const val SECTION_SERIES = "series"

/** Standalone card for screens where the importing playlist does not exist yet. */
@Composable
fun ImportProgressCard(
    progress: SubscriptionProgress,
    modifier: Modifier = Modifier,
) {
    Surface(
        color = MaterialTheme.colorScheme.tertiaryContainer,
        contentColor = MaterialTheme.colorScheme.onTertiaryContainer,
        shape = MaterialTheme.shapes.extraLarge,
        modifier = modifier.fillMaxWidth(),
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.padding(16.dp),
        ) {
            if (progress.title.isNotBlank()) {
                Text(
                    text = progress.title,
                    style = MaterialTheme.typography.titleMedium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            ImportProgressIndicator(progress)
        }
    }
}
