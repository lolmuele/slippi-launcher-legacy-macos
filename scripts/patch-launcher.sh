#!/usr/bin/env bash
# Patch an upstream Slippi Launcher checkout so it builds with Electron 26 and
# runs on macOS 10.13 High Sierra. Every change is described in NOTES.md.
#
# Usage: scripts/patch-launcher.sh LAUNCHER_DIR ELECTRON_VERSION [MACOS_MIN]
#
# Safe to run twice. Each source edit fails loudly if upstream changed the
# file it edits, instead of silently doing nothing.
#
# Optional env:
#   BETTER_SQLITE3_VERSION  override release/app's better-sqlite3 version
#                           (only if the bundled one won't build for Electron 26)
set -euo pipefail

LAUNCHER_DIR=${1:?launcher dir}
ELECTRON_VERSION=${2:?electron version}
MACOS_MIN=${3:-10.13}

HERE=$(cd "$(dirname "$0")" && pwd)
REPLACE_ONCE="$HERE/lib/replace_once.py"
FILES="$HERE/files"

cd "$LAUNCHER_DIR"
LAUNCHER_DIR=$(pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# replace FILE <<OLD ... then <<NEW via two heredocs is awkward in bash, so
# the old and new text are passed as variables.
replace() {
  local file=$1 old=$2 new=$3
  printf '%s' "$old" >"$TMP/old"
  printf '%s' "$new" >"$TMP/new"
  python3 "$REPLACE_ONCE" "$file" "$TMP/old" "$TMP/new"
}

echo "==> Patching $LAUNCHER_DIR for Electron $ELECTRON_VERSION, macOS $MACOS_MIN"

# --- 1-2. package.json: Electron 26, Chromium 116, core-js -------------------
echo "==> package.json"
ELECTRON_VERSION="$ELECTRON_VERSION" node - <<'EOF'
const fs = require("fs");
const file = "package.json";
const pkg = JSON.parse(fs.readFileSync(file, "utf8"));
const need = (cond, msg) => { if (!cond) { console.error("ERROR: " + msg); process.exit(1); } };

need(pkg.devDependencies && pkg.devDependencies.electron, "devDependencies.electron missing");
pkg.devDependencies.electron = process.env.ELECTRON_VERSION;

need(Array.isArray(pkg.browserslist), "browserslist missing or not an array");
pkg.browserslist = ["chrome 116"];

// @types/node stays at upstream's version: vite's peer range rejects 18.
// The workflow typechecks against Node 18 types in a separate step instead.

pkg.dependencies = pkg.dependencies || {};
pkg.dependencies["core-js"] = "^3.40.0";

// Electron 26 runs Node 18; upstream's ">=20" is only about the build tools.
fs.writeFileSync(file, JSON.stringify(pkg, null, 2) + "\n");
console.log("  electron =", pkg.devDependencies.electron, "| browserslist =", pkg.browserslist.join(","));
EOF

# --- 4. better-sqlite3 (only if overridden) ----------------------------------
if [[ -n "${BETTER_SQLITE3_VERSION:-}" ]]; then
  echo "==> release/app/package.json: better-sqlite3 $BETTER_SQLITE3_VERSION"
  BETTER_SQLITE3_VERSION="$BETTER_SQLITE3_VERSION" node - <<'EOF'
const fs = require("fs");
const file = "release/app/package.json";
const pkg = JSON.parse(fs.readFileSync(file, "utf8"));
if (!pkg.dependencies || !pkg.dependencies["better-sqlite3"]) { console.error("ERROR: better-sqlite3 missing"); process.exit(1); }
pkg.dependencies["better-sqlite3"] = process.env.BETTER_SQLITE3_VERSION;
fs.writeFileSync(file, JSON.stringify(pkg, null, 2) + "\n");
EOF
fi

# --- 5-7. electron-builder.json: honest min version, x64 only, unsigned -----
echo "==> electron-builder.json"
MACOS_MIN="$MACOS_MIN" node - <<'EOF'
const fs = require("fs");
const file = "electron-builder.json";
const cfg = JSON.parse(fs.readFileSync(file, "utf8"));
const need = (cond, msg) => { if (!cond) { console.error("ERROR: " + msg); process.exit(1); } };
need(cfg.mac && Array.isArray(cfg.mac.target) && cfg.mac.target.length > 0, "mac.target missing");
need(cfg.productName === "Slippi Launcher", "productName changed upstream; check the settings folder");

cfg.mac.minimumSystemVersion = process.env.MACOS_MIN;
cfg.mac.target = [{ target: "dmg", arch: ["x64"] }];
cfg.mac.identity = null;          // no Apple Developer certificate
cfg.mac.hardenedRuntime = false;  // only meaningful when signed
cfg.mac.notarize = false;
// Electron < 28 can't load ES modules from inside app.asar, and dependencies
// do (kysely-generic-sqlite calls import("kysely") in the replay-database
// worker). Ship the app as plain files instead.
cfg.asar = false;
delete cfg.asarUnpack;
// Compile native modules (better-sqlite3, ...) here, with the workflow's
// -mmacosx-version-min flags, instead of using prebuilt binaries whose
// minimum macOS version is unknown.
cfg.buildDependenciesFromSource = true;
// Those freshly built modules are what loads (node-gyp-build and bindings
// prefer build/Release). Leave out the prebuilt binaries for other platforms
// and the rebuild cache, so the app only ships what it runs.
need(Array.isArray(cfg.files), "files missing");
for (const pattern of ["!**/node_modules/*/prebuilds/**", "!**/node_modules/*/bin/**/*.node"]) {
  if (!cfg.files.includes(pattern)) cfg.files.push(pattern);
}
// The official app updates from project-slippi/slippi-launcher. This build
// must never pick that up, so point the update metadata at this repo.
cfg.publish = { provider: "github", owner: "lolmuele", repo: "slippi-launcher-legacy-macos" };
fs.writeFileSync(file, JSON.stringify(cfg, null, 2) + "\n");
console.log("  mac =", JSON.stringify({ min: cfg.mac.minimumSystemVersion, target: cfg.mac.target }));
EOF

# Notarization is skipped unless SLIPPI_ENABLE_SIGNING is set; make sure the
# guard is still there.
grep -q 'process.env.SLIPPI_ENABLE_SIGNING' .erb/scripts/notarize.js || {
  echo "ERROR: .erb/scripts/notarize.js lost its SLIPPI_ENABLE_SIGNING guard" >&2
  exit 1
}

# --- 8. Self-update: point at this repo's releases, never auto-install ------
echo "==> self-update"
cp "$FILES/legacy_update_check.ts" src/main/legacy_update_check.ts
replace src/main/setup.ts \
'import { getAppBootstrap } from "./bootstrap";' \
'import { getAppBootstrap } from "./bootstrap";
import { checkForLegacyUpdate } from "./legacy_update_check";'
replace src/main/setup.ts \
'  ipc_checkForUpdate.main!.handle(async () => {
    const result = await autoUpdater.checkForUpdatesAndNotify();' \
'  ipc_checkForUpdate.main!.handle(async () => {
    if (process.platform === "darwin") {
      return await checkForLegacyUpdate();
    }
    const result = await autoUpdater.checkForUpdatesAndNotify();'

# --- Dolphin: download this repo's macOS 10.13 rebuild ----------------------
echo "==> Dolphin download URL"
cp "$FILES/legacy_dolphin_url.ts" src/dolphin/install/legacy_dolphin_url.ts
replace src/dolphin/install/fetch_latest_version.ts \
'import type { DolphinLaunchType } from "../types";' \
'import type { DolphinLaunchType } from "../types";
import { legacyMacDolphinUrl } from "./legacy_dolphin_url";'
replace src/dolphin/install/fetch_latest_version.ts \
'      darwin: res.data.getLatestDolphin.macDownloadUrl,' \
'      darwin: legacyMacDolphinUrl(
        dolphinType,
        res.data.getLatestDolphin.version,
        res.data.getLatestDolphin.macDownloadUrl,
      ),'

# --- Electron 26 API fixes ---------------------------------------------------
# webUtils.getPathForFile was added in Electron 29. In Electron 26 the File
# object from a drag-and-drop still carries its absolute path as File.path.
echo "==> Electron 26 API fixes"
replace src/main/preload.ts \
'import { contextBridge, ipcRenderer, shell, webUtils } from "electron";' \
'import { contextBridge, ipcRenderer, shell } from "electron";'
replace src/main/preload.ts \
'      return webUtils.getPathForFile(file);' \
'      return (file as File & { path: string }).path;'

# --- Polyfills for JS built-ins newer than Chromium 116 / Node 18 -----------
echo "==> polyfills"
cp "$FILES/legacy_polyfills.ts" src/legacy_polyfills.ts
replace src/main/main.ts \
'import { delay } from "@common/delay";' \
'import "../legacy_polyfills";
import { delay } from "@common/delay";'
replace src/renderer/index.tsx \
'import "@/styles/styles.scss";' \
'import "../legacy_polyfills";
import "@/styles/styles.scss";'

echo "==> Done."
