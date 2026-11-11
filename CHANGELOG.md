# Changelog

All notable changes to Opticon. Versions follow `CFBundleShortVersionString`; every build also gets a
timestamp build number (`CFBundleVersion`).

## 0.4.5 — 2026-11-11

Lighter on the battery, speakers with names, and a recorder that says when something is wrong.

- **Battery optimization** (Settings › General): on battery, text is read as usual, the quick way, or not
  until there's power. The privacy checks cost about half as much.
- **Problems are shown:** the menu bar says "Not recording" and why. Recording pauses when the disk is
  almost full, and setup says whether the disk has room.
- **Name speakers** by clicking a line's name in the transcript; the same voice takes the name on other lines
  and other days. **Refine Transcript** has an agent clean up the text, name the speakers and summarize.
- **Delete the oldest recordings** with a slider that says the space freed.
- Frames keep their time zone; Playback adds the time there, e.g. "(3:00 PM in New York)", when it differs.
- Playback: the page's address on a browser frame is clickable; Copy Video shows progress and can be
  cancelled; opens faster, without a zoom.
- Settings › Storage: a chart of the last 30 days.
- A browser window opened beside a private one is checked before anything is recorded. Opticon's own
  windows are never captured.
- Fixed: opening a bookmark sometimes didn't show its frame; dragging the timeline across midnight jumped.

## 0.4.4 — 2026-11-10

Better speech recognition, and captions that know when the speaker changes.

- **Speaker changes:** a new caption line where the voice changes, with a speaker number that's kept across
  relaunches. Captions are colored by speaker.
- **Apple's newer speech model** (macOS 26+) where it supports the language, downloaded automatically.
  Settings › Speech recognition has a language picker and each engine's status.
- Caption meeting audio is out of beta.
- Transcript lines can be selected and copied. ⌘K opens bookmarks.
- Agents: Codex is found inside the ChatGPT/Codex app and Claude Code inside the Claude desktop app; tools
  installed through nvm, fnm, asdf, mise or pnpm are found; a hint when Claude Code isn't signed in.
- Settings: Suggested questions moves to the Playback tab.

## 0.4.3 — 2026-11-10

Several displays, and your own voice in FaceTime calls.

- **Several displays:** the one being worked on is captured, each with its own video, and every frame records
  its display. ⌘⇧-scroll drives Playback from any display. Upright displays are no longer saved too small.
- **Meeting captions hear you** during FaceTime and other calls that use Apple's voice processing.
- Search keeps recordings and the history of the universe apart.
- Agents can look up earlier questions and answers.
- Setup takes a test screenshot so macOS asks for screen capture then, and estimates storage from measured use.
- System audio captions are out of beta.
- Fixed: swiping back while Playback opened landed at the first recording.

## 0.4.2 — 2026-11-09

- The history's globe keeps turning the way it was going instead of reversing.

## 0.4.1 — 2026-11-08

- Playback: a click shows "esc to exit · Drag to select a region" by the pointer; the welcome card explains
  dragging to select.
- The history's globe holds still while you look, turns smoothly between events, and draws empires, faiths
  and cultures at their real extent.

## 0.4.0 — 2026-11-08

Automatic updates, and the history before your first recording works like a recording.

- **Updates** download in the background; "Restart to Update" appears in the menu, or it installs on quit.
- **The history is searchable:** search, select and copy in it, and shift-drag a range to save or copy as video.
- Copy Video (⌘C with a time range) puts the video on the clipboard when it's ready.
- ⌘C, ⇧⌘C, ⌘S and ⌘B work with the search field focused. Scrolling up moves forward in time.
- Search: Return on a highlighted result puts the list away; otherwise it asks the agent.
- No emoji palette, completions or Writing Tools over the search bar.
- Fixed: a crash on opening Playback.

## 0.3.0 — 2026-11-07

A new timeline, and the history of everything before your first recording.

### Playback

- **New timeline:** full width along the bottom, a fixed playhead with the day sliding under it, inactive
  stretches and gaps collapsed, and pinch to zoom out to a week.
- **The history of the universe:** scroll back past your first recording, from the Big Bang to the web.
- **Links to a moment:** `opticon://playback?t=…` opens Playback there, optionally with a region selected.
  Agents cite moments with them.
- A dark vignette around the screen's edge.

### Agents

- The menu bar shows a dot while agents are answering, and their questions in the menu.
- Transcripts from an agent name their speakers, from voices and what was on screen.
- Chart colors match the timeline's. Codex falls back to another model when its default isn't available.

### Privacy

- Private browser windows pause recording only while visible; covered or minimized ones are left out of the
  frame instead.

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
