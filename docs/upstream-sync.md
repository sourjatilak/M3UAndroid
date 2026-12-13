# Upstream Sync (M3UDroid)

How to pull the latest updates from the original project into this fork.

| Remote | URL | Role |
|--------|-----|------|
| `upstream` | https://github.com/oxyroid/M3UAndroid | Original project (M3UDroid), GPL-3.0 |
| `origin` / `myfork` | https://github.com/sourjatilak/M3UAndroid | This fork (PotoM3U) |

The upstream project is licensed **GPL-3.0** (`LICENSE` at repo root). Syncing from it
keeps the fork compliant and up to date.

## Why the rename is merge-friendly

The PotoM3U rebrand changes **only** `applicationId` and the app label — Kotlin packages
and Gradle `namespace` values stay `com.m3u.*` on both sides. That means almost every
upstream file merges cleanly, and the fork-specific values are confined to the files
listed below.

## Sync procedure

1. Fetch and inspect:

   ```sh
   git fetch upstream --prune
   git log --oneline master..upstream/master   # what upstream added
   git log --oneline upstream/master..master   # what the fork added
   ```

2. Merge upstream into the fork branch:

   ```sh
   git merge upstream/master
   ```

3. Resolve conflicts. Expected conflict hotspots are the fork-identity files — keep the
   **fork** value for identity lines, take the **upstream** value for everything else:

   | File | Fork value to keep |
   |------|--------------------|
   | `app/smartphone/build.gradle.kts` | `applicationId = "com.mysmartnet.potom3u"` and fork `versionCode`/`versionName` (keep them matching the latest release tag, e.g. `1.26`/`151` for `v1.26`) |
   | `app/tv/build.gradle.kts` | `applicationId = "com.mysmartnet.potom3u.tv"` |
   | `app/smartphone/src/main/res/values/stings.xml` | `app_name` = `PotoM3U` |
   | `app/tv/src/main/res/values/stings.xml` | `app_name` = `PotoM3U` |
   | `app/smartphone/src/snapshotChannel/res/values/stings.xml` | `app_name` = `PotoM3U SNAPSHOT` |
   | `app/smartphone/src/main/res/xml/shortcuts.xml` | `targetPackage="com.mysmartnet.potom3u"` |
   | `baselineprofile/smartphone/build.gradle.kts` | `targetAppId` = `com.mysmartnet.potom3u` |
   | `baselineprofile/tv/build.gradle.kts` | `targetAppId` = `com.mysmartnet.potom3u.tv` |
   | `testing/bin/run-smartphone-provider-ui-matrix.sh` | `app_package="com.mysmartnet.potom3u"` |
   | `testing/device-benchmark/mobly/remote_control_subscribe_test.py` | `PHONE_PACKAGE` / `TV_PACKAGE` constants |
   | `README.md`, `fastlane/metadata/**` | PotoM3U naming, M3UDroid attribution, sync notes |

   `test.md` is local-only (gitignored) and never conflicts.

4. Validate with the smallest relevant build first, then broaden:

   ```sh
   ./gradlew :app:smartphone:assembleDebug
   ```

   For changes touching playback, sync, database, or TV, follow
   `docs/ai/VALIDATION_MATRIX.md` and `app/tv/AGENTS.md` / `data/AGENTS.md` as applicable.

5. Install on a device and smoke-test (launcher label shows **PotoM3U**, package is
   `com.mysmartnet.potom3u`):

   ```sh
   adb install -r app/smartphone/build/outputs/apk/debug/smartphone-debug.apk
   ```

   Note: because the `applicationId` changed, the rebranded app installs **alongside** any
   old `com.m3u.smartphone` install rather than upgrading it. Data does not migrate
   automatically; uninstall the old package if a clean slate is wanted.

6. Push the merge to the fork:

   ```sh
   git push origin master
   ```

## Post-merge fixes: the search fork divergence

Upstream (M3UDroid) still contains the **universal search** pipeline that this fork
removed (commits `c568ae42`, `72f09815`; tags from `v1.26`). After every merge from
upstream, re-apply these fixes and prove them with tests before tagging a release:

1. `app/smartphone/.../ui/AppViewModel.kt` — delete any reintroduced universal-search
   members (`searchQuery`, `searchQueries`, `localSearchResults`,
   `extensionSearchResults`, `channels`, `mapLatestSearchResults`,
   `QuerySearchResults`, `itemsFor`). The search bar is served only by
   `GlobalSearchViewModel`.
2. `app/smartphone/.../ui/App.kt` — delete reintroduced `channels`/`onSearchQuery`
   plumbing; keep the clear-search-query-on-leave behavior.
3. Delete upstream's `AppViewModelSearchFlowTest` / `AppViewModelSearchPagingTest` if
   they reference removed helpers (they will not compile otherwise).
4. Run the regression checks in
   [docs/ai/architecture/search.md](ai/architecture/search.md#regression-tests-for-the-next-sync)
   (device smoke: own sections render, category navigation, channel playback, query
   clearing on tab switch) plus `./gradlew :app:smartphone:testDebugUnitTest`.

## Release procedure

When cutting a release, bump the app version **together with** the tag so the APK
filename matches:

1. Update `versionCode`/`versionName` in `app/smartphone/build.gradle.kts` to match the
   tag (e.g. tag `v1.26` → `versionCode = 151`, `versionName = "1.26"`). The release
   workflow names APKs from `versionName` (`1.26.apk`).
2. Commit, push `master`, then `git tag vX.Y && git push origin vX.Y`.
3. The `v*` tag triggers the Android CI release job, which builds the smartphone, TV,
   and extension-reference release APKs and attaches them to the GitHub release.
   Verify the attached APK names match the new version before announcing.

## Compatibility-sensitive areas during a sync

Per the root `AGENTS.md`, watch for changes in: Extension API, plugin runtime,
AIDL/protobuf contracts, Room schema (migrations must be updated together), M3U/EPG
parser behavior, playback behavior, public user settings, and import/export formats.