--[[
  Config.lua
  Namespace, static configuration, and the MDW integration seeds for the
  WillowdaleMUD UI.

  This package is a CONSUMER of MDW (Mudlet Dockable Widgets). It follows
  MDW's integration contract: at load time it only seeds tables into the
  shared `mdw` namespace - it never calls MDW functions - so it works no
  matter which package loads or installs first. MDW runs mdwui.buildUI()
  every time it builds its UI, including after MDW package updates.

  Data contract: the game's Mudlet widget GMCP guide describes every GMCP
  package, field, and cadence this UI consumes. Field names below mirror
  that guide exactly.

  Dependencies: none (root module of this package).
]]

mdwui = mdwui or {}
-- Must match the mfile "package" name exactly: Mudlet reports this name in
-- sysUninstallPackage, and onUninstall's cleanup only fires on a match.
mdwui.packageName = "WillowdaleMudletUI"
-- Version-exposure convention shared by the Willowdale packages (mdw.version,
-- mapper.version): a plain string matching the mfile "version", assigned at
-- script-load time so any other script can read it at runtime with a guarded
-- lookup. Bump together with mfile - the smoke suite enforces the match.
mdwui.version = "0.7.0"
-- Hard requirement, not a preference: this package is built on the MDW 0.4
-- APIs (createBar, setPromptGauges/setPromptBarMenu, setWidgetRows/
-- setWidgetMenu, showContextMenu, findWidget and the scripted-control
-- functions, gameSettings, gamePackages ownership reaping) plus MDW 0.5's
-- font family (setFontFamily and the applyMainFont seed below). buildUI gates
-- ONCE on this minimum instead of guarding every call. mdw.version exists
-- from MDW 0.3.0 on, so nil means an older MDW still. Bump when we adopt a
-- newer MDW API.
--
-- 0.5.x rather than 0.4.x because the font family is the delivery mechanism
-- for it: a player sitting on 0.4.1 satisfies a 0.4.0 minimum, so ensureMdw
-- would leave them there and applyMainFont would never take effect. The
-- typeface verb itself stays guarded through capability() regardless.
--
-- 0.6.0 IS an API adoption: mdw.swapPackage. The package swap goes through it
-- because MDW is not the package being removed and so can uninstall and
-- install back to back and return what Mudlet actually said - which a package
-- cannot do for itself. The pre-0.6.0 path is kept as a fallback, because the
-- version gate stops this package BUILDING under an older MDW but `ui update
-- install` still works there, and that is how a player gets out of it.
--
-- 0.7.0 IS an API adoption: mdw.addMenuItem. The Connection Stats panel is
-- CLOSED on a first run, so the gear-menu row is the affordance a player
-- finds it by - which makes the API load-bearing for that widget rather than
-- decorative, and the gate the right place to require it instead of a guard
-- at the one call site.
--
-- 0.8.0 likewise: mdw.floatWidget's anchor. The same panel opens in the
-- top-right corner of the main window rather than in a sidebar, and before
-- 0.8.0 a float could only be centred - so under an older MDW the widget
-- would come up in the middle of the game text on its first run.
--
-- 0.8.1 is not an API adoption but a placement one, and it is pinned for the
-- same reason: right-hand anchors there keep the MAIN CONSOLE's scrollbar
-- clear, which Mudlet draws inside the console's own right edge. Under 0.8.0
-- the panel lands underneath it - the exact default this package sets on a
-- first run, so the fix has to be required rather than hoped for. 0.8.2 is the
-- other half of the same placement: there the float area is measured the way
-- MDW reserves its borders, dock gap included, so the panel shows the same
-- margin above it as beside it instead of half of one.
--
-- 0.9.0 is mdw.restoreMainFont, and it is a HARD requirement rather than a
-- guarded nicety: this package ships the family the whole UI draws in, and
-- Mudlet unloads a package's fonts while uninstalling it, then tells the
-- player their font is missing. Only that call, made from our own uninstall
-- handler, gets the console off the family before Mudlet looks.
--
-- 0.9.1 is the chrome bar's reflow callback. Required rather than guarded for
-- the same reason as the 0.8.1 placement pin: MDW never updates itself, so a
-- capability this package only uses when it happens to be there is one no
-- player ever gets. Without it the top bar is repainted solely by our 1s
-- ticker, and its right-aligned version group sits at the old width for up to
-- a second every time a sidebar or the window is dragged.
--
-- 0.9.2 is float edge attachment and the mdw.config.floatSnapInset that goes
-- with it, and it is the third pin of the same placement (0.8.1, 0.8.2): the
-- Connection panel is anchored at that inset so it lands ON the edges a
-- dragged float snaps to and MDW carries it along when a sidebar is dragged
-- wider. Under an older MDW the key is nil, the anchor falls back to
-- floatMargin, and the panel ends up sitting over the sidebar - which is the
-- first-run default this package sets, so again a fix to require rather than
-- hope for.
--
-- 0.9.4 is the fourth of that same lineage and the mildest of them: it is NOT
-- an API adoption, and floatSnapInset is unchanged, so the Connection panel's
-- first-run corner is identical to what 0.9.3 produced. What it changes is
-- what happens once a player MOVES a float - snapped floats join and travel
-- together, a resize snaps its dragged border to its neighbours and the area
-- edges, and floatSnapGap became inset + border so a column of snapped panels
-- is spaced like the gap above the first one. Pinned rather than left to
-- chance for the reason 0.9.1 gives: MDW never updates itself, so a behavior
-- this package does not require is one no player ever gets, and the
-- Connection panel is the only float this package creates.
--
-- 0.9.5 is not an API adoption either. MDW stopped re-applying a row's or a
-- prompt gauge's value, label and position when nothing changed - most of what
-- a combat beat cost, since the Combat widget and the prompt row repaint on
-- every push. Pinned for the reason 0.9.1 gives: MDW never updates itself, so
-- an improvement this package does not require is one no player ever gets.
--
-- 0.9.6 is what makes an MDW-FIRST update finish. Installing MDW starts a
-- profile save, the swap lands in it a second later, and Mudlet refuses every
-- uninstall while it saves; 0.9.5's mdw.swapPackage ignored the refusal and
-- reported success, and the update stopped at "Installing...". 0.9.6 waits the
-- save out and says "retrying"/"queued". It reaches players on OLDER copies of
-- this package as well: their updater installs the MDW pinned here first and
-- then calls ITS swapPackage.
--
-- 0.10.0 is the input bar (useInputBar, mdw.setInputBarVisible) and the
-- prompt bar and scrollbar seeds below. The bar itself still needs a Mudlet
-- that can place its input line; MDW checks for the functions, so on any
-- other Mudlet it is simply not built.
--
-- 0.11.0 is the gap above group tabs, buffered text (Communications) that
-- reflows during a resize drag instead of on release, and the header status
-- and line-sized bars the top bar and time bar use. Those two are still
-- feature-detected in Init.lua, so the pin is what brings them to players,
-- not what makes them safe.
mdwui.minMdwVersion = "0.11.0"
-- The MDW release this package installs when MDW is missing or too old
-- (mdwui.ensureMdw, Update.lua). Mudlet has NO package dependency
-- resolution - the mfile "dependencies" field is read by the package exporter
-- and by nothing else - so the pin above is only half a requirement without a
-- place to get it from. THE TWO MOVE TOGETHER: adopting a newer MDW API means
-- raising the minimum and this URL in the same edit, and never pinning
-- "latest" - MDW never updates itself, by design, so this package is the only
-- thing that ever moves its framework.
--
-- MDW's release tooling keeps the tag format (v<version>) and the asset name
-- (MDW.mpackage) as a contract - the same kind of contract this package's own
-- tag and asset names are with the game server (tools/release.sh). Verify a
-- tag exists before pinning it: an unpublished version here makes every
-- bootstrap download a GitHub error page instead of a package.
-- DERIVED, not a second literal: the updater has to be able to fetch an MDW
-- version this package's own constant does not name. When a release requires a
-- newer MDW than the one running, the requirement arrives in the feed (the
-- `mdw` field of releases.json) and the URL for it is built from the same
-- contract - which also makes it impossible for the pin and the URL to drift
-- apart, the thing the smoke suite had to check for before.
mdwui.mdwUrlFormat = "https://github.com/MorquinDevlar/mdw/releases/download/v%s/MDW.mpackage"
mdwui.mdwUrl = string.format(mdwui.mdwUrlFormat, mdwui.minMdwVersion)

-- Where the self-updater (Update.lua) looks. The GAME SERVER hosts both
-- files, and a player's client reads nothing else. PUBLISHING A GITHUB RELEASE
-- IS DEPLOYING, pushing main is not: the server's release handler downloads
-- the release's two assets into static/resources/ui/, and tools/release.sh is
-- the only thing that publishes one - so the tag format (vX.Y.Z) and the two
-- asset names are a contract with that handler.
--
-- The package file carries NO version in its name: the server keeps exactly
-- one copy, the newest, at a fixed path. The version lives in the feed
-- instead - releases.json, newest entry first, the same shape the mapper
-- package already ships against, plus the MDW the newest release requires:
--   [ { "version": "3.0.0", "released": "2026-08-21", "mdw": "0.9.4", "changes": [ "..." ] } ]
mdwui.updateBaseUrl = "https://updates.willowdalemud.com/static/resources/ui"
mdwui.releasesUrl = mdwui.updateBaseUrl .. "/releases.json"
mdwui.packageUrl = mdwui.updateBaseUrl .. "/" .. mdwui.packageName .. ".mpackage"

---------------------------------------------------------------------------
-- CONFIGURATION
---------------------------------------------------------------------------

mdwui.config = {
  -- Communication channel -> tab routing (mirrors the web client's
  -- channelToTab map in gmcp-ui.js). Unlisted channels land in Global.
  commTabs = { "All", "Room", "Global", "Tells", "Group" },
  channelToTab = {
    say = "Room", sayto = "Room", shout = "Room", emote = "Room",
    broadcast = "Global", login = "Global", logins = "Global", chat = "Global",
    tell = "Tells", otell = "Tells", whisper = "Tells",
    group = "Group",
  },

  -- Char.Inventory.Worn slot keys grouped as the web client's equipment
  -- panel (webclient-pure.html .eq-section markup): section header, then
  -- { wire slot key, display label } rows - the ring slots relabel as
  -- Mainhand/Offhand under Jewelry there. The labels, headers and grouping
  -- here are the FALLBACK; the slot ORDER is not. The payload's own `labels`
  -- object (one name per slot key - a Weaver's slots are tattoos, "Hand ink"
  -- and the rest) wins for every slot it gives a non-empty name. Its
  -- `sections` object (one header per slot key) regroups these slots, in this
  -- order, under its headers - a Weaver's four tattoo slots under "Tattoos" -
  -- but only when it heads every slot here, else this layout stands whole. An
  -- older server sends neither (mdwui.renderEquipment).
  wornSections = {
    { header = "Weapons", slots = {
      { "weapon", "Mainhand" }, { "offhand", "Offhand" } } },
    { header = "Armor", slots = {
      { "head", "Head" }, { "body", "Body" }, { "back", "Back" },
      { "belt", "Belt" }, { "gloves", "Gloves" }, { "legs", "Legs" },
      { "feet", "Feet" } } },
    { header = "Jewelry", slots = {
      { "neck", "Neck" }, { "ringmainhand", "Mainhand" },
      { "ringoffhand", "Offhand" } } },
  },

  -- HP gauge color thresholds, matching the web client (low <= 33%,
  -- mid <= 66%).
  hpLowPct = 0.33,
  hpMidPct = 0.66,

  -- Graphical gauges (prompt layer, Combat widget, Group widget, and the
  -- Sound menu's volume slider). The Qt colors transcribe webclient.css
  -- exactly: translucent track, 60%-alpha fill, #333 frame, 4px radius; HP's
  -- fill shifts amber/red at the shared thresholds, Balance dims while
  -- draining, group members band by percent.
  --
  -- One palette for the whole UI, so an MDW theme keeps applying: a widget
  -- that copied its own colors out of the web client's CSS would be the one
  -- surface a theme could not reach.
  gauges = {
    frame = "border: 1px solid #333333; border-radius: 4px;",
    hpTrack = "rgba(40,130,55,20%)",
    hpFill = "rgba(60,160,80,60%)",
    hpFillMid = "rgba(200,160,40,60%)",
    hpFillLow = "rgba(220,60,50,70%)",
    -- The HP track for the moment after a hit (the health pulse, Combat.lua):
    -- red where the track is, under the fill, so the bar still reads as health.
    hpPulse = "rgba(220,50,50,45%)",
    -- The absorption barrier on the health pool (mdwui.hpGauge), in aether
    -- purple so what the barrier adds never reads as health. The web draws
    -- it as a translucent panel laid over the HP track
    -- (rgba(140,70,200,0.45)) plus a white diagonal hatch; like aeReserved
    -- below, this is those two web colors already composited into the one
    -- brush a Qt track has, minus the hatch.
    hpBarrier = "rgba(120,82,172,56%)",
    aeTrack = "rgba(120,50,160,20%)",
    aeFill = "rgba(140,70,200,60%)",
    -- The bound slice of the aether pool (mdwui.aeGauge). The web draws
    -- it as a translucent panel laid OVER the track
    -- (#gauge-ae-reserved rgba(120,100,140,0.3)) plus a white diagonal hatch;
    -- a Qt gauge track is a single label with one brush, so this is those two
    -- web colors already composited - the same pixels a browser produces,
    -- minus the hatch no Qt stylesheet can repeat.
    aeReserved = "rgba(120,84,146,44%)",
    balTrack = "rgba(40,80,160,20%)",
    balFill = "rgba(60,110,200,60%)",
    balFillDrain = "rgba(50,90,160,50%)",
    -- The Sound menu's volume slider. Its own hue rather than a borrowed
    -- one: it is not a vital, it sits in a dropdown beside no other gauge,
    -- and orange is the accent the header around it is drawn in.
    volTrack = "rgba(200,130,45,20%)",
    volFill = "rgba(200,130,45,65%)",
    enemyTrack = "rgba(180,50,50,20%)",   -- .combat-enemy-gauge-bar
    enemyFill = "rgba(200,60,60,60%)",
    grpTrack = "#111111",                 -- .gauge-bar base (group rows)
    grpHigh = "rgba(80,160,80,60%)",      -- .grp-hp-* bands
    grpMid = "rgba(190,170,60,60%)",
    grpLow = "rgba(200,120,50,60%)",
    grpCritical = "rgba(200,60,60,60%)",
    grpHeight = 14,                       -- .grp-gauge height
    grpGap = 7,                           -- .grp-member gap, drawn as the divider rule
    textColor = "#dddddd",
    -- pt, not px: 10pt (~13px) reads comfortably inside the 16px bar; the
    -- web client's 10px CSS label proved too small in Qt.
    fontSize = 10,
    headerFontSize = 8,                   -- .combat-section-header 10px CSS
    headerHeight = 14,
  },

  -- Which prompt-bar / Combat-widget elements show, before the player's own
  -- saved choices (the vertical-ellipsis menus persist into
  -- mdw.gameSettings). Values mirror the web client's promptBarSettings and
  -- combatWidgetSettings defaults; `info` is the enemy-names section and
  -- `companion` the companion's health bar, both on like the web client's.
  -- The last four are the fight feedback, which the web client does not draw
  -- yet: `hits` the tags on the enemy bars, `pulse` the flash on the HP
  -- gauges, `summary` the last fight's sentence, `alert` the ambush row. They
  -- reach the prompt bar's HP and enemy gauges too, so they live here, with
  -- the panel that owns the fight.
  promptBarDefaults = { vitals = false, worth = true, hp = true, ae = true,
    balance = true, enemy = false },
  combatDefaults = { hp = true, ae = false, balance = false, companion = true,
    enemy = true, info = true, hits = true, pulse = true, summary = true, alert = true },

  -- Hit tags (Combat.lua) take their colour from the hit's `damage_type`;
  -- a type not listed here draws as physical, and a miss or a dodge in grey.
  -- CSS colours rather than decho triplets: a tag sits inside a gauge label,
  -- which Qt draws as rich text, as a <span>.
  hitColors = { physical = "#ff5f5f", fire = "#ff8700", water = "#5fafff",
    earth = "#d7af5f", air = "#afffff", elemental = "#d787ff" },
  hitMissColor = "#b2b2b2",

  -- Numpad walking is the package's own native key folder (src/keys/keys.json
  -- and src/keys/<folder>/keys.json): Mudlet installs and removes it with the
  -- package and shows it in the Keys editor; `ui numpad` only flips the folder
  -- with enableKey/disableKey, so this name must match the JSON exactly (the
  -- smoke suite checks).
  numpadKeyFolder = "Numpad Walking",

  -- The numpad walking toggle (Keys, `ui numpad`): on by default to
  -- match the web client, where it is unconditional; off hands the keypad
  -- back to typing numbers.
  keyDefaults = { numpad = true },

  -- decho color triplets used across the renderers, named for intent so a
  -- reskin is one edit here rather than a hunt through every renderer.
  colors = {
    label   = "198,183,138", -- section labels / slot names
    text    = "200,200,200", -- default body text
    dim     = "120,120,120", -- empty slots, timestamps, de-emphasis
    faint   = "102,102,102", -- empty states, .aff-permanent (#666)
    good    = "95,225,95",   -- healthy / positive
    warn    = "225,200,80",  -- mid health / attention
    bad     = "225,90,90",   -- low health / hostile
    aether  = "95,200,225",  -- AE pool
    link    = "140,190,235", -- clickable actions
    balance = "225,225,225", -- balance gauge
    alert   = "255,95,95",   -- the Combat widget's "Attacked by" row (#ff5f5f)

    -- Equipment item flags [C][E][Q] (webclient.css .eq-flag-*)
    flagBracket   = "128,128,128", -- .eq-flag brackets (#808080)
    flagCursed    = "175,0,0",     -- (#af0000)
    flagEnchanted = "136,136,255", -- (#8888ff)
    flagQuest     = "230,168,0",   -- (#e6a800)

    -- Attunement percentage bands (webclient.css .eq-attune-*): one hue per
    -- quarter of the channel, so the share reads as a state before it reads
    -- as a number. Four of the five hexes are the quest palette's, transcribed
    -- again under their own names because the web client names them again -
    -- an .eq-attune-* that later moves must not drag .qst-status-* with it.
    attune100 = "74,163,214",  -- .eq-attune-100 full strength (#4aa3d6)
    attune75  = "79,165,95",   -- .eq-attune-75 (#4fa55f)
    attune50  = "224,176,32",  -- .eq-attune-50 (#e0b020)
    attune25  = "200,120,50",  -- .eq-attune-25 (#c87832)
    attune0   = "225,90,90",   -- .eq-attune-0, under a quarter (#e15a5a)

    -- Shared web-client panel palette: webclient.css .char-* transcribed
    -- exactly, reused wherever the web client reuses the same hex - the
    -- keychain table's .key-type is this gold, .key-location and the affects
    -- panel's .aff-duration this parchment, .key-where and every header row
    -- this label gray.
    charHeader  = "232,220,200", -- .char-header-name / .key-location (#e8dcc8)
    charGold    = "196,163,90",  -- .char-header-class / .key-type (#c4a35a)
    charAttr    = "109,186,109", -- .char-attr core attributes (#6dba6d)
    charCyan    = "92,179,179",  -- .char-cyan defense column (#5cb3b3)
    charBlue    = "122,158,199", -- .char-blue power column (#7a9ec7)
    charLabel   = "136,136,136", -- .char-label / .key-where (#888)
    charDivider = "58,53,48",    -- .char-header / .char-divider rule (#3a3530)
    itemTeal    = "92,179,165",  -- .eq-value / .inv-name / .key-sequence (#5cb3a5)

    -- Top bar version strip: one hue per package so the three versions read
    -- apart at a glance without separators. Only the digits take these -
    -- the "v" and the dots stay dim, so the punctuation reads as structure
    -- rather than as part of the number.
    verUI       = "92,179,165",  -- this package
    verMDW      = "122,158,199", -- the MDW framework
    verMapper   = "168,123,209", -- the mapper package
    -- The top bar in MDW's header row takes the web client's toolbar text
    -- color for the character after "Playing as: " (that label is charGold,
    -- .charinfo-label) and for the connection time.
    toolbar     = "153,153,153", -- .toolbar-charinfo / .toolbar-connection-time (#999)
    -- The time bar above the game text (webclient.css #time-bar): its
    -- calendar and its two labels are charLabel (#888) and the game time
    -- charGold (#c4a35a), the same hexes; only the phase has colors of its own.
    phaseDawn   = "212,160,86",  -- .time-phase-dawn (#d4a056)
    phaseDay    = "232,208,128", -- .time-phase-day (#e8d080)
    phaseDusk   = "192,120,64",  -- .time-phase-dusk (#c07840)
    phaseNight  = "112,144,192", -- .time-phase-night (#7090c0)

    -- Group widget (webclient.css .grp-*). The web client carries
    -- leader/aggro on the member card's BORDER, which a row of Qt labels
    -- has nowhere to put, so those two colors land on the member's name.
    -- Green rather than the web client's gold .grp-member.is-leader border:
    -- on a name (not a border) gold reads as another class/tag color, so the
    -- leader takes green against the aggro red the same column can show.
    grpLeader   = "109,186,109", -- leader name + "(leader)"
    grpTag      = "138,131,120", -- .grp-tag and .grp-location (#8a8378)
    grpClass    = "156,143,176", -- .grp-class (#9c8fb0)
    grpAuto     = "111,175,111", -- .grp-auto.is-on (#6faf6f)
    grpManual   = "111,106,99",  -- .grp-auto, the quiet default (#6f6a63)

    -- Quests widget (webclient.css .qst-*): the status colors mirror the
    -- telnet ansi aliases - gold ready, azure active, purple rumor.
    questReady   = "224,176,32",  -- .qst-status-ready (#e0b020)
    questActive  = "74,163,214",  -- .qst-status-active (#4aa3d6)
    questRumor   = "168,123,209", -- .qst-rumor / .qst-status-rumor (#a87bd1)
    questObj     = "153,153,153", -- .qst-obj objective lines (#999)
    questObjDone = "79,122,79",   -- .qst-obj-done (#4f7a4f)
    questDone    = "79,165,95",   -- .qst-status-done (#4fa55f)

    -- Journal widget (webclient.css .qj-detail-*): the expanded per-row
    -- quest detail block.
    qjDesc = "184,172,152", -- .qj-detail-desc step/completion prose (#b8ac98)
    qjKv   = "201,189,166", -- .qj-detail-kv / -quote / -reward (#c9bda6)
    qjKey  = "138,127,109", -- .qj-detail-key muted label (#8a7f6d)
    qjBeat = "184,154,106", -- .qj-detail-beat giver's recalled counsel (#b89a6a)
  },
}

-- Runtime state shared across the modules. Preserved (`or`) across script
-- re-runs, NOT reset: the widget/handler/timer registries are the only record
-- of what a previous run created, and wiping them mid-session would orphan a
-- live ticker or widget from lifecycle cleanup (buildUI's killAllTimers could
-- no longer see the old affects ticker, so re-runs would stack duplicates).
mdwui.state = mdwui.state or {
  widgets = {},        -- our widget names -> true (for cleanup on uninstall)
  handlers = {},       -- named event handlers we registered (for cleanup)
  timers = {},         -- timers we own, one-shots included (for cleanup)
  affectsReceivedAt = 0, -- os.time() when Char.Affects last arrived (local countdown)
  questDetailId = nil, -- quest id whose detail view is showing (nil = list view)
  questExpanded = {},  -- quest id -> true while its objective lines are open;
                       -- module-lifetime like the web client's questExpanded,
                       -- so frequent re-renders don't snap an open quest shut
  -- Quest/Journal caches, all seeded lazily (see Quests seedState) so a
  -- state table preserved from an older script run gains them on the fly:
  --   questDetailCache   id -> Char.Quest.Detail payload (web questDetailCache)
  --   questDetailPending id -> true while a detail request is in flight
  --   questCompletedCache last full completed list (progress-only pushes omit it)
  --   journalExpanded    row key -> true for expanded Journal rows
  --   journalFilters     { zone, status, category } filter selections
  --   charName           last Char.Info.name, to spot a character switch
  -- loginAt (runtime): os.time() of the current connection - the start the
  -- top bar's connection timer counts up from; refreshed by
  -- sysConnectionEvent, seeded at build as a fallback for mid-session
  -- installs. false while there is no connection: the clock shows zero.
  -- timeCalendar / timeClock (Init, runtime): the last Game.Calendar worth
  -- showing (copied) and the last Game.Clock as HH:MM - what the time bar
  -- paints from, kept here rather than taken from gmcp because Engine.Reset
  -- wipes gmcp at every login and game time is the same for the next
  -- character. nil until the first of them arrives, and the bar stays hidden
  -- until then. timeBarText / timeBarConsole: what the bar last painted and
  -- into which console, so a Game.Clock that changes nothing on screen is not
  -- cleared and echoed again.
  -- hpFillCss / balFillCss / hpTrackCss / aeTrackCss (runtime): the
  -- last-applied prompt-gauge styles - the two fill colours, the HP track
  -- carrying the barrier and the AE track carrying the bound slice - so the
  -- per-payload updates only restyle on a band crossing or a move of the
  -- barrier or the reserve. Seeded by setupPromptGauges with what it just
  -- declared, and cleared by the mdw.onTeardown hook with the gauges they
  -- describe.
  -- promptText / promptConsole (runtime): the prompt bar text last written,
  -- and the MDW console it went into - so a Vitals push whose prompt reads the
  -- same skips the rewrite, while the new console every MDW setup creates
  -- still gets it.
  -- keyedTimers (Core, runtime): key -> the one pending timer armed under it
  -- (mdwui.setKeyedTimer); its ids are in `timers` too, so cleanup sees them.
  -- Combat feedback keys (Combat, all runtime, seeded lazily): fight (the
  -- fight in progress, opened by its first combat event and closed by
  -- Char.Combat.Ended - whether the player acted and whether anything has
  -- hit them yet), combatFx (the effects on screen, each with the getEpoch()
  -- moment it runs out: hit tags per enemy id, the HP gauge's own tag, the
  -- pulse and the attack alert), lastFight (the summary sentence of the last
  -- fight, the room it ended in, and whether the Combat tab is still held in
  -- front for it) and summaryText / summaryConsole / summaryWrap (what the
  -- Combat console last showed, so a repaint rewrites it only on a change).
  -- questsZone / journalZone (runtime): the zone (Room.Info.Basic.area) the
  -- Quests widget and the quest journal last drew with, so a room step
  -- repaints them only when it crosses into another zone.
  -- Self-update keys (Update, all runtime): updateBusyAt (os.time() of
  -- the download in flight - a timestamp, so a stalled one goes stale),
  -- updateFeedPath / updateFile / updateUrl (what we asked for, matched
  -- against sysDownloadDone's path), updateVersion (the release on offer),
  -- updateNewer (the releases the last check found newer, kept for `ui update
  -- notes` so reading them costs no second download), updateManual (`ui
  -- update` speaks even with nothing to say; the session check does not),
  -- updateCheckArmedAt (os.time() the session check was armed at the first
  -- Char.Info - a timestamp, because an MDW teardown can kill the timer
  -- before it fires and a stale one has to re-arm), updateCheckedThisSession,
  -- and updateInstalled - the all-clear the watchdog reads, which only works
  -- because this table survives the package swap in the Lua state.
  -- connectionAskedAt (Connection/Commands, runtime): os.time() when `ui
  -- connection` last asked. Game.Connection is pull-only, so the answer is
  -- printed on ARRIVAL - and a timestamp, not a flag, so an answer that came
  -- back long after the question (or one of the widget's own 2s polls) prints
  -- nothing.
  -- MDW bootstrap keys (Update, runtime): mdwFile (the download in
  -- flight, matched against sysDownloadDone's path) and mdwFetchedFor - the
  -- minMdwVersion the last bootstrap attempt was made for, so a dead network
  -- cannot turn into a retry loop while an update that RAISES the pin still
  -- gets an attempt of its own. It is not a boolean for that reason: this
  -- table survives a package swap, and a boolean made a session that had ever
  -- fetched MDW unable to ever fetch it again.
}

---------------------------------------------------------------------------
-- MDW INTEGRATION SEEDS
-- Tables only - no MDW calls - so Mudlet's script/install order is free.
---------------------------------------------------------------------------

mdw = mdw or {}

-- Our widgets replace the demo set (and reuse some of its names).
mdw.loadExamples = false

mdw.gameConfig = mdw.gameConfig or {}
-- Brand MDW's chrome as this game's UI: the admin menu reads
-- "Uninstall WillowdaleUI", the ready message names it likewise.
mdw.gameConfig.uiName = "WillowdaleUI"
-- The face this UI is drawn in, and the reason the package ships
-- FiraCodeWillowdale-Regular.ttf: Mudlet loads a package's fonts on install and
-- unloads them on uninstall, so the font is ours to supply and ours to name.
-- Seeded rather than assumed - MDW's own default is a neutral monospace, and
-- gameConfig is the seam where a game states its preference (MDW validates it
-- against getAvailableFonts and falls back on its own if it is missing).
-- The name is the font's own family string, not the file name - Mudlet
-- matches on family. Fira Code is what the web client and the website render
-- in, so a player moving between them sees one face. The bundled build is the
-- web side's own: no ligature features (its GSUB carries only ccmp and locl,
-- so "->" stays two characters) and the full box-drawing range the tinymap
-- needs. Across the symbol ranges - arrows, math, misc technical, box
-- drawing, block elements, geometric shapes, misc symbols, dingbats - the
-- symbols the game's content and map code actually print that Fira Code lacks
-- are merged from JuliaMono, and nothing more, so it is still a SUBSET: a
-- glyph outside it, like U+2228, is silently drawn from another family at
-- another width, so keep checking a character is in the font before printing
-- it - letters and anything outside subset-ranges.txt especially. A new
-- symbol in content needs a rebuild in the server repo, where that range list
-- and the build, scripts/build-fonts.py, live, and a package release here.
--
-- Renamed from plain "Fira Code" because Mudlet registers a package font
-- with QFontDatabase::addApplicationFont, which does not disambiguate two
-- families of the same name: a player with stock Fira Code installed would
-- get one or the other, unpredictably, ligatures and all. The web client
-- keeps the plain name - there @font-face binds the name to a downloaded
-- file, so no system font can shadow it. Re-syncing the font from the web
-- side means re-applying this rename.
mdw.gameConfig.fontFamily = "Fira Code Willowdale"
-- ...and ask MDW to put the MAIN console in it too, so the game's own text
-- matches the widgets instead of sitting in whatever face the profile had.
-- MDW keeps this opt-in and captures the player's original family before it
-- applies one, restoring it on a full uninstall. Inert before MDW 0.5, which
-- is where applyMainFont arrived - an unknown gameConfig key is merged into
-- mdw.config and simply never read.
mdw.gameConfig.applyMainFont = true
-- The server drives the prompt bar through GMCP (Char.Vitals.prompt/prompt2
-- arrive as real ANSI), so MDW's line-capture trigger must stay out of the way.
mdw.gameConfig.usePromptTrigger = false
-- Room for the gauge row plus the one default text line (Worth) on a fresh
-- install; a player's own saved bar height still wins (gameConfig merges as
-- defaults). Re-enabling the Vitals line grows the bar via
-- ensurePromptBarHeight at toggle time.
mdw.gameConfig.promptBarHeight = 48
-- The prompt bar's settings button as a burger (U+2630), not MDW's default
-- vertical ellipsis. A departure from the web client, by choice.
mdw.gameConfig.promptBarMenuGlyph = "\226\152\176"
-- The web client's prompt bar is the terminal's own colour (#111010 for
-- #terminal-panel, #prompt-bar and #input-area alike), so it floats above
-- the input instead of reading as a panel. Its 10px side padding is the
-- input area's too, which lines the gauges and the burger up with the
-- field's edges below.
mdw.gameConfig.promptBarMatchesMain = true
mdw.gameConfig.promptBarPaddingX = 10
-- The web client's panels draw thin rounded scrollbars (webclient.css
-- .dv-content-container: thumb #3a3530 on the panel background); MDW does
-- the same for every console. This replaces any profile style sheet the
-- player set through setProfileStyleSheet - MDW hands it back empty when
-- the UI is torn down.
mdw.gameConfig.styleConsoleScrollBars = true
-- Wider than MDW's 250 for the same reason, and only on a fresh profile: the
-- left dock carries the two-column panels - Character's label/value pairs,
-- Affects' name against its right-aligned duration - and at 250 those columns
-- meet in the middle with names clipped. 320 is about 44 characters at the
-- default content font size. The right dock keeps MDW's width: it holds Comm
-- and the map, which take whatever they are given.
mdw.gameConfig.leftDockWidth = 320
-- The web client's input field sits under the game text, between the
-- panels, not across the window's foot: MDW's input bar moves Mudlet's own
-- line there (`ui input` turns it off and on). Inert on a Mudlet that cannot
-- place its input line, and on an MDW without the bar - the keys below are
-- then merged into mdw.config and never read. The look is webclient.css
-- #input-area (the strip: #111010, padding 4 10 6) and #command-input (the
-- field: #333, white, no border, 5px radius, 10px padding); the field's font
-- is the main console's, which is the terminal's face there too. The strip's
-- colour is left unset: #111010 is MDW's mainBackground, which the strip
-- follows by default, so it stays one colour with the terminal and the
-- prompt bar under any theme.
mdw.gameConfig.useInputBar = true
mdw.gameConfig.inputBarFieldBackgroundRGB = { 51, 51, 51 }
mdw.gameConfig.inputBarFieldForegroundRGB = { 255, 255, 255 }
mdw.gameConfig.inputBarFieldRadius = 5
mdw.gameConfig.inputBarFieldPadding = 10
-- Top and bottom less than the web's 10: the field is one row, and 10 there
-- made it taller than the row needs. The sides keep the web's 10.
mdw.gameConfig.inputBarFieldPaddingY = 4
-- The web field is a textarea that grows as lines are added (Shift+Return,
-- or a line that wraps); five rows keeps a long multi-line command readable
-- without the field taking over the terminal above it.
mdw.gameConfig.inputBarMaxRows = 5
mdw.gameConfig.inputBarPaddingTop = 4
mdw.gameConfig.inputBarPaddingRight = 10
mdw.gameConfig.inputBarPaddingBottom = 6
mdw.gameConfig.inputBarPaddingLeft = 10

-- MDW runs this on every UI build (install, profile load, MDW update). The
-- closure indirection matters: buildUI is defined in a later script, but is
-- only CALLED at setup time, long after every script has loaded.
mdw.onReady = mdw.onReady or {}
mdw.onReady[mdwui.packageName] = function()
  mdwui.buildUI()
end

-- The teardown mirror: stop our repeating timers (the affects ticker) while
-- the widgets they render into still exist - buildUI restarts them on the
-- next setup. Same closure indirection as onReady.
mdw.onTeardown = mdw.onTeardown or {}
mdw.onTeardown[mdwui.packageName] = function()
  if mdwui and mdwui.killAllTimers then mdwui.killAllTimers() end
  -- The prompt-gauge memos describe gauges that die with this teardown, and
  -- MDW rebuilds the row from its DECLARED styles before onReady runs. A memo
  -- that outlived its gauge would make the first payload after a build that
  -- never reached setupPromptGauges (an error earlier in buildUI, or the
  -- version gate refusing) skip the restyle a low band, a standing barrier
  -- or a held reserve needs.
  if mdwui and mdwui.state then
    mdwui.state.hpFillCss, mdwui.state.balFillCss = nil, nil
    mdwui.state.hpTrackCss, mdwui.state.aeTrackCss = nil, nil
  end
end

-- Register for co-removal: MDW's one-button full uninstall removes this
-- package first (mdwui.onUninstall runs while MDW's APIs are still alive),
-- then MDW itself - so the player's "Uninstall WillowdaleUI" takes down the
-- whole UI.
mdw.gamePackages = mdw.gamePackages or {}
mdw.gamePackages[mdwui.packageName] = true
