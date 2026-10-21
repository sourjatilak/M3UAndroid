package com.m3u.data.repository.playlist

import java.io.IOException

/**
 * Thrown when an import exceeds the staged channel limit.
 *
 * @param limit the maximum number of items allowed.
 * @param section the Xtream section (live, vod or series) that exceeded the limit, or null when
 * the limit applies to the whole playlist.
 */
class PlaylistTooLargeException(
    val limit: Int,
    val section: String? = null,
) : IOException(
    if (section == null) "Playlist too large: more than $limit items"
    else "Playlist too large: more than $limit $section items"
)
