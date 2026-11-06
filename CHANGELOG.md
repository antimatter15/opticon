# Changelog

All notable changes to Opticon. Versions follow `CFBundleShortVersionString`; every build also gets a
timestamp build number (`CFBundleVersion`).

## Unreleased

- **Signal disappearing messages (beta):** a never-record entry that pauses recording while Signal shows a chat
  with disappearing messages on, or a message sent while they were. Off by default.

## 0.2.0 — 2026-11-06

Ask questions about your screen history: from Playback, from Claude Desktop, or with one-click suggestions.

### Ask an agent

- **Ask Claude / Codex** from Playback's search bar. Progress shows in cards beside it; answers include text,
  clickable thumbnails and crops, and charts. Answers can be copied, collapsed, and are saved across restarts.
- **Suggested questions** above the search bar: transcribe a recent meeting, summarize the day (evenings) or a
  weekly time report (Friday afternoons). Can be turned off.
- **Claude Desktop connector:** an MCP server for search, frames and read-only SQL, installed from Settings.
- A notification when an answer is ready. Agents run in `<storage>/Agents`, without your terminal hooks.

### Playback

- **Activity overview:** pinch out to see every day as a grid; click a day to go there.
- App icons on search results; simpler search bar; indexing progress on the timeline.
- Transcript lines from the same speaker merge; clicked lines stay selected.
- Close button at the far left; opens with a fade in place.

### Recording

- Saves the front window's open document, its position and size, and every app switch.

### Privacy

- Exclusions (apps, websites, password managers, private albums, the Trash) pause recording while on screen.
- **Excluded folders:** recording pauses while Finder shows one.
- Redaction now also covers emails, phone numbers, addresses, IP addresses and labeled ID numbers, plus any long
  random-looking token.
- Deleting recordings also deletes app switches and agent answers about that time.

### Settings

- Settings is split into tabs; setup's Agents step matches it. Keep raw audio is out of beta.

### Other

- Disk image has Opticon's icon.

## 0.1.0 — 2026-11-05

The first release: a menu bar app for macOS 14+ that screenshots your screen every 1–30 seconds into HEVC video,
indexes the text on it, and lets you search and scrub back through it.

### Recording

- Periodic ScreenCaptureKit screenshots of the display under the mouse, saved as 15 fps timelapse segments in
  `<folder>/<yyyy-MM-dd>/<HH-mm-ss>.mp4`, with capture times in SQLite and a keyframe every 60 frames.
- **Context per frame:** front app and bundle ID, window title, browser URL and every visible window, all searchable.
- **Mouse input** per frame: movement, clicks (with what was clicked, via Accessibility; never password fields),
  drags and scrolling. The keyboard is never recorded.
- **Pause menu:** 30 minutes, 1 hour or indefinitely; until plugged in (on battery); until the Mac next sleeps.
- **Inactive stretches** of 2+ minutes are compacted to their first and last frames.

### Search

- On-device OCR (Apple Vision), re-reading only the 64 px tiles that changed, plus the front app's exact text via
  Accessibility to correct OCR.
- Each distinct line is stored once in SQLite FTS5 with the stretches of time and position it was on screen; search
  requires all words on screen together and shows previews.
- **Battery-aware OCR:** fast recognition on battery, re-read at full quality on power.

### Audio captions

- **Captions** from system audio (a Core Audio tap) and meeting audio (the microphone while another app records),
  transcribed on device, shown in Playback, searchable, with a transcript card. Off by default; an optional setup step.
- **Echo cancellation** for meeting audio (WebRTC AEC3, built from pinned sources), so the other side of a call isn't
  transcribed twice.
- **Speaker fingerprints** (WeSpeaker ResNet34-LM, Core ML) per caption line, for telling voices apart.
- **Keep raw audio** (beta, for testing, off by default): lossless files in the storage folder's `Audio/`.

### Playback

- ⌘⇧ + scroll opens a full-screen view; scroll, arrow keys or drag the timeline. Recording pauses while it's open.
- **Search** with matches boxed on the frame and ticked on the timeline, caption results, and bookmarked matches
  first; the timeline tucks away (with a nub) when a match is under it. The search bar can be dragged.
- **Calendar** on the date, shaded by activity; local-time hour marks.
- **Video clips:** shift-drag the timeline to pick a range, then Save Video / Copy Video for the whole screen or a
  selected region.
- **Bookmarks:** drag a region and press ⌘B (copies are bookmarked too); outlined on the frame with Copy Text /
  Copy Image, flags on the timeline, and a Bookmarks window.

### Privacy

- Pauses while a private browsing window is open (Chrome, Safari, Firefox, Brave, Edge, Arc, Zen).
- Never records password managers, chosen apps and websites (their windows are left out of the frame), Photos'
  Hidden / Recently Deleted albums or the Trash. Fails closed when a check can't be made.
- **Redaction (beta, off by default):** API keys and tokens; card numbers, US SSNs and IBANs.

### Deleting and storage

- Delete any time range (partly covered segments are re-encoded), Delete Recent in the tray, Delete All, and
  retention. Rewrites are journaled for crash recovery; deleted text is overwritten in the database.

### Agents and setup

- **Agent skill** for Claude Code and Codex: folder layout, schema, query recipes (including meeting transcripts and
  grouping speakers), and pulling frames with ffmpeg.
- Setup wizard with guided permissions, launch at login, and Developer ID signed, notarized builds.
