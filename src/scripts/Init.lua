--[[
  Init.lua
  Builds the widget layout and wires the GMCP event handlers.

  Layout mirrors the web client's default (dockview-widgets.js, layout v3):

    Left dock                      Right dock
      [Affects | Keyring]            [Map]  (native Mudlet mapper)
      [Equipment | Inventory |       [Comm | Quests | Journal]
       Forage]
      [Character | Combat | Group]

  The default grouping only applies on a first run: once the player has a
  saved MDW layout, every widget is claimed by a saved group (via
  _pendingStackId) and placement belongs entirely to MDW's restore.

  Dependencies: all other scripts in this package.
]]

---------------------------------------------------------------------------
-- LAYOUT
---------------------------------------------------------------------------

--- Group widgets THIS BUILD created into a named stack, unless a saved
-- layout already owns any of them. Returns silently in either case - the
-- player's arrangement always beats our default.
--
-- `created` is the whole first-run test, and it has to be, because neither
-- half is enough on its own:
--
--   * `_pendingStackId` only marks a widget a saved layout puts in a GROUP.
--     It is consumed by mdw.rebuildStacksFromLayout at the end of a setup,
--     so a SECOND build in the same session sees none of them.
--   * `widget.stackId` cannot stand in for it either: MDW wraps every widget
--     in its own "home" stack at creation (mdw.wrapInHomeStack), so it is set
--     on a brand-new widget too.
--
-- And a second build in one session is ordinary, not exotic: MDW re-asserts a
-- registered game package's onReady on sysInstallPackage, which lands on the
-- same event as our own mdw.rebuild() after a self-update. Widget:new hands
-- back an EXISTING widget untouched, so "this build created it" is exactly
-- the question - a widget that was already there is already placed, by the
-- player or by the restore, and regrouping it is how an update used to hand
-- the player back the default layout.
local function defaultGroup(names, stackName, dock, created)
  for _, name in ipairs(names) do
    local widget = mdw.widgets[name]
    if not widget or not created[name] or widget._pendingStackId then return nil end
  end
  return mdw.groupWidgetsIntoStack(names, { dock = dock, name = stackName })
end

--- The height a stack needs to show `rows` lines without scrolling: the
-- measured line box times the rows, plus the chrome a stack always carries.
-- mdw.charHeightEstimate reads the real advance out of Qt (calcFontSize) and
-- falls back to a ratio of the point size, so this tracks the player's font
-- setting instead of assuming one.
--
-- WHY measured rows and not a fraction of the window: a fraction is wrong at
-- both ends - too small on a laptop to show an equipment loadout, needlessly
-- large on a big screen - while what a player actually wants is "show me all
-- of it", and that is a row count, not a percentage.
local function heightForRows(rows)
  local cfg = mdw.config
  local line = (mdw.charHeightEstimate and mdw.charHeightEstimate(cfg.contentFontSize))
    or math.ceil((cfg.contentFontSize or 11) * (cfg.lineHeightRatio or 1.4))
  return math.ceil(rows * line) + (cfg.titleHeight or 0) + (cfg.tabBarHeight or 0)
    + (cfg.contentPaddingTop or 0) * 2
end

--- Rows a full equipment loadout occupies, counted from the SAME table the
-- renderer walks - a header and its slots per section, with a blank line
-- between - so adding a slot moves this height with it instead of leaving a
-- number behind to rot.
local function equipmentRows()
  local rows = 0
  for i, section in ipairs(mdwui.config.wornSections or {}) do
    if i > 1 then rows = rows + 1 end
    rows = rows + 1 + #(section.slots or {})
  end
  return rows
end

--- Apply a first-run height to a stack defaultGroup actually created.
--
-- The fill guard is the whole point. MDW auto-fills the BOTTOM row of a dock,
-- and reorganizeDock does not merely recompute a fill row's height - when the
-- row stops filling it restores the height captured when it started filling,
-- which is the one from before this call. Sizing a stack while it is still
-- the bottom row therefore has no effect whatsoever, silently. That is what
-- kept every default height in this file at MDW's 200px default no matter
-- what fraction was asked for, on every profile, in every version.
--
-- So: heights are applied only once EVERY group exists, and a row that is
-- still the fill is declined outright - exactly as mdw.setWidgetHeight
-- declines one, and for the same stated reason.
local function defaultHeight(stack, px)
  if not stack or stack.fill then return end
  local _, winH = getMainWindowSize()
  -- Never claim so much that MDW's fill row is left with nothing: its budget
  -- clamps at zero, so an over-large claim silently collapses the group below.
  mdw.resizeWidgetClass(stack, nil, math.min(px, math.floor((winH or 0) * 0.55)))
end

-- A top-bar layout is a list of {color, text} runs, so the width that decides
-- whether it fits and the decho that paints it come from one list and cannot
-- disagree. Byte length is the column count (names, classes and versions are
-- ASCII). A run whose color is false carries on in the one before it: the
-- padding and the space between two versions, which are only spaces.
local function runsWidth(runs)
  local n = 0
  for _, run in ipairs(runs) do n = n + #run[2] end
  return n
end

local function runsDecho(runs)
  local out = {}
  for i, run in ipairs(runs) do
    out[i] = run[1] and ("<" .. run[1] .. ">" .. run[2]) or run[2]
  end
  return table.concat(out)
end

local function joinRuns(...)
  local out = {}
  for i = 1, select("#", ...) do
    for _, run in ipairs((select(i, ...))) do out[#out + 1] = run end
  end
  return out
end

--- The first `width` columns of a layout, cut mid-run where they end.
local function cutRuns(runs, width)
  local out = {}
  for _, run in ipairs(runs) do
    if width <= 0 then break end
    out[#out + 1] = { run[1], run[2]:sub(1, width) }
    width = width - #run[2]
  end
  return out
end

--- The three package versions as run lists, in the order the top bar sheds
-- them from the right. Only the package name carries its hue; the "v" is dim
-- and the version itself is the same body text as the clock's digits, so the
-- versions read as three colored labels over one uniform kind of number.
-- Read at render time with guarded lookups, so no package needs the others.
local function versionRuns(C)
  return {
    { { C.verUI, "UI: " }, { C.dim, "v" }, { C.text, tostring(mdwui.version) } },
    { { C.verMDW, "MDW: " }, { C.dim, "v" }, { C.text, tostring((mdw and mdw.version) or "-") } },
    -- The mapper clears its version when it is uninstalled, so a missing
    -- version is a missing mapper, and the bar says so in words.
    (mapper and mapper.version)
      and { { C.verMapper, "Mapper: " }, { C.dim, "v" }, { C.text, tostring(mapper.version) } }
      or { { C.verMapper, "Mapper: " }, { C.dim, "not installed" } },
  }
end

--- The first `count` versions, one space apart.
local function versionGroup(versions, count)
  local group = {}
  for i = 1, count do
    if i > 1 then group[#group + 1] = { false, " " } end
    for _, run in ipairs(versions[i]) do group[#group + 1] = run end
  end
  return group
end

--- Whether MDW carries a status line in its header bar, and the two-row
-- chrome bar the time bar needs (mdw.barHeightForLines, createBar's `lines`).
-- With both, the top bar renders in the header row and the time bar stands
-- above the game text; without them it is the WillowdaleTop chrome bar, so
-- an older MDW (the minimum this package needs has neither) keeps the strip
-- it always had.
local function headerStatusAvailable()
  return mdw and mdw.setHeaderStatus ~= nil and mdw.headerStatusColumns ~= nil
    and mdw.barHeightForLines ~= nil
end

--- A Char.Info field worth showing: a name, class or level the server sent,
-- not an absent one or the userdata sentinel an older server's JSON null
-- decodes to.
local function charInfoValue(v)
  return (type(v) == "string" and v ~= "") or type(v) == "number"
end

--- The top bar in MDW's header row, after the last menu button: the web
-- client's toolbar, "Playing as: Morquin, Lvl. 4, Weaver" in the middle of
-- the row and "Connection time: 00:12:53" then the versions flush right, as
-- MDW's centre and right parts. MDW places them, slides the centre part aside
-- when the middle of the window would bring it too close to the buttons or to
-- the right part, and hides a part that does not fit; this picks the richest
-- text that fits mdw.headerStatusColumns(), so the player loses pieces, not
-- parts. The order is the strip's, the versions first, one at a time from the
-- right, then the "Playing as" group, then the "Connection time: " label,
-- which leaves the bare clock. MDW's test is the same sum against the same
-- count (the centre part's columns and the right part's together), so MDW
-- shows every part this sends except a bare clock longer than the count.
local function renderHeaderStatus()
  local C = mdwui.config.colors
  local info = mdwui.tbl(gmcp and gmcp.Char and gmcp.Char.Info)
  local secs = math.max(0, os.time() - (mdwui.state.loginAt or os.time()))
  local clock = { { C.toolbar, string.format("%02d:%02d:%02d",
    math.floor(secs / 3600), math.floor(secs / 60) % 60, secs % 60) } }
  local session = joinRuns({ { C.toolbar, "Connection time: " } }, clock)

  -- Empty until Char.Info names a character; level and class each join only
  -- once the server has sent them, as the web client's toolbar does.
  local identity = {}
  if charInfoValue(info.name) then
    local who = tostring(info.name)
    if charInfoValue(info.level) then who = who .. ", Lvl. " .. tostring(info.level) end
    if charInfoValue(info.class) then who = who .. ", " .. mdwui.titleCase(info.class) end
    identity = { { C.charGold, "Playing as: " }, { C.toolbar, who } }
  end

  local cols = mdw.headerStatusColumns()
  local versions = versionRuns(C)
  local center, right
  for count = #versions, 0, -1 do
    local candidate = session
    if count > 0 then
      candidate = joinRuns(session, { { false, "    " } }, versionGroup(versions, count))
    end
    if runsWidth(identity) + runsWidth(candidate) <= cols then
      center, right = identity, candidate
      break
    end
  end
  if not right then
    -- The bare clock is sent even when it does not fit: MDW hides it then,
    -- and a status that is never cleared keeps this package's stamp.
    right = runsWidth(session) <= cols and session or clock
  end
  mdw.setHeaderStatus({ center = center and runsDecho(center) or nil, right = runsDecho(right) })
end

--- The top chrome bar: session and identity strip between the header and the
-- main console, split left/right. Left is who you are (Char.Info name,
-- class and level) plus the connection timer counting up from
-- mdwui.state.loginAt;
-- right is the version-exposure convention in action - ours, MDW's and the
-- mapper's, all read at render time with guarded lookups so no package needs
-- the others installed. The two groups are padded apart to the bar console's
-- own wrap width (the same mdw.calculateWrap MDW applies to it in
-- layoutBars), which is what keeps the right group flush at the bar's right
-- edge as the window and sidebars change size.
--
-- The line must never REACH that wrap. The bar is one row tall and a
-- MiniConsole shows the last line it holds, so a line that wrapped showed
-- only its tail - on a narrow bar, the mapper's version number and nothing
-- else. So the line stays at least one column short of the wrap, never
-- carries a newline, and sheds WHOLE pieces when it does not fit, the
-- richest layout that fits winning: the versions first, one at a time from
-- the right (the mapper's, MDW's, then ours), then the "Con. Time:" label,
-- then class and level, and only then a hard cut of name and clock. The
-- versions go first because they are static and `ui` prints them; ours goes
-- last because it is the one a bug report asks for.
--
-- It is also the bar's reflow, run on every mouse move of a sidebar drag, and
-- the 1s ticker's repaint: a pure repaint from state, nothing kept or sent.
--
-- On an MDW with a header status the same content goes to the header row
-- instead (renderHeaderStatus) and there is no bar; every caller of this one
-- function reaches whichever of the two the running MDW has.
function mdwui.renderTopBar()
  if headerStatusAvailable() then return renderHeaderStatus() end
  local bar = mdw and mdw.bars and mdw.bars["WillowdaleTop"]
  if not (bar and bar.console) then return end
  local C = mdwui.config.colors
  local info = mdwui.tbl(gmcp and gmcp.Char and gmcp.Char.Info)
  local name = info.name or "-"
  local cls = mdwui.titleCase(info.class or "-")
  local lvl = (info.level == nil) and "-" or tostring(info.level)
  local secs = math.max(0, os.time() - (mdwui.state.loginAt or os.time()))
  local cols = mdw.calculateWrap and bar.console.get_width
    and mdw.calculateWrap(bar.console:get_width(), mdw.config.contentFontSize) or 0

  -- Digits body text, unit letters the class gold. No inner spaces: the
  -- clock is in every layout down to the last, where each column counts.
  local clock = {
    { C.text, string.format("%02d", math.floor(secs / 3600)) }, { C.charGold, "h" },
    { C.text, string.format("%02d", math.floor(secs / 60) % 60) }, { C.charGold, "m" },
    { C.text, string.format("%02d", secs % 60) }, { C.charGold, "s" },
  }
  local identity = {
    { C.charHeader, name .. " " }, { C.charGold, "- " .. cls .. " " },
    { C.charLabel, "Lvl. " }, { C.text, lvl .. "    " },
  }
  local session = joinRuns(identity, { { C.charLabel, "Con. Time: " } }, clock)
  local versions = versionRuns(C)

  local limit = cols - 1
  local line
  for count = #versions, 1, -1 do
    local group = versionGroup(versions, count)
    local gap = limit - runsWidth(session) - runsWidth(group)
    if gap >= 4 then
      line = joinRuns(session, { { false, string.rep(" ", gap) } }, group)
      break
    end
  end
  if not line then
    local nameClock = joinRuns({ { C.charHeader, name .. "    " } }, clock)
    for _, layout in ipairs({ session, joinRuns(identity, clock), nameClock }) do
      if runsWidth(layout) <= limit then line = layout break end
    end
    line = line or cutRuns(nameClock, limit)
  end
  bar.console:clear()
  bar.console:decho(runsDecho(line))
end

---------------------------------------------------------------------------
-- TIME BAR
-- The web client's #time-bar (gmcp-ui.js updateTimeBar/updateTimeClock):
-- the calendar and the game time above the game text, on an MDW with a
-- header status, where the top bar's own text sits in the header row.
---------------------------------------------------------------------------

local TIME_BAR = "WillowdaleTime"
-- The fewest columns between the calendar and the game time block: the
-- strip's own least gap between its two groups.
local TIME_GAP = 4
-- The web client's .time-clock-val: a 5ch slot with the value centred, so the
-- time and the phase line up under each other ("Night" is the longest).
local TIME_SLOT = 5
local ORDINAL_SUFFIX = { "st", "nd", "rd" }
-- The palette key for each phase, by its lower-cased name: the web client
-- colours .time-phase-<name> and leaves a name it has no class for in the
-- bar's gray.
local PHASE_COLOR = { dawn = "phaseDawn", day = "phaseDay", dusk = "phaseDusk", night = "phaseNight" }

--- The web client's ordinal(): 1st, 2nd, 3rd, 4th, and 11th, 12th, 13th.
-- Written out rather than ported: the original leans on JavaScript's sign
-- for the remainder of a negative number, which Lua's % does not share.
local function ordinal(n)
  local v = n % 100
  local suffix = "th"
  if v < 11 or v > 13 then suffix = ORDINAL_SUFFIX[v % 10] or "th" end
  return tostring(n) .. suffix
end

--- A Game.Calendar payload worth showing, copied, or nil. One without a phase
-- changes nothing at all, as in the web client, whose updateTimeBar returns
-- before it touches the bar.
local function acceptCalendar(cal)
  if type(cal) ~= "table" or type(cal.phase) ~= "string" or cal.phase == "" then return nil end
  return { phase = cal.phase, day_name = cal.day_name, day = cal.day, mire = cal.mire,
    mire_num = cal.mire_num, turning = cal.turning, age = cal.age }
end

--- A Game.Clock payload as HH:MM, or nil. The server sends "HH:MM" (the
-- 24-hour clock); anything after the minutes is dropped, so the value always
-- fills the 5-column slot.
local function acceptClock(clock)
  local time = type(clock) == "table" and clock.time
  if type(time) ~= "string" then return nil end
  local hh, mm = time:match("^(%d%d?):(%d%d)")
  return hh and string.format("%02d:%s", tonumber(hh), mm) or nil
end

--- `text` centred in `width` columns, the odd column on the right.
local function slot(text, width)
  local before = math.floor((width - #text) / 2)
  return string.rep(" ", before) .. text .. string.rep(" ", width - #text - before)
end

--- The calendar's two rows, each as its texts richest first: the date drops
-- "(the Nth mire)" before anything is cut. A row whose fields are missing is
-- empty, never "nil" in words.
local function calendarRows(cal)
  if not cal then return {}, {} end
  local date, era = {}, {}
  local day, mireNum = tonumber(cal.day), tonumber(cal.mire_num)
  if type(cal.day_name) == "string" and day and type(cal.mire) == "string" then
    local short = cal.day_name .. ", the " .. ordinal(day) .. " of " .. cal.mire
    date = mireNum and { short .. " (the " .. ordinal(mireNum) .. " mire)", short } or { short }
  end
  if tonumber(cal.turning) and type(cal.age) == "string" then
    era = { "Turning " .. tostring(cal.turning) .. " of the " .. cal.age }
  end
  return date, era
end

--- One row at `limit` columns: the richest calendar text that leaves
-- TIME_GAP columns before the game time block, the last one cut when none
-- does, and the block flush right. The block is never shortened to make room
-- for the calendar; only a bar narrower than the block itself cuts it, so a
-- row never wraps.
local function timeRow(texts, block, limit)
  local blockWidth = runsWidth(block)
  if blockWidth >= limit then return cutRuns(block, math.max(0, limit)) end
  local room = limit - blockWidth - TIME_GAP
  local left = ""
  for _, text in ipairs(texts) do
    if #text <= room then left = text break end
  end
  if left == "" and #texts > 0 and room > 0 then left = texts[#texts]:sub(1, room) end
  local C = mdwui.config.colors
  return joinRuns(left ~= "" and { { C.charLabel, left } } or {},
    { { false, string.rep(" ", limit - #left - blockWidth) } }, block)
end

--- The time bar: two rows above the game text, as the web client's. Left,
-- the calendar in the bar's gray; right, flush to the edge, "Game time:" and
-- "It is now:" with their values in one slot, so the labels and the values
-- line up under each other. Every row stays one column short of the
-- console's wrap: a MiniConsole shows only its last lines, so a row that
-- wrapped would push the date out of sight.
--
-- The bar's reflow (MDW calls it after every resize of the bar, live drags
-- and font changes included) and the Game.Calendar/Game.Clock repaint. It
-- paints from mdwui.state, not gmcp (see captureGameTime), and leaves the
-- console alone when the text it would write is what is already there: a
-- Game.Clock that moves nothing on screen is not painted again.
function mdwui.renderTimeBar()
  local bar = mdw and mdw.bars and mdw.bars[TIME_BAR]
  -- A hidden bar is left empty: MDW lays it out and calls this again when it
  -- is shown, at the width it then has.
  if not (bar and bar.console) or bar.visible == false then return end
  local C = mdwui.config.colors
  local cal, clock = mdwui.state.timeCalendar, mdwui.state.timeClock or ""
  local phase = cal and cal.phase or ""
  -- One slot width for both values, so a phase longer than the slot still
  -- leaves the two labels in one column.
  local width = math.max(TIME_SLOT, #clock, #phase)
  local timeBlock = { { C.charLabel, "Game time: " }, { C.charGold, slot(clock, width) } }
  local phaseBlock = { { C.charLabel, "It is now: " },
    { C[PHASE_COLOR[phase:lower()]] or C.charLabel, slot(phase, width) } }
  local date, era = calendarRows(cal)
  local limit = (mdw.calculateWrap and bar.console.get_width
    and mdw.calculateWrap(bar.console:get_width(), mdw.config.contentFontSize) or 0) - 1
  local text = runsDecho(timeRow(date, timeBlock, limit)) .. "\n"
    .. runsDecho(timeRow(era, phaseBlock, limit))
  if text == mdwui.state.timeBarText and bar.console == mdwui.state.timeBarConsole then return end
  mdwui.state.timeBarText, mdwui.state.timeBarConsole = text, bar.console
  bar.console:clear()
  bar.console:decho(text)
end

--- Copy the game time in gmcp into mdwui.state, which is what the bar
-- paints from. Not gmcp itself: Engine.Reset wipes the gmcp table at every
-- login, game time is the same for the next character, and a bar painted
-- from gmcp would go blank until the login batch's own Game.Calendar and
-- Game.Clock.
-- A payload not worth showing leaves the last good value standing.
local function captureGameTime(calendar, clock)
  local game = mdwui.tbl(gmcp and gmcp.Game)
  local cal = calendar and acceptCalendar(game.Calendar)
  local time = clock and acceptClock(game.Clock)
  if cal then mdwui.state.timeCalendar = cal end
  if time then mdwui.state.timeClock = time end
  return (cal or time) ~= nil
end

--- Whether the time bar has anything to show: the first Game.Calendar or
-- Game.Clock this session.
local function timeKnown()
  return mdwui.state.timeCalendar ~= nil or mdwui.state.timeClock ~= nil
end

--- Repaint the time bar, showing it first if this is the first game time it
-- has had. Shown through MDW, which reserves its strip above the game text
-- and lays it out; that layout pass paints it through the reflow.
local function showGameTime()
  local bar = mdw and mdw.bars and mdw.bars[TIME_BAR]
  if bar and bar.visible == false and timeKnown() and mdw.setBarVisible then
    mdw.setBarVisible(TIME_BAR, true)
  else
    mdwui.renderTimeBar()
  end
end

--- Game.Calendar (guide 5.13): the login batch, a request, and each phase
-- change of the day.
function mdwui.onGameCalendar()
  if captureGameTime(true, false) then showGameTime() end
end

--- Game.Clock (guide 5.13): the login batch, a request, and every third beat.
function mdwui.onGameClock()
  if captureGameTime(false, true) then showGameTime() end
end

--- The time bar for this build, on the header-status path. Hidden until the
-- first Game.Calendar or Game.Clock, like the web client's, so the login
-- screen and the character list have nothing standing above them; and
-- what an earlier build in this session (or an MDW rebuild) already knew is
-- shown at once, since game time is the same for every character.
local function buildTimeBar()
  captureGameTime(true, true)
  -- Two rows sized in lines of the content font (MDW's `lines`), so the bar
  -- follows a font change; a pixel height would not. reflow is the repaint
  -- MDW calls after every resize of the bar.
  local bar = mdw.createBar({ name = TIME_BAR, edge = "top", console = true, lines = 2,
    visible = timeKnown(), reflow = mdwui.renderTimeBar })
  -- createBar hands back the bar an earlier build made untouched, hidden or
  -- not, so the first data may have arrived since.
  if bar.visible == false and timeKnown() then mdw.setBarVisible(TIME_BAR, true) end
end

--- Repaint every surface from whatever the gmcp table already holds. Used at
-- build time (data may predate the UI - e.g. an MDW update mid-session) and
-- harmless when the table is still empty.
function mdwui.renderAll()
  mdwui.renderCharacter()
  mdwui.renderAffects()
  mdwui.renderGroup()
  mdwui.renderEquipment()
  mdwui.renderInventory()
  mdwui.renderKeyring()
  mdwui.renderForage()
  mdwui.renderCombat()
  mdwui.renderQuests()
  mdwui.renderJournal()
  mdwui.renderConnection()
  mdwui.renderTopBar()
  mdwui.renderTimeBar()
  mdwui.updatePromptBar()
  mdwui.updatePromptGauges()
  mdwui.onCommHistory()
end

---------------------------------------------------------------------------
-- TYPEFACE
---------------------------------------------------------------------------

-- When the post-build typeface assertion runs, in seconds after the build.
-- The first pass is DEFERRED rather than inline because "after the build" is
-- the whole point: mdw.revalidateFontFamily is a no-op until mdw.isSetUp,
-- which MDW only sets once every onReady callback (this package's buildUI
-- among them) has returned.
--
-- The rest is a short ladder, never a poll. A font that is genuinely absent -
-- a player who removed it, this package uninstalled from under MDW - must
-- keep MDW's fallback and stop asking, so the passes run out.
local FONT_ASSERT_DELAYS = { 0, 1, 3 }

--- Is the family this package asks for the one actually being rendered?
local function fontSettled()
  local cfg = mdw.config
  if mdw.activeFontFamily() ~= cfg.fontFamily then return false end
  if not cfg.applyMainFont then return true end
  -- getFont reports the family Qt RESOLVED to, which is not always the one
  -- setFont was handed. Guarded, and an answer we cannot get counts as
  -- settled: on a Mudlet without getFont, the family MDW believes in is the
  -- best available answer and retrying cannot improve it.
  local ok, applied = pcall(function() return getFont and getFont("main") end)
  if not ok or type(applied) ~= "string" or applied == "" then return true end
  return applied == cfg.fontFamily
end

--- Re-assert the UI typeface - the MAIN CONSOLE above all - once the build
-- has settled, and again a moment later if it did not take.
--
-- Mudlet registers a package's TTF with Qt separately from running that
-- package's scripts, so MDW's setup-time validateFontFamily can look for
-- "Fira Code Willowdale" while it is not yet loadable. It then resolves to
-- MDW's own fallback and applyMainFont puts the GAME's text in a face nobody
-- chose - and nothing re-checks, because MDW's re-validation is driven by
-- OTHER packages installing and uninstalling, neither of which happens on an
-- ordinary profile load. This is the re-check.
--
-- @param step number|nil Which pass of FONT_ASSERT_DELAYS to arm; nil starts.
function mdwui.assertFont(step)
  step = step or 1
  local delay = FONT_ASSERT_DELAYS[step]
  if not delay then return end
  local tid = tempTimer(delay, function()
    -- MDW may have been torn down between arming and firing; applyMainFont
    -- has no guard of its own, and a torn-down MDW has already handed the
    -- main console back to the player's own font.
    if not (mdw and mdw.isSetUp) then return end
    -- MDW re-applies the surfaces it owns (widgets, tabs, bars, prompt bar,
    -- stylesheets) only when the resolved family CHANGED; the main console is
    -- asserted every pass, because it is the surface a stale fallback is
    -- visible on and the call costs nothing when it already matches.
    if mdw.revalidateFontFamily then mdw.revalidateFontFamily() end
    if mdw.applyMainFont then mdw.applyMainFont() end
    if not fontSettled() then mdwui.assertFont(step + 1) end
  end)
  if tid then mdwui.addTimer(tid) end
end

--- Create the full widget set. Runs on every MDW setup (registered in
-- Config via mdw.onReady), so it must be idempotent: Widget:new
-- returns existing widgets, defaultGroup respects saved layouts, and the
-- ticker replaces itself.
function mdwui.buildUI()
  -- One hard gate instead of a guard per MDW call: under an older MDW the
  -- player gets one useful line on the main console rather than a nil error
  -- part-way through the build. It must run BEFORE any side effect
  -- (killAllTimers, widget creation) so a refused build leaves the session
  -- untouched. No retry logic needed: MDW re-runs the onReady registration on
  -- its next setup, which is exactly when the player updates MDW.
  if not mdwui.mdwSatisfied() then
    local have = (mdw and mdw.version) or "older than 0.3.0"
    -- The bootstrap (mdwui.ensureMdw) is already fetching MDW by the time an
    -- old MDW gets this far, so the line says so - but it keeps the manual
    -- instruction and the URL, because this gate is exactly what a player
    -- with no network or a blocked GitHub is left holding.
    -- Two sentences on two lines: one of them is a URL, and a single
    -- ~150-character line wraps mid-URL on a narrow main window.
    local msg = string.format("%s needs MDW %s or newer (installed: %s) - fetching MDW now.\n"
      .. "If it does not arrive, install it by hand from %s",
      mdwui.packageName, mdwui.minMdwVersion, have, mdwui.mdwUrl)
    -- mdw.notify only exists from MDW 0.3 on, hence the plain-echo fallback.
    if mdw and mdw.notify then mdw.notify(msg) else echo(msg .. "\n") end
    return
  end

  mdwui.killAllTimers()

  -- MDW's demo widgets share names with ours ("Affects", "Map", "Comm") and
  -- already exist when this package installs MID-SESSION - the
  -- loadExamples=false seed only stops future setups. Widget:new would hand
  -- us the demo instead (worst case the demo Comm, whose different tab set
  -- would silently eat our Global/Tells routing), so clear demo leftovers we
  -- did not create ourselves. "Items" is demo-only and would linger otherwise.
  for _, name in ipairs({ "Items", "Affects", "Map", "Comm" }) do
    local existing = mdw.widgets[name]
    if existing and not mdwui.state.widgets[name] and existing.destroy then
      existing:destroy()
    end
  end

  -- The journals used to be two widgets; they are one now (the web client
  -- merged them the same way). A saved layout from that version still
  -- restores "PlayerJournal", so retire it rather than leave an empty panel
  -- docked forever.
  -- ...and the Music widget, retired the same way for the same reason: the
  -- Sound header menu carries the web client's sound panel now, and two
  -- surfaces for one thing is what this removed.
  for _, gone in ipairs({ "PlayerJournal", "Music" }) do
    local stale = mdw.widgets[gone]
    if stale and stale.destroy then stale:destroy() end
    mdwui.state.widgets[gone] = nil
  end

  -- The gameConfig seeds merge only during MDW setup; a mid-session install
  -- builds without one, so apply the live-relevant settings directly
  -- (configure re-applies them immediately; harmless when already merged).
  if mdw.configure then
    mdw.configure({ usePromptTrigger = false, uiName = mdw.gameConfig.uiName })
  end

  local defs = {
    -- name, renderer, options (creation order = default row order). `title`
    -- overrides the tab label: the widget NAME is the saved-layout key, so
    -- the two journals are retitled rather than renamed.
    { "Affects", mdwui.renderAffects, { dock = "left" } },
    { "Keyring", mdwui.renderKeyring, { dock = "left" } },
    { "Equipment", mdwui.renderEquipment, { dock = "left" } },
    { "Inventory", mdwui.renderInventory, { dock = "left" } },
    { "Forage", mdwui.renderForage, { dock = "left" } },
    { "Character", mdwui.renderCharacter, { dock = "left" } },
    { "Combat", mdwui.renderCombat, { dock = "left" } },
    { "Group", mdwui.renderGroup, { dock = "left" } },
    { "Map", nil, { dock = "right" } },
    { "Quests", mdwui.renderQuests, { dock = "right" } },
    -- One Journal widget holding the whole `journal` command: the player
    -- journal's categories plus a Quests category carrying the quest journal
    -- (see Journal.lua). The Quests widget above stays lean.
    { "Journal", mdwui.renderJournal, { dock = "right" } },
    -- What the session costs on the wire (guide 5.17). CLOSED on a first
    -- run - see below - so it is the one widget here whose default is not to
    -- be there: it answers a question a player asks occasionally, and the
    -- node behind it is pull-only, so an open panel is a request every two
    -- seconds. The gear menu is where it is reopened from.
    { "Connection", mdwui.renderConnection, { dock = "right", title = "Connection Stats" } },
  }
  -- Asked BEFORE Widget:new, which is the only moment the answer exists: it
  -- returns an existing widget untouched, so afterwards the two cases look
  -- identical. See defaultGroup.
  local created = {}
  for _, def in ipairs(defs) do
    local title = def[3].title or def[1]
    created[def[1]] = mdw.widgets[def[1]] == nil
    local widget = mdw.Widget:new({ name = def[1], title = title, dock = def[3].dock })
    -- Widget:new hands back an EXISTING widget untouched, so a retitle on an
    -- already-built session has to be applied explicitly.
    if widget.title ~= title and widget.setTitle then widget:setTitle(title) end
    mdwui.state.widgets[def[1]] = true
    if def[2] then
      mdwui.bindRenderer(widget, def[2])
    end
  end
  mdw.widgets["Map"]:embedMapper()

  -- Comm is a TabbedWidget: channel tabs with "All" mirroring every message.
  created["Comm"] = mdw.widgets["Comm"] == nil
  mdw.TabbedWidget:new({
    name = "Comm",
    title = "Communications",
    tabs = mdwui.config.commTabs,
    allTab = "All",
    activeTab = "All",
    dock = "right",
  })
  mdwui.state.widgets["Comm"] = true

  -- Default grouping (first run only - see defaultGroup). Order builds the
  -- left dock top-to-bottom; the last group in each dock auto-fills.
  --
  -- Heights are measured ROWS (heightForRows), not a fraction of the window:
  -- Affects gets a handful of timer lines, the items group a whole equipment
  -- loadout (equipmentRows) before an inventory is counted - a console with
  -- more content than height scrolls to the BOTTOM, so being short by two
  -- lines hides the Weapons header rather than the tail.
  --
  -- MDW auto-fills the LAST row of a dock (reorganizeDock's autoFill), which
  -- here is MDWUI_Char - so every pixel these two do not claim goes to
  -- Character/Combat/Group, whose content is a dozen fixed lines. The fill
  -- row's budget clamps at zero (reorganizeDock's fillRowBudget), which is why
  -- defaultHeight caps each claim at a share of the window: a claim sized for a
  -- big screen would otherwise collapse the character group on a laptop.
  --
  -- All first-run only: defaultGroup skips any widget whose placement a saved
  -- layout already owns.
  local statusStack = defaultGroup({ "Affects", "Keyring" }, "MDWUI_Status", "left", created)
  local itemsStack = defaultGroup({ "Equipment", "Inventory", "Forage" }, "MDWUI_Items", "left", created)
  defaultGroup({ "Character", "Combat", "Group" }, "MDWUI_Char", "left", created)
  defaultGroup({ "Comm", "Quests", "Journal" }, "MDWUI_Comms", "right", created)
  -- AFTER every group exists, never during: see defaultHeight. Until the
  -- character group is created, the items group is the dock's bottom row and
  -- anything set on it is discarded.
  defaultHeight(statusStack, heightForRows(8))
  defaultHeight(itemsStack, heightForRows(equipmentRows()))
  local map = mdw.widgets["Map"]
  if map and created["Map"] and not map._pendingStackId and map.stackId then
    mdw.resizeWidgetClass(mdw.widgets[map.stackId], nil, 380)
  end

  -- The prompt-layer gauges render in MDW's prompt bar, not in a widget, so
  -- they are re-declared here alongside the widget builds - as are the two
  -- vertical-ellipsis settings menus (prompt bar + Combat widget).
  mdwui.setupPromptGauges()
  mdwui.setupPromptBarMenu()
  mdwui.setupWidgetMenus()
  -- The gear-menu row that reopens the Connection Stats panel, and the poll
  -- that feeds it. Both re-declared per build: addMenuItem replaces its row
  -- by id, and killAllTimers above has already taken the previous poll.
  mdwui.setupConnectionMenu()
  mdwui.startConnectionPoll()
  -- The Sound header menu, re-declared per build for the same reason and
  -- replaced by id the same way.
  mdwui.setupSoundMenu()

  -- Numpad walking. Not a widget, but this is the first point where the
  -- player's saved choice exists: MDW restores mdw.gameSettings in
  -- loadLayout, one step before it runs these callbacks. Idempotent: it only
  -- enables or disables the native key folder.
  mdwui.applyNumpadKeys()
  -- Guarded like every cross-module call at build time; one line, once per
  -- session (announceCommands remembers).
  if mdwui.announceCommands then mdwui.announceCommands() end
  -- The top bar: identity, connection timer and versions. loginAt starts the
  -- connection timer, and is seeded here as a fallback for mid-session
  -- installs - the real value comes from sysConnectionEvent. It is false
  -- while there is no connection, and the clock then shows zero, so only a
  -- loginAt that was never set is seeded: from now when Mudlet is connected,
  -- and as false when it is not.
  if mdwui.state.loginAt == nil then
    local connected = true
    if getConnectionInfo then connected = select(3, getConnectionInfo()) ~= false end
    mdwui.state.loginAt = connected and os.time() or false
  end
  if headerStatusAvailable() then
    -- An MDW with a header status carries it in the header row, after the
    -- menu buttons, and the row above the game text is the web client's time
    -- bar instead. A strip an earlier build in this session left behind goes;
    -- renderAll below paints the header.
    mdw.removeBar("WillowdaleTop")
    buildTimeBar()
  else
    -- Otherwise the WillowdaleTop chrome bar. Unguarded - the version gate at
    -- the top of buildUI guarantees the MDW 0.4 createBar API. reflow (MDW
    -- 0.9.1) is what makes the strip follow a drag live, the way panel
    -- content does: MDW resizes the bar console and then calls this back, so
    -- the right-aligned version group re-pads at the new wrap width on every
    -- mouse move rather than a tick later. It also paints the bar here,
    -- before any GMCP has to arrive.
    mdw.createBar({ name = "WillowdaleTop", edge = "top", console = true,
      reflow = mdwui.renderTopBar })
  end

  -- The Connection panel's first run: float it in the top-right corner at a
  -- size its content fits, then close it. All of it is first-run only (the
  -- same `created` test defaultGroup uses) - once the player has a saved
  -- layout, where this panel sits and whether it is open are theirs. That
  -- holds because MDW persists a float's x/y and mdw.showWidget brings a
  -- hidden float back where it was instead of re-centring it, so the gear row
  -- reopens it wherever they left it.
  --
  -- Floating rather than docked because it is a readout a player glances at
  -- and closes again, not a panel that earns a permanent slice of a sidebar.
  --
  -- AFTER the top bar, not with the other first-run defaults above: the
  -- anchor is measured from the main console area, and the bar above the
  -- game text (the WillowdaleTop strip, or the time bar on an MDW with a
  -- header status) is part of what defines it. Placed a moment earlier, the
  -- panel would sit a bar's height too high and end up under it. A time bar
  -- still hidden takes no room yet, and MDW carries the panel down with the
  -- edge it is attached to when the bar appears.
  --
  -- Placed, sized, then placed again - the anchor is computed from the box's
  -- current size, so the resize has to happen between the two.
  -- The `created` test alone is NOT enough here, for the reason defaultGroup
  -- spells out: an uninstall/reinstall destroys and recreates this widget, so
  -- `created` is true again while the saved layout still owns where it sits.
  -- Placing it then tears it out of the group the restore is about to rebuild
  -- it into (floatWidget re-homes it), and the panel comes back adrift.
  -- _pendingStackId is the restore's own marker, still set at this point -
  -- rebuildStacksFromLayout consumes it at the END of the setup.
  local connection = mdw.widgets["Connection"]
  if created["Connection"] and connection and not connection._pendingStackId then
    -- The margin is MDW's SNAP inset rather than its anchor default: at that
    -- distance the panel lands exactly ON the two edges a dragged float snaps
    -- to, so MDW reads it as attached to them and carries it along when a
    -- sidebar is dragged wider or the window resized, instead of leaving it
    -- stranded over the sidebar. nil on an MDW without the key, which is the
    -- floatMargin placement this had before.
    local anchored = { anchor = "topright", margin = mdw.config.floatSnapInset }
    mdw.floatWidget("Connection", anchored)
    local group = mdw.widgets[mdw.widgets["Connection"].stackId]
    if group then
      -- Twelve content lines - the eight figures, a blank, and a footnote
      -- that wraps to three at this width - plus the Session bandwidth strip,
      -- which is a row above the console rather than a line in it.
      mdw.resizeWidgetClass(group, 300,
        heightForRows(12) + (mdw.config.rowTextHeight or 0))
    end
    mdw.floatWidget("Connection", anchored)
    mdw.hideWidget("Connection")
  end

  -- Paint from cached data, then ask the server for everything fresh. The
  -- full payload includes Comm.History (guide 8.22) and the whole Game
  -- namespace, Game.Calendar and Game.Clock among it, so a mid-session
  -- install or a rebuild has the time bar's data without asking for those two
  -- by name; Client.Map wakes the native mapper feed - never a Map.Nearby
  -- reimplementation (guide 5.12).
  mdwui.renderAll()
  mdwui.requestFullPayload()
  mdwui.request("Client.Map")

  -- Affects countdowns are driven locally (no per-second push from the
  -- server), so a 1s ticker repaints the panel while durations run down - and
  -- only then: permanent affects, or none, read the same every second. The
  -- top bar rides along: its connection clock ticks on the same beat. Resizes
  -- are NOT this timer's job - the bar's reflow callback repaints the strip
  -- as MDW lays it out, and a window resize repaints the header status - but
  -- the clock still needs a beat of its own.
  local tid = tempTimer(1, function()
    if mdwui.affectsTicking() then mdwui.renderAffects() end
    mdwui.renderTopBar()
  end, true)
  if tid then mdwui.addTimer(tid) end
  -- The combat feedback's expiry timer went with killAllTimers above; a hit
  -- tag or pulse the rebuild just painted still needs it to go away.
  mdwui.rearmCombatFx()

  -- LAST, deliberately - see assertFont. Everything above is built; the only
  -- thing left is to make sure it is all drawn in the face this package ships.
  mdwui.assertFont()
end

---------------------------------------------------------------------------
-- EVENT WIRING
-- One table, one registration loop. Named handlers, so re-running this
-- script replaces rather than duplicates, and uninstall can remove them all.
---------------------------------------------------------------------------

local handlers = {
  -- Character panel aggregates the web client's updateCharacterPanel
  -- triggers: Info, Attributes, and Worth. Info also feeds the top bar's
  -- name/class strip.
  ["gmcp.Char.Info"] = function()
    -- Name first: a character switch mid-session invalidates the quest
    -- caches, and the journal render below must not reuse the old
    -- character's completed history.
    mdwui.onCharName(mdwui.tbl(gmcp.Char and gmcp.Char.Info).name)
    mdwui.renderCharacter()
    mdwui.renderTopBar()
    -- The session's only automatic update check, and this is the earliest
    -- honest signal that the player is IN the game: Char.Info arrives once a
    -- character is selected, never during login. It arms a timer rather than
    -- checking here, so the offer lands after the game's own login block
    -- (see scheduleUpdateCheck), and it remembers it ran - so neither the
    -- rebuilds MDW triggers nor a later Char.Info push re-checks. Nothing is
    -- printed unless a newer release exists, and nothing but the release
    -- feed is downloaded until the player says so.
    mdwui.scheduleUpdateCheck()
  end,
  ["gmcp.Char.Attributes"] = function() mdwui.renderCharacter() end,
  ["gmcp.Char.Worth"] = function() mdwui.renderCharacter() end,

  ["gmcp.Char.Vitals"] = function() mdwui.onVitals() end,
  ["gmcp.Char.Balance"] = function() mdwui.onBalance() end,
  ["gmcp.Char.Combat.Enemies"] = function() mdwui.onCombatEnemies() end,
  ["gmcp.Char.Combat.Status"] = function() mdwui.onCombatStatus() end,
  -- The combat one-shots (Combat.lua's fight feedback). Ended closes the
  -- fight as well as clearing the display.
  ["gmcp.Char.Combat.Ended"] = function() mdwui.onCombatEnded() end,
  ["gmcp.Char.Combat.Started"] = function() mdwui.onCombatStarted() end,
  ["gmcp.Char.Combat.DamageDealt"] = function() mdwui.onCombatDamageDealt() end,
  ["gmcp.Char.Combat.DamageReceived"] = function() mdwui.onCombatDamageReceived() end,
  ["gmcp.Char.Combat.AttackMissed"] = function() mdwui.onCombatAttackMissed() end,
  ["gmcp.Char.Combat.AttackAvoided"] = function() mdwui.onCombatAttackAvoided() end,
  ["gmcp.Char.Combat.Target"] = function()
    local target = (gmcp.Char and gmcp.Char.Combat and gmcp.Char.Combat.Target) or {}
    if target.name and target.name ~= "" then
      -- setInCombat renders and updates the prompt gauges itself, and a
      -- fight opening with a Target push fronts the Combat tab (web parity:
      -- the Target handler also calls setCombatActive).
      mdwui.setInCombat(true)
    else
      mdwui.renderCombat()
      mdwui.updatePromptGauges() -- the prompt bar's enemy gauge tracks Target
    end
  end,

  ["gmcp.Char.Affects"] = function()
    -- Anchor the local countdown to arrival time (guide 8.5).
    mdwui.state.affectsReceivedAt = os.time()
    mdwui.renderAffects()
  end,

  ["gmcp.Char.Inventory.Worn"] = function() mdwui.renderEquipment() end,
  ["gmcp.Char.Inventory.Backpack.Items"] = function() mdwui.renderInventory() end,
  ["gmcp.Char.Inventory.Backpack.Summary"] = function() mdwui.renderInventory() end,
  ["gmcp.Char.Inventory.Keyring"] = function() mdwui.renderKeyring() end,
  ["gmcp.Char.Inventory.Ingredients"] = function() mdwui.renderForage() end,

  ["gmcp.Group.Info"] = function() mdwui.renderGroup() end,
  -- Vitals also carries the companion bar the Combat widget draws, and it is
  -- the only push that does - Char.Vitals never mentions the companion. The
  -- extra repaint is the same pure function the per-beat combat pushes
  -- already call, and Group.Vitals arrives on movement and combat-state
  -- changes rather than per beat.
  ["gmcp.Group.Vitals"] = function()
    mdwui.renderGroup()
    mdwui.renderCombat()
  end,

  -- Journal counts (guide 5.15). The counts handler takes the event's second
  -- argument - Mudlet raises gmcp.Char.Journal for List and Entry arrivals
  -- too, and only the real key tells them apart.
  ["gmcp.Char.Journal"] = function(event, key) mdwui.onJournalCounts(event, key) end,
  ["gmcp.Char.Journal.List"] = function() mdwui.onJournalList() end,
  ["gmcp.Char.Journal.Entry"] = function() mdwui.onJournalEntry() end,

  ["gmcp.Char.Quests"] = function() mdwui.onQuests() end,
  ["gmcp.Char.Quest.Detail"] = function() mdwui.onQuestDetail() end,
  -- The Quests widget's Here section and the Journal's "Current zone" filter
  -- are both keyed on the current zone (the web client re-renders
  -- updateQuestsPanel from its Room.Info handler). This arrives on EVERY step,
  -- so the handler repaints only what crossing into another zone changes.
  -- A step out of the room a fight ended in also lets the Combat tab go.
  ["gmcp.Room.Info.Basic"] = function()
    mdwui.onRoomInfoBasic()
    mdwui.onCombatRoom()
  end,

  -- Music (guide 5.16). The catalog is static for the session and the
  -- settings arrive after every change, from this client or any other. The
  -- Sound menu reads both when it opens, so the only thing a push has to
  -- repaint is the header button's own muted/unmuted text.
  ["gmcp.Game.Music"] = function() mdwui.setupSoundMenu() end,
  ["gmcp.Char.Audio"] = function() mdwui.onCharAudio() end,

  -- The time bar (guide 5.13). Global to the game, not the character, so
  -- neither Engine.Reset nor a disconnect clears it: the web client leaves its
  -- bar standing through both, and a character switch must not blank it.
  ["gmcp.Game.Calendar"] = function() mdwui.onGameCalendar() end,
  ["gmcp.Game.Clock"] = function() mdwui.onGameClock() end,

  -- Connection stats (guide 5.17). Pull-only: this only ever fires as the
  -- answer to a request of ours - the widget's poll, its Refresh row, or
  -- `ui refresh connection`.
  ["gmcp.Game.Connection"] = function()
    mdwui.renderConnection()
    -- ...and, if `ui connection` is what asked, print it to the main console.
    mdwui.reportConnection()
  end,
  -- Track-end relay: a playlist track plays once and the client reports the
  -- end, which is what advances the playlist (guide 5.16).
  ["sysMediaFinished"] = function(event, fileName, path, mediaType)
    mdwui.onMediaFinished(event, fileName, path, mediaType)
  end,

  ["gmcp.Comm.Channel"] = function() mdwui.onCommChannel() end,
  ["gmcp.Comm.History"] = function() mdwui.onCommHistory() end,

  -- Server hot-reload: cached state may be stale - re-request everything
  -- (guide 8.15).
  ["gmcp.Engine.Copyover"] = function() mdwui.requestFullPayload() end,
  -- A new character session on this connection (guide 8.16): the first packet
  -- of every login, ahead of the character's own data. Mudlet's gmcp table
  -- outlives a logout, and combat and balance are only pushed during a fight -
  -- so a character that logged out mid-fight would hand its enemies, its target
  -- and its drained balance to the next one. Wiped WHOLE, as the guide
  -- prescribes and the web client's Engine.Reset handler does: the new
  -- character's data arrives right behind this, and the combat state is the
  -- one thing no push of theirs would clear. The one place this package writes
  -- to gmcp (.luacheckrc says so for this file alone).
  ["gmcp.Engine.Reset"] = function()
    gmcp = {}
    -- The fight feedback is client state, not gmcp, so the wipe above does
    -- not reach it: the old character's fight, its effects and its summary
    -- go here, before the repaint below.
    mdwui.resetCombatFx(true)
    mdwui.setInCombat(false)
  end,

  -- Start of the top bar's connection timer: each (re)connection restarts it.
  ["sysConnectionEvent"] = function()
    mdwui.state.loginAt = os.time()
    mdwui.renderTopBar()
  end,
  -- The header status's share of the header row changes with the window's
  -- width, and the richest text that fits is this package's to pick again.
  -- MDW lays the parts out on the same event, and either may run first:
  -- both measure the window itself, not each other. The strip needs nothing
  -- here, since MDW calls its reflow when it resizes the bar.
  ["sysWindowResizeEvent"] = function()
    if headerStatusAvailable() then mdwui.renderTopBar() end
  end,
  -- A dropped connection may never send the Ended for a fight in progress, so
  -- the fight is forgotten here, or the next one would inherit it. The
  -- summary stays until the next login's Engine.Reset.
  ["sysDisconnectionEvent"] = function()
    -- The connection clock goes back to zero, as the web client's does.
    mdwui.state.loginAt = false
    mdwui.renderTopBar()
    mdwui.resetCombatFx(false)
    mdwui.renderCombat()
    mdwui.updatePromptGauges()
  end,

  -- The game's own lifecycle commands for this package (Update):
  -- mudletui = "remove" / "update". Guarded on that key, because Mudlet's
  -- native package install arrives on the same message.
  ["gmcp.Client.GUI"] = function() mdwui.onClientGui() end,

  ["sysUninstallPackage"] = function(event, package) mdwui.onUninstall(event, package) end,

  -- Self-update (Update). Mudlet raises the download events for EVERY
  -- download in the profile - the mapper's, MDW's - so those handlers match
  -- on the exact path we asked for; sysInstallPackage closes the swap and
  -- is what tells the watchdog to stay quiet.
  ["sysDownloadDone"] = function(event, path) mdwui.onDownloadDone(event, path) end,
  ["sysDownloadError"] = function(event, err, path) mdwui.onDownloadError(event, err, path) end,
  ["sysInstallPackage"] = function(event, package) mdwui.onInstallPackage(event, package) end,

  -- MDW bootstrap (Update): Mudlet resolves no package dependencies, so
  -- a profile carrying this package but no MDW installs MDW here. Every
  -- script in the profile has loaded by the time this fires, which is why
  -- mdw.version - a load-time assignment - can be trusted; calling ensureMdw
  -- at script-load time instead would read a version that arrives a moment
  -- later and throw away the load-order freedom the MDW contract gives us.
  ["sysLoadEvent"] = function() mdwui.ensureMdw() end,
}

for event, fn in pairs(handlers) do
  mdwui.registerHandler(event, fn)
end

-- Late-join (MDW contract): if MDW is already running - this package was just
-- installed or its scripts re-ran - build instead of waiting for the next
-- profile load. MDW also re-runs the registration on every future setup.
--
-- ARMED a tick, never run here, and that tick is load-bearing. Mudlet runs a
-- package's scripts INSIDE installPackage, so this line is reached in the
-- middle of an install - before sysInstallPackage, and therefore before
-- anything has re-read the saved layout. Building at that moment produced
-- this package's FIRST-RUN defaults (mdw.pendingLayouts was consumed by the
-- previous build and the file had not been re-read), MDW saved them, and the
-- mdw.rebuild() that follows on sysInstallPackage then faithfully restored
-- the defaults it had just been handed. Every update reset the player's
-- layout that way. A tick later that rebuild has already happened, our
-- widgets exist, and this is the no-op it should be.
--
-- When there is no install behind it - a script re-run from Mudlet's editor -
-- nothing else builds, and this still does. buildUI's killAllTimers cancels a
-- pending one, which is only ever correct: it means a build already ran.
if mdw.isSetUp and mdw.runReadyCallbacks then
  local lateId = tempTimer(0, function()
    if mdw.isSetUp and mdw.runReadyCallbacks then mdw.runReadyCallbacks(mdwui.packageName) end
  end)
  if lateId then mdwui.addTimer(lateId) end
end
