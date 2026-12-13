# Search Architecture (PotoM3U)

How search works in this fork, and what to watch for when merging from upstream
(M3UDroid). Last updated: 2026-12-13 (tags `v1.26`, commits `c568ae42`, `72f09815`).

## Current design: one global search, app-owned

There is exactly **one** search implementation. The search bar is pure input; all
results come from the app's own business module:

```
Search tab (Destination.Search)
  └─ GlobalSearchRoute  (app/smartphone/.../ui/business/search/GlobalSearchScreen.kt)
       └─ GlobalSearchViewModel  (business/search/.../GlobalSearchViewModel.kt)
            ├─ debounced (300 ms), min 3 chars
            ├─ ChannelRepository.searchCategories      → "Categories" section
            ├─ ChannelRepository.searchByPrefix        → "Channels" section
            ├─ ChannelRepository.searchByPlaylistUrls  → "Live Streams" section (Xtream LIVE)
            ├─ ChannelRepository.searchByPlaylistUrls  → "Video on Demand" section (Xtream VOD)
            └─ playlists hidden via home-visibility toggles are excluded
```

Behavior rules that must be preserved:

- **Own sections only.** Results are grouped as Categories / Channels / Live Streams /
  VOD, each expandable, capped at 5 items until expanded. Each result shows its
  playlist name.
- **Category chips navigate.** Tapping a category resolves its playlist URL and jumps
  into that playlist at the category (`navigateToPlaylist`).
- **Channel tap plays.** Tapping a result calls `helper.play(...)` and opens
  `PlayerActivity`, then collapses the search bar.
- **Query lifecycle.** The query lives in one shared `TextFieldState` (app-wide). It is
  cleared when the Search tab stops being visible (`GlobalSearchRoute` ON_STOP observer
  plus an app-level `LaunchedEffect` guard in `AppImpl`), so a stale query never lingers
  on other tabs. Collapsing the bar (without leaving the tab) keeps the query so
  reopening restores results.
- **The universal search must NOT be invoked.** Upstream's Material3 universal search
  pipeline (`AppViewModel`: paged local search + extension-provider search combined into
  a `channels: Flow<PagingData<ChannelWithProgramme>>`) was **removed**. It ran on every
  keystroke but its output was never rendered — `GlobalSearchRoute` replaced it. If any
  code path feeds keystrokes into a paged/extension search again, the fork requirement
  is violated.

## Files that own search

| File | Role |
|---|---|
| `app/smartphone/.../ui/business/search/GlobalSearchScreen.kt` | Search UI + route (sections, navigation, query clearing) |
| `business/search/.../GlobalSearchViewModel.kt` | Search state, debouncing, repository queries |
| `app/smartphone/.../ui/App.kt` | Search bar host, shared `TextFieldState`, clear-on-leave wiring |
| `app/smartphone/.../ui/common/AppNavHost.kt`, `RootGraph.kt` | Pass `searchQuery` / `onClearSearchQuery` to routes |

## Upstream-merge checklist (what to fix after every sync)

Upstream still carries the universal search. After `git merge upstream/master`, verify:

1. **`AppViewModel.kt`** — upstream may reintroduce `searchQuery`, `searchQueries`,
   `localSearchResults`, `extensionSearchResults`, `channels`, or the
   `mapLatestSearchResults` / `QuerySearchResults` / `itemsFor` helpers. Delete them;
   keep only `hasFavorites`, `debugWorkerInfos`, EPG refresh, and TV-connect logic.
2. **`App.kt`** — upstream may reintroduce the `channels`/`onSearchQuery` parameters
   (`AppImpl`, `AppContent`, `AppContentArguments`) and the keystroke-forwarding
   `LaunchedEffect`. Remove them; keep the clear-on-leave `LaunchedEffect` and the
   `onClearSearchQuery` wiring.
3. **Tests** — upstream tests (`AppViewModelSearchFlowTest`,
   `AppViewModelSearchPagingTest`) reference the removed helpers and will fail to
   compile. Delete them unless upstream rewrote them against surviving APIs.
4. **Behavior test** — after the merge, run the smoke checks below on a device before
   tagging a release.

## Regression tests for the next sync

These are the checks that caught the issues last time; run them after every upstream
merge (device smoke test via ADB, or instrumented tests if extended):

| # | Check | Expected |
|---|---|---|
| 1 | Type ≥3 chars in the search bar | App's own sections appear (Categories when matching, Channels, Live Streams, VOD) with playlist names |
| 2 | `grep` the build for universal-search remnants | No `extensionContributionRepository.search` call reachable from the search bar; no `Pager(` in `AppViewModel` |
| 3 | Tap a category chip | Navigates into the matching playlist at that category |
| 4 | Tap a channel result | `PlayerActivity` opens and playback starts |
| 5 | Search, then switch tabs | Query cleared; bar shows the placeholder; re-entering Search shows the fresh prompt |
| 6 | Collapse the bar (back arrow) | Query and results preserved on reopen |
| 7 | `./gradlew :app:smartphone:testDebugUnitTest` | Passes (no dangling references to removed helpers) |

Known device quirk: after a reinstall, the first search may render a blank content
area until the app process is force-stopped and relaunched (stale process). This is not
a search regression.