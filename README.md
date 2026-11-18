# Opticon

A minimal menu-bar screen recorder for macOS 14+: periodic ScreenCaptureKit screenshots saved as HEVC segments,
with local text search and a full-screen Playback.

- **System audio captions** (off by default, Settings › Recording): speech in what the Mac plays (not microphones) is captured through a Core
  Audio process tap (macOS 14.2+, "System Audio Recording" permission) and transcribed on device with Apple's speech
  recognizer into a `captions` table; Playback shows them subtitle-style. The audio isn't kept. Capture only runs
  while recording and something (not excluded) is playing, so macOS's purple audio dot isn't up all day.
- **Meeting captions** (beta, off by default): the microphone is transcribed the same way, but only while another app
  (a call) is recording from it; these lines are stored with `source = 'microphone'` and shown with a mic icon.
  During calls in apps that use Apple's voice processing (FaceTime, WhatsApp…) macOS gives ordinary recorders of the
  built-in microphone near-silence, so Opticon then captures it with voice processing too, in a small helper process
  (`OpticonMicHelper`), and only then: beside a calling app that doesn't use it, it could disturb that app's microphone.
- **Mouse input** (on by default, Settings › Recording): each frame stores the pointer's movement, drags, clicks
  (with what was clicked, via Accessibility) and scrolling since the previous frame in `frames.input`: a JSONB list
  of compact integer arrays `[event, ms, x, y, ...]` in frame pixels. Straight, steady movement is thinned to its ends. Nothing is kept over windows left out of the
  image or while paused, and the keyboard is never watched.
- Captures the display you're working on (the focused window's, or the pointer's if you used that last; each display
  keeps its own video files) every 1–30 s into `<folder>/<yyyy-MM-dd>/<HH-mm-ss>.mp4`
  (a timelapse at 15 fps). Each frame's capture time is recorded in `<folder>/opticon.sqlite` (`frames` table)
  as it's captured; that's the only record of when frames were taken.
- **Pauses automatically while a private browsing window is open**: Chrome Incognito, Safari Private Browsing,
  Firefox Private Browsing (and Brave/Edge/Arc/Zen). Browsers mark private windows in their titles ("— Private
  Browsing", ", Private Browsing", "(Incognito)"); Opticon reads them via the window list (Firefox) or Accessibility
  (Safari, Chrome), driven by window-created/focus notifications rather than polling. Each frame compares the
  browsers' window IDs and is skipped if a new window hasn't been checked yet. Without Accessibility, Chrome falls back
  to Apple Events and Safari counts as private while it's open.
- **Never record these apps, websites and folders**: password managers (built-in list), apps you pick, website
  domains (subdomains included) and folders (subfolders included). Recording pauses while any of them is visible
  (some part of its window, on any display, isn't covered by windows in front, sampled on a 12 pt grid; minimized
  windows, hidden apps and other Spaces don't count), with the reason in the menu bar ("Paused — Password manager on
  screen"); it resumes on its own when it's gone. Apps count when they have a real window (not a menu bar icon or a
  window under 50 pt). Excluded windows that are covered are still left out of the image, since a translucent
  window in front would show them (the window list can't tell translucent windows apart). Websites: each browser window's page URL is read via Accessibility; without
  it, pages can't be told apart, so any browser window on screen pauses. Folders are the exception to "visible":
  any Finder window showing one pauses recording, even covered, minimized or on another Space. Finder is asked over
  Apple Events (`id` and `URL of target` of every Finder window, about 30 ms) while it's the frontmost app, or when
  its windows' IDs or titles change; Accessibility can't name an empty folder, hence Apple Events. Without Finder
  access (asked for when the first folder is added), any open Finder window pauses. Privacy checks fail closed: if a
  private-window, website or folder check can't complete, that frame isn't saved.
- **Photos' Hidden and Recently Deleted albums and Finder's Trash** pause recording the same way: while Photos'
  selected sidebar item (read via Accessibility) is one of them and Photos is on screen, or a Finder window titled
  "Trash" is. Private browsing, these albums and the Trash share one "Private Windows" entry in the never-record list.
- **Redaction (beta, both off by default)**: *API keys and tokens* (sk-…, AKIA…, ghp_…, xox…, Stripe, Google, JWTs,
  `api_key = …`) and *personal information* (Luhn-checked card numbers, US SSNs written with dashes or spaces,
  mod-97-checked IBANs). Matches are painted black in the saved frame and replaced with `[REDACTED]` in searchable text.
- **Agents**: setup (and Settings › Agents) installs an `opticon` skill for Claude Code (`~/.claude/skills/opticon`)
  and Codex (`~/.agents/skills/opticon`). It documents the folder layout, the SQLite/FTS5 schema,
  tested query recipes (search, what was on screen at a time, daily timeline, time per app, bookmarks) and how to pull
  frames with ffmpeg. Installed copies are refreshed when Opticon updates or the storage folder moves.
- **⌘⇧ + swipe sideways** on the trackpad (or scroll a mouse wheel) anywhere opens full-screen Playback. Scroll or drag on the timeline to move through time; ↑ ↓ move between search results; Esc closes it.
- **Text search**: every frame is OCR'd
  on-device with Apple Vision. Frames are split into 64 px tiles and compared with the previous frame; only changed
  regions are re-read (merged into one pass, or a full read when most of the screen changed).
- **Accessibility text**: at each capture, the frontmost app's visible text is also read through Accessibility
  (static text, labels, visible part of text fields; never password fields; ~0.2 s budget). Each OCR line is matched
  to the element containing it (whole-string similarity for single lines, fuzzy alignment inside paragraphs) and
  replaced by the app's exact text, keeping OCR's line geometry. Live numbers that changed between the two reads keep
  the on-screen value; text OCR missed is added only where OCR found nothing (labels of icon buttons never are).
- **Line-span index** (`<folder>/opticon.sqlite`, SQLite + FTS5): each distinct line of text is stored once, and
  `line_spans` records each continuous stretch it was on screen at a given position. Editing a document only adds
  the lines that changed. Search intersects the spans of each word in time (so all words were on screen together),
  and returns one result per stretch. Skipped frames are saved to `.ocr-pending/` and read as soon as there's room.
- **Text store**: those tables are on the way out. A recording that's finished, read in full and looked through
  for inactive stretches is *sealed*: its text is written once, small, in parts that are read apart (each line's
  runs of frames; the lines' text in compressed chunks; each sighting's box), and its lines go into a full-text
  index with a document a line and each word's place in it, so FTS5 answers for a line exactly as it did for
  `lines_fts` (phrases, NEAR), and only the matching lines' runs and text are read. On a library of 2.35 million
  frames the text takes 1.07 GB where the tables took 7.85, and every search of 84 tried is faster than it was
  (112 s of them in 14). Recordings still open keep their frames and each frame's text as one blob in a small file
  of their own (`opticon-recent.sqlite`), so capturing a frame writes about 12 KB, not 195. A new index keeps its
  text this way from the start. One that has the tables moves over by itself, in the background: while the indexer
  is idle, recordings are sealed beside the tables one at a time (the tables still what's read and written, every
  seal, edit and search compared with their answer: `Opticon --text-store-status` says what agreed and what
  didn't), and once every settled recording is sealed, what isn't goes into the open recordings' file, the tables
  are dropped and the file is made again without the room they took, for good (about a minute on that library
  in the app, once, during which frames captured wait to be written; cut short, it's made again at a later
  launch; the sealing before it took fourteen minutes there, in the background). `defaults write com.eponymous.opticon textStore
  shadow` keeps the tables and goes on comparing; `legacy` leaves all of it out. A sealed recording says which
  version of the format it was sealed in (`PackStore.version`): one sealed in an older version is sealed again in
  the background (from the tables while they're there, then from its own pack), and an index sealed by a newer
  Opticon isn't opened, rather than misread. Once the text is in packs, agents read the index through
  `OpticonQuery --sql "SELECT …"` (a small program beside the app's
  own, which is only that, so a statement doesn't wait for the app to load; `Opticon --sql` does the same, and the
  skill and the MCP server use them), where `frames` has the open recordings' frames too and `screen_text` is the
  text on screen as rows (`WHERE query = '…'` in FTS5's syntax; in order of `start` with a LIMIT, only the first
  few are read). See `Sources/Opticon/Index/TextStore.swift` and `PackStore.swift`. Sealing also finds
  *passages*, the lines that read on from one another down a block of text, worked out from which lines were
  seen one right under another, and indexed whole,
  so that a phrase the screen wrapped is found over the end of its line (`screen_text` gives the lines it's on).
  A recording keeps each passage's lines one after another, in the order they're read, and in
  the index once, with the passage, not each alone as well: a hundredth more to keep, and what's asked finds the
  same lines as before, but a word that's in passages takes longer to look up (which line it's on is read from
  the passage: from a terminal 1 ms more for a word few lines have, 15 for "the"; NEAR and brackets, which are
  asked of each line again, are the slow part still). It finds some three in five of the wraps the text itself
  shows are wraps (`Sources/Opticon/Index/Passages.swift`).
- **Battery-aware OCR**: on battery or in Low Power Mode, new frames are read with Vision's `.fast` recognition
  (5-7x cheaper) and the backlog waits. Back on power, fast-read segments are re-read at `.accurate` quality one at a
  time (fast text is kept in separate spans, so it's replaced cleanly).
- **Context per frame**: frontmost app + bundle id, focused window title, browser URL (via the Accessibility
  `AXWebArea`/`AXURL`, with Apple Events as a fallback for Chrome), and every visible window. This is searchable too.
- **Playback search**: the field above the timeline is focused when Playback opens. Results open upward, matches are boxed
  on the frame and ticked on the timeline, and the top-left chip shows the app, title and URL. Recording pauses while Playback is open.
- **Inactive stretches**: once a recording is finished and indexed (on power), it's decoded at low resolution and
  any stretch of 2+ minutes where ≤1% of the screen changed (cursor, clock) is collapsed to its first and last frame.
  The text that stayed on screen still covers the whole stretch, and the timeline shows it as "Inactive".
- **Bookmarks**: drag a region in Playback and press Bookmark (⌘B); anything copied with Copy Text / Copy Image is
  bookmarked too (Settings). Bookmarks show as flags on the timeline and in tray › Bookmarks…, a list you can step
  through with the cropped region, its text and app, and "Show in Playback".
- **Deleting**: the trash button in Playback deletes any time range, or use tray › Delete Recent. Segments fully inside
  the range are removed; partially covered ones are re-encoded without those frames. The index is updated to match.
  Edits are journaled in `.rewrites/` so a crash mid-edit is finished or rolled back at the next launch; deleted
  text is overwritten in the database (`secure_delete`), and Delete All also vacuums it.
- Setup wizard, launch at login, and retention (auto-delete after N days).
- **Importing from Rewind**: Settings › Storage › Import lists the other apps whose recordings are on this Mac
  (Rewind, found at `~/Library/Application Support/com.memoryvault.MemoryVault`): how many videos, their size and
  the dates they span, and about how many are from times Opticon has no recordings of. Import brings those in while
  Opticon keeps recording, with a progress bar (the day it's on, videos done, frames imported) and a Stop button;
  importing again carries on where it stopped. What comes over: every video, each frame's capture time, the text
  Rewind read with its place on screen, the app, window and URL, and stars as bookmarks (not audio). Only what
  doesn't overlap is imported: a video from a time Opticon already has a recording of is left out, and one that's
  partly from such a time is re-encoded without those frames. Otherwise nothing is re-encoded or read again: each
  video is a copy-on-write clone of Rewind's chunk with its header's timing changed from 30 frames a second to 15
  (so it takes no more room on the same APFS volume), and Rewind's own files are only read (its encrypted database
  is decrypted into a temporary copy, removed afterwards). Frames Rewind had no text for are left for Opticon to
  read. If "Keep recordings for" would delete what's imported, Import asks to set it to Forever first.
  From a terminal, with Opticon quit: `/Applications/Opticon.app/Contents/MacOS/Opticon --import-rewind`
  (`--keep-forever` sets "Keep recordings for" to Forever first, and the import refuses to run otherwise; `--from`,
  `--to` and `--limit <videos>` choose other folders or a first few videos to try). About 750 frames a second into
  the open index, about 2,000 from the terminal.

## Acknowledgements

Also in the app, under Settings › Acknowledgements, with full license texts.

- The screen recorder is adapted from [Dayflow](https://github.com/JerryZLiu/Dayflow) (MIT).
- The text search approach (tile change detection, region OCR caching) is ported from
  [Retrace](https://github.com/haseab/retrace) (MIT).
- The guided permission flow (System Settings opens with a card you drag Opticon's icon from) is vendored from
  [AskForPermission](https://github.com/riko2chen/AskForPermission) (MIT) in `Sources/Opticon/Vendor/AskForPermission`,
  minus its private-TCC-SPI file, which Opticon doesn't need.

## Build

```sh
./scripts/build-webrtc-apm.sh # once, before `swift build`/`swift test` (build.sh runs it if needed)
./scripts/build.sh            # → build/Opticon.app
./scripts/build.sh --install  # copy to /Applications and launch
./scripts/build.sh --release  # notarized build for other Macs → build/Opticon-<version>.zip
swift test                    # writer, OCR, search, delete, privacy tests
OPTICON_RENDER=1 swift test --filter RenderTests   # renders UI screenshots to build/shots
# times search, Playback's lists and frame decoding against a real library (a copy of its opticon.sqlite):
OPTICON_BENCH_DIR=<copy> OPTICON_BENCH_VIDEOS=<storage folder> swift test -c release -Xswiftc -enable-testing --filter LibraryScaleProbe
# compares the tables the text began in with the packs it's sealed into (Sources/Opticon/Index/PackStore.swift), on such a copy:
OPTICON_BENCH_DIR=<copy> swift test -c release -Xswiftc -enable-testing --filter PackStoreProbe
# the text store on such a copy: sealing all of it in shadow and comparing searches; moving it to packs and
# comparing everything with another copy left in tables (OPTICON_BENCH_TABLES): searches, boxes, what agents ask
# in SQL (the same rows, and how long each way), what capturing writes, what a statement costs with a recording open:
OPTICON_BENCH_DIR=<copy> OPTICON_BENCH_TABLES=<another copy> swift test -c release -Xswiftc -enable-testing --filter TextStoreProbe
# passages on a copy already in packs: what they come to by several rules, which wraps they join, their size,
# whether a passage's lines are found by what each would be alone (FTS5 asked of each line), and how long asking takes:
OPTICON_BENCH_DIR=<copy in packs> swift test -c release -Xswiftc -enable-testing --filter PassageProbe
OPTICON_TEXT_STORE=shadow swift test   # the whole suite with the text in the old tables, sealed beside them (as it is: in packs)
```

Echo cancellation for meeting captions uses WebRTC's audio processing module (freedesktop.org's
`webrtc-audio-processing`, BSD), built from pinned sources into `Vendor/WebRTCAPM.xcframework` (not checked
in) by `scripts/build-webrtc-apm.sh`. It needs git and python3 and takes about a minute.

Bundle ID `com.eponymous.opticon`, signed for **Eponymous Labs, Inc** (team `VV9VCS7UWW`) with the hardened
runtime. The script uses the team's "Developer ID Application" certificate if one is in the keychain, otherwise the
team's "Apple Development" certificate (which only runs on this Mac). Certificates are picked by fingerprint and
checked against the team. Override with `OPTICON_SIGN_IDENTITY` / `OPTICON_TEAM_ID`. Every build gets a timestamp
build number (`CFBundleVersion`), so copies can be told apart.

## Distributing

Other Macs only open Opticon if it's signed with a Developer ID certificate and notarized by Apple. One-time setup:

1. **Developer ID certificate** (needs the team's Account Holder or an Admin): Xcode › Settings › Accounts ›
   Eponymous Labs › Manage Certificates… › + › *Developer ID Application*.
2. **Notarization credentials**: make an app-specific password at account.apple.com (Sign-In and Security ›
   App-Specific Passwords), then
   `xcrun notarytool store-credentials opticon-notary --apple-id <apple id> --team-id VV9VCS7UWW`.

Then `./scripts/build.sh --release` signs, notarizes, staples the ticket, checks that Gatekeeper accepts it as
"Notarized Developer ID", and writes `build/Opticon-<version>.zip` to send. If Apple rejects it, the script prints
Apple's log.
