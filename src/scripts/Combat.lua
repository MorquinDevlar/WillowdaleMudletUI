--[[
  Combat.lua
  The Combat widget (real gauges, status, clickable enemy list), the
  GMCP-driven prompt bar with its gauge layer, and the two vertical-ellipsis
  settings menus (prompt bar + Combat widget), all mirroring the web client.

  Combat data cadence is per-beat while engaged (guide section 4), so the
  render path must stay cheap: MDW's setWidgetRows diffs rows in place, and
  gauge restyles only happen on band crossings.

  Dependencies: Config.lua, Core.lua.
]]

---------------------------------------------------------------------------
-- COMBAT FEEDBACK
-- Hit tags on the enemy bars, the health pulse, the fight summary and the
-- attack alert, all fed by the combat one-shots (Char.Combat.Started,
-- DamageDealt, DamageReceived, AttackMissed, AttackAvoided, Ended). Mudlet
-- keeps the last one-shot payload in the gmcp table for the rest of the
-- session, so a renderer that read one would paint the session's last hit on
-- every repaint. Each handler turns its payload into client state with an
-- expiry instead, and the renderers read only that state, dropping anything
-- that has run out. The web client has handlers for these nodes and draws
-- nothing from them yet, so the behaviour here is this package's own.
---------------------------------------------------------------------------

-- Hits that land together - a weapon's two damage types, two swings in one
-- pass - arrive as separate payloads a few milliseconds apart. Inside this
-- window they read as one number.
local MERGE_SECONDS = 0.25
local TAG_SECONDS, CRIT_TAG_SECONDS, MISS_TAG_SECONDS = 1.2, 1.8, 0.9
local PULSE_SECONDS, CRIT_PULSE_SECONDS = 0.45, 0.75
local ALERT_SECONDS = 2
local FX_TIMER = "combatFx"

--- Seconds, with the millisecond resolution these effects need: os.time()
-- has whole seconds, which would round a 0.45 s pulse to nothing or to one.
local function now()
  return getEpoch and getEpoch() or os.time()
end

local function combatSettings()
  return mdwui.settings("combat", mdwui.config.combatDefaults)
end

--- The effects on screen. Seeded lazily, like every key added to mdwui.state
-- after a release: the table survives a script re-run.
local function fxState()
  local fx = mdwui.state.combatFx
  if not fx then
    fx = { tags = {} }
    mdwui.state.combatFx = fx
  end
  return fx
end

local function combatPayload(name)
  return mdwui.tbl(mdwui.tbl(mdwui.tbl(gmcp and gmcp.Char).Combat)[name])
end

--- The room the player stands in (Room.Info.Basic.id, guide 5.14).
local function currentRoomId()
  return mdwui.tbl(mdwui.tbl(mdwui.tbl(gmcp and gmcp.Room).Info).Basic).id
end

--- A tag that has not run out yet, else nil. The renderers ask this rather
-- than trusting the expiry timer to have pruned: an MDW teardown kills the
-- timer, and the next paint after it must not bring back a stale hit.
local function liveTag(tag, t)
  if tag and tag.expires > t then return tag end
  return nil
end

--- A tag as it sits in a gauge label, which Qt draws as rich text.
local function tagHtml(tag)
  return string.format('<span style="color:%s">%s</span>', tag.color,
    tag.crit and ("<b>" .. tag.text .. "</b>") or tag.text)
end

--- `text` with the tag after it, or `text` alone with no live tag.
local function withTag(text, tag)
  if not tag then return text end
  return text .. " " .. tagHtml(tag)
end

--- Fold one hit into the tag a bar shows. A hit inside the merge window of
-- the damage already there adds to it, a crit in either making it a crit;
-- anything later starts a tag of its own.
local function foldHit(old, amount, crit, damageType)
  local t = now()
  if old and not old.miss and t - old.at <= MERGE_SECONDS then
    amount = amount + old.amount
    crit = crit or old.crit
  end
  local colors = mdwui.config.hitColors
  return { amount = amount, crit = crit, at = t,
    color = colors[damageType] or colors.physical,
    text = (crit and "CRIT -" or "-") .. mdwui.fmtNum(amount),
    expires = t + (crit and CRIT_TAG_SECONDS or TAG_SECONDS) }
end

--- Fold one miss or dodge. A partly dodged attack sends its damage and a
-- miss together, and the damage is the news, so a miss never covers damage
-- that young.
local function foldMiss(old, avoidType)
  local t = now()
  if old and not old.miss and t - old.at <= MERGE_SECONDS then return old end
  return { miss = true, at = t, color = mdwui.config.hitMissColor,
    text = avoidType == "dodge" and "dodged" or "missed", expires = t + MISS_TAG_SECONDS }
end

--- True while the Combat tab is held in front for a fight summary: from the
-- Ended that brought it until the player leaves that room or fights again.
-- A closed Combat widget holds nothing, so Character comes back as it always
-- did - the same isVisible test bringToFront makes.
local function holdingSummary()
  local last = mdwui.state.lastFight
  if not (last and last.held and combatSettings().summary) then return false end
  local widget = mdw and mdw.widgets and mdw.widgets["Combat"]
  return widget ~= nil and widget.isVisible ~= nil and widget:isVisible() and true or false
end

--- The fight in progress, opened by whichever combat event comes first. The
-- last fight's summary goes as this one opens: it describes a fight that is
-- over, and the hold that kept the Combat tab in front for it goes with it.
local function openFight()
  local fight = mdwui.state.fight
  if fight then return fight end
  fight = { acted = false, incoming = false }
  mdwui.state.fight = fight
  mdwui.state.lastFight = nil
  return fight
end

--- Something hit or swung at the player. The first time in a fight, and only
-- if the player has not acted in it yet, that is an ambush, and the Combat
-- widget names the attacker.
local function noteIncoming(fight, name)
  if not (fight.incoming or fight.acted) then
    fxState().alert = { name = name, expires = now() + ALERT_SECONDS }
  end
  fight.incoming = true
end

--- The earliest moment anything on screen runs out, or nil with nothing up.
local function nextExpiry(fx)
  local soonest
  local function consider(at)
    if at and (not soonest or at < soonest) then soonest = at end
  end
  for _, tag in pairs(fx.tags) do consider(tag.expires) end
  consider(fx.self and fx.self.expires)
  consider(fx.pulse)
  consider(fx.alert and fx.alert.expires)
  return soonest
end

--- Drop what has run out, so the state is never bigger than the screen.
local function pruneFx(fx, t)
  for id, tag in pairs(fx.tags) do
    if tag.expires <= t then fx.tags[id] = nil end
  end
  if fx.self and fx.self.expires <= t then fx.self = nil end
  if fx.pulse and fx.pulse <= t then fx.pulse = nil end
  if fx.alert and fx.alert.expires <= t then fx.alert = nil end
end

--- One timer for the whole set, armed for the earliest expiry: when it fires
-- it drops what ran out, repaints, and arms for the next. The few hundredths
-- past the deadline keep a timer that fires a hair early from re-arming for
-- nothing.
local function armFx()
  local soonest = nextExpiry(fxState())
  if not soonest then
    mdwui.cancelKeyedTimer(FX_TIMER)
    return
  end
  mdwui.setKeyedTimer(FX_TIMER, math.max(0.02, soonest - now() + 0.01), function()
    pruneFx(fxState(), now())
    mdwui.renderCombat()
    mdwui.updatePromptGauges()
    armFx()
  end)
end

--- Re-arm the expiry timer for whatever is still on screen. buildUI calls it:
-- its killAllTimers, and an MDW teardown before it, take the pending timer,
-- and an effect painted by the rebuild would otherwise stay up until some
-- other push repainted the widget.
function mdwui.rearmCombatFx()
  armFx()
end

--- Repaint what the effects draw on, after a handler changed them.
local function fxChanged()
  armFx()
  mdwui.renderCombat()
  mdwui.updatePromptGauges()
end

---------------------------------------------------------------------------
-- COMBAT WIDGET
-- The web combat panel (webclient-pure.html #combat-panel): enemy name
-- list, PLAYER gauges (HP/AE/Balance), enemy health bars - every section
-- behind a settings toggle from the widget's menu.
---------------------------------------------------------------------------

--- Bring a widget's stack tab to the front, but never resurrect one the
-- player closed or hid: the web client's setCombatActive only activates a
-- panel that exists. isVisible covers exactly that split - true for any
-- member of a shown group (inactive tabs included), false once closed - and
-- Widget:show on a visible member reduces to selecting its tab.
local function bringToFront(name)
  local widget = mdw and mdw.widgets and mdw.widgets[name]
  if widget and widget.isVisible and widget.show and widget:isVisible() then
    widget:show()
  end
end

--- Combat can end two ways (guide 8.17): Char.Combat.Ended, or Status with
-- in_combat:false. Both funnel here, as does a new character session
-- (Engine.Reset); the stale per-beat payloads in the gmcp table must not keep
-- painting a fight that is over, hence the local flag.
function mdwui.setInCombat(flag)
  flag = flag and true or false
  local was = mdwui.state.inCombat and true or false
  mdwui.state.inCombat = flag
  -- Auto-switch tabs like the web client (setCombatActive, gmcp-ui.js):
  -- Combat to the front when a fight starts, Character back when it ends.
  -- Only on the TRANSITION - the web re-asserts per combat beat, but here
  -- per-push switching would wrestle a player who tabbed away mid-fight and
  -- let the login batch's idle Status steal whatever tab the layout restored.
  -- A fight summary on show keeps Combat in front instead, until the player
  -- leaves the room (mdwui.onCombatRoom) or the next fight starts.
  if flag ~= was then
    if flag then
      -- Enemies or the target can come before any one-shot does, and they
      -- start the fight just the same.
      openFight()
      bringToFront("Combat")
    elseif not holdingSummary() then
      bringToFront("Character")
    end
  end
  mdwui.renderCombat()
  mdwui.updatePromptGauges() -- the prompt bar's enemy gauge clears with combat
end

--- Balance gauge state shared by the prompt layer and the Combat widget:
-- full bar + "Balanced" when is_balanced - the numbers are noise then
-- (guide 8.4) - else drain, showing the preformatted `seconds` STRING
-- verbatim in the dimmer draining fill.
local function balanceGauge()
  local g = mdwui.config.gauges
  local bal = (gmcp and gmcp.Char and gmcp.Char.Balance) or {}
  if bal.is_balanced or bal.balance == nil then
    return 1, 1, "Balanced", g.balFill
  end
  return tonumber(bal.balance) or 0, tonumber(bal.max_balance) or 1,
    tostring(bal.seconds or "") .. "s", g.balFillDrain
end

--- The companions in gmcp.Group.Vitals, in the order the server lists them.
-- Group.Vitals is the ONLY push carrying a companion's health - the Group
-- panel reads these same rows - and it names no owner, so every companion
-- present is drawn rather than one guessed to be the player's: in a party of
-- two shamans, picking the first would put someone else's beast under the
-- player's own gauges. A player outside a group is still sent Group.Vitals
-- listing their own charmed creatures (guide 5.19), so a solo companion draws
-- here too.
local function companionVitals()
  local companions = {}
  for _, v in ipairs(mdwui.tbl(((gmcp and gmcp.Group) or {}).Vitals)) do
    if v.companion then companions[#companions + 1] = v end
  end
  return companions
end

function mdwui.renderCombat()
  local widget = mdwui.w("Combat")
  if not widget then return end
  -- Under an MDW predating the rows API the widget simply stays empty.
  if not (mdw and mdw.setWidgetRows) then return end
  local cfg = mdwui.config
  local C = cfg.colors
  local g = cfg.gauges
  local s = mdwui.settings("combat", cfg.combatDefaults)
  local char = (gmcp and gmcp.Char) or {}
  local vitals = char.Vitals or {}
  local combat = char.Combat or {}
  local target = combat.Target or {}
  local targetId = (target.name and target.name ~= "") and target.id or nil
  local inCombat = mdwui.state.inCombat
  local enemies = mdwui.tbl(combat.Enemies)
  local t = now()
  local fx = fxState()

  local rows = {}
  local function header(id, text)
    rows[#rows + 1] = { id = id, type = "text", height = g.headerHeight,
      fontSize = g.headerFontSize, text = string.format("<%s>%s", C.charLabel, text) }
  end
  -- `backCss` is a finished stylesheet, not a color: the HP track carries the
  -- barrier and the AE track the bound slice as a gradient, so there is no
  -- single color to hand over.
  local function gaugeRow(id, value, max, text, fill, backCss)
    rows[#rows + 1] = { id = id, type = "gauge", value = value, max = max,
      text = text, front = mdwui.fillCss(fill), back = backCss,
      fgColor = g.textColor, fontSize = g.fontSize }
  end

  -- An ambush names the attacker above everything else. Its row comes and
  -- goes with the fight's first moments, when the idle row is leaving too, so
  -- the row block it reshapes is being rebuilt anyway.
  if s.alert and fx.alert and fx.alert.expires > t then
    local name = fx.alert.name
    rows[#rows + 1] = { id = "alert", type = "text",
      text = string.format("<%s>%s", C.alert,
        (type(name) == "string" and name ~= "") and ("Attacked by " .. name) or "Attacked") }
  end

  -- The web client dims the whole panel instead (combat-inactive opacity);
  -- Qt labels cannot fade wholesale, so say it in a row.
  if not inCombat then
    rows[#rows + 1] = { id = "idle", type = "text",
      text = string.format("<%s>Not in combat", C.dim) }
  end

  -- Section order mirrors the web panel: names, player, enemy bars.
  if s.info then
    header("hdr_names", "ENEMIES:")
    if inCombat then
      -- Status text rule (guide 5.2): explicit action wins, then
      -- engaged-in-melee, else advancing. Shown after the target's name.
      local status = combat.Status or {}
      local statusText
      if status.combat_action and status.combat_action ~= "" then
        statusText = status.combat_action
      elseif status.in_melee then
        statusText = "engaged"
      else
        statusText = "advancing"
      end
      for _, enemy in ipairs(enemies) do
        -- (T) marks the live target by Target.id, which wins over
        -- is_primary when they disagree (guide 8.18).
        local isTarget = enemy.id == targetId
        local id = enemy.id
        rows[#rows + 1] = { id = "name_" .. tostring(id), type = "text",
          text = string.format("<%s>%s<%s>%s%s", C.charGold, isTarget and "(T) " or "",
            C.text, enemy.name or "?",
            isTarget and string.format(" <%s>(%s)", C.warn, statusText) or ""),
          -- Click-to-target; bare combat ids need the # prefix (guide 8.8).
          -- Silent, like every other click affordance (see mdwui.link).
          onClick = function() send("target #" .. tostring(id), false) end }
      end
    end
  end

  header("hdr_player", "PLAYER:")
  if s.hp then
    -- The pulse is a new track stylesheet, which MDW applies as a restyle of
    -- this row in place - the row set itself does not change shape per hit.
    local value, max, text, track = mdwui.hpGauge(vitals, s.pulse and fx.pulse and fx.pulse > t)
    gaugeRow("hp", value, max, withTag(text, s.pulse and liveTag(fx.self, t)),
      mdwui.hpFillColor(vitals.health, vitals.health_max), track)
  end
  if s.ae then
    local value, max, text, track = mdwui.aeGauge(vitals)
    gaugeRow("ae", value, max, text, g.aeFill, track)
  end
  if s.balance then
    local value, max, text, fill = balanceGauge()
    gaugeRow("balance", value, max, text, fill, mdwui.trackCss(g.balTrack))
  end

  -- The companion sits between the player's gauges and the enemy bars: it
  -- fights beside the player without being either. Drawn with the GROUP
  -- widget's bands and track rather than the player's own HP colors - the
  -- same creature's bar is already on screen over there, and two panels
  -- painting one beast differently would read as two different creatures.
  -- With no companion, or the toggle off, the section contributes no rows at
  -- all and MDW drops the gauges along with them.
  if s.companion then
    local companions = companionVitals()
    if #companions > 0 then
      header("hdr_companion", #companions > 1 and "COMPANIONS:" or "COMPANION:")
      for _, c in ipairs(companions) do
        local value, max, label = mdwui.grpGauge(c)
        gaugeRow("comp_" .. tostring(c.id), value, max,
          string.format("%s %s", c.name or "?", label),
          mdwui.grpFillColor(value, max), mdwui.trackCss(g.grpTrack))
      end
    end
  end

  if s.enemy then
    header("hdr_bars", "ENEMIES:")
    if inCombat then
      for _, enemy in ipairs(enemies) do
        local hp, hpMax = tonumber(enemy.health) or 0, tonumber(enemy.health_max) or 0
        -- The tag is part of the label, never a row of its own: a row per
        -- hit would change the row set and rebuild every row on every swing.
        gaugeRow("bar_" .. tostring(enemy.id), hp, hpMax,
          withTag(string.format("%s %s/%s", enemy.name or "?", mdwui.fmtNum(hp), mdwui.fmtNum(hpMax)),
            s.hits and liveTag(fx.tags[tostring(enemy.id)], t)),
          g.enemyFill, mdwui.trackCss(g.enemyTrack))
      end
    end
  end

  mdw.setWidgetRows("Combat", rows)

  -- The last fight's summary goes in the console under the rows, where a
  -- sentence wraps instead of being clipped by an 18 px text row. Rewritten
  -- only when the sentence, the console or its wrap width changed: this
  -- render runs on every combat beat, and the rows above never touch the
  -- console. The wrap is in the memo because Mudlet wraps a line as it is
  -- written, so a resize needs the sentence written again.
  local co = widget.content
  local summary = s.summary and mdwui.state.lastFight and mdwui.state.lastFight.summary or nil
  local st = mdwui.state
  if summary ~= st.summaryText
      or (summary and (co ~= st.summaryConsole or widget._wrapWidth ~= st.summaryWrap)) then
    st.summaryText, st.summaryConsole, st.summaryWrap = summary, co, widget._wrapWidth
    co:clear()
    if summary then co:decho(string.format("<%s>%s\n", C.text, summary)) end
  end
end

--- Auto-target is a CLIENT behaviour the server will not do for us (guide
-- 8.19): when the live target drops out of the enemy list but enemies
-- remain, retarget the first one - replicated from the web client.
function mdwui.onCombatEnemies()
  local combat = (gmcp and gmcp.Char and gmcp.Char.Combat) or {}
  local enemies = mdwui.tbl(combat.Enemies)
  if #enemies == 0 then
    mdwui.renderCombat()
    return
  end
  mdwui.setInCombat(true) -- renders too; a fresh fight fronts the Combat tab
  local target = combat.Target or {}
  if target.name and target.name ~= "" and target.id then
    local present = false
    for _, enemy in ipairs(enemies) do
      if enemy.id == target.id then present = true break end
    end
    if not present then
      -- Silent like every click affordance (mdwui.link): the player typed none
      -- of this, and the game still answers with the new target.
      send("target #" .. tostring(enemies[1].id), false)
    end
  end
end

function mdwui.onCombatStatus()
  local status = (gmcp and gmcp.Char and gmcp.Char.Combat and gmcp.Char.Combat.Status) or {}
  mdwui.setInCombat(status.in_combat)
end

---------------------------------------------------------------------------
-- COMBAT ONE-SHOTS (see COMBAT FEEDBACK above)
-- Each reads its own payload once, here, and never again: what it leaves
-- behind is client state the renderers read.
---------------------------------------------------------------------------

--- Char.Combat.Started: which side the player is on. A defender has been
-- attacked; an attacker has acted.
function mdwui.onCombatStarted()
  local p = combatPayload("Started")
  local fight = openFight()
  if p.role == "attacker" then
    fight.acted = true
  elseif p.role == "defender" then
    noteIncoming(fight, p.attacker_name)
  end
  fxChanged()
end

--- Char.Combat.DamageDealt: the player's hit, tagged on the bar of the enemy
-- it landed on (target_id is the enemy's id in Char.Combat.Enemies).
function mdwui.onCombatDamageDealt()
  local p = combatPayload("DamageDealt")
  openFight().acted = true
  if combatSettings().hits then
    local tags = fxState().tags
    local id = tostring(p.target_id)
    tags[id] = foldHit(tags[id], tonumber(p.amount) or 0, p.is_critical == true, p.damage_type)
  end
  fxChanged()
end

--- Char.Combat.AttackMissed: the player's swing that found nothing.
function mdwui.onCombatAttackMissed()
  local p = combatPayload("AttackMissed")
  openFight().acted = true
  if combatSettings().hits then
    local tags = fxState().tags
    local id = tostring(p.defender_id)
    tags[id] = foldMiss(tags[id], p.avoid_type)
  end
  fxChanged()
end

--- Char.Combat.DamageReceived: a hit on the player. The HP gauges pulse red
-- and carry the damage; each hit restarts the pulse, though never shorter
-- than a crit's that is still running.
function mdwui.onCombatDamageReceived()
  local p = combatPayload("DamageReceived")
  noteIncoming(openFight(), p.source_name)
  if combatSettings().pulse then
    local fx = fxState()
    local crit = p.is_critical == true
    fx.self = foldHit(fx.self, tonumber(p.amount) or 0, crit, p.damage_type)
    fx.pulse = math.max(fx.pulse or 0, now() + (crit and CRIT_PULSE_SECONDS or PULSE_SECONDS))
  end
  fxChanged()
end

--- Char.Combat.AttackAvoided: a swing at the player that missed. The HP
-- gauges say so, without the pulse - nothing was lost.
function mdwui.onCombatAttackAvoided()
  local p = combatPayload("AttackAvoided")
  noteIncoming(openFight(), p.attacker_name)
  if combatSettings().pulse then
    local fx = fxState()
    fx.self = foldMiss(fx.self, p.avoid_type)
  end
  fxChanged()
end

--- Char.Combat.Ended closes the fight. Only the Ended that closes a fight
-- carries `totals` and `summary`, and Mudlet merges every payload into the
-- table it already holds - so a second Ended for the same fight still shows
-- the first one's sentence. Whether a fight was open is the only honest test
-- of which Ended this is; any other Ended just clears the combat state.
function mdwui.onCombatEnded()
  local p = combatPayload("Ended")
  local fight = mdwui.state.fight
  mdwui.state.fight = nil
  -- The alert is about how the fight began; it has no business outliving it.
  fxState().alert = nil
  armFx()
  local fresh = fight ~= nil and type(p.totals) == "table"
    and type(p.summary) == "string" and p.summary ~= ""
  if fresh then
    mdwui.state.lastFight = { summary = p.summary, roomId = currentRoomId(), held = true }
  end
  mdwui.setInCombat(false) -- repaints both surfaces
  -- Status can say in_combat:false before this arrives, and then the end of
  -- the fight has already handed the tab back to Character.
  if fresh and combatSettings().summary then bringToFront("Combat") end
end

--- Room.Info.Basic (every step): leaving the room a fight ended in lets the
-- Combat tab go, and Character comes back the way it does when a fight ends
-- with nothing to show. The same room sent again is not a move.
function mdwui.onCombatRoom()
  local last = mdwui.state.lastFight
  if not (last and last.held) or currentRoomId() == last.roomId then return end
  local holding = holdingSummary()
  last.held = false
  if holding and not mdwui.state.inCombat then bringToFront("Character") end
end

--- Forget the fight and everything it put on screen: a new character
-- session (Engine.Reset, which also takes the last summary) or a dropped
-- connection, where no Ended may ever come for the fight in progress.
function mdwui.resetCombatFx(withSummary)
  local holding = withSummary and holdingSummary()
  mdwui.state.fight = nil
  mdwui.state.combatFx = nil
  mdwui.cancelKeyedTimer(FX_TIMER)
  if withSummary then mdwui.state.lastFight = nil end
  -- A summary that held the Combat tab lets it go as it leaves, the way a
  -- step out of the room does: the next character starts on Character.
  if holding and not mdwui.state.inCombat then bringToFront("Character") end
end

---------------------------------------------------------------------------
-- COMBAT WIDGET SETTINGS MENU (web #cw-settings-menu)
---------------------------------------------------------------------------

--- Set one Combat-widget section on or off (nil toggles), repaint, persist.
-- Shared by the menu row below and `ui combat <key>`, so the mouse and the
-- keyboard cannot drift apart. Returns the new value.
function mdwui.setCombatOption(key, value)
  local s = mdwui.settings("combat", mdwui.config.combatDefaults)
  if value == nil then value = not s[key] end
  s[key] = value and true or false
  mdwui.renderCombat()
  -- The pulse and the hit tags draw on the prompt bar's gauges as well.
  mdwui.updatePromptGauges()
  mdwui.saveSettings()
  return s[key]
end

local function combatMenuItems()
  local s = mdwui.settings("combat", mdwui.config.combatDefaults)
  local function toggle(key, label)
    return { label = label, checked = s[key] and true or false, keepOpen = true,
      onClick = function() mdwui.setCombatOption(key) end }
  end
  -- What the widget shows, then the fight feedback, which also reaches the
  -- prompt bar's gauges.
  return {
    toggle("hp", "HP Gauge"),
    toggle("ae", "AE Gauge"),
    toggle("balance", "Balance"),
    toggle("companion", "Companion"),
    toggle("enemy", "Enemy Gauges"),
    toggle("info", "Enemy Names"),
    { separator = true },
    toggle("hits", "Hit Tags"),
    toggle("pulse", "Health Pulse"),
    toggle("summary", "Fight Summary"),
    toggle("alert", "Attack Alert"),
  }
end

-- Declared here rather than at widget creation because a widget menu dies
-- with its widget, so it has to be re-declared on every build.
function mdwui.setupWidgetMenus()
  if not (mdw and mdw.setWidgetMenu) then return end
  mdw.setWidgetMenu("Combat", combatMenuItems, "Combat")
end

---------------------------------------------------------------------------
-- PROMPT BAR (Char.Vitals.prompt / prompt2)
-- The server renders the player's real prompt to ANSI for Mudlet (guide 8.2),
-- so the bar mirrors in-game prompt config exactly. The numeric fields are
-- the fallback for payloads without a prompt string. Which lines show is the
-- player's choice: Vitals is line 1, Worth is line 2 (prompt2) - the web
-- client's names for them, defaulting vitals OFF because the gauges already
-- carry those numbers.
---------------------------------------------------------------------------

function mdwui.updatePromptBar()
  if not (mdw and mdw.setPrompt) then return end
  local s = mdwui.settings("promptBar", mdwui.config.promptBarDefaults)
  local vitals = (gmcp and gmcp.Char and gmcp.Char.Vitals) or {}
  local C = mdwui.config.colors

  local parts = {}
  if s.vitals then
    if vitals.prompt and vitals.prompt ~= "" then
      parts[#parts + 1] = mdwui.ansiToDecho(vitals.prompt)
    else
      parts[#parts + 1] = string.format("<%s>[<%s>HP:%s/%s <%s>AE:%s/%s<%s>]:",
        C.text, mdwui.healthColor(vitals.health, vitals.health_max),
        mdwui.fmtNum(vitals.health), mdwui.fmtNum(vitals.health_max),
        C.aether, mdwui.fmtNum(vitals.aether), mdwui.fmtNum(vitals.aether_max), C.text)
    end
  end
  if s.worth and vitals.prompt2 and vitals.prompt2 ~= "" then
    parts[#parts + 1] = mdwui.ansiToDecho(vitals.prompt2)
  end
  -- Vitals arrives up to ten times a second and the lines it carries mostly
  -- read the same, so a prompt the console already shows is not cleared and
  -- echoed again. Keyed on the console as well as the text: MDW creates a new
  -- one on every setup, and a memo that outlived its console would leave the
  -- new one blank until the prompt next changed.
  local text = table.concat(parts, "\n")
  if text ~= mdwui.state.promptText or mdw.promptBar ~= mdwui.state.promptConsole then
    mdwui.state.promptText, mdwui.state.promptConsole = text, mdw.promptBar
    if #parts == 0 then
      if mdw.clearPrompt then mdw.clearPrompt() end
    else
      mdw.setPrompt(text)
    end
  end
  return #parts
end

---------------------------------------------------------------------------
-- PROMPT-LAYER GAUGES (HP / AE / Balance / Enemy)
-- The web client's prompt-bar gauge set (gmcp-ui.js promptBarSettings;
-- enemy defaults off). Rendered by MDW's prompt-gauge row; this package
-- declares the web-client styles and feeds values.
---------------------------------------------------------------------------

--- Declare the row per the player's settings. Runs from buildUI on every
-- MDW setup and from the settings menu; guarded so an MDW predating the
-- prompt-gauge API just keeps the plain text bar.
function mdwui.setupPromptGauges()
  if not (mdw and mdw.setPromptGauges) then return end
  local g = mdwui.config.gauges
  local s = mdwui.settings("promptBar", mdwui.config.promptBarDefaults)
  local defs = {}
  local function add(id, fill, track)
    defs[#defs + 1] = { id = id, front = mdwui.fillCss(fill), back = mdwui.trackCss(track),
      fgColor = g.textColor, fontSize = g.fontSize }
  end
  if s.hp then add("hp", g.hpFill, g.hpTrack) end
  if s.ae then add("ae", g.aeFill, g.aeTrack) end
  if s.balance then add("balance", g.balFill, g.balTrack) end
  if s.enemy then add("enemy", g.enemyFill, g.enemyTrack) end
  mdw.setPromptGauges(defs)
  -- Fresh gauges carry the styles just declared, so the memos start AS the
  -- declaration: the update below then restyles only what has already moved
  -- away from it (a low band, a standing barrier, a held reserve) instead of
  -- re-applying the declaration on every build and every menu toggle.
  mdwui.state.hpFillCss = g.hpFill
  mdwui.state.balFillCss = g.balFill
  mdwui.state.hpTrackCss = mdwui.trackCss(g.hpTrack)
  mdwui.state.aeTrackCss = mdwui.trackCss(g.aeTrack)
  mdwui.updatePromptGauges()
end

--- Repaint the declared gauges from the gmcp table (pure function of it,
-- like the panels; gauges the player toggled off simply do not exist and
-- their setters no-op).
function mdwui.updatePromptGauges()
  if not (mdw and mdw.setPromptGaugeValue) then return end
  local char = (gmcp and gmcp.Char) or {}
  local vitals = char.Vitals or {}
  -- The fight feedback reaches these gauges too, under the Combat widget's
  -- own switches: the pulse and its tag on HP, the hit tags on the enemy.
  local s = combatSettings()
  local t = now()
  local fx = fxState()

  local hpValue, hpMax, hpText, hpTrack = mdwui.hpGauge(vitals, s.pulse and fx.pulse and fx.pulse > t)
  mdw.setPromptGaugeValue("hp", hpValue, hpMax, withTag(hpText, s.pulse and liveTag(fx.self, t)))
  -- Band restyles only on crossings - Vitals can arrive 10/sec (guide 4).
  local fill = mdwui.hpFillColor(vitals.health, vitals.health_max)
  if fill ~= mdwui.state.hpFillCss then
    mdwui.state.hpFillCss = fill
    mdw.setPromptGaugeStyle("hp", mdwui.fillCss(fill))
  end
  -- The track only when the barrier segment moves or a pulse starts or ends,
  -- for the same reason; with neither it never does.
  if hpTrack ~= mdwui.state.hpTrackCss then
    mdwui.state.hpTrackCss = hpTrack
    mdw.setPromptGaugeStyle("hp", nil, hpTrack)
  end

  local aeValue, aeMax, aeText, aeTrack = mdwui.aeGauge(vitals)
  mdw.setPromptGaugeValue("ae", aeValue, aeMax, aeText)
  -- Restyle only when the bound slice moves, for the same reason as HP's
  -- bands: Vitals arrives up to 10/sec and the track is otherwise constant.
  if aeTrack ~= mdwui.state.aeTrackCss then
    mdwui.state.aeTrackCss = aeTrack
    mdw.setPromptGaugeStyle("ae", nil, aeTrack)
  end

  local value, max, text, balFill = balanceGauge()
  mdw.setPromptGaugeValue("balance", value, max, text)
  if balFill ~= mdwui.state.balFillCss then
    mdwui.state.balFillCss = balFill
    mdw.setPromptGaugeStyle("balance", mdwui.fillCss(balFill))
  end

  -- Enemy (web _setEnemyGauge): the live target's name + HP; the empty-name
  -- sentinel (guide 8.6) or combat's end shows the No Enemy idle state.
  local target = (char.Combat or {}).Target or {}
  if mdwui.state.inCombat and target.name and target.name ~= "" then
    mdw.setPromptGaugeValue("enemy", target.hp_current, target.hp_max,
      withTag(string.format("%s %s/%s", target.name,
        mdwui.fmtNum(target.hp_current), mdwui.fmtNum(target.hp_max)),
        s.hits and liveTag(fx.tags[tostring(target.id)], t)))
  else
    mdw.setPromptGaugeValue("enemy", 0, 1, "No Enemy")
  end
end

--- Char.Balance repaints its gauge in both the prompt layer and Combat.
function mdwui.onBalance()
  mdwui.updatePromptGauges()
  mdwui.renderCombat()
end

--- Char.Vitals feeds three surfaces at once (rate-limited server-side to one
-- push per 100ms). Not the Character panel: it draws no pool - HP and AE are
-- the prompt layer's there and here alike - so a repaint per push would only
-- redraw what Info, Attributes and Worth already drew.
function mdwui.onVitals()
  mdwui.updatePromptBar()
  mdwui.updatePromptGauges()
  mdwui.renderCombat()
end

---------------------------------------------------------------------------
-- PROMPT BAR SETTINGS MENU (web #pb-settings-menu)
---------------------------------------------------------------------------

--- Set one prompt-bar element on or off (nil toggles), re-declare the gauge
-- row, refit the bar, persist. Shared by the menu row below and
-- `ui prompt <key>`. Returns the new value.
function mdwui.setPromptBarOption(key, value)
  local s = mdwui.settings("promptBar", mdwui.config.promptBarDefaults)
  if value == nil then value = not s[key] end
  s[key] = value and true or false
  mdwui.setupPromptGauges() -- re-declares the gauge row per the new set
  local lines = mdwui.updatePromptBar()
  -- The bar is content-driven, like the web client's: fit it to the new
  -- element set right here - a re-enabled line shows without dragging, a
  -- hidden one gives its space back, and gauges-only collapses around the
  -- row. Manual splitter drags still work after.
  if mdw.fitPromptBarHeight then
    mdw.fitPromptBarHeight(lines)
  elseif mdw.ensurePromptBarHeight then -- older MDW: at least grow
    mdw.ensurePromptBarHeight(lines)
  end
  mdwui.saveSettings() -- last, so the fitted height persists too
  return s[key]
end

local function promptBarMenuItems()
  local s = mdwui.settings("promptBar", mdwui.config.promptBarDefaults)
  local function toggle(key, label)
    return { label = label, checked = s[key] and true or false, keepOpen = true,
      onClick = function() mdwui.setPromptBarOption(key) end }
  end
  return {
    toggle("vitals", "Vitals"),
    toggle("worth", "Worth"),
    toggle("hp", "HP Gauge"),
    toggle("ae", "AE Gauge"),
    toggle("balance", "Balance"),
    toggle("enemy", "Enemy"),
  }
end

function mdwui.setupPromptBarMenu()
  if not (mdw and mdw.setPromptBarMenu) then return end
  mdw.setPromptBarMenu(promptBarMenuItems, "Prompt Bar")
end
