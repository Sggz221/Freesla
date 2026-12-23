<p align="center">
  <img src="Design/Freesla-logo-app.png" alt="Freesla app icon" width="128">
</p>

<h1 align="center">Freesla</h1>

<p align="center">A native dynamic island for the MacBook notch.</p>

<p align="center"><strong>🌐 <a href="https://freeslaweb.xyz">freeslaweb.xyz</a></strong>: download it and try the interactive demo.</p>

## Features

- **Island over the notch**: expands with a spring animation **when clicked** (hovering does not open it) and collapses when you move the pointer away. It is black (#000000), like the physical notch. When expanded, a thin strip along the bottom blends into the system glass (`glassEffect`, tinted to keep content readable; can be disabled in Settings), while a subtle reflection outlines the island. The **lock** in the top-right corner keeps it open when you move the pointer away.
- **Categories**: the expanded island is organized into *Music*, *Files*, *Tools*, *System*, and *Agents*, with an icon bar on the left to switch between them. It remembers your last selection and switches to the relevant category when you drop a file (*Files*) or the timer ends (*Tools*).
- **Notch-sized when collapsed**: when there is nothing to show, the collapsed island is exactly the same width as the notch (it does not stick out at the sides or cover app menus). It only widens into “ears” when music is playing or an agent is working or has finished.
- **Displays without a notch**: the system clock (using macOS’s 12- or 24-hour format) is centered in the island, with tall, bold, translucent digits in the style of the Lock Screen clock.
- **Full screen**: when a video, presentation, game, or app is full screen on the island’s display, the island hides. A coding agent’s permission request still shows it (and it hides again once answered), as does the global shortcut. On displays with a notch, macOS keeps a black band at the top in full-screen apps, so the island may still appear there.
- **Music** (TIDAL or any player): a small album cover and animated bars appear in the notch (the bars are still when paused; the ear disappears only when there is no player). In the *Music* category, you get a large cover, a progress bar you can click or drag to seek, ±10-second controls, pause, next, and restart (double-click to go to the previous track).
- **Coding agents (Claude Code and Codex CLI)**: the agent’s logo with a ring showing usage of its shortest usage window (5 hours on paid plans); notifications when each task finishes or needs your attention (an orange dot that disappears when you respond). If several sessions are active at once (from one or both agents), the notch shows up to two of them, most urgent first, with “+N” for the rest; the expanded header lists them with their project. The *Agents* category has a *Sessions* tab with all recent sessions and their status, plus a tab for each agent with its plan, the usage limits of that plan under their real names (5-hour and weekly on paid plans; the free Codex plan has a single 30-day window), session tokens, tokens per second and tokens per day. Claude Code is not available on Claude’s free plan; when signed in with an API key there are no limits to show, but token counts still appear. Connect each agent with one click in Settings → *Coding agents* (see [Requirements and setup](#requirements-and-setup)).
- **System**: real-time charts (gradient lines, last minute) for CPU, GPU, memory, and network, along with chip, cores, RAM, macOS version, and uptime. On a MacBook, a battery row adds the time remaining (or until fully charged), current power in watts, battery health, and cycle count. It samples every second while the island is open and every 5 seconds while closed, so history is ready when you open it; sampling pauses while the display is off. You can turn monitoring off in Settings; when disabled, it collects no data.
- **Shelf**: drop files onto the island (it expands automatically while dragging) and drag them out to retrieve them.
- **Agent permissions from the island**: when Claude Code or Codex requests permission, the island opens with the agent, the command, file, or URL it wants to use, and buttons for *Allow*, *Always Allow* (Claude Code only, and only when it suggests a specific rule; it never broadens permissions generically), *Deny*, and *In Terminal*. Enable this per agent in Settings → *Coding agents* → *Answer permission requests from the island*. This adds a `PermissionRequest` hook to its configuration (and backs up the original file); restart open sessions for the change to take effect. If Freesla is not running, you do not respond in time (30 seconds by default), or you choose *In Terminal*, the agent asks in the terminal as usual.
  User questions and plan approvals (`AskUserQuestion`, `ExitPlanMode`) are never handled here. Claude Code limitations: in **auto mode**, the classifier decides on its own and the hook does not run (you will only see requests in normal/manual mode or when auto mode does not approve something). In non-interactive sessions (`claude -p`), there is no terminal in which to respond, so *In Terminal* is equivalent to denying the request. If you respond in the terminal while the island is waiting, the request disappears as soon as the agent proceeds (this requires the status integration).
- **AirDrop**: there is an AirDrop target next to the shelf. Drop files onto it (or drag them from the shelf) to open the system AirDrop picker and choose a device. One click sends the entire shelf, and each shelf item has a *Send with AirDrop* command in its context menu. macOS does not allow choosing a recipient programmatically, so the system picker is used.
- **Clipboard**: a history of the last 10 copied text items, in a tab in the *Files* category (next to the shelf). Click an item to copy it again. The history is kept in memory only, and copies marked by password managers are ignored.
- **Battery**: shown only while the island is expanded. When the battery drops below the threshold (20% by default, and again at half that level) while unplugged, the island opens automatically for 10 seconds with a red warning.
- **Bluetooth device batteries**: up to two devices (the ones with the lowest charge) appear next to the Mac’s battery, with an icon and percentage. The tooltip shows the name and, for AirPods, left/right/case levels. Battery data comes from the standard BLE battery service (CoreBluetooth; macOS asks for Bluetooth permission the first time), the IOKit registry (keyboards, mice, controllers), `system_profiler` (AirPods), and, for **Nothing / CMF headphones**, their own RFCOMM protocol (the one used by the Nothing X app; it opens the channel, requests the battery level, and closes it, so it does not block Nothing X). A device will not appear if none of these sources provides its battery level, and it disappears when it disconnects. Warnings also appear for 20% and 10% (the island stays open for 10 seconds).
- **Timer / Pomodoro**: in the *Tools* category. Includes focus and break presets, custom durations, pause, +1 minute, and cancel. When the island is collapsed, the countdown appears in the left ear (next to the music bars if something is playing). When the timer ends, the island opens automatically and plays a sound.
- **Keep awake**: in the *Tools* category (and in the menu bar menu), keep the Mac from going to sleep for 30 minutes, 1 hour, or until you turn it off. With *With agents* on, it also stays awake while a coding agent is working (this needs the agent’s status integration). It turns off when the battery is low. The display can still turn off, and closing the lid still puts the Mac to sleep.
- **Welcome window**: the first time you open Freesla, a short window explains how to open the island, offers to connect the coding agents installed on your Mac, and to open Freesla at login. You can open it again from Settings → *Show welcome*.
- **Settings** (menu bar icon → *Settings…*, ⌘,): choose which modules to show, set the low-battery threshold and how long alerts keep the island open, configure clipboard history size and timer durations, enable launch at login and automatic updates, and change the global shortcut.
- **Automatic updates** (from version 0.7): Freesla checks for new versions with [Sparkle](https://sparkle-project.org) every time it starts and once a day, and offers to download and install them (it only shows something when there is a new version). Menu bar icon → *Freesla <version>* → *Check for Updates…* checks right away and explains clearly what went wrong if it fails (no connection, feed unavailable, invalid signature…). Each update is signed (EdDSA) and verified before installing.
- **Global shortcut** (⌃⌥N by default, configurable): expands or collapses the island from the keyboard (it stays open until you press the shortcut again or move the pointer over it and away). It is also available in the menu bar menu.
- **Menu bar icon**: the Freesla logo (a *template* image that adapts to light and dark mode). The menu lets you refresh agent usage, empty the shelf, enable launch at login, and quit; the *Freesla <version>* submenu has *Check for Updates…* and *Uninstall Freesla…*. For reliable launch at login, install the app in `/Applications` and enable it there.

- **Languages**: English and Spanish (neutral Spanish for Spain and Latin America, using each region’s macOS terms, such as *Ajustes* or *Configuración*). Freesla follows your Mac’s language; any other language shows English. To change it for Freesla only: *System Settings → General → Language & Region → Applications*.

> **Status: pre-release (0.x).** The app is still under development; features may change and bugs may occur.

## Installation

### Option 1: Download a release

1. Download `Freesla-0.9.0.dmg` from [Releases](https://github.com/Sggz221/Freesla/releases) and open it.
2. Drag `Freesla` to the `Applications` folder in the window (required for reliable launch at login).
3. The app is signed with a development certificate but **not notarized**, so macOS will block it the first time. Remove the quarantine attribute and open it:

   ```sh
   xattr -dr com.apple.quarantine /Applications/Freesla.app
   open /Applications/Freesla.app
   ```

   (Alternatively, try to open it, then choose *System Settings → Privacy & Security → Open Anyway*.)
4. The welcome window lets you connect your coding agents and enable **Open at Login** (both can be changed later in Settings; see [Requirements and setup](#requirements-and-setup)).

You only need to do this once: from version 0.7, Freesla updates itself, and updates do not need the `xattr` step.

### Option 2: Build from source

```sh
git clone https://github.com/Sggz221/Freesla.git
cd Freesla
open Freesla.xcodeproj
```

In Xcode, select your team in *Signing & Capabilities* (a free Apple ID works) and press ⌘R. To build a standalone app:
`xcodebuild -scheme Freesla -configuration Release -derivedDataPath build build` places `Freesla.app` in
`build/Build/Products/Release/`.

To create the `.dmg` installer (requires `brew install create-dmg`; the first time, macOS asks for Automation permission so Terminal can control Finder), run `./scripts/make-dmg.sh`. It creates `build/Freesla-<version>.dmg`.

### Uninstall

Use **Uninstall Freesla…** in the menu bar menu (*Freesla <version>* submenu) or in Settings. After you confirm, it removes Freesla’s hooks from
Claude Code and Codex (leaving the rest of their configuration untouched), disables *Open at Login*, deletes its data
and preferences, moves the app to the Trash, and quits.

Deleting the app is not enough on its own: its hooks would stay in your agents’ configuration. If you already deleted it,
or you are on a version before 0.7, do it by hand:

1. In `~/.claude/settings.json` and `~/.codex/hooks.json`, delete the hook entries whose command mentions `Freesla`
   (or restore `<file>.freesla-backup` if you have not changed anything else since installing Freesla).
2. Delete `~/Library/Application Support/Freesla` and `~/Library/Caches/com.sggz221.Freesla`, and run
   `defaults delete com.sggz221.Freesla`.
3. Remove Freesla from *System Settings → General → Login Items* if it is still there.

## Requirements and setup

- macOS 26+. The App Sandbox is disabled (the app needs to read `~/.claude`, access Keychain, and launch `/usr/bin/perl`).
- **Code signing**: the project’s `DEVELOPMENT_TEAM` belongs to the author; select your own team in Signing & Capabilities (a free Apple ID works).
- **Music**: uses [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3), already built in `Freesla/Resources/MediaRemoteAdapter/`. To rebuild it, run `./scripts/build-mediaremote-adapter.sh`.
  `seek` positions are in microseconds, and TIDAL ignores `seek 0` (so “restart” requests 1 µs).
- **Claude usage**: reads the Claude Code token from Keychain (`Claude Code-credentials`) and queries the same endpoint as `/usage`. You must be signed in to Claude Code.
- **Codex usage**: there is no documented API. Everything comes from its session files (`~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`): limits and plan from the latest `rate_limits`, and token counts from the `token_usage_record` line of each response. Limits only update when you use Codex.
- **Coding agents**: in Settings → *Coding agents*, each agent has two switches:
  - *Show its status in the island*: adds hooks (`UserPromptSubmit`, `Stop`, `PostToolUse` and, depending on the agent, `Notification` or `PermissionRequest` and `SessionEnd`) that run `~/Library/Application Support/Freesla/hooks/agent-event.sh <agent>`. The script writes each event to `agent-events/`, with the agent name prefixed to the filename.
  - *Answer its permission requests from the island*: adds the `PermissionRequest` hook with `permission-hook.sh <agent>`.

  Claude Code reads these from `~/.claude/settings.json`, and Codex from `~/.codex/hooks.json` (same format). The first time, a copy of the file is saved as `<file>.freesla-backup`, and only the `hooks` key is changed. Restart open sessions after changing these settings. **Codex** does not run new hooks until you approve them: open Codex, enter `/hooks`, and approve Freesla’s hooks (once; the commands do not change between Freesla versions). Status hooks added manually in previous versions continue to work; the switch replaces them with the new hooks.

## Project structure

```
Freesla/
  App/        entry point and AppDelegate (creates services and panel, tracks the pointer)
  Island/     SwiftUI island views (Categories/: one view per expanded island category)
  Panel/      NotchPanel (floating window over the notch) and screen utilities
  Services/   music, Claude usage, agent events, shelf, system monitor…
  Settings/   settings and welcome windows
FreeslaTests/ unit tests (Swift Testing): xcodebuild test -scheme Freesla -destination 'platform=macOS'
scripts/      app icon, background, .dmg installer, and update feed (appcast)
appcast.xml   update feed read by installed copies (generated on each release)
Design/       original logos (black and white)
```

## Credits

- The Nothing / CMF RFCOMM protocol was reimplemented based on reverse-engineering documentation from
  [BudsLink](https://github.com/maniacx/BudsLink), [ear-web](https://github.com/radiance-project/ear-web), and [earctl](https://github.com/DaanHessen/earctl).
