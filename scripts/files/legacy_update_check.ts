// Added by slippi-launcher-legacy-macos (unofficial build for macOS 10.13–10.15).
//
// The official self-updater would replace this build with the official one,
// which needs macOS 11. Instead, check this repo's releases and point the user
// at the download page. Nothing is downloaded or installed automatically.
import { app, dialog, shell } from "electron";
import log from "electron-log";
import { coerce, gt } from "semver";

const OWNER = "lolmuele";
const REPO = "slippi-launcher-legacy-macos";
const RELEASES_URL = `https://github.com/${OWNER}/${REPO}/releases/latest`;
// "latest" is always a Launcher release (vX.Y.Z-legacy); the repo's Dolphin
// releases are published with --latest=false.
const LATEST_API = `https://api.github.com/repos/${OWNER}/${REPO}/releases/latest`;

let dialogOpen = false;

export async function checkForLegacyUpdate(): Promise<{ updateAvailable: boolean }> {
  try {
    const res = await fetch(LATEST_API, { headers: { Accept: "application/vnd.github+json" } });
    if (!res.ok) {
      throw new Error(`GitHub returned ${res.status}`);
    }
    const release = (await res.json()) as { tag_name: string };
    if (!/^v\d+\.\d+\.\d+-legacy$/.test(release.tag_name)) {
      return { updateAvailable: false };
    }
    const latest = coerce(release.tag_name)?.version;
    const current = app.getVersion();
    if (!latest || !gt(latest, current)) {
      return { updateAvailable: false };
    }

    log.info(`Legacy macOS build ${latest} is available (running ${current})`);
    if (!dialogOpen) {
      dialogOpen = true;
      // Don't await: the startup check must not wait for the user to click.
      dialog
        .showMessageBox({
          type: "info",
          message: `Slippi Launcher ${latest} is available`,
          detail:
            "Download the new version of this macOS 10.13–10.15 build and install it the same way as before. " +
            "Your settings and replays are kept.\n\n" +
            "Don't install the official update from slippi.gg: it needs macOS 11 or later.",
          buttons: ["Open download page", "Later"],
          defaultId: 0,
          cancelId: 1,
        })
        .then(({ response }) => (response === 0 ? shell.openExternal(RELEASES_URL) : undefined))
        .catch(log.warn)
        .finally(() => {
          dialogOpen = false;
        });
    }
    return { updateAvailable: true };
  } catch (err) {
    log.warn("Legacy update check failed:", err);
    return { updateAvailable: false };
  }
}
