# Changelog

All notable changes to Opticon. Versions follow `CFBundleShortVersionString`; every build also gets a
timestamp build number (`CFBundleVersion`).

## 0.5.25 — 2026-12-27

- **A report viewer of its own:** reports open in a window of Opticon's, not the browser, with buttons for the file,
  its PDF and the browser, and a field under the page to ask the agent that made it about it or for a change. The
  page is shown again when it changes.
- **Ask while it's busy:** something asked under a report while its agent is working waits its turn, listed above
  the field, and is sent when the agent is done. Each can be taken back until then.
- **See the moment a link leads to:** pointing at a link to a moment in a report shows the screen then, beside the
  link.
- **Reports with buttons:** a report's page can act in the viewer: a daemon's page can have a "Mark done" or
  "Snooze" button that records what you did and writes the page again, or one that asks its agent to look into
  something. What a button runs is kept in as the daemon's checks are (no network, writing only in its own folder),
  and daemons learn of this before their next check.
- **A confirmation before a daemon is removed.**
- **Captions when the sound's rate changes:** when the Mac's output changed rate under a running capture (Bluetooth
  headphones going to 16 kHz while their microphone is in use, 44.1 against 48 kHz), captions came out garbled and
  the audio archive filled with thousands of tiny files. Opticon now measures the rate the audio arrives at and
  follows it.
- **The agent menu closes on a click outside it:** the menu by "Ask Claude" in the search bar stayed open until an
  agent was picked. A click anywhere else, or Escape, now closes it.

## 0.5.24 — 2026-12-09

- **Follow-up questions:** an agent's answer has an "Ask a follow-up…" box at the bottom. The agent picks up where it
  left off, and its answer appears under your question in the same card, with the whole conversation in one scroll
  view. A report a follow-up makes stays available after a restart.
- **Daemons keep up with Opticon:** when an update changes Opticon's instructions to agents, each daemon is told what
  changed before its next check, and updates itself to match (its check script, its reports, their PDFs).
- **Report PDFs on Letter pages:** a report's PDF is now split into US Letter pages, as a browser prints it, instead
  of one very long page.
- **Quiet speech is captioned:** speaking softly or whispering into a quiet microphone is now transcribed. Before,
  it was taken for silence.
- **Choose the default microphone:** a new setting under Audio picks the microphone used when you turn it on from
  the menu. During a call, Opticon still listens to the microphone the call uses. A transcript line's preview now
  shows which microphone recorded it.
- **Search for one-line queries only:** once what you type wraps onto a second line, it's treated as a question:
  search results go away, and ↑/↓ move between lines.
- **Smoother answer cards:** folding an answer card no longer bounces twice.
- **Copy Text on long unbroken lines:** copying a tight selection around a long line with no spaces (a recovery code,
  words joined by hyphens) no longer comes back empty.

## 0.5.23 — 2026-12-05

- **A steady capture dot:** the small blue dot next to the clock stays lit while Opticon records, so the clock no
  longer shifts a few pixels with every frame. A small helper process keeps it lit cheaply, without the large
  screen-recording icon, and lets it go out in Low Power Mode.
- **Pause in Low Power Mode:** a new setting under Battery stops all recording (screen, microphone and sound) while
  Low Power Mode is on. The menu bar shows it as paused, and recording resumes when Low Power Mode is off. It's off by
  default.
- **Tables in agents' answers:** Markdown tables appear as real tables, with a bold header row, aligned columns and
  text that wraps within each cell. A single `~` now means "about" (~$300K) rather than starting strikethrough.

## 0.5.22 — 2026-12-03

- **Fewer crashes on unexpected data:** Opticon now refuses, or reads safely, things that could crash it before.
  These include an agent's answer with an empty link or an impossible time, an `opticon://` link like that, a
  corrupt or cut-short text pack, malformed or zero-sized recordings, odd audio from the microphone or a call, and
  an agent script whose output has closed.

## 0.5.21 — 2026-12-02

- **Private windows stay private when a notification arrives:** while a notification came in, Opticon could take a
  frame with a private browser window or an excluded app on screen, because macOS briefly lays a see-through window
  over the whole screen. That window no longer counts as hiding what's under it.

## 0.5.20 — 2026-12-02

- **Antigravity as an agent:** Google's Antigravity (`agy`) can answer questions and run daemons, like Claude Code
  and Codex. Under "Ask me" it asks before going beyond the routine, and it runs sandboxed under "Full sandbox".
- **A heads-up before recording resumes:** 30 seconds before a timed pause ends, a notification says so, with a
  button to pause 30 minutes longer.
- **Dates from another year say which year:** in search results, bookmarks, an agent's answers (and what's copied
  from them), a transcript's times, the Delete button for the day you're looking at, and the timeline where the
  year changes.

## 0.5.19 — 2026-12-01

- **A line for each thing you point at:** talking into the microphone while circling things on screen, each thing
  circled gets its own transcript line and screenshot, rather than a minute of speech joined into one line with
  every circle on it. Copying a transcript with its screenshots shows the screen again for a line where the
  pointer moved or clicked.
- **Daemons open quickly:** a daemon's record no longer slows Playback down. A command shows as a summary until
  clicked. A report a daemon posted has a gear that opens the daemon, and an open daemon has a button that shows
  its folder in the Finder.
- **Agents can pause and resume daemons** when you ask them about one.
- **Refined transcripts are on the right day:** a transcript refined days later is listed on the day it was said,
  not the day it was refined.

## 0.5.18 — 2026-11-29

- **Scheduled work runs as a daemon:** ask for something on a schedule ("every night go through my day", "each
  Friday write up…") and the agent sets up a daemon, listed in Playback where you can pause, change or delete it,
  rather than a cron job or LaunchAgent. A run missed while the Mac was asleep is made up once.

## 0.5.17 — 2026-11-28

- **Pausing takes back the moment before it:** pausing from the menu also deletes the last 6 seconds of recording,
  which is what was on screen while you reached for the menu.
- **Pause longer:** while paused, the menu's pause row adds time on (+30m, +1h). A timed pause ends that much
  later, and an open-ended one becomes one that ends that long from now.

## 0.5.16 — 2026-11-26

- **The right screen beside a transcript line:** a line picked just after it was said no longer shows the screen
  from a couple of seconds before. The earlier screen shows only until the video of that moment has been saved,
  then the preview switches to the right one.
- **Answers know what hasn't been read yet:** when you ask a question in Playback, the agent is told which
  stretches of recording haven't had their text read yet, why (on battery, Opticon can put off reading text to
  save power), and whether that's catching up, so it can say when results may be missing and look at the
  screenshots instead.

## 0.5.15 — 2026-11-24

- **AirPods stay out of call mode:** Opticon's microphone records straight from the MacBook's microphone, so it no
  longer puts AirPods in their call mode (lower-quality sound, with a break each time they switch). It no longer
  moves onto AirPods when they connect, though it still follows a call that uses them.
- **The microphone no longer stops and starts while browsing:** a quick check for private windows no longer
  cuts the microphone, and tooltips, hover cards and other popups no longer set off that check (screen
  recording stopped skipping frames for them too).
- **Which app the sound came from:** each transcript line notes the app playing it, or for the microphone the
  app recording it, and the screen preview beside a transcript shows it.
- **Numbers in transcripts** read as they'd be written: "thousands of people" and "3 million", not "1000s of
  people" and "3000000".
- **The microphone starts again** if it stops hearing anything, such as after AirPods connect.

## 0.5.14 — 2026-11-23

- **Copy Recent Transcript:** in the menu, under Open Live Transcript: what's being said (or was last), every
  line with the screen at it and the mouse's trail, ready to paste into a document or a chat.
- **Transcript screenshots from the middle of each line:** beside the transcript and in what's copied, the screen
  halfway through the speaker's turn, with the mouse's trail over all of it (fading in only just before it).
- **Open Live Transcript stays live** through long pauses, and **Start Microphone stays on** across restarts.
- **The microphone the other app uses:** when another app records (a call, a dictation app), Opticon records
  from the same microphone, not always the default one (which could put AirPods in their call mode).
- **Private windows:** audio now pauses only while a private window can be seen, as the screen does. Start
  Microphone is greyed out, with why, when it couldn't listen.
- **Mission Control and App Exposé:** no frames are taken while they show a private window or an excluded app's.
- **Mouse trails:** kept while Opticon's own windows are in front (the transcript open), and over a window with an
  excluded app's (1Password's) behind it, where they were cut off.
- **Echo:** the microphone's echo is taken out only while the speakers play something that lasts, so a click no
  longer takes words out with it.
- **Asking Claude:** under Ask me, Claude Code's safety check no longer refuses the history lookups a question needs.
- **Granting permissions on macOS 27.3:** the guide says to click + under the list (dragging no longer works there),
  and stays clear of the button.
- **The search field** shows every line of a long question.

## 0.5.13 — 2026-11-23

- **OpenCode:** where it's installed, OpenCode is an agent beside Claude Code, Codex, Grok Build and Muse.
  It has no sandbox of its own, so its commands run in Opticon's, and they can't plant configuration
  that would run outside it.
- **Allow and Deny from the notification:** when a task asks for permission, its notification has Allow
  and Deny buttons; the notification goes away once the request is answered anywhere.
- **Bookmark notes:** a bookmarked region in Playback can have a note (on a sticky note beside it), and
  Delete beside Copy Image and Copy Text. Search finds notes' words, and the bookmarks list opens faster.
  Agents see the notes too.
- **Transcript copying:** the copy button is an icon with a menu beside it: Copy Line, Copy Transcript, and
  Copy Transcript with Screenshots (with the mouse trail; pastes into documents and into Claude and
  ChatGPT). ⌘A selects every line, the same in Playback and in the transcript's own window.
- **The transcript opens on the line clicked:** clicking a caption sometimes opened it scrolled past the
  lines, showing nothing.
- **Playback opens quickly after a long break:** three lookups read far more of the index than they needed.

## 0.5.12 — 2026-11-22

- **Playback's first frame shows sooner after a pause:** on a web page, finding where the browser's window
  was read every frame in the library, over a second when it hadn't been read lately, and the frame's app
  and link waited on it. It now reads only the recording the frame is in.
- **Indexing progress no longer recounts everything:** removing idle stretches (about every half hour) made
  the next progress check count every frame again, which held up Playback opening alongside it. The count
  is now kept, less the frames removed.

## 0.5.11 — 2026-11-21

- **Playback opens at once after a pause:** opening it a while after you last did could take a couple of
  seconds to show the timeline, waiting behind a check of the newest recordings that read through all of
  them. That check now takes about a millisecond, and Playback reads on connections of its own.
- **Setup points out the menu bar icon:** its last step shows a bubble under the icon saying what a click
  does (pause recording, or start captioning the microphone) and what a right click does.
- **A full menu bar:** when there are too many icons and Opticon's ends up hidden behind the camera notch,
  setup says so and how to make room.

## 0.5.10 — 2026-11-20

- **Deleting can be stopped:** a delete goes recording by recording, and Stop (or Escape) halts it between
  recordings or partway through re-encoding one. What was already deleted stays deleted; the recording it
  was on is left as it was.
- **Coarse delete:** a checkbox (off by default) deletes the whole recordings with matching frames instead
  of cutting the frames out, which is much faster. The card says how many recordings, frames and how much
  space that is, and their captions, audio, transcripts and app history go with them.
- **Deleting words takes what search finds:** frames with the words on screen, in a window's title, a
  page's address or an app's name; caption lines that said them, with the audio then; and transcripts
  whose title or summary has them.
- **Import another Opticon library:** Settings › Import › Another Opticon library brings in its recordings
  (cloned, not copied, where the disk allows), their text and its bookmarks.
- **Playback opens at once on a large library:** it holds only the recordings around where you are
  (about 25 ms to open, even at a year's worth), scrolls without getting stuck across days the Mac was
  asleep, and its timeline shows straight away. The date has its year when it isn't this one.
- **Deleting no longer fails** with "The file .DS_Store couldn't be opened".
- **Granting a permission:** the window you started from comes back in front when you press Back in the
  guide or once access is given.
- **Agents:** voices in JavaScript (`opticon.voices`, `opticon.voice`) to group and compare lines by
  voice, with nothing to install.

## 0.5.9 — 2026-11-19

- **Playback on every screen:** with more than one display connected, and recordings of them from the last
  day, Playback opens on each screen. Every screen shows its own display as it was at the moment you're on,
  so scrubbing updates the screen whose display changed; the current frame (with its highlights, mouse trail
  and selection) is on the screen it was recorded on. A display that isn't connected shows on the screen with
  the timeline.
- **Mouse trails:** Playback draws where the pointer went in the few seconds before each frame, smoothed and
  fading with time, with clicks as small rings and scrolls as arrows. Hold Option to see what was clicked.
  The transcript window's preview shows it too.
- **Menu bar:** Open Live Transcript appears above Playback while something was captioned in the last minute.
  Start Microphone (or a right click on the icon) captions the microphone even when no other app is using it.
- **Transcript window:** picking a line shows the screen at that moment beside it; double-click, or Open in
  Playback, opens it there. The newest lines show the screen too (they said nothing was recorded).
- **Better text from Accessibility:** apps' own text is merged with what's read off the screen more
  carefully (cut-off titles stay cut off, look-alike letters are fixed, hidden text isn't added), only from
  windows actually on screen, and it's kept for frames read later on battery.
- **Agents:**
  - Daemons' check scripts can be written in JavaScript, run by Opticon itself (`Opticon --js`), so nothing
    needs installing.
  - Agents can get a frame as an image with the mouse's trail and their own annotations drawn on (an SVG
    overlay), without ffmpeg: `opticon-frame` in Opticon's tasks, `Opticon --frame` elsewhere, and
    `get_frame` for Claude Desktop.
  - A transcript a refinement splits into several meetings gets a card for each.
- **Tasks column:** a caret folds the column of answers, transcripts and reports into a small pill by the
  search bar.

## 0.5.8 — 2026-11-19

- **Calls named for who they're with:** Refine Transcript titles a call with the other people in it, by name,
  from the call window, its tiles, the calendar's guests, the contact and names said. A generic title like
  "Zoom Meeting" is replaced, and no one is guessed.
- **Raw audio a tenth the size:** with Keep raw audio on, audio is kept as AAC at 16 kHz (about 15 MB an hour
  instead of 130–180), using less CPU than before, and a file left open by a crash can still be played up to
  where it stopped. Existing recordings are still read.
- **Search while you type:** "No matches" no longer flashes on every key, a long question wraps onto more
  lines instead of scrolling out of sight, and the highlights on the frame stay put instead of jumping as
  results come in. They fade in, too.
- **Opened from the disk image:** Get Started moves Opticon into Applications, ejects the disk image and
  carries on with setup from there.
- **Settings:** the speech engine is one line saying which is in use (or offering SpeechAnalyzer's download);
  the agent menu says Claude and Grok; updates are looked for every hour.
- The site is also at getopticon.app, and its landing page shows reports agents have written: guides to
  something done once, research and a daily report.

## 0.5.7 — 2026-11-18

- **Import from Coast, Dayflow and Screenpipe:** Settings › Storage › Import finds their recordings on this
  Mac too, beside Rewind's, and brings over the ones from times Opticon has none of. Coast's come with the
  text on them and the app, window and page in front; Screenpipe's with the app, window and page (of the
  screen it recorded most); Dayflow's are its screenshots. Opticon reads the text of those that have none.
  Their own files are only read.
- **About:** Settings › About shows the version, has Check for Updates (a new version downloads with a
  progress bar, then Restart to Update), and Version Info (build, commit, macOS, Mac) to copy into a report.
- **Fewer pauses for private windows:** a browser that's slow to answer no longer pauses recording when
  all its windows have been checked before (a private window is always a new one); Chrome is also asked
  over Apple Events when Accessibility can't read it, if Opticon is allowed to. When it does pause, the
  menu says which browser and how it isn't answering, and an Accessibility grant gone stale says so.
- **Storage:** the tab no longer flickers and jumps to the top when an import finishes; Last 30 days keeps
  its place while it's measured.

## 0.5.6 — 2026-11-18

- **A much smaller index:** the text on screen moves out of the database's tables into compact packs, by
  itself, in the background, each recording checked against the old tables before they're dropped. On a
  library of 2.35 million frames the index went from 7.9 GB to 1.3 GB, every search tried is faster, and
  capturing a frame writes about 12 KB instead of 195. A phrase that wrapped onto the next line is found
  too. Agents query it in SQL (`OpticonQuery --sql`, or `Opticon --sql`).
- **Import from Rewind:** Settings › Storage finds Rewind's recordings on this Mac and brings over the ones
  from times Opticon has none of, with the text on them, the app and window in front, and starred moments,
  with progress and Stop. Rewind's own files are only read. Also `Opticon --import-rewind`.
- **Ask Grok, Ask Muse, Ask Local Apple LLM:** Playback's agent menu offers Grok Build and Muse when they're
  installed, and Apple's on-device model (macOS 26+, Apple Intelligence on), next to Claude Code and Codex.
- **Ask me, the new sandbox default:** agents can reach anything (files, commands, the internet, your MCP
  servers), but anything out of the ordinary waits for your OK in Playback (Allow once, Allow for this task,
  Deny), or a notification if Playback is closed. The "Sandbox with internet" level is gone (set to it, a Mac
  moves to Ask me).
- **Tutorials with screenshots:** a guide or how-to an agent writes is illustrated with screenshots from the
  recordings, cropped to what each step is about and annotated, whatever it's written as.
- **Search finds what has a name:** named transcripts, agents' answers, reports and monitors come first in
  Playback's search, by title or text.
- **Exclude what's in front:** the tray's Delete Recordings menu has Exclude (the site) and Exclude (the
  app), opening the delete card with it picked. The confirmation for the last few minutes, the last hour or
  today says how many frames and about how much space go.
- **Settings:** Capture and Quality are in the Storage tab, with the rough space a day they take; General no
  longer shows Status (the tray menu does).
- **Granting a permission:** System Settings comes in front of the setup window, which could cover the list
  the card says to drag Opticon to.
- The site on iOS doesn't zoom, and a pinch no longer throws the timeline to its start or end. The history:
  gitk's panes keep their size, and windows' pictures no longer blink as others open and close.

## 0.5.5 — 2026-11-16

- **Sounds:** whenever audio is captured, the Mac's built-in sound classifier notes what's playing every few
  seconds (music, speech, singing, laughter, typing… about 300 kinds), joined into stretches in a new `sounds`
  table, kept and deleted under the same privacy rules as captions. Agents can ask when music was on. A sung
  caption shows a note before it, and sung and spoken lines aren't merged.
- **Easier on the battery:** moving the mouse no longer queries the window list on every event, and audio
  captions skip their full privacy check while nothing is playing. Opticon's CPU on battery is about half
  what it was.
- The Daemons popover is dark throughout, with white icons for the suggested daemons.
- The history: OLDUVAI is a 3D first-person shooter, with a sky that turns as you look about, a track streaming
  past and trees, grass and rocks in the world. Cambréon GO catches creatures across the Cambrian;
  FertileCrescent, the Silk Road order, the Wallet and others have new pictures; the weather windows have
  backdrops of their own; the Boring Billion gets a screen saver; one Air Quality window runs from the Great
  Oxidation to the Carboniferous; the Wright Flyer is assembled, tested in a wind tunnel and flown, and lands;
  the Panopticon is drawn in SketchUp; and windows ending on their last word stay a moment to be read.

## 0.5.4 — 2026-11-15

- **Meetings:** Refine Transcript now says what a stretch of speech really is: one meeting or several, each
  with a title, a kind (call, video, lecture, podcast), its start and end, and a summary of its own shaped by
  its kind (decisions and action items for a call, main ideas for a lecture). It can split a transcript the
  2-minute pause rule ran together, or merge one it cut in two. A meeting still going on keeps growing until
  its speech pauses. The transcript's header shows its name, with an icon for its kind.
- **Agents and daemons can refine transcripts:** `opticon-refine START [END]` starts Refine Transcript on a
  meeting (or a stretch of time), so a daemon can summarize each meeting once it's over.
- **Suggested daemons:** with none set up yet, the Daemons list offers Daily Activity Report, Daily Follow-up
  Report (what was promised in meetings, and messages left unanswered) and Auto-Summarize Meetings, each one
  click away.
- The history: the BIOS's memory test shows "10^80 particles OK" in one step. The site's heading is "You Can
  See Everything.", with a link preview of its own.

## 0.5.3 — 2026-11-15

- **Ask about a selection:** a box drawn on the frame, or a range picked on the timeline, goes to Claude with
  the question, so "this" means what's selected.
- **The timeline's colors stay put:** each app or site's color comes from its name, the same every day and
  while scrubbing. A day's apps load as soon as the playhead reaches it, and the days around it from halfway to
  zoomed out; they fade in instead of popping in.
- **Private windows in any language:** private-window titles are matched in every language each browser has,
  read from the browser itself, and Photos' Hidden and Recently Deleted albums too. One list of browsers for
  excluded sites and private windows alike (Atlas, Comet, Firefox's forks and Chromium added).
- **Recording:** a sleep, lock or display pause whose ending never arrives clears itself once the Mac is
  plainly in use again. "Pause until sleep ends" survives a restart only if the Mac hasn't since slept or
  started up. Fixes to privacy checks, indexing, deletion and Playback.
- **Faster:** OCR only rereads the parts of the screen that changed, identical OCR and Accessibility merges are
  reused, Core Audio is polled off the main thread, neighboring full-resolution frames stay cached at 5K, the
  timeline's layout is reused while scrubbing, dense search results draw static outlines, and storage is only
  measured when its Settings tab is shown.
- Playback loads the recordings either side of a long gap, so the night before shows as a break with its
  midnight. opticon:// links work while Opticon is still launching. The storage chart names days as their
  folders are named.
- **The history:** a layout for phones and upright tablets, and a desk drawn bigger than life on big screens;
  23 windows with text cut off or hidden put right; 35 events that were only a line in Notes removed (222
  remain); the dating app is Tindr. The site's landing page reads without JavaScript.

## 0.5.2 — 2026-11-14

- **The history is one page, in the app and on the web:** the app shows the same history as
  opticon.observer, drawn once. The app is 13 MB smaller for it.
- **Apollo 11 on the globe:** the view draws back until the Moon fits (to scale), follows the flight out along
  its real coast, closes in on the Moon for the Eagle's landing, and comes home to the Pacific. Houston gets
  the news by text, and a photo. Méliès's *A Trip to the Moon* is open beside it, as Cinématok.
- **Optics, and eyes:** the trilobite asks for access to the camera, Displays switches from two cones to
  three, Galileo's Telescope zooms in on Jupiter's moons, and the Mona Lisa's eyes follow the cursor
  (xeyes | xmona).
- New in the history: the Mother of all Demos with Engelbart talking in its corner and the first mouse for a
  cursor, Bentham's Panopticon in SketchUp, a login to the EUNUCHS system for Zheng He's fleets, Pangaea
  breaking up by text message, the Moon as a class action settlement, Tardygram, Discordance, a tabloid
  Press, a Wi-Fi menu for ARPANET, and an ice age that takes over the display.
- The Dark Ages, the first stars and reionization are one chapter. The Big Bang comes up over the start-up
  screen while it is still being written.
- Chapters dissolve into one another without windows showing twice or the background dimming. A window
  that's used again later in its chapter stays open, and the plague's popups stay as long as their warning.
- **Playback:** ⌘C on a selection waits for the frame instead of doing nothing when pressed too soon. The
  time labels share their strip with the date row, and fade where the tooltip passes over them.
- Fewer Photos windows in the history, and no Babylonian calculator.

## 0.5.1 — 2026-11-13

- **Daemons:** what monitors are now called, after Maxwell's demon (the being that watches every molecule,
  and the reason background programs have been called daemons since MIT's Project MAC).
- The history tells that story: Carnot and the laws of thermodynamics, Darwin, Samuel Butler's "Darwin among
  the Machines", Maxwell's demon, Boltzmann,
  Schrödinger's negative entropy, Shannon's bit, Landauer's limit and Project MAC's daemons.
- In the history: a Moore Progress chart in the computer age, the Wright Flyer as a model in a CAD program, the
  first telephone call as a circuit schematic, and a friend request from Dog.
- **Delete frames containing a word:** with a search under way, the delete card offers the searched words.
- Settings lists the Claude Desktop connector as "Claude Desktop".
- **The history's desktop:** events are told with parody apps in place of photos and weather cards, on one
  continuous desk, with fewer events and notifications: Cambrian GO, a stone tool catalogue, the plague as
  scareware, Newton on OpenCourseWare, an insurance claim for the Moon, Gatekeeper asking before life opens.
- **The universe starts up like a computer:** a BIOS boot, then a Setup Assistant ("Quickly Set Up Universe")
  with the Standard Model and the physical constants as its terms and conditions. JWST shares a photo by
  AirDrop, and its deep field becomes the desktop picture.
- What's written in the history's hand-drawn windows can be searched.
- Windows in the history stack by when they were last used, and one that has gone out of sight doesn't come
  back into view by itself.

## 0.5.0 — 2026-11-12

- **Search:** results from recent recordings appear at once, then the whole history. A long query is
  fast, and one of small words ("to be or not to be") finds the phrase, not every screen with those words.
- Highlights mark words that start with what you typed, not ones that merely contain it.
- **Drag a range's ends** by the Start and End labels over the timeline.
- **Delete recordings** opens on the selected range, shows its ends on the timeline and a progress bar.
- Selecting lines in a transcript selects that time on the timeline.
- Speakers keep their colors while a transcript is coming in.
- A spoken search result shows the line that matched. Agent tasks show when they were asked.

## 0.4.9 — 2026-11-11

- Fixed: a search for several words that fill the screen together (a table, a log) could use tens of gigabytes
  of memory and hang Opticon.

## 0.4.8 — 2026-11-11

- **Monitors:** ask an agent to keep watching ("tell me when I've spent 5 minutes on x.com this hour"). It writes
  a check that runs every minute and notifies you; pause, resume or guide them from the timeline's Monitors list.
- **Reports:** an agent's answer, or a monitor's digest, can be a page with a PDF, kept on its day in Playback.
- Settings › Agents › Sandbox: full, with internet, or none.
- Long transcripts scroll quickly; a popped-out transcript shows its summary's thumbnails.

## 0.4.7 — 2026-11-11

- **Live transcripts:** an open transcript shows what's being said as it's said, and keeps up as lines arrive.
- **Pop out** a transcript into its own window.
- Steadier speakers in one-to-one calls: one person no longer becomes several. Unknown speakers are gray.
- Searching for a site's address ("ups.com") lists the times that site was open first.
- Transcription tasks have their own icon; Copy Summary on a transcript's Summary tab.

## 0.4.6 — 2026-11-11

- **Exclude & Delete:** the delete card offers the app or website of the frame on screen; it removes every frame
  where that was in front and stops recording it, with a progress bar and the frames marked on the timeline.
- Search finds a page's address by any part of it (`www.` or not, the middle of a word, part of a path).
- The search field no longer offers to fill in a verification code from Messages.
- The history follows light and dark mode, with the asteroid's DM in its own window and the impact on the globe.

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

The first release.

- **Captions** from system and meeting audio, transcribed on device and searchable, with echo cancellation.
- **Video clips:** shift-drag the timeline, then Save Video or Copy Video.
- Mouse movement, clicks and scrolling saved with each frame.
- A calendar on the date, shaded by activity. The search bar can be dragged.
- Pause for 30 minutes, an hour, until plugged in, or until the Mac next sleeps.
- Privacy checks fail closed when they can't be made.

## Before 0.1.0 — 2026-11-04

Day one: a menu bar app for macOS 14+ that screenshots your screen every few seconds into video, reads the
text on it, and lets you search and scrub back through it.

- **Recording:** HEVC timelapse segments with the app, window title and URL for each frame.
- **Search:** on-device OCR, stored in SQLite full-text search; fast on battery, redone on power.
- **Playback:** ⌘⇧ + scroll opens it; search, select a region to copy, and bookmarks.
- **Privacy:** pauses for private browsing; never records password managers, chosen apps and websites.
- Delete any time range, with retention. Inactive stretches are compacted.
- An agent skill for Claude Code and Codex. Guided setup. Notarized builds.
