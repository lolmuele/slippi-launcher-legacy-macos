# Build notes

What `scripts/patch-launcher.sh` changes in the upstream Launcher, and why.
When a new upstream version breaks the build, add the fix to the script and
a line here.

## Why Electron 26

Upstream moved from Electron 19 to 34 in v2.12.0 (December 2025). Electron 34
needs macOS 11, so the last official Launcher that runs on 10.13 is v2.11.10.
Electron 27 dropped macOS 10.13/10.14, so **26.x is the newest line that runs
on High Sierra**: Chromium 116, Node 18.16. The workflow always uses the latest
26.x. Electron 26 has been end-of-life since early 2024.

Upstream tried Electron 26 once before: PR #394 (October 2023) upgraded to it,
and PR #396 reverted to 19 nine days later because `better-sqlite3` (their new
replay database) stopped working with it. That was a version problem in 2023:
`better-sqlite3` 11.10 builds and runs fine on Electron 26 (checked: it loads
under Electron 26.6.10 / Node 18.16.1 and the database migrations run).

## Patches (all versions, from v2.15.2)

| # | File | Change | Why |
|---|---|---|---|
| 1 | `package.json` | `electron` pinned to the exact 26.x version | Electron 34 needs macOS 11 |
| 2 | `package.json` | `browserslist` → `chrome 116` | Electron 26's Chromium; makes the bundler lower newer syntax |
| 3 | `package.json` | add `core-js` | for the polyfills (#10) |
| 4 | `electron-builder.json` | `mac.minimumSystemVersion` → `10.13`, `mac.target` → DMG, x64 only | honest min version; every 10.13 Mac is Intel |
| 5 | `electron-builder.json` | `mac.identity: null`, `hardenedRuntime: false`, `notarize: false` | no Apple Developer certificate; build unsigned |
| 6 | `electron-builder.json` | `publish` → this repo | update metadata must never point at the official (macOS 11) builds |
| 7 | `electron-builder.json` | `asar: false` | Electron < 28 can't load ES modules from inside `app.asar`. `kysely-generic-sqlite` calls `import("kysely")` in the replay-database worker, so with asar the database fails with `ENOTDIR … app.asar/node_modules/…`. Shipping plain files fixes this for every dependency. |
| 8 | `electron-builder.json` | `buildDependenciesFromSource: true` | compile `better-sqlite3` etc. with `-mmacosx-version-min=10.13` (set in the workflow) instead of prebuilt binaries with an unknown minimum |
| 9 | `src/main/setup.ts` + new `src/main/legacy_update_check.ts` | on macOS, "check for updates" looks at this repo's releases and offers to open the download page; never downloads or installs | the official updater would replace this build with one that needs macOS 11. Dolphin updates are untouched. |
| 10 | new `src/legacy_polyfills.ts`, imported first in `src/main/main.ts` and `src/renderer/index.tsx` | `import "core-js/es"` | the bundler lowers syntax but doesn't add missing built-ins (`Object.groupBy`, `Promise.withResolvers`, Set methods, …) that Chromium 116 / Node 18 lack. Web APIs are left alone. Worker threads aren't covered. |
| 11 | `src/main/preload.ts` | `webUtils.getPathForFile(file)` → `file.path` | `webUtils` was added in Electron 29; in 26, `File.path` still holds the dropped file's path |
| 12 | `src/dolphin/install/fetch_latest_version.ts` + new `legacy_dolphin_url.ts` | on macOS, stable Dolphin (Netplay and Playback) downloads from this repo's `dolphin-vX.Y.Z-legacy` release instead of the official DMG. The version still comes from Slippi's API. | the official Mac Dolphin doesn't load on macOS < 14 (see below) |

Left alone on purpose: `productName` (it names the settings folder, so
renaming it would hide the user's settings and replays) and the version
number.

## Build config (.env)

Upstream's CI writes a private `.env` (Firebase web config, Slippi's GraphQL
and broadcast server URLs) that webpack inlines into the app. Without it the
app can't log in or go online. These values are public, since they ship in
every official download, so `scripts/extract-env.py` reads them back out of
the official x64 macOS zip of the **same version** at build time. Nothing is
committed. It fails if any value isn't found exactly once.

## Checks

* `npm run typecheck` with Electron 26's types: catches Electron APIs newer
  than 26.
* `npm run typecheck` again with `@types/node@18`: catches Node 20+ APIs. It
  runs after packaging because `@types/node@18` conflicts with Vite's peer
  range, so it's installed with `--no-save --legacy-peer-deps`.
* `scripts/check-minos.sh 10.13` over the whole app: every Mach-O file must
  have `minos` ≤ 10.13.
* `scripts/smoke-test.mjs`: launches the app on the runner, reloads the window
  while listening through the DevTools protocol, fails on renderer exceptions
  and on log lines that point at an old runtime (missing functions, native
  module load errors, database setup errors). Saves a screenshot.
* Upstream's unit tests (`npm run test`) are **not run**. They need Vitest 4,
  which needs Node 20.19+, but the script runs them inside Electron (Node 18
  here) so `better-sqlite3` matches. Under plain Node they fail on
  `electron-log` setup.

The runner is macOS 15, so the launch test doesn't prove the app runs on 10.13.
The `minos` scan and `LSMinimumSystemVersion` are the real compatibility check.

## Slippi Dolphin

The Launcher downloads stable Slippi Dolphin (Ishiiruka) itself, one build for
Netplay and one for Playback, both from the `project-slippi/Ishiiruka` source.
Its CMake build targets 10.13, but upstream's CI bundles Homebrew's `libao` and
`hidapi`, which are built for the runner's macOS. Scanning the official v3.7.0
Mac DMG found `libao.4.dylib` and `libhidapi.0.15.0.dylib` with **minos 14.0**,
so the official Dolphin can't start on 10.13–10.15.

`dolphin.yml` (called by the daily build) rebuilds the latest Ishiiruka tag
for both configs on the same Intel runner, with these changes:

* `-DENABLE_AO=OFF`: libao is an optional sound backend; macOS uses CoreAudio.
* Homebrew's `libao`, `hidapi`, `libpng` and `sound-touch` are uninstalled, so
  CMake builds Dolphin's in-tree copies (`Externals/hidapi`, `Externals/libpng`,
  `Externals/soundtouch`) for 10.13.
* `MACOSX_DEPLOYMENT_TARGET=10.13`, which the Rust extension's Cargo build follows.
* Full git history, so `Slippi Dolphin --version` reports the real version.
  The Launcher compares it with Slippi's API to decide whether to update.

It checks every binary with `check-minos.sh` and checks `--version`, then
publishes `dolphin-vX.Y.Z-legacy` (not marked "Latest") with both DMGs and the
source. When upstream ships a new Dolphin, the API reports the new version
right away, but the rebuild can take up to a day. Until then the Launcher's
Dolphin update fails and the installed Dolphin keeps working.

The mainline Dolphin beta targets macOS 11 and can't be used.

## Version log

* **v2.15.2** (2026-12-04): first build, Electron 26.6.10, patches 1–12.
  CI: both typechecks pass; all 19 Mach-O files in the app have minos ≤ 10.13;
  the launch test on macOS 15 Intel shows the login screen with no renderer
  errors, and the Launcher downloads and installs both rebuilt Dolphins
  (v3.7.0) from this repo. Dolphin v3.7.0 rebuild: all 4 Mach-O files per
  config at minos 10.13, `--version` reports 3.7.0, and it imports only basic
  libcurl functions (`curl_easy_init/setopt/perform/cleanup`), which exist in
  10.13's system curl 7.54.
