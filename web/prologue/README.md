# The history of the universe

Opticon's "cosmic prologue": the history of everything before your first recording, played out on a make-believe
desktop, in plain HTML, CSS and JavaScript. This folder is the one implementation of it. It is used twice:

- **The website** (`index.html`, published by `scripts/web-deploy.sh`): the landing page, then the whole history
  with a timeline and search bar of its own (`js/timeline.js`).
- **The app** (`index.html?embed=1`, in a web view: `Sources/Opticon/Prologue/PrologueWeb.swift`). The page
  draws the desktop and nothing else, and takes no input. Playback's timeline, search bar, welcome card and
  region selection are the app's own, drawn natively over it, and ask this code for what they need:
  - the page, through `window.OpticonEmbed` (defined in `index.html`): `show(p)`, `settle(p)` (for a picture
    or a video frame), `search(query)` (the search bar's results), `highlights(query)` (where the matches are);
  - `data/prologue-data.js` and `js/core.js`, run on their own in JavaScriptCore
    (`Sources/Opticon/Prologue/PrologueModel.swift`), for the chapters and the text of a moment. So `core.js`
    must keep running without a DOM (as `scripts/web-parity.js` also runs it).

  `scripts/build.sh` copies this folder into the app (Contents/Resources/PrologueWeb) with only the symbols in
  `sym-used.txt`: run `scripts/web-symbols.py` after changing which symbols are drawn.

A new SF Symbol: `swift scripts/web-symbol-export.swift <name>` (its drawings, in `sym/`, and its size, in
`data/symbols.js`), then `scripts/web-symbols.py`, then `git add -f` its files named in `sym-used.txt` (the rest
of `sym/` is ignored).

It began as a port of Swift views that the app used to draw the history with. Those are gone; names like
`CosmicPrologue.swift` in the comments say which part of them a piece of code came from. Their pictures remain
in `build/web-ref/` (see "Checking against the old app" below) as a record of how everything should look.

Open `index.html` in Safari (WebKit is the target: it is what the app shows it with, and has the system fonts).

## Layout

| File | What it ports |
| --- | --- |
| `js/ui.js` | Shared building blocks (below). Not a port of anything. |
| `js/load.js` | Loads the files below in order. |
| `data/prologue-data.js` | The history itself: chapters, events, what every window says. First exported from the app's Swift; now edited here. |
| `data/symbols.js`, `data/lineheights.js`, `data/land.js` | Measurements and shapes exported once from the app and the system (symbol sizes, SwiftUI's line heights, coastlines). |
| `sym/` | Every SF Symbol the app names, as an SVG per weight, used as a mask (generated). |
| `img/` | Link to `Resources/Prologue` (the pictures). |
| `js/core.js` | `CosmicPrologue` (the model: where a position is, clocks, text) and `CosmicHistory`'s functions |
| `js/scenes.js` | `Scenes` (what's on the desk at a moment), `CosmicScene`, `SceneLayer`, `DesktopWindow`, menu bar, cursor |
| `js/early.js` | The early universe's scenes; the Notes, monitor and chart panels |
| `js/diorama.js` | The globe (`CosmicDiorama.swift`) |
| `js/setup.js` | The Setup Assistant (`CosmicSetup.swift`) |
| `js/artifacts-{a,b,c}.js` | The app windows in `CosmicArtifacts.swift` |
| `js/artifacts-d.js` | Windows written here first (never Swift): Cinématok (1902), the Mother of all Demos (1968) |
| `js/parody-{1,3,4}.js`, `js/windows.js` | The app windows in `CosmicParodyApps*.swift` and `CosmicWindows.swift` |
| `js/timeline.js` | The timeline, the search bar, the welcome card, playing and scrubbing |

Everything is a plain script that adds to one global, `P`. No modules, no build step, no dependencies.

## Screen sizes

Where everything goes on the desk is `P.Stage(size)` (`js/scenes.js`): every view asks it for its place, and
nothing else knows the screen's size. It lays the desk out one of four ways (`stage.mode`), by the room there is:

| Mode | Screens | The desk |
| --- | --- | --- |
| `wide` | a laptop and bigger, a tablet on its side (1000 points wide or more) | The app's layout: windows on the left with the globe at their top right, and a column of the monitor, the notepad and the charts down the right. Where the column is too short for it all (a browser window on a laptop, a tablet), the charts go first: mammals, then population, then the tracker. |
| `tablet` | a tablet held upright (600 to 1000 wide, 800 tall or more) | A band along the top: the globe, and beside it the monitor over the notepad. Windows below, the charts along the bottom under them. |
| `short` | a phone on its side, a small browser window (under 560 tall, or under 800 and under 1000 wide) | Windows on the left with the globe at their right, the notepad down the right (the monitor over it where there's room). No charts. |
| `narrow` | a phone held upright (under 600 wide) | The notepad at the top, the globe below it, and every window in the same place: the middle of the bottom, over the globe and as far up over the notepad as it's tall, so what shows of the notepad is its headline. No monitor, no charts, no early weather. |

Only `wide` is something the app has, and at 1440 x 900 it is exactly what the old app drew (the pictures in
`build/web-ref/`). What a mode has no room for isn't drawn at all: it would be under everything else. The
globe goes under the desk's windows wherever the desk is under 1400 points wide, and outside `wide` so do the
notepad, the monitor and the charts.

On a screen bigger than a laptop's the desk isn't given more room, it's shown bigger (`P.Stage.scaleFor`,
`stage.scale`): it is laid out as a screen no more than 960 points tall and at least 1536 wide, and drawn at
that scale, as a recording of a laptop would be. 2560 x 1440 and 1920 x 1080 are both a 1707 x 960 desk, at
1.5 and 1.125 times. Everything in a stage is in the desk's own points (`stage.size`); `stage.screen` is the
screen's. The timeline and the search bar are the page's, not the desk's, and stay their own size: the desk
keeps clear of them (`P.Stage.chrome`), and `js/timeline.js` asks the stage how tall they are, so the two agree.

A picture of every size at once is the way to check a change to any of this: `build/webshot` takes a width
and a height (390 x 844 and 844 x 390 for a phone, 744 x 1133 and 1133 x 744 for a small tablet, 1440 x 900,
1920 x 1080, 2560 x 1440).

## How drawing works

There is no state in the views. A view is a function from its inputs (an artifact and `t`, or a position) to
a freshly built DOM node, exactly as a SwiftUI `body` is. The page rebuilds the scene whenever the position
changes and `P.morph`s it into what's showing. So:

- Never keep state in a node, never animate with CSS transitions or timers. Everything follows from `t`.
- `P.morph` keeps the node of anything that says what it is: a window (`data-win`), a picture (`data-img`, which
  `P.Img` sets), or whatever was given a `data-key`; the rest are matched by their order. It matters for big
  pictures: Safari draws one a moment late in a node that hasn't drawn it before, so a window made again in
  another node blinks. On the desk the order things are stacked in is a `z-index` on each (`data-stack`), not
  their order on the page, so nothing is moved or remade as windows come, go and change places.
- Build nodes with the helpers in `ui.js`. Read that file first; it is short and every helper is documented.
  `P.V/H/Z` are VStack/HStack/ZStack as flexboxes, `P.T` is Text, `P.Sym` is `Image(systemName:)`,
  `P.Img` is a picture, `P.Canvas` is a SwiftUI `Canvas` (points, 2x backing), `P.Spacer`, `P.div`, `P.el`.
- Colours: `P.rgb(r, g, b, a)` for `Color(red:green:blue:)`, `P.white(w, a)` for `Color(white:)`,
  `P.sys('orange')` for SwiftUI's `.orange` (also `'secondary'`, `'primary'`, `'gray'`, `'blue'`…; these are the
  exact values the app resolves, for dark and light), `P.Desk.gray(0.12)`, `P.Desk.text(0.5)` for `Desk.swift`.
  `.white.opacity(0.3)` is `P.white(1, 0.3)`. `.secondary` text is `P.sys('secondary')`.
- `P.smooth(x, a, b)` is Swift's `smooth`.

A window registers itself by its `Artifact` case name:

```js
P.artifacts.reminders = (a, t) => {          // a = P.data.artifacts[chapter][event]; a.args are the case's values, in order
  const [list, items] = a.args;
  return P.V({ align: 'leading', spacing: 12, style: { padding: 22, background: P.Desk.gray(0.12) } }, …);
};
```

`js/artifacts-c.js` has that one in full, as a worked example. The node fills the window's content area
(`a.size`, without the title bar). Tuples with labels arrive as objects (`{mine, text}`), others as arrays;
look at `P.data.artifacts` for the exact shape.

Views that aren't artifacts go in `P.views` by name (`P.views.setupAssistant = (chapter, event, lu) => Node`).
A helper another file may want goes in `P.x` (`P.x.BrowserBar = …`). If you need a helper that lives in a
Swift range someone else is porting, port your own private copy rather than waiting for theirs.

## SwiftUI to CSS: what matters for an exact match

- **Defaults.** `VStack`/`HStack` spacing defaults to 8 and alignment to center: pass what the Swift passes,
  and nothing when it passes nothing. Default text is 13 pt regular in the primary colour.
- **Text height.** `P.T` already gives each line the height SwiftUI gives it (measured from the app,
  `data/lineheights.js`), so stacks of text land on the same pixels. Don't set `line-height` yourself;
  `lineSpacing` is an option of `P.T`.
- **`.frame(maxWidth: .infinity)`** is `alignSelf: 'stretch'` in a V, `flex: '1 1 0'` in an H.
  `.frame(maxWidth: .infinity, alignment: .leading)` also needs the content at the start.
  `Spacer()` is `P.Spacer()`. `.fixedSize()` is `nowrap` / `flex: 'none'`.
- **`.padding(n)`** is `padding`. **`.background(RoundedRectangle(cornerRadius: r).fill(c))`** is `background`
  plus `borderRadius`. `.stroke(c, lineWidth: w)` on a shape is a border drawn *centred* on the edge in
  SwiftUI: use `outline`/`box-shadow: inset` tricks or an inset of w/2 so it lands on the same pixels;
  `.strokeBorder` is inside (a plain CSS `border`).
- **`.overlay` / `.background { view }`** don't change the size: absolutely position them inside a
  `position: relative` box. **`.offset`** is `transform: translate`. **`.scaleEffect`** is `transform: scale`
  (with `transform-origin` for the anchor). **`.position(x:y:)`** centres the view at that point:
  `position: absolute; left: x; top: y; transform: translate(-50%, -50%)`. **`.opacity`**, **`.blur`**,
  **`.shadow(color:radius:x:y:)`** (CSS blur radius is about 2x SwiftUI's radius for the same look: check it
  against the picture), **`.clipShape`**, **`.rotationEffect`** map directly.
- **`.minimumScaleFactor`** : `P.T(text, {minScale, fitWidth})` (you work out the width it has to fit).
  **`.lineLimit(1)`** truncates with an ellipsis: `lineLimit: 1`.
- **`LinearGradient(colors:startPoint:endPoint:)`** is `linear-gradient` (top to bottom is `180deg`;
  `.topLeading` to `.bottomTrailing` is the box's diagonal: `to bottom right`). `RadialGradient` likewise.
- **`Canvas { ctx, size in … }`** is `P.Canvas(w, h, (ctx, w, h) => …)` with the 2D canvas API: `Path` to
  `beginPath/moveTo/lineTo/…`, `ctx.fill(path, with: .color(c))` to `fillStyle` + `fill()`,
  `stroke(…, lineWidth:)` to `strokeStyle/lineWidth/stroke()`, `StrokeStyle(dash:)` to `setLineDash`.
  Text drawn into a canvas with `ctx.draw(Text(…), at:)` is centred on the point unless an anchor is given.
  For a picture in a canvas use `P.picture(key)` (null until it has loaded; the page redraws once it has).
- **`GeometryReader`**: you know the window's size (`a.size`), so compute what it would report.
- **Pseudo-random numbers** (stable hashes like `rnd`, `seeded`, `noise`, `hash`): port the arithmetic
  exactly, with `BigInt` for the 64-bit wrapping maths (`&*`, `&+`, `UInt64`), so the same things land in the
  same places.
- **Number formatting**: Swift's `String(format:)`, `.formatted()` and `NumberFormatter` grouping must
  produce the same strings (`toLocaleString('en-US')` for grouping).
- **Emoji and special characters** in strings: copy them exactly from the Swift.

## Checking against the old app

Pictures of the Swift views' drawing, from before they were removed, are in `build/web-ref/` if you have them
(dark appearance, 2 pixels per point; they are not in the repository, and can't be made again):

- `art/<chapter>-<event>@<t>.png`: every artifact window alone, at t = 0.10, 0.35, 0.60, 0.90
- `scene/<chapter>-<event>@0.60.png`: the whole desktop (no timeline), 1440 x 900, for every event
- `setup/<chapter>-<event>@<t>.png`: the Setup Assistant's window, chapters 1 to 9
- `ui/<chapter>-00@0.50.png`: the desktop with the timeline and search bar

`scripts/web-compare.py` takes the same picture of this version (with WebKit, `build/webshot`) and puts them
side by side: old app | web | difference, in `build/web-cmp/…`, with the mean difference and the share of pixels
that differ. It is a check that a change here didn't disturb something else; for anything new, the picture
`build/webshot` takes is what there is to look at.

Some windows no longer match their old pictures, on purpose: the app's drawing had faults that were ported
faithfully and have since been put right here (text cut off or drawn over other text, a page taller than its
window, white text on a white page in the dark appearance). `git log -- web/prologue/js` says which and why; for
those, a difference from the old picture is expected.

```sh
scripts/web-compare.py 18 12            # one artifact at all four moments
scripts/web-compare.py --all 0.9        # every artifact, worst first
scripts/web-compare.py --scene 13 0 0.6 # a whole desktop
scripts/web-compare.py --setup 3 0 0.6  # a Setup Assistant page
```

The app's side is checked by `swift test --filter CosmicPrologueTests` (the model through core.js, search and
highlights through the page, pictures and video of it, and Playback showing it).
