# Changelog

All notable changes to Opticon. Versions follow `CFBundleShortVersionString`; every build also gets a
timestamp build number (`CFBundleVersion`).

## 0.4.5 — 2026-11-11

- **Battery optimization** setting: on battery, text is read as usual, the quick way, or not until there's power.
- The menu bar says "Not recording" and why. Recording pauses when the disk is almost full.
- **Name speakers** in the transcript; **Refine Transcript** has an agent clean it up and summarize.
- Delete the oldest recordings with a slider.
- Frames keep their time zone; Playback shows the time there when it differs.
- The page's address on a browser frame is clickable. Copy Video shows progress.
- Settings › Storage charts the last 30 days.
- Fixed: a bookmark sometimes opened on another frame; dragging the timeline across midnight jumped.

## 0.4.4 — 2026-11-10

- **Speaker changes:** a new caption line where the voice changes, colored by speaker.
- Apple's newer speech model (macOS 26+), with a language picker in Settings.
- Caption meeting audio is out of beta.
- Agents: Codex and Claude Code are found inside their desktop apps.

## 0.4.3 — 2026-11-10

- **Several displays:** the one being worked on is captured, each with its own video.
- Meeting captions hear you during FaceTime and other voice-processing calls.
- Agents can look up earlier questions and answers.
- System audio captions are out of beta.

## 0.4.2 — 2026-11-09

- The history's globe keeps turning the way it was going.

## 0.4.1 — 2026-11-08

- A click in Playback shows a hint: esc to exit, drag to select a region.
- The history's globe turns smoothly and draws empires and cultures at their real extent.

## 0.4.0 — 2026-11-08

- **Automatic updates**, downloaded in the background.
- Search, select, copy and export video in the history of the universe.
- ⌘C, ⇧⌘C, ⌘S and ⌘B work with the search field focused.
- Fixed: a crash on opening Playback.

## 0.3.0 — 2026-11-07

- **New timeline:** full width, a fixed playhead, inactive stretches collapsed, pinch to zoom out to a week.
- **The history of the universe:** scroll back past your first recording.
- `opticon://` links open Playback at a moment.
- Private browser windows pause recording only while visible.

## 0.2.0 — 2026-11-06

- **Ask Claude or Codex** from Playback's search bar, with suggested questions.
- **Claude Desktop connector** for search, frames and read-only SQL.
- Pinch out for an overview of every day.
- **Excluded folders:** recording pauses while Finder shows one.
- Redaction also covers emails, phone numbers, addresses and long random tokens.
- Saves the front window's document, position and size, and every app switch.

## 0.1.0 — 2026-11-05

The first release: a menu bar app for macOS 14+ that screenshots your screen every few seconds into video,
reads the text on it, and lets you search and scrub back through it.

- **Recording:** HEVC timelapse segments with the app, window title, URL and mouse input for each frame.
- **Search:** on-device OCR, stored in SQLite full-text search.
- **Captions** from system and meeting audio, transcribed on device, with echo cancellation.
- **Playback:** ⌘⇧ + scroll opens it; search, calendar, video clips and bookmarks.
- **Privacy:** pauses for private browsing; never records password managers, chosen apps and websites.
- Delete any time range, with retention. An agent skill for Claude Code and Codex. Guided setup.

## Before 0.1.0

Day by day, from Opticon's own recordings (there are no commits before the night of Nov 4).

### 2026-11-04: day one

Started at 2:05 PM as "a minimal version of Dayflow"; first commit at 11:44 PM.

- **Afternoon:** a menu bar app that screenshots into HEVC video and pauses for private Chrome windows, with a
  setup wizard, a timed pause, and a full-screen "rewind" view opened by scrolling.
- On-device OCR into SQLite with search in the rewind view; delete parts of recordings; no recording while
  the view is open.
- The timeline spans whole days, colored by app or website, with indexing progress.
- **Evening:** each line of text stored once with the stretches it was on screen, not once per frame.
- Drag to select a region, then Copy Text or Copy Image. Bookmarks, and a Bookmarks window.
- 1Password and Photos' hidden albums left out; fast OCR on battery, redone on power; inactive stretches
  compacted; apps' own text through Accessibility preferred over OCR.
- **Night:** "rewind" renamed Playback; the agent skill; Developer ID signing and a notarized build.

### 2026-11-02 and 2026-11-03

No development. Trying existing screen recorders; Opticon's history for these days was imported from
Dayflow's recordings on Nov 4 (a one-time import, removed the same evening).
