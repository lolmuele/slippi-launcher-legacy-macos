// Added by slippi-launcher-legacy-macos.
//
// The official Mac build of Slippi Dolphin bundles libraries built for
// macOS 14, so it won't start on macOS 10.13–10.15. This repo rebuilds the same
// version for old macOS (see .github/workflows/dolphin.yml); download that
// instead. Only stable Ishiiruka versions ("3.7.0") are rebuilt: anything
// else (the mainline beta) keeps the official URL.
import type { DolphinLaunchType } from "../types";

const RELEASES = "https://github.com/lolmuele/slippi-launcher-legacy-macos/releases/download";

export function legacyMacDolphinUrl(dolphinType: DolphinLaunchType, version: string, officialUrl: string): string {
  if (!/^\d+\.\d+\.\d+$/.test(version)) {
    return officialUrl;
  }
  return `${RELEASES}/dolphin-v${version}-legacy/Slippi-Dolphin-${version}-legacy-${dolphinType}-Mac.dmg`;
}
