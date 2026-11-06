# Changelog

All notable changes to Opticon. Versions follow `CFBundleShortVersionString`; every build also gets a
timestamp build number (`CFBundleVersion`).

## 0.2.0 — 2026-11-06

Everything since the first release, two days earlier: 49 commits. Builds made between the two releases still said
0.1.0, so some of this already reached people who got those builds.

Opticon went from a screen recorder with text search to one you can **ask questions about your screen history**:
from Playback's search bar (through Claude Code or Codex), from Claude Desktop, or via one-click suggested questions.
It also gained **audio captions** with speaker voice fingerprints, **video clips**, **mouse input**, more
**context per frame**, and broader **privacy** protections.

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

### Audio captions and meetings

- **Captions** from system audio (a Core Audio tap) and meeting audio (the microphone while another app records),
  transcribed on device, shown under Playback's search bar, searchable, with a transcript card. Off by default.
- **Echo cancellation** for meeting audio (WebRTC AEC3, built from pinned sources), so the other side of a call isn't
  transcribed twice.
- **Speaker fingerprints** (WeSpeaker ResNet34-LM, Core ML) per caption line, for telling voices apart.
- **Transcript card:** consecutive lines from the same speaker merge into one (voice match, short pauses, up to 60 s),
  and clicking a line keeps it selected.
- **Keep raw audio** (for testing, off by default): lossless files in the storage folder's `Audio/`.

### Playback

- **Video clips:** shift-drag the timeline to pick a range, then Save Video / Copy Video for the whole screen or a
  selected region, with the range's first and last frames shown on the timeline.
- **Activity overview:** pinch out for every day as a grid (a column per week, months labeled), shaded by recorded
  time; click a day to go there.
- **Calendar** on the date (hover), shaded by activity; timeline seeks stay on the shown day; local-time hour marks.
- **Search bar:** draggable (double-click to put back); app icons on results instead of names; "No matches" shown
  where results go; no result count or "Keep typing…"; clears after asking an agent.
- Bookmarked regions are outlined with Copy Text / Copy Image; matches inside bookmarks are listed first; the
  timeline tucks away (with a nub) when a match is under it.
- Indexing progress moved from the search bar to the timeline (in place of "x minutes ago").
- The close button is at the far left. Playback fades in where it is when it opens (it used to grow out to the
  corners), and captions sit above the suggestion pills.

### Recording and what's saved

- **Mouse input** per frame: movement, clicks (with what was clicked, via Accessibility; never password fields),
  drags and scrolling. The keyboard is never recorded.
- **Open document** path of the front window, **front window position and size** per frame, and **every app switch**
  at the moment it happens (`app_switches`), for exact time per app.
- Frame capture times live only in SQLite (no more `.frames` sidecars). A keyframe every 60 frames (about 23% smaller,
  same OCR accuracy).
- **Pause menu:** 30 minutes, 1 hour or indefinitely; until plugged in (on battery); until the Mac next sleeps.

### Privacy

- **Exclusions pause recording** while they're on screen, instead of leaving windows out of the frame: excluded apps,
  password managers, excluded websites, Photos' Hidden / Recently Deleted albums and the Trash. The menu bar says why
  ("Paused — Password manager on screen"); windows entirely covered by others don't count.
- **Never record folders:** while any Finder window shows an excluded folder (or one inside it), recording pauses
  ("Excluded folder open in Finder", without naming it).
- Fails closed: unreadable private-window checks count as private; without Accessibility, browser windows aren't
  recorded at all when websites are excluded; Opticon's own windows are never indexed.
- **Personal information redaction** now also covers email addresses, phone numbers, street addresses, public IP
  addresses, UK National Insurance numbers, and labeled dates of birth, passport / license, bank, tax, national ID,
  medical record and policy numbers (on top of cards, US SSNs and IBANs). Document paths are scrubbed too.
- **Token redaction** also catches long random-looking tokens (mixed letters and digits, high entropy), not just
  known key formats; commit hashes, UUIDs, identifiers, paths and URLs stay visible.
- **Deleting recordings** (Playback, tray, Delete All, retention) also deletes app switches and agent answers about
  that time; Delete All also removes the agents' scratch folder.

### Agent skill

- New recipes: meeting transcripts, grouping speakers by voice, clicks and mouse activity, exact time per app from
  app switches, open documents, cropping to the front window.
- The Codex row is labeled **ChatGPT + Codex** (the skill folder is shared).

### Settings and setup

- Settings is split into tabs: **General, Privacy, Audio, Storage, Playback, Agents, About**.
- Setup's Agents step matches Settings (skills, Claude Desktop, suggested questions); setup has an optional captions
  step.

### Index and reliability

- Rewrites (delete, compaction, repair) are serialized and journaled for crash recovery; a failed re-encode never
  replaces the original.
- `secure_delete`, search-index optimize after deletes, `VACUUM` after Delete All.
- A read-only connection for search and Playback; `PRAGMA optimize` on open and every 6 hours.

### Removed

- The Browse Recordings window.
- The screenpipe acknowledgement (no screenpipe code is included).

### Build

- The disk image and its volume have Opticon's icon.
- Render tests create their output folder (a fresh checkout's Playback render used to fail with a misleading error).

## 0.1.0 — 2026-11-04

The first release: a menu bar app for macOS 14+ that screenshots your screen every 1–30 seconds into HEVC video,
indexes the text on it, and lets you search and scrub back through it.

- **Recording:** periodic ScreenCaptureKit screenshots of the display under the mouse, saved as 15 fps timelapse
  segments in `<folder>/<yyyy-MM-dd>/<HH-mm-ss>.mp4`.
- **Text search:** on-device OCR (Apple Vision), re-reading only the 64 px tiles that changed, plus the front app's
  exact text via Accessibility to correct OCR. Each distinct line is stored once in SQLite FTS5 with the stretches of
  time and position it was on screen; search requires all words on screen together.
- **Context per frame:** front app and bundle ID, window title, browser URL and every visible window, all searchable.
- **Playback:** ⌘⇧ + scroll opens a full-screen view; scroll, arrow keys or drag the timeline; search with matches
  boxed on the frame and ticked on the timeline. Recording pauses while it's open.
- **Bookmarks:** drag a region and press ⌘B (copies are bookmarked too); flags on the timeline and a Bookmarks window.
- **Privacy:** pauses while a private browsing window is open (Chrome, Safari, Firefox, Brave, Edge, Arc, Zen); never
  records password managers, chosen apps and websites (left out of the frame), Photos' Hidden / Recently Deleted
  albums or the Trash.
- **Redaction (beta, off by default):** API keys and tokens; card numbers, US SSNs and IBANs.
- **Battery-aware OCR:** fast recognition on battery, re-read at full quality on power.
- **Inactive stretches** of 2+ minutes are compacted to their first and last frames.
- **Deleting** any time range (re-encoding partly covered segments), Delete Recent in the tray, and retention.
- **Agent skill** for Claude Code and Codex: folder layout, schema, query recipes, pulling frames with ffmpeg.
- Setup wizard with guided permissions, launch at login, a Browse Recordings window, and Developer ID signed,
  notarized builds.
