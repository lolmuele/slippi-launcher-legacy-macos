# Slippi Launcher for older Macs (macOS 10.13–10.15)

**Download:** [Slippi-Launcher-Legacy-macOS.dmg](https://github.com/lolmuele/slippi-launcher-legacy-macos/releases/latest/download/Slippi-Launcher-Legacy-macOS.dmg)
(or browse the [Releases page](https://github.com/lolmuele/slippi-launcher-legacy-macos/releases))

This is an **unofficial** rebuild of Project Slippi's open-source
[Slippi Launcher](https://github.com/project-slippi/slippi-launcher) for Intel
Macs running macOS 10.13 High Sierra, 10.14 Mojave or 10.15 Catalina. The
official Launcher needs macOS 11 Big Sur or later. This build is **not
affiliated with or supported by Project Slippi**, so please don't ask them
for help with it. On macOS 11 or later, use the official download at
[slippi.gg](https://slippi.gg).

## Install

1. If an official Slippi Launcher is already installed, drag it to the Trash.
   Your replays, settings and Melee ISO location are kept in
   `~/Library/Application Support/Slippi Launcher` and stay put.
2. Open the DMG and drag **Slippi Launcher** to Applications.
3. The app isn't signed by Apple, so the first launch has to get past
   Gatekeeper: in Applications, **right-click Slippi Launcher → Open → Open**.
   If macOS says the app is "damaged", open Terminal and run this once:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/Slippi Launcher.app"
   ```

4. Log in, let the Launcher download Dolphin, choose your Melee 1.02 ISO,
   and play. In the Launcher's settings, **don't turn on the mainline Dolphin
   beta**: it needs macOS 11.

## Updating

When a new version is out, the Launcher tells you and offers to open this
page. New versions usually show up here within a day of the official release.
Download the DMG again and repeat steps 2–3. Your settings are kept.

Don't install the official update from slippi.gg: it needs macOS 11 and won't
open on your Mac. Dolphin updates inside the Launcher are fine.

## Good to know

* This build uses an older version of Electron (the framework the Launcher is
  built on), the last one that runs on High Sierra. That version **no longer
  gets security fixes**. That's acceptable for a game launcher that mostly
  talks to Slippi's own servers, but don't use the Launcher's built-in
  browser windows for anything else.
* If your Mac can upgrade to macOS 11 or later, the official Launcher is the
  better option. Many Macs from 2013 onward can, for free.

## How it's built

A GitHub Actions workflow checks for a new upstream Launcher release every
day, patches it to build with Electron 26, checks that every binary in the app
can load on macOS 10.13, launches it once on a test Mac, and publishes it
here. What's changed from upstream, and why, is in [NOTES.md](NOTES.md).
Each release includes the patched source code, as the GPL-3.0 license
requires.
