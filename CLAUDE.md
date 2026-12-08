# WillowdaleMUD UI (WillowdaleMudletUI) for Mudlet

A Mudlet package that recreates the Willowdale web client's widgets on top of
MDW (Mudlet Dockable Widgets). Lua 5.1 only (Mudlet's runtime) - no goto, no
integer division, no 5.2+ stdlib.

## The three repos

- `../mdw` - the MDW framework this package consumes. Never put game-specific
  code there; if MDW lacks an API this package needs, add it to MDW as a
  general capability (e.g. `addToStack` migration was added for this package).
- The game server's own checkout, alongside these two. Not public, so never
  cite it by name or path in anything that ships. Two things in it are
  authoritative:
  - The Mudlet widget GMCP guide - THE data contract. Read it before touching
    any GMCP handling. Every field name, cadence, and edge case in this
    package comes from it; renderer comments cite its section numbers. Never
    invent or rename a GMCP field - they are the exact snake_case wire names
    from the Go structs.
  - The web client's `gmcp-ui.js` and `dockview-widgets.js` - the reference
    implementation. When a behavior question comes up (channel routing,
    combat status text, auto-target, unread logic), match what the web client
    does.

## The MDW integration contract (why load order never matters)

Scripts must NEVER call `mdw.*` functions at load time - only seed tables:
`mdw = mdw or {}`, `mdw.onReady[mdwui.packageName] = ...`, `mdw.gameConfig`,
`mdw.loadExamples`. MDW runs the registration on every UI build (install,
profile load, MDW package updates), and `Init.lua` ends with the
late-join call for when this package installs while MDW is already up -
ARMED on a `tempTimer(0)`, never run at load time, for the reason in
"Update vs remove". `mdwui.packageName` must always equal the mfile's
"package" value - Mudlet reports that name in sysUninstallPackage, and
cleanup only fires on a match. Consequence: `mdwui.buildUI()` must stay
idempotent - `Widget:new` returns existing widgets, re-running must not
duplicate anything, and a re-run must not re-apply first-run defaults over
what is already placed.

MDW >= `mdwui.minMdwVersion` is a HARD requirement, gated ONCE at the
top of `mdwui.buildUI()` via `mdwui.mdwSatisfied()` - before any side effect,
so a refused build leaves the session untouched - instead of guarding every
MDW 0.4 call site. Bump the constant when adopting a newer MDW API - and with
it `mdwui.mdwUrl`, since the package installs MDW itself when it is missing or
too old (see "Bootstrapping MDW"). The `ui`
command dispatcher keeps its per-capability guards regardless: the alias is
installed even when the build was refused under an old MDW.

## Rendering architecture (the rules that look like accidents)

- Panels are PURE FUNCTIONS of Mudlet's `gmcp` table: clear the console,
  repaint from the latest payloads. Safe to call anytime, with any subset of
  data present. Keep them that way - no incremental DOM-style patching.
  What is skipped is the CALL, never part of a paint: `Room.Info.Basic`
  arrives on every step, so its handler repaints the zone-keyed widgets only
  when the zone differs from the one each last DREW with (recorded by the
  renders, not the handler - a handler-side memo misses a repaint driven by
  anything else), the prompt bar is only rewritten when its text or its
  console changed, and the 1s ticker repaints Affects only while a duration
  counts down.
- One-shot payloads are NOT a gmcp read. Mudlet keeps the last
  `Char.Combat.DamageDealt` (and every other one-shot) in the table for the
  rest of the session and merges each new one into it, so a renderer that read
  one would repaint the session's last hit forever, and a later `Ended` still
  shows the first one's `summary`. The fight feedback (Combat.lua) is client
  state instead: the handler reads its payload ONCE and records an effect with
  a `getEpoch()` expiry in `mdwui.state.combatFx` (or `lastFight`), and the
  renderers read only that state, skipping anything past its deadline - never
  trusting the expiry timer, which an MDW teardown kills. One keyed timer
  (`mdwui.setKeyedTimer`) is re-armed for the earliest expiry, so the timer
  registry holds one id however fast hits come. Which `Ended` carries the
  summary is decided by the fight being open (`mdwui.state.fight`), not by the
  table: after a merge the two look alike. Effects ride existing rows - a tag
  is gauge label text, a pulse is a track restyle - because a new row id
  changes MDW's row signature and rebuilds every row; only the ambush alert
  adds a row, and only at the fight's start and two seconds later.
- `gmcp.Engine.Reset` (guide 8.16) WIPES the whole `gmcp` table, as the guide
  prescribes and the web client does - the one place this package writes to
  it, and the only file `.luacheckrc` lets do so. It is shared with every other
  package in the profile (the mapper included), and the new character's data
  arrives right behind the reset.
- Panel renderers write DIRECTLY to `widget.content` and are bound as the
  widget's `reflow` via `mdwui.bindRenderer`. Never route panel output through
  `widget:echo`/`:decho`: MDW's echo buffer cannot replay clickable links, so
  buffered content would lose its links on every resize. The renderer-as-reflow
  binding is what keeps links alive.
- The Comm widget is the one exception: chat is a stream, so it goes through
  MDW's buffered `dechoTo` pipeline (which also provides the "All" mirror).
- Widget actions send REAL game commands (`send("target #5")`), never GMCP -
  the web client's rule: GMCP only carries data a command could also reveal.
- Use the `ansi` field of payloads + `ansi2decho()`; never the `html` field.
- Default grouping runs ONLY on a first run: `defaultGroup` skips any widget
  with `_pendingStackId` because a saved MDW layout owns placement. Widgets
  "not regrouping" after the player rearranged them is correct behavior.
- The Connection widget is the one PULL-ONLY panel (guide 5.17). Nothing
  pushes `Game.Connection`, so `Connection.lua` owns a 2s poll - and the poll
  is gated on `mdw.isWidgetShown`, because a closed panel must not cost the
  connection a request every two seconds for a session. It is also the one
  widget CLOSED on a first run (`created["Connection"]`, the same test
  `defaultGroup` uses), which is what the gear-menu row exists to undo; a
  saved layout owns its visibility from then on.
- That same first run FLOATS it top-right (`mdw.floatWidget` with an anchor,
  MDW 0.8) instead of docking it, at a size its content fits. It happens after
  the top bar is built, not with the other first-run defaults: the anchor is
  measured from the main console area and, on an MDW without a header status,
  `WillowdaleTop` is part of what defines that, so placing it earlier puts the
  panel a bar's height too high, underneath the bar. (With the header status
  the bar above the game text is the time bar, hidden until the first game
  time arrives, so on a fresh profile the corner is right under the header;
  the panel sits on the snap edges, so MDW carries it down with the top edge
  when the time bar appears.) It stays a
  DEFAULT rather than a rule because MDW
  persists a float's x/y and `mdw.showWidget` reveals a hidden float without
  moving it - so the gear row reopens it wherever the player last left it.
  The corner is MDW's to compute, scrollbar included (`mainScrollBarWidth`,
  0.8.1) - this package passes an anchor, never pixels. The MARGIN it passes
  with that anchor is `mdw.config.floatSnapInset`, not MDW's anchor default:
  at that distance the panel lands exactly ON the two edges a dragged float
  snaps to, so MDW reads it as ATTACHED and carries it along when a sidebar is
  dragged wider or the window resized - the alternative is a panel sitting
  over the sidebar. It is nil on an MDW without the key, which falls back to
  `floatMargin` and the placement this had before. The placement carries
  `defaultGroup`'s OTHER guard as well as `created`: a reinstall recreates the
  widget, so `created` is true again while the restore still owns it, and
  floating it then tears it out of the group `rebuildStacksFromLayout` is about
  to rebuild. `_pendingStackId` is that marker, and it is still set at buildUI
  time.

## The typeface

ONE family everywhere, ours to supply and ours to name. `Config.lua` seeds
`mdw.gameConfig.fontFamily = "Fira Code Willowdale"` and
`applyMainFont = true`; MDW resolves that to `mdw.config.effectiveFontFamily`
(falling back to Bitstream Vera Sans Mono when the font is not loaded, without
touching the preference) and applies `mdw.activeFontFamily()` to every widget
console, tab, bar, the prompt bar, the header-menu stylesheets and the
glyph-width maths. The MAIN console is the only surface MDW touches on our
say-so, which is what `applyMainFont` is. The bundled TTF carries the rename:
Mudlet registers package fonts with `QFontDatabase::addApplicationFont`, which
does not disambiguate two families called "Fira Code", so a player with the
stock face installed would get one or the other unpredictably.

The font is applied LAST, and then re-checked - `mdwui.assertFont`, the final
line of `buildUI`. Mudlet registers a package's TTF with Qt separately from
running its scripts, so MDW's setup-time resolution can look for our family a
moment before it is loadable, fall back, and leave the GAME's own text in a
face nobody chose. Nothing else re-checks: MDW's re-validation is driven by
OTHER packages installing and uninstalling, neither of which happens on an
ordinary profile load. The first pass is DEFERRED, not inline, because
`mdw.revalidateFontFamily` is a no-op until `mdw.isSetUp` - which MDW sets
only after every onReady callback has returned. The remaining passes are a
short ladder that RUNS OUT (`FONT_ASSERT_DELAYS`), never a poll: a font that
is genuinely gone must keep the fallback and stop asking.

## Lifecycle discipline

Every event handler, timer, and widget goes through `mdwui.registerHandler` /
`mdwui.addTimer` / `mdwui.state.widgets`, so `mdwui.onUninstall` can remove
every trace while leaving MDW itself running. Anything registered another way
will leak across uninstalls. Two one-shot timers in `Update.lua` are BARE on
purpose, and both read their state when they fire: the watchdog for a swap MDW
is still finishing, which has to outlive this copy's own uninstall (part of the
very swap it watches), and the retry ladder for a refused MDW uninstall, which
has to survive an MDW teardown. MDW ALSO reaps our creations by ownership stamp
(everything built inside the onReady callback), but our own handler stays -
it is what covers older MDW versions and handler-order races, and it must
remove ALL our registrations: onReady, onTeardown, gamePackages, the top bar
(the `WillowdaleTop` bar, and the header status, which survives MDW's
teardowns like the header menus and is cleared with `mdw.setHeaderStatus(nil)`)
and the `WillowdaleTime` time bar.
The `mdw.onTeardown` hook kills our timers at every MDW teardown so the
affects ticker never outlives its widget. Numpad walking is the package's own
native key folder (`src/keys`), which Mudlet installs and removes with the
package; this package binds no temp keys at all, so there is nothing
key-related to collect at teardown or uninstall.

`mdwui.onUninstall` also hands the MAIN CONSOLE back its own font
(`mdw.restoreMainFont`), first thing inside the layout-save hold. This package
SHIPS the family the whole UI draws in, and Mudlet unloads a package's fonts
as it uninstalls it, then checks whether the profile's display font still
exists - warning the player and moving them to the bundled default if not
(`Host::substituteMissingDisplayFont`, run from `uninstallPackage`). That
check happens after our handler returns, so the family has to be off the
console by then; re-resolving instead sees nothing wrong, because Mudlet
raises the event BEFORE unloading the fonts. An update pays one repaint -
`mdwui.assertFont` re-applies it on the rebuild.

## Update vs remove (what a player keeps)

There are TWO ways this package goes away and they must not behave alike:

- **Update** - Mudlet's uninstall immediately followed by an install (a
  self-update through `mdw.swapPackage`, or a player reinstalling the
  `.mpackage`). The player keeps EVERYTHING: widget grouping, rows and
  heights, per-widget font sizes, closed widgets, tab order, dock widths,
  theme, and our own menu toggles.
- **Remove** - `mdw.uninstall()`, reached from the admin menu or the game's
  `Client.GUI` `mudletui = "remove"`. It takes every registered game package,
  restores the main console font and background, DELETES the layout file and
  then removes MDW. Nothing is kept, deliberately.

Only two of those live in this package's own state: `mdw.config` (dock widths,
theme, font sizes) and `mdw.gameSettings[mdwui.packageName]` (our toggles),
both of which survive in memory across a package swap. Everything per-widget -
which is what a player actually means by "my layout" - exists ONLY in MDW's
layout file, so an update is preserved or lost entirely by whether that file
is still intact when MDW next reads it. Three separate things used to erase
it, and all three guards must stay:

1. `mdwui.onUninstall` holds MDW's layout-save lock (`mdw.deferLayoutSaves` /
   `mdw.resumeLayoutSaves(false)`) across its whole body. Every
   `widget:destroy()` asks MDW to save, and `saveLayout` rewrites
   `layout.widgets` from the LIVE registry - so a dismantle that saves as it
   goes writes a file with this package's widgets missing. MDW's own reap
   (`cleanupGame`) holds the same lock, but which of the two
   `sysUninstallPackage` handlers Mudlet runs first is not ours to choose.
2. The late-join at the bottom of `Init.lua` is ARMED a tick late, not run.
   Mudlet runs a package's scripts INSIDE `installPackage`, so building there
   happens before anything has re-read the layout - it stamped the first-run
   defaults over the saved file, and `mdw.rebuild()` on the following
   `sysInstallPackage` then restored those defaults faithfully. A tick later
   the rebuild has already happened and the late-join is a no-op; when there
   is no install (a script re-run in the editor) it still builds.
3. `defaultGroup` only groups widgets THIS build created (the `created` map
   in `buildUI`). Neither half of the old test was enough: `_pendingStackId`
   is consumed by `mdw.rebuildStacksFromLayout` at the end of a setup, and
   `widget.stackId` is set on every brand-new widget because MDW wraps each
   one in its own home stack. A second build in one session is ordinary - MDW
   re-asserts a registered package's onReady on `sysInstallPackage`, landing
   on the same event as our own `mdw.rebuild()`.

Each of the three has its own check in the smoke suite (section 12f); removing
any one of them fails a different one.

MDW holds up its half as well, since 0.6.9 - which is what the pin buys:
`mdw.runReadyCallbacks(name)` called while the UI is up - a re-join -
brackets the callbacks with `mdw.reloadPendingLayouts()` and
`rebuildStacksFromLayout()`, so a consumer that comes back WITHOUT a full
`mdw.setup()` still gets the player's layout rather than its own defaults.
Guard 1 above is the consumer side of that same contract, and MDW's README
now asks every consumer for it. The three guards here do NOT become optional
because of it: they are what makes the ordinary path - `mdwui.onInstallPackage`
finishing a swap with `mdw.rebuild()` - preserve a layout at all, and the
suite still passes with them in place under 0.6.8. What 0.6.9 adds is the
path this package does not take itself, so that a re-join by any other route
lands on the player's layout too.

## Keyboard command surface (`ui`)

`Commands.lua` holds the dispatcher `mdwui.command(line)`; `src/aliases`
holds the only shipped alias, a one-line shim into it. The alias and the smoke
suite both enter through that one function, so a check against
`mdwui.command` is a check against what the player types. It must
NEVER `send()` unknown input - the server has no `ui` command - and every MDW
0.4 capability it calls is guarded on existence (`capability("focusWidget")`),
the same style as the rest of this package. All output goes to the MAIN
console - the surface is typed, so its answers belong in the stream the
player typed into, not in a widget that may be hidden or closed - and it
speaks
`cecho`/`cechoLink` with Mudlet's NAMED colours (its local `P` table).
`Update.lua` is the only other module that does, for the same reason and
with its own `P`; the widget renderers keep `decho` and the RGB palette
transcribed from the web CSS. Angle-bracket placeholders (`ui show <widget>`) are safe in that output:
Mudlet prints an unrecognised tag literally, so only `<r> <b> <i> <u> <s> <o>`
and real colour names must be avoided - text from the GAME still goes through
`plain()`, since a quest title could contain either. The overview and
`ui help <verb>` come from ONE source: the `OVERVIEW` table for the screen,
the command table's own `usage`/`help` for the detail, so a new verb cannot be
listed in one and missing from the other. The overview is a config-style status
table (OVERVIEW sections of {cmd, link, opts, value getter}): command, live
value, options; the on/off section comes first and the options column
word-wraps at 80 columns. A new verb gets a row there, with a value getter when
it has a state.
Widgets resolve as `mdwui.widgetSynonyms` first, then `mdw.findWidget` (exact
name, exact title, unique prefix), and print by TITLE - group names never
reach the player. Numpad walking ships as native Mudlet keys -
`src/keys/keys.json` (the `Numpad Walking` folder) and
`src/keys/Numpad Walking/keys.json` (keypad 1-9, minus, plus: NumLock-on codes
ONLY, because macOS stamps the Keypad modifier on the arrow keys too) - and
`ui numpad` just flips that folder with `enableKey`/`disableKey`;
`mdwui.config.numpadKeyFolder` must equal the folder name, and the smoke suite
checks the JSON against the web client's `codeShortcuts`.
`mdwui.applyNumpadKeys` (called from `buildUI`) re-applies the folder's on/off
state on every build. Rule: every new widget or player-facing toggle gets a
`ui` verb and a smoke check in the same change.

The `Sound` HEADER menu is the other half of that split, and the rule between
them: a gear row is one action, a header menu is a SET of choices. It is the
web client's site-nav sound menu - slider, Mute, the transport (Play, Stop,
Prev, Next), divider, Repeat/Shuffle, catalog, who picks the music, Clear
playlist - and it
REPLACED a Music widget that drew the same panel: one surface for sound, in the
place the web client puts it. The transport sits ABOVE the divider with the
volume and Mute rather than at the foot of the card: it acts on whatever is
playing, the login intro that plays before either payload lands included, so it
must not sit behind a scroll of songs - the same argument that puts Repeat and
Shuffle over the list. Mute is not a substitute for Stop: it takes the sound
effects with it and leaves the track running underneath. The widget is retired
on sight in `buildUI`, beside `PlayerJournal`, because a saved layout still
restores it. A track row carries the web's two controls on ONE row - the box
adds to the playlist, the title plays - via MDW's `onCheck`, which was added
for this menu rather than working around a row with one click.
`mdwui.setupSoundMenu` (Music.lua) declares it from `buildUI` the same way, and
`mdwui.onUninstall` withdraws it by hand for the same reason
(`mdw.gameHeaderMenus` outlives a teardown too). It is the ONE MDW call in
`buildUI` that is guarded on existence as well as covered by the version
gate: `setupSoundMenu` also runs from the `Game.Music` and `Char.Audio`
handlers, which fire under any MDW, a refused one included. Two
things about it are load-bearing: MUTE is Mudlet's own
`setConfig("muteMediaGame")`, never a volume of zero through GMCP, because the
web client mutes client-side too and a zero would overwrite the levels the
player chose; and the muted state reaches the button by RE-DECLARING the menu,
since `title` must be a plain string. It is the WORD "(Muted)", not an icon:
the header draws at `headerMenuFontSize`, where a speaker glyph is too small
to read as anything - tried in a live client with two glyphs merged into the
bundled font, and both the icon and the font change were reverted.

The gear (admin) dropdown is MDW's, and `mdw.addMenuItem` (MDW 0.7, which is
what the current pin buys) is how this package puts a row in it -
`mdwui.setupConnectionMenu`, declared from `buildUI` so MDW stamps the row with
this package and reaps it with us. Unguarded, like every other MDW call inside
`buildUI`: the row is not a garnish, since the Connection panel is closed on a
first run and the gear is where a player finds it. `mdwui.onUninstall`
withdraws it by hand all the same, because `mdw.gameMenu` survives a teardown
and the order of two `sysUninstallPackage` handlers is not ours to choose.

## Version exposure (Willowdale package convention)

Every Willowdale package exposes `<ns>.version` as a plain string matching
its mfile "version", assigned at script-load time: `mdw.version`,
`mdwui.version`, `mapper.version` (the mapper's is build-substituted from
`__VERSION__`). Read another package's version only at runtime and guarded -
`(mapper and mapper.version) or "not installed"` - never at load time. The mapper
clears `mapper.version` when it is uninstalled, so a missing version means a
missing mapper, and the top bar then shows "Mapper: not installed" and the `ui`
overview "Mapper not installed". The smoke suite
enforces that `mdwui.version` matches the mfile; bump them together.

The top bar (`mdwui.renderTopBar`, Init.lua) shows who is playing, the
connection timer and the UI, MDW and mapper versions, and has two homes,
picked per build by what the running MDW offers. On an MDW with
`mdw.setHeaderStatus`, `mdw.headerStatusColumns` and `mdw.barHeightForLines`
(the two-row bar the time bar below needs) it lives in MDW's header
row, after the last menu button, as the web client's toolbar does. "Playing
as: Morquin, Lvl. 4, Weaver" (the label `charGold`, the rest `toolbar`, #999;
level and class each only once Char.Info has sent them, and nothing at all
before a name) is MDW's CENTRE part, centred on the window as long as there is
room; this package sends no left part. The right part is "Connection time:
HH:MM:SS" (`toolbar`), four spaces, then the versions in their strip colours.
MDW places the parts, slides the centre part aside when the middle of the
window would bring it closer than its gap to the buttons or to the right
part, and hides a part that does not fit; `renderHeaderStatus` picks the
richest text whose two parts together are no longer than
`mdw.headerStatusColumns()`, which is MDW's own fit test, so the player loses
pieces rather than parts, in the user's order: the mapper's version, MDW's,
ours, the "Playing as" group, then the "Connection time: " label, leaving the
bare clock. That build makes no `WillowdaleTop` bar, removes one an earlier
build left, and puts the time bar above the game text instead. Three things
re-pick the text: the 1s ticker, a
`sysWindowResizeEvent`, and `setupSoundMenu` (a retitled Sound button moves
where the buttons end); a menu font change is picked up on the next tick.
`minMdwVersion` was NOT raised for this, by decision: an older MDW keeps the
strip below and gets no time bar. MDW never updates itself (see the pins in
Config.lua), so a player sees the header row and the time bar once their MDW
has all three functions, which for most means once a later release raises
the pin to such an MDW.

The time bar (`mdwui.renderTimeBar`, Init.lua) is the web client's
`#time-bar`: the `WillowdaleTime` chrome bar, created with `lines = 2` so
MDW sizes it to two rows of the content font and regrows it when the font
family changes. Left, in `charLabel` (#888), "Wanderday, the 3rd of
Thalrunmire (the 6th mire)" over "Turning 312 of the New Growth"; right,
flush to the edge, "Game time: HH:MM" (the value `charGold`) over "It is
now: Day" (the value in `phaseDawn`, `phaseDay`, `phaseDusk` or
`phaseNight`, a phase the web client has no class for in `charLabel`). Both
values sit centred in one slot of 5 columns, or of the longer value's
width, so the two labels line up. It is hidden until the first
Game.Calendar or Game.Clock of the session, and a Game.Calendar without a
`phase` changes nothing, as in the web client. It paints from
`mdwui.state.timeCalendar` and `timeClock`, copies taken from gmcp, because
Engine.Reset wipes gmcp at every login and game time is the same for the
next character: a character switch and a disconnect leave the bar as it is,
like the web client's. Each row stays one column short of the wrap, as in
the strip. Short of width the date drops "(the Nth mire)" first, then the
calendar text is cut; the game time block is never shortened to make room,
and only a bar narrower than the block itself cuts the block. Game.Calendar,
Game.Clock and the bar's `reflow` (every MDW layout pass, live drags and
font changes included) repaint it, and `timeBarText`/`timeBarConsole` skip a
repaint whose text is already on screen, so a Game.Clock in the same minute
changes nothing. Our uninstall removes it; a rebuild (an MDW swap, a package
update) shows it again at once from `mdwui.state`.

On an MDW without them, the top bar is the `WillowdaleTop` chrome bar (MDW
`createBar`): Char.Info name/class and the
connection timer left-aligned, and the UI, MDW and mapper versions
right-aligned - padded to the bar console's wrap width (the same
`mdw.calculateWrap` MDW applies to it). It is ONE row and never wraps: a
MiniConsole shows the last line it holds, so a line that wrapped showed only
its tail - the mapper's version number and nothing else. Short of width it
sheds whole pieces instead, in a fixed order the user chose: the versions
first (static, and the `ui` overview prints them), one at a time from the
right so that ours - the one a bug report asks for - goes last, then the
clock's `Con. Time:` label, then class and level; below that it cuts name and
clock at `wrap - 1`. Two things repaint it and they cover different ground: the
1s ticker carries the connection clock, and the bar's `reflow` (MDW 0.9.1,
passed to `createBar`) carries the WIDTH - MDW calls it after resizing the bar
console on every layout pass, live drag moves included, which is what re-pads
the version group, or sheds from it, as the window or a sidebar is dragged
instead of a tick later.

## Verification (all three before calling work done)

```bash
lua5.1 tests/smoke.lua                      # from repo root; needs ../mdw
~/.luarocks/bin/luacheck src/ tests/        # must be 0 warnings
muddle                                      # builds build/WillowdaleMudletUI.mpackage
```

`src/resources/` ships verbatim into the package ROOT, and the mfile `icon`
names a file in there which muddler ALSO copies to `.mudlet/Icon/` - so the
icon is stored twice and its bytes count twice against every self-update
download. Keep it small for that reason. The bundled
`FiraCodeWillowdale-Regular.ttf` is the face the whole UI draws in - see
"The typeface".

The smoke suite runs the real MDW + this package against `tests/stub_mudlet.lua`
(a headless Mudlet API) and fixture GMCP payloads. Add a check for every
behavior change; if new code uses a Mudlet API the stub lacks, extend the stub.
The harness cannot validate Qt rendering or real GMCP framing - flag when a
change needs a live Mudlet test against the game.

## Releases and self-update

PUBLISHING THE GITHUB RELEASE IS DEPLOYING - pushing main is not. The game
server subscribes to this repo's *release* events; when one is published it
downloads that release's two assets into its own `static/resources/ui/`, which
is the ONLY place an installed client ever looks. There is no deploy-on-push,
by design: a release is a deliberate act with a deliberate payload, so an
ordinary commit - or a mistaken one - can never reach a player.

Consequently NOTHING GENERATED IS COMMITTED. `build/` and `releases/` are both
gitignored; `tools/release.sh` builds the package, generates the feed into a
temp file, and uploads both as release assets. A generated file in git is a
generated file someone can ship by mistake, which is the exact failure this
design exists to remove.

The tag format `vX.Y.Z` and the two ASSET BASENAMES are therefore a contract
with the server's release handler, which looks assets up by name:

- `WillowdaleMudletUI.mpackage` - the package itself;
- `releases.json` - the update feed.

A release published with only one of them deploys a package no feed announces,
or a feed pointing at a package that never arrived. Rename either, or the tag
scheme, and a published release deploys nothing at all.

Changelog entries land under `## Unreleased` in `CHANGELOG.md` in the same
commit as the change, player-facing only - so the notes for a release exist
before the release does. `tools/release.sh X.Y.Z` is the ONLY way a release is
cut: it bumps `mfile` and `mdwui.version` together (the smoke suite asserts
they match), promotes `## Unreleased` to `## X.Y.Z - <date>`, generates the
feed from that changelog, runs the three verification steps, commits
"Release X.Y.Z" (SOURCE ONLY), tags `vX.Y.Z`, pushes main, and publishes the
release with both assets attached - which is the deploy. An empty
`## Unreleased` is a hard stop, as is a feed whose newest entry is not the
version being cut, and any failure from the bump onwards restores the tree.
Never bump a version, tag, or publish by hand.

The feed is GENERATED at release time, never hand-edited and never committed -
`tools/changelog_to_releases.lua` turns `CHANGELOG.md` into it, so the notes a
player is shown and the notes in the repo cannot drift apart. Its shape is the
game server's, shared with the mapper package: a JSON array, newest first, of
`{ version, released, changes[] }`, plus `mdw` on the newest entry - the MDW
that release requires, read from `mdwui.minMdwVersion`, which the updater
installs FIRST (`mdwui.requiredMdwVersion`) so the new package never lands on a
framework its build gate refuses. The heading pattern's digit class excludes
`## Unreleased` in the generator exactly as it did in the package's old
parser - work that is in no release must never be offered as one.

The updater in `Update.lua` therefore reads two fixed URLs
(`mdwui.releasesUrl`, `mdwui.packageUrl` in `Config.lua`) and constructs
neither:

- it fetches `releases.json`, decodes it with `json_to_value` (the same
  decoder the Journal reads book documents with - the package has one JSON
  parser, not two), and takes the entries newest-first;
- it compares against `mdwui.version` with the existing `mdwui.versionAtLeast`
  - no second comparison implementation;
- it downloads the package from ONE fixed path. The version is carried through
  for the message and the filename, but it does not select what arrives, so a
  feed and a package can never disagree about where to look.

A feed entry is remote text from a server having a possible bad day: a
non-array, a missing version, a wrong-typed field are each skipped rather than
thrown, because an error inside a download handler costs the player the update
path entirely.

Move the server paths and every installed client silently loses its update
path - they have no other way to find a release.

The server side of this lives in the game's own repo (its release-event
handler); `RELEASE_DEPLOY_HANDOFF.md`, gitignored like the other cross-repo
notes, is the spec it was built from.

The updater's own invariants, none of them obvious from the code:
`mdwui.state`'s `update*` keys are read across the swap - the watchdog armed by
the OLD script run is what the NEW one silences by setting `updateInstalled`,
so those keys must stay on `mdwui.state` (seeded with `or`) rather than in a
module local. Both of the swap's timers are created AFTER `uninstallPackage`,
because our own cleanup runs inside that call and `killAllTimers` would
otherwise take the pending install with it. The in-flight guard is a TIMESTAMP
with a 60s staleness window, never a boolean: Mudlet does not raise
`sysDownloadDone` or `sysDownloadError` in every failure mode, and a boolean
would wedge the checker for the session. Feed text is REMOTE text and
goes through `plain()` like anything from the game.

Update checking has deliberately NO periodic timer: once per session, plus on
demand via `ui update`. A player who wants a poll can type one. WHEN that one
check happens is load-bearing and not obvious: it is armed by the first
`gmcp.Char.Info` - the earliest honest signal the player is IN the game, since
the server only sends it once a character is selected - and NOT by `buildUI`,
where it used to live. A build is profile load, so a check armed there printed
its offer through the connection banner, the username prompt and the character
list. Even Char.Info only ARMS it: `mdwui.scheduleUpdateCheck` waits
`AFTER_LOGIN_SECONDS` so the game's own login block (latest-change note,
inbox line, room) finishes first. Its armed marker is a TIMESTAMP, like the
in-flight guard and for the same reason - an MDW teardown kills our timers, so
an armed check can vanish, and a stale marker lets the next Char.Info arm a
fresh one rather than the session losing its only check.

The offer is an INTERRUPTION, not a reading room: it shows the NEWEST
release's notes only, capped, however far behind the player is - "should I
take this?" is answered by the top of the feed - and counts the rest in one
line pointing at `ui update notes`, which prints every change since the
installed version from the list the check already parsed (no second
download). Showing every newer release is what once put forty lines of
changelog and a "(93 more lines)" apology across someone's login.

It is also SPACED: blank lines above the block, below it, and between the
notes and the install line, because it lands between a room description and
whatever the player types next. The unasked-for check leads with a magenta
headline saying what it is before any version numbers appear; `ui update`
skips that line, since someone who typed the question is already looking at
the answer. The `[ UI - ]` tag around it stays gold either way - the marker a
player scans back for must never change colour with the message, which is why
the hue goes on the body and not on `mdwui.say`.

The install is reachable BOTH ways - the offer's underlined `Click here to
install the update` link and `ui update install` - because the link is a mouse affordance and this
surface is a keyboard one. Link and typed command look exactly like the
mapper's update offer (ForestGreen underlined words, the command in yellow on
the same line), so the two packages' offers read as one convention; change
one and change the other. The underline is permanent, not on hover: Mudlet
styles hover only on OSC 8 links from the game, whose clicks can only send
text to the server. Installing NEVER happens on its own: the check prints the new
version and its notes with a link, and only that link installs. The swap
itself is defensive because a failed one leaves a player with no UI at all -
verify the download BEFORE touching the installed package (zip magic `PK`,
plausible size), then uninstall and install; defer `installPackage` by one tick
so Mudlet's installer is not re-entered from inside its own event; and arm a
watchdog that prints a manual-install link if the swap has not completed by the
time it fires.

A PROFILE SAVE can stop the swap halfway, and an MDW-first update always swaps
into one: Mudlet refuses every uninstall while it saves the profile (nil back,
no event), Mudlet 5 queues every install behind the save and answers true at
once, and installing MDW is what starts the save the UI swap lands in a second
later. Unhandled, the uninstall was refused, the queued install was refused
over the copy still installed, and the update stopped at "Installing..." with
nothing said. `mdw.swapPackage` (MDW 0.9.6) checks the package list, retries a
refused uninstall after 1, 2, 4 and 8 seconds and answers `"retrying"` or
`"queued"`; `swapNow` then says so and arms the watchdog (`PENDING_WATCHDOG_SECONDS`)
on a bare timer. The manual-install link REPLACES the package through
`mdw.swapPackage` while Mudlet still holds the old copy, because an install
over it is refused. The fix reaches players on older copies of this package
too: their updater installs the pinned MDW first and then calls ITS swap -
which is why the pin was raised to 0.9.6 and must never drop below it.

## Bootstrapping MDW

Mudlet resolves NO package dependencies - the mfile's `dependencies` field is
read by the package exporter and by nothing else - so a player who installs
only this package would meet `buildUI`'s version gate and one line of
explanation instead of a UI. `mdwui.ensureMdw()` (bottom of
`Update.lua`, reusing the updater's `verified()`, its download-path
dispatch and its in-flight guard) therefore installs MDW itself.

The pin lives in TWO constants in `Config.lua` and they move TOGETHER:
`mdwui.minMdwVersion` (what the code needs) and `mdwui.mdwUrl` (where to get
it). Adopting a newer MDW API means raising both in one edit; never pin
"latest". MDW never updates itself, by design - a framework swap is only safe
when the thing built on it says so - so this package is the only thing that
ever moves its framework, and it moves it in ONE direction: a player running
an MDW newer than the minimum is left alone.

The rules that keep a bootstrap from costing a player the UI they already
have:

- Download, verify, THEN uninstall. `uninstallPackage("MDW")` takes the whole
  UI down with it, so a GitHub error page must never get that far - same
  order, same `verified()`, as the self-update.
- Uninstall only when `table.contains(getPackages(), "MDW")`: absent is the
  ordinary case, and Mudlet just refuses to install over a name it holds.
- An MDW installed as a MODULE is refused outright, with the manual URL:
  `getPackages()` does not list modules, so the check above would read
  "absent" and leave a package named MDW beside the module - two copies of
  the `mdw` singleton over one UI, which is the very thing keeping MDW and
  this package separate packages is meant to prevent. A module is a
  deliberate choice by the player and stays theirs to update.
- The install `tempTimer` is created AFTER `uninstallPackage`, because MDW's
  teardown runs our own `mdw.onTeardown` hook and `killAllTimers` would take
  the pending install with it. Same rule as the package swap, one step more
  lethal.
- A refused MDW uninstall is retried before any install is offered: Mudlet
  refuses while it saves the profile, and an install over the copy it still
  holds is refused in turn. Same 1, 2, 4, 8 second ladder as `mdw.swapPackage`,
  on bare timers (see "Lifecycle discipline").
- One attempt per session per requirement (`mdwui.state.mdwFetchedFor`), and
  every failure path prints `mdwui.mdwUrl` so a player behind a proxy can
  finish by hand.
- Nothing "activates" the UI afterwards: MDW's install runs setup -> onReady
  -> buildUI and this package only ever seeded `mdw.onReady`, so the UI builds
  itself. Do not add an activation call.

Triggers are events, NEVER script load: our own `sysInstallPackage` (deferred
a tick - Mudlet's installer must not be re-entered from inside its own event)
and `sysLoadEvent`. Calling `ensureMdw` at load time would read an
`mdw.version` that arrives a moment later and throw away the load-order
freedom the MDW contract guarantees. `buildUI`'s gate stays exactly where it
is: it is what protects the session when the bootstrap cannot run, and its
message keeps the manual URL for that case.

## Style

Comments explain WHY, not what - constraints the code cannot show, usually a
guide section number or a web-client behavior being matched. Don't extract a
function for something just as clear written inline.

## Developing with agents

- The main session plans, designs and reviews, whatever model it runs on (Fable
  5.1 by default). Code is written by the `implementer` agent
  (`.claude/agents/implementer.md`, `model: opus`, effort `xhigh`), started with
  the Agent tool and a self-contained brief: the agreed plan, the files
  involved, the rules of this file that bear on it, and what done means. The
  agent does not see the conversation.
- Exceptions the main session does itself: trivial edits (a few lines, a config
  or data tweak, a doc fix), and reading, planning and review of any size. A
  main session that itself runs Opus may write the code directly, since the code
  is Opus's either way.
- The main session reviews the agent's change before anything is reported done,
  stages by explicit path and commits it; the agent never commits, stages,
  pushes or deploys. `CHANGELOG.md` and the version stay with the main session
  too - see `/commit` and "Releases and self-update" above.
