# Changelog

All notable changes to Opticon. Versions follow `CFBundleShortVersionString`; every build also gets a
timestamp build number (`CFBundleVersion`).

## 0.2.0 — 2026-11-06

Everything since 0.1.0 was cut the afternoon before: 46 commits. Builds made in between still said 0.1.0, so some
of this already reached people who got those builds.

Opticon went from a screen recorder you search to one you can **ask questions about your screen history**: from
Playback's search bar (through Claude Code or Codex), from Claude Desktop, or via one-click suggested questions. It
also saves more **context per frame**, and **privacy** exclusions now pause recording and cover more.

### Ask an agent from Playback

- **Ask Claude / Ask Codex** in the search bar (if `claude` or `codex` is installed). Return or the button sends the
  question; the chevron picks the agent. The agent runs in its command-line JSON mode with the Opticon skill as
  instructions, starting in `<storage>/Agents`, and its output can include text, moments, crops and charts.
- **Task cards** to the right of the search bar show the question, live steps (thinking, commands, files read) and
  elapsed time. Questions queue and run one at a time; × stops or dismisses.
- **Answers** render Markdown, clickable thumbnails of moments (jump there) and crops (select that region), bar
  charts and pie charts. Cards collapse and expand with a spring animation (click anywhere on a collapsed card), have
  a copy button (plain text, Markdown kept), and the question is selectable once expanded.
- Collapsed answers stay with **the day they were asked**; expanded ones show on every day.
- Answers are **saved in `opticon.sqlite`** and come back after a restart.
- A **notification** when an answer is ready (click to open Playback).
- Agents run **without your terminal hooks** (Claude Code's hooks and Codex's `notify`), so Opticon never prompts to
  control your terminal app. Claude Code may only use `sqlite3`, `ffmpeg`, `python3` and file reading; Codex's
  sandbox only lets it write in `Agents/`, not the recordings or database.

### Suggested questions

- Pills centered above the empty search bar (at most two):
  - **Transcribe recent meeting:** a meeting app used for more than 5 minutes in the last 6 hours, with captions on.
    Covers Zoom, Webex, Teams, FaceTime, GoTo, Skype, RingCentral and Google Meet / Zoom / Webex / Teams / Whereby in a
    browser.
  - **Weekly time report:** Friday afternoons.
  - **Summarize my day:** other evenings, after a day with some recording.
- Each hides once asked (per meeting, day or week). Settings › Agents › Suggested questions turns them off.

### Claude Desktop connector (MCP)

- `Opticon --mcp` runs a local MCP server over stdio, read-only, with tools to **search** the screen history, **see a
  frame** (optionally cropped) as an image, run one **read-only SQL** query, and read the **guide**.
- Settings › Agents › Claude Desktop installs it into `claude_desktop_config.json` (other entries kept, the previous
  file backed up), with a Restart Claude button. Available in Desktop's Chat tab.

### Playback

- **Activity overview:** pinch out for every day as a grid (a column per week, months labeled), shaded by recorded
  time; click a day to go there.
- **Search results** show the app's icon instead of its name; "No matches" appears where results go; no result
  count or "Keep typing…"; the bar clears after asking an agent.
- Indexing progress moved from the search bar to the timeline (in place of "x minutes ago").
- **Transcript card:** consecutive lines from the same speaker merge into one (voice match, short pauses, up to
  60 s), and clicking a line keeps it selected.
- The close button is at the far left. Playback fades in where it is when it opens (it used to grow out to the
  corners), and captions sit above the suggestion pills.

### Recording and what's saved

- **Open document** path of the front window (Xcode, Pages, Preview, TextEdit and many editors).
- **Front window position and size** on every frame.
- **Every app switch** at the moment it happens (`app_switches`), for exact time per app.

### Privacy

- **Exclusions pause recording** while they're on screen, instead of leaving windows out of the frame: excluded apps,
  password managers, excluded websites, Photos' Hidden / Recently Deleted albums and the Trash. The menu bar says why
  ("Paused — Password manager on screen"); windows entirely covered by others don't count.
- **Never record folders:** while any Finder window shows an excluded folder (or one inside it), recording pauses
  ("Excluded folder open in Finder", without naming it).
- **Personal information redaction** now also covers email addresses, phone numbers, street addresses, public IP
  addresses, UK National Insurance numbers, and labeled dates of birth, passport / license, bank, tax, national ID,
  medical record and policy numbers (on top of cards, US SSNs and IBANs). Document paths are scrubbed too.
- **Token redaction** also catches long random-looking tokens (mixed letters and digits, high entropy), not just
  known key formats; commit hashes, UUIDs, identifiers, paths and URLs stay visible.
- **Deleting recordings** (Playback, tray, Delete All, retention) also deletes app switches and agent answers about
  that time; Delete All also removes the agents' scratch folder.

### Agent skill

- New recipes: exact time per app from app switches, open documents, cropping to the front window.
- The Codex row is labeled **ChatGPT + Codex** (the skill folder is shared).

### Settings and setup

- Settings is split into tabs: **General, Privacy, Audio, Storage, Playback, Agents, About**.
- **Keep raw audio** has its own section and is no longer marked beta.
- Setup's Agents step matches Settings (skills, Claude Desktop, suggested questions).

### Removed

- The screenpipe acknowledgement (no screenpipe code is included).

### Build

- The disk image and its volume have Opticon's icon.
- Render tests create their output folder (a fresh checkout's Playback render used to fail with a misleading error).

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
