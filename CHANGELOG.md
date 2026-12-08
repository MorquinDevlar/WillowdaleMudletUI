# Changelog

Only what a player notices: widgets, commands, keys, and the things that go
wrong for them. Development tooling, tests, and Claude Code commands are not
listed here - anyone who cares about those reads the code.

An entry is written under `## Unreleased` in the same commit as the change it
describes. That way the notes for a release already exist when the release is
cut, instead of being reconstructed from the git log after the fact.
`tools/release.sh X.Y.Z` promotes `## Unreleased` to `## X.Y.Z - YYYY-MM-DD`,
leaves a fresh empty `## Unreleased` behind, and publishes the promoted body
verbatim as the GitHub release notes.

Installed clients read this file too: every release turns it into the update
feed (releases.json), and the updater shows a newer release's notes from it.
Everything written here is text a player will eventually be shown.

**A dated `## X.Y.Z` section is published history: never edit one.** The
update feed is REGENERATED from this whole file on every release, so changing
an old section rewrites notes players have already been shown. New entries go
under `## Unreleased` and nowhere else - anchor on that heading itself, not on
whatever bullet happens to sit below it, because the last release promoted
those bullets into the section above. `tools/release.sh` refuses to release
when a released section no longer matches the copy at its tag.

The release tag format `vX.Y.Z` and the asset names
`WillowdaleMudletUI.mpackage` and `releases.json` are a contract - publishing a
release is what deploys it, and the game server's release handler finds the two
assets by name - so none of them may change.

## Unreleased

## 0.8.1 - 2026-12-08

### Changed

- When you are several releases behind, the update offer's line about the earlier releases stands on its own, with `ui update notes` in yellow.

## 0.8.0 - 2026-12-08

### Added

- A strip above the game text shows the calendar, the game time and whether it is dawn, day, dusk or night.
- The bar at the top of the window shows who you are playing, your connection time and the UI, MDW and mapper versions.

### Changed

- `Sidebars`, `Widgets`, `Font Size` and `Theme` are rows in the gear menu at the top left, and each opens beside it.
- The connection time reads like 00:12:53 and goes back to 00:00:00 when you disconnect.
- The mapper's version reads "not installed" when the mapper is missing.
- Requires MDW 0.11.0, which the update installs first. With it, group tabs
  keep a small gap to the panel above them, and the Communications panel
  re-wraps its text while you drag a sidebar edge, not only when you let go.

## 0.7.0 - 2026-12-07

### Added

- An input bar puts Mudlet's input line under the prompt bar, on a Mudlet that can place it.
- `ui input [on|off]` and a Sidebars menu row turn the input bar off and on.

### Changed

- The prompt bar sits on the game text's background, and its settings button is a burger.
- Scrollbars in the main window and every widget are thin and rounded.

## 0.6.2 - 2026-12-07

### Changed

- The update offer's install link reads "Click here to install now" and is underlined.

### Fixed

- `Journal` entries showed colour markup such as `<ansi fg="command">` around words.

## 0.6.1 - 2026-10-30

### Added
- `Sound` menu: Play, Stop, Prev and Next sit on one row under the volume slider.
- `ui music play` and `ui music prev` are new, and `ui music repeat` takes off, all or one.

### Changed
- Repeat is off, all or one, stepped by a click in the `Sound` menu, and no longer shows ticked while off.
- The `Sound` menu ticks the row of whoever picks the music, "Play playlist" or "Let the game pick the music".
- "Let the game pick the music" keeps your playlist; a new `Clear playlist` row and `ui music clear` empty it.
- The "(playing)" mark and `ui music` name the track you actually hear, in server mode too.

## 0.6.0 - 2026-10-23

### Added
- Your hits, crits and misses show briefly on the enemy bars in `Combat` and the prompt bar's enemy gauge.
- The HP gauges in `Combat` and the prompt bar flash red when you are hit, with the damage you took.
- After a fight, `Combat` shows the game's summary of it and stays in front until you leave the room.
- When something attacks you before you act, `Combat` names it for two seconds.
- Each of the four has a switch in the `Combat` menu and under `ui combat`: `hits`, `pulse`, `summary` and `alert`.
- `Equipment` and `Inventory` show the focus crystal set in a staff, or -nothing- for an empty socket.

### Changed
- `Comm` shows emotes in the Room tab and whispers in the Tells tab.

## 0.5.11 - 2026-10-03

### Changed
- Tattoo tooltips in `Equipment` and `Inventory` name the slot the tattoo fills, such as Back ink.

### Fixed
- Item menus offer Sell in every room with a merchant, and only there.

## 0.5.10 - 2026-10-03

### Changed
- `Equipment` groups a Weaver's four tattoo slots under Tattoos, leaving Neck alone under Jewelry.

## 0.5.9 - 2026-10-03

### Changed
- `Equipment` names a Weaver's tattoo slots Hand ink, Chest ink, Back ink and Face ink.

## 0.5.8 - 2026-09-27

### Added
- The HP gauges in `Combat` and the prompt bar show a barrier as a purple stretch after your health.

### Changed
- A narrow top bar drops its versions one at a time, the mapper's first and the UI's last.

## 0.5.7 - 2026-09-24

### Changed
- The top bar's connection clock now reads `00h00m58s`.

### Fixed
- When the window is too narrow, the top bar drops the versions first instead of showing only a version number.

## 0.5.6 - 2026-09-24

### Fixed
- An update that also installs a newer MDW no longer stops at "Installing..." halfway through.
- The manual install link shown after a failed update now replaces the old UI instead of failing.

## 0.5.5 - 2026-09-24

### Changed
- Auto-targeting the next enemy no longer echoes its command into your main window.
- Walking and fighting redraw far less of the UI, most of all with the Journal open on Quests.

### Fixed
- Switching characters no longer leaves the previous character's fight in the Combat widget and prompt bar.

## 0.5.4 - 2026-09-21

### Added
- Your companion's health bar in the Combat widget, between your own gauges and
  the enemy bars. It shows whenever your companion is out, grouped or not, and the widget's
  settings menu has a `Companion` row to turn it off (`ui combat companion off`).

## 0.5.3 - 2026-09-10

### Added
- A `Stop the music` row in the Sound menu, and `ui music stop` from the keyboard.

### Changed
- Floating panels snapped together move as one, and a dragged float border snaps to its neighbours.

### Fixed
- Map symbols such as the garden florette and tundra snowflake showed as a
  missing-glyph box in the mapper.

## 0.5.2 - 2026-09-07

### Added
- A "Sound" menu in the header bar, next to Font Size and Theme - the web
  client's own sound menu: a volume slider you drag with Mute beside it,
  Repeat and Shuffle, the music catalog with a tick box for the playlist and
  a title that plays, and rows to play the playlist or clear it and hand the
  music back to the game. The button reads "Sound (Muted)" while muted, so you
  can see at a glance whether the game is making noise. Mute is Mudlet's own
  client-side mute, so your volume levels are untouched and come back exactly
  as they were. Needs MDW 0.9.3; on an older MDW the rest of the UI is
  unaffected and the menu simply does not appear.
- `ui music mute [on|off]` silences the game's music and sound effects from
  the keyboard - the same switch as the Sound menu's Mute box, and it leaves
  your volume levels untouched.
- `ui music clear` empties your playlist and hands the choosing of music back
  to the game, the keyboard route to the Sound menu's last row.

### Removed
- The Music widget. The Sound menu above carries everything it did, in the
  place the web client puts it, so the panel is gone rather than duplicated -
  it disappears from your layout on the next start, and `ui show music` is no
  longer a thing to type. Everything else about music is unchanged, including
  the whole `ui music` command.

### Fixed
- Playing a track now keeps it playing. The report that a track finished names
  the file it was, so the stop that happens as one track hands over to the next
  is no longer read as the end of a track and no longer jumps your playlist to
  the top a second after you asked for something else.
- Picking a song in the Sound menu while another was playing stopped the music
  instead of switching to it. The interrupted track was being reported to the
  server as having finished, which advanced the playlist straight past the
  song just picked.

### Changed
- Every music track that finishes is now reported to the game, not only the
  ones on your playlist. The login music can play to its end before your own
  track or the music of the place you are standing takes over.
- Affect durations now line up in a column down the right edge of the panel
  instead of trailing each name, and a permanent affect reads "Permanent"
  rather than "perm", in a faint italic against the lighter countdowns.
  Permanent affects also sort to the top of the list, so an expiring
  countdown no longer reshuffles the rows around them.
- The gear menu's Connection Stats row is now a plain "Show connection
  stats" / "Hide connection stats" action instead of a checkbox, and the
  wording follows the panel however you closed it - the row, the Widgets
  menu, or the panel's own X.
- The left sidebar now starts 320px wide instead of 250, so the Character and
  Affects panels fit their two columns without clipping names. Only on a
  profile that has never had the sidebar dragged: your own width still wins,
  and `ui reset` returns to 320.

## 0.5.1 - 2026-09-06

### Changed
- The Connection Stats panel now opens tucked against the top and right edges
  of the main window and STAYS on them: drag a sidebar wider, toggle one, or
  resize the window and the panel moves with the edge instead of ending up
  over the sidebar. Move it yourself and it goes back to staying exactly where
  you put it. Needs MDW 0.9.2, which the UI fetches for you if you are on an
  older one - it is what carries a panel along with an edge, and what draws
  the lighter border telling you a panel is attached to one.

### Fixed
- Closing the Connection Stats panel with the x on its tab and opening it
  again brings it back where it was, instead of dropping it in the middle of
  the screen. Closing it also stays closed across a restart.
- The top bar's name, level, connection clock and version strip now follow a
  window or sidebar resize as you drag it, instead of staying at the old width
  until the next second ticked over.

## 0.5.0 - 2026-09-05

### Added
- The Connection Stats panel opens floating in the top-right corner of the
  main window instead of taking a slice of a sidebar - clear of the scroll bar,
  and of the right sidebar when you have one. Move or resize it and it stays
  where you put it, every time you close and reopen it.

### Changed
- Dragging a floating panel snaps it flush against the edges of the main
  window and against your other floating panels, so they line up without
  nudging, and it keeps clear of the scroll bar.

### Fixed
- Removing or reinstalling the UI no longer leaves Mudlet warning that the
  "Fira Code Willowdale" font is not installed. The font ships with this
  package, so Mudlet unloads it as the package goes - the main window is now
  handed back to your own font first, and gets ours again when the new copy
  builds.
- Reinstalling the UI no longer moves the Connection Stats panel, and no
  longer reopens one you had closed.

## 0.4.0 - 2026-09-04

### Added
- A Connection Stats panel: transport, whether compression is running and
  which kind, the bytes the server sent, the bytes that reached the socket,
  and the share saved with its ratio. Only the server can measure this, so the
  panel asks for it every two seconds while it is open and does not ask at all
  while it is closed. Refresh at the top of the panel asks on demand.
- The panel starts closed. The gear menu at the top left opens it, and that
  menu now carries this UI's own entries above Rebuild UI and Uninstall.
- `ui connection` prints the same figures in the main window. `ui show conn`
  opens the panel; `ui refresh connection` pulls fresh numbers without it.
- The AE gauge shows the part of your aether that is bound. A Weaver's Spirit
  Shield holds a share of the pool in reserve and recovery cannot refill past
  what is left, so that share sits as a dimmed segment at the full end of the
  bar, in the prompt bar and the Combat widget, with your aether running up to
  meet it. The numbers beside the bar stay your true current and maximum.
  With nothing bound the gauge looks exactly as it always has.
- A Music widget, in the right dock beside the Journal: a volume slider, then
  every track the world has, with a box for your playlist and the title to
  click to play it. Whatever is playing is highlighted. Repeat and Shuffle sit
  under the list.
- `ui music` does the rest from the keyboard: bare for what is playing, your
  playlist and your levels, then `ui music repeat on`, `ui music shuffle off`,
  `ui music mode server|playlist` for who picks the track, `ui music next`,
  `ui music stop`, and `ui music volume combat 40` for any of the four sound
  levels.

### Changed
- Clicking something in a widget no longer echoes the command it stands for
  into your main window. The game still answers as it always did.

## 0.3.0 - 2026-08-30

### Added
- The Equipment widget shows how much of each item you are channelling.
  Every worn piece carries its percentage between the slot label and its
  name, the same as the game's own equipment list, colored by how much of
  the item you hold: blue at full strength, then green, yellow and orange
  as the share falls, and red at the bottom. Each piece also carries its
  item level in parentheses before the name. `Att:` and `Lvl:` headings sit
  on the Weapons line over their columns whenever you have gear on.

### Fixed
- Taking an update no longer prints a Lua error part way through
  (`invalid key to 'next'`). The swap ran while Mudlet was still working
  through the handlers for the event that started it, which could also stop
  other packages' handlers for that event from running at all.

## 0.2.2 - 2026-08-25

### Fixed
- The UI now applies its typeface as the last step of every build, and
  checks again a moment later. Mudlet sometimes loads a package's font
  after it has run the package's scripts, which left the main console in
  a font nobody chose while the widgets used the right one.
- Updating the UI no longer resets your layout. Widget grouping, per-widget
  font sizes, closed widgets and sidebar widths now come back exactly as you
  left them after an update; only removing the UI clears them, as before.
- The game's own "remove the UI" and "update the UI" commands work again
  after a change on the server side.

### Changed
- The UI now needs MDW 0.6.9, and updates MDW for you if you are on an older
  one. That is the version which hands a package its saved layout back when
  it is reinstalled, so the two halves of the fix above are in place together.

## 0.2.1 - 2026-08-23

### Changed
- The update offer has room to breathe: blank lines above it, below it, and
  between the changes and the install line, so it no longer runs straight on
  from the room you are standing in.
- It also opens with a line in magenta saying a new version is ready, so you
  can tell at a glance what it is before reading any version numbers. Typing
  `ui update` yourself skips that line - you already know what you asked.

## 0.2.0 - 2026-08-23

### Changed
- The update offer no longer lands on top of your login. It waits until you
  are in the game with a character chosen, then a few seconds more, so the
  connection banner, the username prompt, the character list and the game's
  own welcome all go past first.
- An update offer is now a few lines instead of a screenful: the newest
  release's changes, and a count of the older ones behind it. Type
  `ui update notes` to read every change since the version you have.

## 0.1.23 - 2026-08-22

### Changed
- Needs MDW 0.6.8, which the UI fetches for you. It stops the layout being
  rewritten dozens of times while the interface is built or taken apart, which
  is what left widget sizes wrong after an update.

## 0.1.22 - 2026-08-22

### Fixed
- Widget sizes survive an update. Tearing the UI down was overwriting your
  saved layout as it went, so a group could come back collapsed - the Equipment
  group in particular - and stay that way. Needs MDW 0.6.7, which the UI
  fetches for you.

## 0.1.21 - 2026-08-22

### Fixed
- The interface comes back after an update that also replaces MDW. It was
  returning with the header, top bar and prompt gauges but empty sidebars, and
  only `ui rebuild` brought the widgets back - the UI now does that itself, as
  the last step of every update.

## 0.1.20 - 2026-08-22

### Changed
- Needs MDW 0.6.5, which the UI fetches for you before it updates itself.

## 0.1.19 - 2026-08-22

### Fixed
- If the interface does not come back after an update, the UI now notices and
  rebuilds it, instead of leaving you to type `ui rebuild`. It says so when it
  happens.

## 0.1.18 - 2026-08-22

### Fixed
- The interface comes back by itself after an update, instead of returning
  with only the prompt bar and needing `ui rebuild`. MDW now restores it when
  Mudlet reports the package installed, rather than the UI waiting a second and
  hoping.

## 0.1.17 - 2026-08-22

### Changed
- Needs MDW 0.6.3, which the UI fetches for you before it updates itself. That
  MDW fixes an update coming back with the prompt bar and no widgets, and
  drops the header bar and widget titles to the same font size as everything
  else.

## 0.1.16 - 2026-08-22

### Fixed
- After an update, the interface comes back on its own. It could return with
  only the prompt bar, leaving the widgets missing until you typed
  `ui rebuild`.

## 0.1.15 - 2026-08-22

### Changed
- Needs MDW 0.6.1, which the UI fetches for you before it updates itself.

## 0.1.14 - 2026-08-22

### Changed
- When an update needs a newer MDW, the UI now fetches MDW **first** and then
  updates itself. Before, it installed the new version and then discovered it
  could not start, so you were left with no interface until the framework
  caught up.
- Messages are now written `[ UI - like this ]`, matching MDW's, with a blank
  line between one topic and the next instead of a single unbroken block.

## 0.1.13 - 2026-08-22

### Changed
- Updates are now carried out by MDW rather than by the UI replacing itself,
  so a refused install is reported at once instead of after a twenty-second
  wait. Needs MDW 0.6.0, which the UI fetches for you.

## 0.1.12 - 2026-08-22

### Fixed
- An update that needs a newer MDW now fetches it. If MDW had already been
  installed for you earlier in the same Mudlet session, the UI would decline to
  fetch a newer one - silently - and sit there refusing to build. Reloading the
  profile was the only way out.

## 0.1.11 - 2026-08-22

### Changed
- The UI now asks for MDW 0.5.1, and fetches it for you if you are on an older
  one. You will see the interface disappear for a moment while MDW is replaced,
  then rebuild itself.

## 0.1.10 - 2026-08-22

### Added
- A finished update now says so, and names the version you are on, instead of
  going quiet and leaving you to wonder whether it is still working.

## 0.1.9 - 2026-08-22

### Fixed
- Clicking a crafting material in the forage bag no longer offers to eat it.
  Eat is offered for food, and for anything the game says is eaten.

## 0.1.8 - 2026-08-22

### Fixed
- Updating installs again. The new package was being handed to Mudlet before
  the old one had finished being removed, which Mudlet accepted and then
  quietly ignored, so every update ended at "the update did not finish
  installing" until it was installed by hand.

## 0.1.7 - 2026-08-22

### Fixed
- The Equipment, Inventory and Forage group finally opens at a useful size. It
  had been stuck at the framework's default height on every profile and every
  version, whatever the setting said, so an equipment loadout arrived already
  scrolled past its first lines.

### Changed
- Widget heights are now worked out from the font you are using and the number
  of rows a widget has to show, rather than a share of the window - so a full
  equipment loadout fits on a laptop and does not waste half a large screen.

## 0.1.6 - 2026-08-22

### Fixed
- An update that took a few seconds to install was reported as failed while it
  was still going. The wait is now longer than the message that reports it,
  and when an update really does fail the message says what went wrong rather
  than only that it did.
- Removing the UI now removes the whole interface - the MDW framework this
  package installed, the saved layout and the font it applied - instead of
  leaving the framework behind.

### Changed
- `ui height <widget>` with no size now tells you the row's height and its
  share of the window, instead of explaining the syntax.

## 0.1.5 - 2026-08-21

### Changed
- When an update cannot install, the message now says so in red and the link
  reads "Click here to manually install the update", so a failure is not lost
  among ordinary output.
- The Equipment, Inventory and Forage group opens taller again, so a full
  equipment loadout is visible without dragging. First-run layout only - if you
  already have a layout saved, `ui reset confirm` is what puts the new
  defaults back.

## 0.1.4 - 2026-08-21

### Fixed
- Updating no longer fails silently. The install now waits for Mudlet to
  actually release the old package instead of guessing at a delay, so it goes
  in as soon as the client is ready rather than being refused without a word.
  The same fix covers installing a newer MDW over an older one.

## 0.1.3 - 2026-08-21

### Added
- The game can now ask the UI to remove itself, or to check for an update, and
  the UI does it.

### Changed
- Inventory, Equipment and Forage open with room to show a full inventory
  without scrolling, and Affects and Keyring no longer take more height than
  they use. This is the first-run layout only - once you have moved or resized
  anything, your own layout is kept.

## 0.1.2 - 2026-08-21

### Changed
- Updates now come from the game server rather than from GitHub, so the UI
  finds and fetches a new version the same way the mapper does.

## 0.1.1 - 2026-08-21

### Changed
- The UI is now called **WillowdaleMUD UI** - the name Mudlet's package
  manager shows, and the one the `ui` screen opens with.

## 0.1.0 - 2026-08-21

### Added
- **The Willowdale widget set on MDW.** Character, Combat, Affects, Group,
  Equipment, Inventory, Keyring, Forage, Quests, Journal, Communications and
  Mudlet's native map, arranged in the web client's layout across the two
  docks and driven live by the game's GMCP feed. Every widget can be moved,
  grouped into tabs, resized, floated or closed, and MDW remembers where you
  put it.
- **Character, Combat, Affects and Group panels.** Identity, attributes,
  wealth, XP and the game clock/calendar; HP/AE/Balance/Enemy gauges with
  combat status and a clickable enemy list that targets on click and
  re-targets when your target dies; buffs and states with countdowns that keep
  ticking between updates; group members with health bands.
- **Clickable item lists.** Equipment, Inventory, Keyring and Forage each act
  on a click - look, use with the item's own verb, drop, remove - by sending
  the real game command, exactly as if you had typed it.
- **Quests widget** - the quests you are tracking plus anything turn-in-able
  in the zone you are standing in, with track toggles and per-quest detail
  fetched on demand.
- **Journal widget** - the whole `journal` command in one place: books,
  documents, rumors, observations and your own notes, paginated and pulled a
  page at a time, plus a Quests category holding the full quest list with zone,
  status and category filters.
- **Communications** - channel tabs (All / Room / Global / Tells / Group) with
  the server's own history replayed when the UI loads, and an All tab that
  mirrors every message.
- **GMCP prompt bar** - your real in-game prompt as the server sends it, with
  HP, AE, Balance and Enemy gauges and a worth line beside it. Each element
  toggles from the bar's own menu, and your choices persist with the layout.
- **Top bar** - character name and class, how long this session has been
  connected, and the UI, MDW and mapper versions.
- **Numpad walking** - keypad 1-9 walk (5 looks), `-` goes up and `+` goes
  down, whether or not the command line already holds text. They are ordinary
  Mudlet keys under WillowdaleMudletUI > Numpad Walking, so you can read and
  edit them; on by default, and `ui numpad off` hands the keypad back. PC
  keypads need NumLock on; the arrow keys are untouched.
- **The `ui` command** - the entire interface from the keyboard, with all
  output on the main window where a screen reader is reading. Show, hide,
  toggle, focus, float, dock, group and ungroup widgets; flip the sidebars and
  the prompt bar; set dock widths, widget heights, fonts and the theme; scroll
  and read a widget's text; switch comm tabs; toggle prompt-bar and Combat
  elements; walk quests and the journal; `ui refresh` to re-ask the server for
  data, `ui debug` to see what actually arrived, `ui reset` and `ui rebuild`.
  Bare `ui` prints a status screen listing every command with its current
  value and its options, each line clickable, and `ui help <command>`
  explains one. Names match on a unique prefix and widgets answer to their
  spoken shorthands, so `ui sh que` is `ui show quests`.
- Revealing a widget with the keyboard puts it back where it was - its old
  group, otherwise the end of its old dock - rather than floating it in the
  middle of the screen where there is no drag to put it back with.
- **The package's own icon**, so it is recognisable in Mudlet's package
  manager, and the web client's own Fira Code, bundled so the interface
  renders in the same face as the website. It is installed as "Fira Code
  Willowdale", so it cannot collide with a Fira Code you already have, and
  you can pick it in Mudlet's settings for the main window too.
- **One typeface for the whole session.** The main window is drawn in the
  same face as the interface, instead of the widgets and the game text
  disagreeing. `ui font family <name>` switches it, and your original font is
  put back if you ever remove the UI.
- **Self-update.** The UI checks GitHub once when it builds and tells you
  what a newer release changed, straight from this changelog. Nothing is
  downloaded until you say so: click the offer's link or type `ui update
  install`, and `ui update` asks again whenever you want. There is no
  background polling. The download is checked before anything is removed, so
  a failed one leaves the working UI exactly where it was.
- **One package to install.** The UI runs on the MDW framework, and installs
  it for you when it is missing or too old - Mudlet cannot do that on its own.
  A newer MDW than the UI needs is never touched, the download is checked
  before the MDW you are running is replaced, and if it cannot be fetched you
  are told where to get it by hand.
- Requires MDW 0.5.1 or newer, which the UI installs for you if it is
  missing - install order with MDW does not matter, in either direction, and
  the UI rebuilds itself when MDW updates. With an older MDW the package
  declines to build and prints one explanatory line instead of half a UI
  while the version it needs is fetched.
