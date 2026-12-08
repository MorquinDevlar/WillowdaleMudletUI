--[[
  Update.lua
  The package's self-update: read the release feed the game server hosts,
  say when a newer release exists, and swap the package on the player's word.
  And, at the bottom, the same machinery pointed at MDW: the bootstrap that
  installs the framework this package cannot run without.

  The feed is releases.json, generated from CHANGELOG.md at release time and
  deployed with the package by publishing a GitHub release (tools/release.sh).
  No URL ever travels in it: the package comes from ONE fixed path beside the
  feed (Config.lua), so a feed cannot point an installer anywhere else.

  Nothing is periodic. The check runs once per session, armed by the first
  Char.Info (scheduleUpdateCheck), and on demand from `ui update`; a timer
  polling all evening would buy nothing a login and a command do not.

  The install ORDER is the point of the whole module: download, verify, and
  only then uninstall. A player whose download was an error page must still
  have a working UI, so nothing is removed until the replacement is on disk
  and starts with a zip's "PK". The watchdog is the second half of that
  promise - if the reinstall never reports back, the saved file is handed
  over with a one-click install rather than left as a dead end.

  Output goes to the MAIN console with Mudlet's NAMED colours, the same
  reasoning as Commands.lua: an update offer has to survive whatever
  the player has hidden or closed, and this text is literal English rather
  than a transcription of the web client's CSS. Feed text is REMOTE text, so
  every line of it goes through plain() before it is echoed - "<b>" in a
  bullet must print, not paint.

  Dependencies: Config.lua (the release constants and the MDW pin),
  Core.lua (versionAtLeast, mdwSatisfied, addTimer). Its event handlers
  are registered with the rest of the package's in Init.lua.
]]

-- A stalled download must not wedge the checker for the rest of the session,
-- so the in-flight guard is a TIMESTAMP: Mudlet raises neither sysDownloadDone
-- nor sysDownloadError in every failure mode, and a boolean would never clear.
local STALE_SECONDS = 60
-- An offer is an INTERRUPTION, not a reading room: it shows the newest
-- release's notes and nothing else. A player twenty releases behind was
-- getting forty lines and a "(93 more lines)" apology printed across their
-- login - the one stretch of a session that cannot be skimmed. `ui update
-- notes` is where the full history lives, for whoever asks for it.
local MAX_OFFER_LINES = 12
local MAX_NOTES_LINES = 400
-- After the player reaches the game, not before: long enough that the game's
-- own login block - the latest-change note, the inbox line, the room - has
-- finished printing, so an offer appears under it rather than through it.
local AFTER_LOGIN_SECONDS = 10
-- Smaller than any build this package has ever produced, so a 404 page or a
-- truncated transfer fails the check without a checksum to maintain.
local MIN_PACKAGE_BYTES = 20000
-- The wait between uninstalling the old package and installing the new one.
-- One second, because that is what the mapper package and the old UI both do
-- and both have always worked:
--   uninstallPackage(name); tempTimer(1, function() installPackage(path) end)
--
-- It is not a tick and it is not a poll on getPackages(). A live client
-- reported "offered after no wait and Mudlet returned true, but it never
-- reported the package as installed" - the registry drops the name the moment
-- uninstallPackage returns, so waiting on it installs immediately into an
-- uninstall that has not finished, and Mudlet accepts the call and does
-- nothing. There is no signal to wait for here; there is a working sequence,
-- and this is it.
local INSTALL_WAIT_SECONDS = 1
-- Long enough for Mudlet to unpack a package and run its scripts, short enough
-- that a player is still watching the screen they clicked from - and always
-- comfortably past INSTALL_WAIT_SECONDS, so it can never announce a failure
-- over the top of an install that has not been attempted yet. A LAST resort:
-- it says what Mudlet reported rather than only that nothing arrived.
local WATCHDOG_SECONDS = 20
-- Mudlet refuses every uninstall while it saves the profile, and Mudlet 5
-- queues every install behind the save - and installing a package is what
-- starts one, so an MDW-first update swaps this package into a save a second
-- after installing MDW. mdw.swapPackage (MDW 0.9.6) waits it out on a ladder
-- of 1, 2, 4 and 8 seconds, and installMdwNow uses the same ladder for the MDW
-- swap this package makes itself. The watchdog for a swap still in progress
-- leaves the whole ladder plus the install room to finish.
local RETRY_DELAYS = { 1, 2, 4, 8 }
local PENDING_WATCHDOG_SECONDS = 30

--- Named Mudlet colours only (verified against color_table in GUIUtils.lua -
-- a name missing there prints literally).
local P = {
  -- The unasked-for headline only. It is the one line here that has to catch
  -- an eye already reading something else, so it takes a hue nothing else in
  -- this package uses. The [ UI - ] tag around it stays gold like every other
  -- line the client prints - the marker a player scans back for must not
  -- change colour with the message.
  banner = "magenta",
  head = "cyan",        -- version headings
  text = "grey",        -- bullets and body text
  name = "white",       -- the installed version
  good = "green",       -- the version on offer
  dim = "dim_gray",     -- dates, URLs, asides
  link = "ForestGreen", -- the clickable install lines
  -- The typed command beside a link. Link and command share their look with
  -- the mapper's update offer (green underlined words, yellow command), so a
  -- player who has seen one knows the other.
  cmd = "yellow",
}

--- Remote text quoted onto the console: drop "<" so a bullet reading "<b>"
-- prints instead of turning the rest of the line bold. Same rule (and same
-- reason) as Commands.lua's plain().
local function plain(text)
  return (tostring(text):gsub("<", ""))
end

local function line(text)
  if cecho then cecho(tostring(text) .. "\n") end
end

---------------------------------------------------------------------------
-- THE FEED (releases.json, newest release first)
---------------------------------------------------------------------------

--- Inline markdown a bullet can carry. Stripped rather than rendered: Mudlet
-- has no bold in a cecho stream worth the tag noise, and a raw "**" or a
-- backtick in the middle of a sentence reads as damage.
local function inline(text)
  return (tostring(text):gsub("%*%*", ""):gsub("`", ""))
end

--- Parse the server's releases.json into an ordered list of releases, newest
-- first: { version = "3.0.0", date = "2026-08-21", mdw = "0.9.4",
-- notes = { "line", ... } }. The shape is the game server's, generated from
-- CHANGELOG.md and deployed with each release (tools/release.sh), and it is
-- the one the mapper package already ships against:
-- [ { version, released, mdw, changes = { "line", ... } } ].
--
-- Every entry is defensive because this is REMOTE text: a feed that is not an
-- array, an entry with no version, a changes list that is not a list - each is
-- skipped rather than thrown, since the alternative is an error inside a
-- download handler and a player with no update path at all.
--
-- inline() strips markdown from every line: these strings are prose we do not
-- control.
function mdwui.parseReleases(text)
  if type(text) ~= "string" or text == "" then return {} end
  -- json_to_value is the decoder this package already reads book documents
  -- with (Journal), so the feed does not introduce a second one. Guarded
  -- the same way: no decoder means no update path, not an error.
  if not json_to_value then return {} end
  local ok, feed = pcall(json_to_value, text)
  if not ok or type(feed) ~= "table" then return {} end
  local releases = {}
  for _, entry in ipairs(feed) do
    if type(entry) == "table" and type(entry.version) == "string" and entry.version ~= "" then
      local release = {
        version = entry.version,
        date = type(entry.released) == "string" and entry.released or nil,
        -- The MDW this release needs. It travels in the feed because the pin
        -- lives INSIDE the package: a running client cannot read the next
        -- version's requirement any other way, and finding out by installing
        -- it is the order that leaves a UI installed but unable to start.
        mdw = type(entry.mdw) == "string" and entry.mdw or nil,
        notes = {},
      }
      if type(entry.changes) == "table" then
        for _, change in ipairs(entry.changes) do
          if type(change) == "string" or type(change) == "number" then
            release.notes[#release.notes + 1] = inline(tostring(change))
          end
        end
      end
      releases[#releases + 1] = release
    end
  end
  return releases
end

--- The releases strictly newer than `installed`, in feed order. One
-- comparator asked twice (mdwui.versionAtLeast is the package's only version
-- compare): at least as new, and not also the other way round - which is
-- equality.
function mdwui.newerReleases(releases, installed)
  local out = {}
  for _, release in ipairs(releases or {}) do
    if mdwui.versionAtLeast(release.version, installed)
      and not mdwui.versionAtLeast(installed, release.version) then
      out[#out + 1] = release
    end
  end
  return out
end

---------------------------------------------------------------------------
-- PRESENTATION
---------------------------------------------------------------------------

--- Every listed release's notes as ready-to-echo lines, so the caps above can
-- count them before any of them is printed. `headings` puts each release's
-- version and date at the top of its block: the full history needs them to
-- separate one release from the next, while the offer prints the same pair in
-- its own first line and would only be repeating itself.
local function noteLines(list, headings)
  local out = {}
  for _, release in ipairs(list) do
    if headings then
      out[#out + 1] = string.format("  <%s>%s%s", P.head, plain(release.version),
        release.date and string.format(" <%s>- %s", P.dim, plain(release.date)) or "")
    end
    -- Two spaces in the offer; under a version heading, one step further in
    -- than the heading itself, so the listing keeps its hierarchy.
    local indent = headings and "    " or "  "
    for _, note in ipairs(release.notes) do
      out[#out + 1] = string.format("%s<%s>- %s", indent, P.text, plain(note))
    end
  end
  return out
end

--- The offer: what is installed, what is on offer, and one click that takes
-- it. Only the NEWEST release's notes, however far behind the player is -
-- "should I take this?" is answered by what the top of the feed changed, and
-- the answer has to fit on a screen someone is trying to play on. Everything
-- else is one line pointing at `ui update notes`, which prints the lot.
local function announce(newer, manual)
  local latest = newer[1]
  -- A headline for the check the player did NOT ask for. Arriving unannounced
  -- in the middle of a room description, the offer has to say what it is
  -- before it says any numbers - a bare version line reads as one more thing
  -- the game printed. `ui update` skips it: someone who typed the question is
  -- already looking at the answer, and a third tagged line above it would be
  -- the wall this spacing exists to break up.
  if not manual then
    mdwui.sayTopic(string.format("<%s>A new %s is ready to install! Here is what it changes:",
      P.banner, mdwui.packageName))
  end
  -- Blank lines around the block, not just above it. The offer lands between a
  -- room description and whatever the player types next, so without them it
  -- reads as part of one or the other.
  mdwui.sayTopic(string.format("%s <%s>%s <%s>-> <%s>%s%s", mdwui.packageName,
    P.name, mdwui.version, P.text, P.good, plain(latest.version),
    latest.date and string.format(" <%s>(%s)", P.dim, plain(latest.date)) or ""))
  local lines = noteLines({ latest }, false)
  for i = 1, math.min(#lines, MAX_OFFER_LINES) do
    line(lines[i])
  end
  -- The pointer to the rest stands on its own line, flush left after a blank
  -- one and with the command in the install line's yellow: indented and dim
  -- it read as one more bullet of the newest release, and a player far behind
  -- is the one who most needs to find it.
  local behind = #newer - 1
  if behind > 0 then
    line("")
    line(string.format("<%s>Plus <%s>%d earlier release%s<%s> since %s. Type <%s>ui update notes<%s> to read every change.",
      P.text, P.name, behind, behind == 1 and "" or "s", P.text, mdwui.version, P.cmd, P.text))
  elseif #lines > MAX_OFFER_LINES then
    line("")
    line(string.format("<%s>Plus <%s>%d more line%s<%s>. Type <%s>ui update notes<%s> to read them.",
      P.text, P.name, #lines - MAX_OFFER_LINES, #lines - MAX_OFFER_LINES == 1 and "" or "s",
      P.text, P.cmd, P.text))
  end
  line("") -- the call to action stands apart from the notes it follows
  if cechoLink then
    -- A client action, not a game command: the outbound rule (widget
    -- affordances send real commands) has nothing to send here.
    -- Underlined, not bracketed: the underline is what reads as a link in
    -- a stream of plain text, and the words say what a click does. Always
    -- underlined rather than on hover: Mudlet styles hover only on OSC 8
    -- links from the game, and those can only send text to the server.
    cechoLink(string.format("<%s><u>Click here to install the update</u>", P.link),
      function() mdwui.installUpdate() end,
      string.format("Download and install %s %s", mdwui.packageName, latest.version), true)
    -- The link is a mouse affordance and this surface is a keyboard one, so
    -- the typed form goes out beside it: plenty of players would rather not
    -- reach for the mouse mid-session.
    line(string.format("<reset>  or type <%s>ui update install", P.cmd))
  else
    line(string.format("<reset>Type <%s>ui update install<reset> to take it.", P.cmd))
  end
  line("")
end

--- Every newer release in full: the reading room the offer is not. It prints
-- what the last check already parsed rather than fetching again - the offer
-- that sent the player here came off that same list seconds ago, and a second
-- download to re-read it would be a request the server did not need.
function mdwui.showUpdateNotes()
  local newer = mdwui.state.updateNewer
  if not newer or #newer == 0 then
    mdwui.say("Nothing to read - run ui update first.")
    return
  end
  mdwui.sayTopic(string.format("Every change since %s:", mdwui.version))
  local lines = noteLines(newer, true)
  for i = 1, math.min(#lines, MAX_NOTES_LINES) do
    line(lines[i])
  end
  if #lines > MAX_NOTES_LINES then
    line(string.format("  <%s>(%d more lines not shown)", P.dim, #lines - MAX_NOTES_LINES))
  end
  line("")
end

---------------------------------------------------------------------------
-- CHECKING
---------------------------------------------------------------------------

local function homeDir()
  return (getMudletHomeDir and getMudletHomeDir()) or "."
end

local function busy()
  local since = mdwui.state.updateBusyAt
  return since ~= nil and (os.time() - since) < STALE_SECONDS
end

local function readFile(path, mode)
  local fh = io.open(path, mode or "r")
  if not fh then return nil end
  local text = fh:read("*a")
  fh:close()
  return text
end

--- Ask the game server for the release feed. `manual` is the `ui update` path:
-- it speaks
-- even when there is nothing to say. The session's own check stays silent
-- unless there is an update - a login is not a question the player asked.
function mdwui.checkForUpdate(manual)
  if busy() then
    if manual then mdwui.say("An update check is already running.") end
    return false
  end
  if not downloadFile then
    if manual then mdwui.say("This Mudlet cannot download files.") end
    return false
  end
  mdwui.state.updateBusyAt = os.time()
  mdwui.state.updateManual = manual and true or false
  mdwui.state.updateFeedPath = string.format("%s/%s-releases.json", homeDir(), mdwui.packageName)
  if manual then
    mdwui.sayTopic(string.format("Checking for a newer %s...", mdwui.packageName))
  end
  downloadFile(mdwui.state.updateFeedPath, mdwui.releasesUrl)
  return true
end

--- The session's one automatic check, armed by the player reaching the game -
-- the first Char.Info, which the server only sends once a character is
-- selected.
--
-- NOT from buildUI, where it used to live: the UI builds at profile load, so
-- the offer printed itself over the connection banner, the username prompt
-- and the character list - hijacking the exact stretch of a session a player
-- has to read. Everything downstream of this waits for a timer, so nothing
-- can reach the screen before the game does.
--
-- The flags live on mdwui.state, which survives a script re-run, so the
-- rebuilds MDW triggers cannot turn this into a check per build. The armed
-- marker is a TIMESTAMP for the same reason the in-flight guard is one: MDW's
-- teardown kills our timers, so an armed check can vanish without ever
-- running, and a stale marker lets the next Char.Info arm a fresh one instead
-- of the session losing its only check.
function mdwui.scheduleUpdateCheck()
  if mdwui.state.updateCheckedThisSession or not tempTimer then return end
  local armed = mdwui.state.updateCheckArmedAt
  if armed and (os.time() - armed) < AFTER_LOGIN_SECONDS * 2 then return end
  mdwui.state.updateCheckArmedAt = os.time()
  mdwui.addTimer(tempTimer(AFTER_LOGIN_SECONDS, function()
    if mdwui.state.updateCheckedThisSession then return end
    mdwui.state.updateCheckedThisSession = true
    mdwui.checkForUpdate(false)
  end))
end

--- The release feed landed: compare, and either offer the update or say nothing.
local function readFeed(path)
  local manual = mdwui.state.updateManual
  mdwui.state.updateManual = false
  local text = readFile(path)
  os.remove(path) -- a cache of it would only ever be read as fresh
  if not text or text == "" then
    if manual then mdwui.say("Could not read the release list. Try again later.") end
    return
  end
  local newer = mdwui.newerReleases(mdwui.parseReleases(text), mdwui.version)
  -- Kept for `ui update notes`, and cleared when there is nothing on offer:
  -- a list left over from before an install would read as current.
  mdwui.state.updateNewer = (#newer > 0) and newer or nil
  if #newer == 0 then
    if manual then
      mdwui.say(string.format("You are on the latest version (%s).", mdwui.version))
    end
    return
  end
  mdwui.state.updateVersion = newer[1].version
  mdwui.state.updateMdw = newer[1].mdw
  announce(newer, manual)
end

---------------------------------------------------------------------------
-- INSTALLING
---------------------------------------------------------------------------

--- Fetch the package the server is hosting. The URL is FIXED, not built from
-- the version: the server keeps exactly one copy at one path, replaced each
-- time a release is published. The version the feed offered is still carried
-- through - it names the download and the message - but it does not select
-- what arrives, so a feed and a package can never disagree about the path.
function mdwui.installUpdate()
  local version = mdwui.state.updateVersion
  if not version then
    mdwui.say("No update is pending - run ui update first.")
    return
  end
  if busy() then
    mdwui.say("A download is already running.")
    return
  end
  if not downloadFile then
    mdwui.say("This Mudlet cannot download files.")
    return
  end

  -- MDW FIRST when this release needs a newer one. Doing it the other way
  -- round installs a package that cannot build: its gate refuses, the player
  -- is left with no UI and a line of explanation, and the framework only
  -- arrives afterwards through the bootstrap. Upgrading first means the new
  -- package installs into an MDW that already satisfies it and starts at once.
  -- The swap resumes from onInstallPackage when MDW reports in.
  if not mdwui.mdwReady() then
    local needed = mdwui.requiredMdwVersion()
    mdwui.sayTopic(string.format("%s %s needs MDW %s - fetching that first.",
      mdwui.packageName, version, needed))
    mdwui.state.updateAfterMdw = true
    if not mdwui.ensureMdw() then
      -- ensureMdw said why, or had already tried this session for this
      -- version. Either way the update cannot proceed on its own.
      mdwui.state.updateAfterMdw = nil
      mdwui.sayBad("The update cannot go ahead until MDW is updated.")
    end
    return
  end

  mdwui.state.updateUrl = mdwui.packageUrl
  mdwui.state.updateFile = string.format("%s/%s-%s.mpackage", homeDir(), mdwui.packageName, version)
  mdwui.state.updateBusyAt = os.time()
  mdwui.sayTopic(string.format("Downloading %s %s...", mdwui.packageName, version))
  downloadFile(mdwui.state.updateFile, mdwui.state.updateUrl)
end

--- Is the downloaded file actually this package? It must open, be too big to
-- be an error page, and start with "PK" - an mpackage is a zip. A missing file
-- or a tag that does not exist comes back as a short HTML page, which is
-- neither.
-- @return true, or false plus what was wrong with it
local function verified(path)
  local fh = io.open(path, "rb")
  if not fh then return false, "the download never landed on disk" end
  local head = fh:read(2)
  local size = fh:seek("end")
  fh:close()
  if (size or 0) <= MIN_PACKAGE_BYTES then
    return false, string.format("the download is only %d bytes", size or 0)
  end
  if head ~= "PK" then return false, "the download is not a Mudlet package" end
  return true
end

--- The manual install behind the link below. A REPLACEMENT while Mudlet
-- still holds this package - most failures that end at the link leave the
-- old copy in place, and Mudlet refuses an install offered over it - so it
-- goes through mdw.swapPackage, which uninstalls first. A plain install
-- otherwise.
local function manualInstall(path)
  local held = getPackages and table.contains(getPackages(), mdwui.packageName)
  if held and mdw and type(mdw.swapPackage) == "function" then
    local ok, why = mdw.swapPackage(mdwui.packageName, path)
    if not ok then mdwui.sayBad(string.format("Update failed - %s.", plain(tostring(why)))) end
    return
  end
  installPackage(path)
end

--- Hand the verified package back. Shared, because every way an update can
-- fail ends the same way: the file is on disk and good, so the one useful
-- thing left is a click that installs it.
--
-- Spelled out, not "Install it now": this only ever appears when something
-- has gone wrong, and the player reading it has just watched an update not
-- happen. It should say what clicking will do.
function mdwui.offerManualInstall(path)
  if not cechoLink then return end
  cechoLink(string.format("<%s><u>Click here to install the update manually</u>", P.link),
    function() manualInstall(path) end, "Install " .. plain(path), true)
  line("")
end

--- The last line of defence: if Mudlet never reported our package installed,
-- the swap failed somewhere we cannot see. The verified file is still on
-- disk, so hand it over with a click rather than leave a player with no UI.
-- `why` is the caller's account when it has one; the fallback swap's own
-- state gives it otherwise.
function mdwui.updateWatchdog(path, why)
  if mdwui.state.updateInstalled then return end
  mdwui.sayBad("The update did not finish installing. The package is saved at:")
  line(string.format("  <%s>%s", P.text, plain(path)))
  -- WHY it did not, in the terms the swap actually works in. Two theories about
  -- this failure have already been wrong, so the next one reports rather than
  -- leaves it to be guessed at from a timestamp.
  if not why and mdwui.state.installAttempted then
    why = string.format("Mudlet returned %s from the install and then never reported the package installed.",
      tostring(mdwui.state.installReturned))
  elseif not why then
    why = "The install never ran - the timer that carries it did not fire."
  end
  line(string.format("  <%s>%s", P.dim, why))
  mdwui.offerManualInstall(path)
end

--- The package file landed. Verify FIRST: nothing is uninstalled until the
-- replacement is proven, because the running UI is the only copy the player
-- has.
-- Forward declaration: installDownloaded arms it a tick ahead of its body.
local swapNow

local function installDownloaded(path)
  local ok, why = verified(path)
  if not ok then
    mdwui.sayBad(string.format("Update failed - %s. Nothing was changed.", why))
    line(string.format("  <%s>%s", P.dim, plain(mdwui.state.updateUrl or "")))
    os.remove(path)
    mdwui.state.updateFile = nil
    return
  end
  local version = mdwui.state.updateVersion or "latest"

  -- Installed as a MODULE: Mudlet reloads a module from its own file, so the
  -- verified download has to BECOME that file. Copied only now - downloading
  -- straight onto the module path would have destroyed the working copy the
  -- moment the fetch turned out to be garbage.
  local modulePath = getModulePath and getModulePath(mdwui.packageName)
  if modulePath then
    local blob = readFile(path, "rb")
    local fh = blob and io.open(modulePath, "wb")
    if not fh then
      mdwui.sayBad(string.format("Update failed - could not write %s. Nothing was changed.",
        plain(modulePath)))
      line(string.format("  <%s>the download is saved at %s", P.dim, plain(path)))
      return
    end
    fh:write(blob)
    fh:close()
    os.remove(path)
    mdwui.state.updateFile = nil
    mdwui.say(string.format("Installing %s %s (module)...", mdwui.packageName, version))
    reloadModule(mdwui.packageName)
    return
  end

  mdwui.say(string.format("Installing %s %s - the UI rebuilds itself when it lands.",
    mdwui.packageName, version))
  mdwui.state.updateInstalled = false

  -- ONE TICK OUT OF THE EVENT DISPATCH, and everything below happens inside
  -- it. This function is reached from a sysDownloadDone handler, and Mudlet's
  -- dispatcher walks its handler table with pairs() while it runs
  -- (dispatchEventToFunctions, mudlet-lua/lua/Other.lua) - so a swap performed
  -- here installs a package, which RUNS that package's scripts, which register
  -- event handlers, which insert into the very table being walked. Clearing a
  -- field mid-walk is legal Lua; adding one can rehash the table and strand the
  -- iterator, and Mudlet reports that as "invalid key to 'next'" raised in the
  -- dispatcher itself - which means the remaining handlers for that event never
  -- run at all. A live client reported that error while taking 0.2.2; which
  -- package's load-time registration did the inserting was never established,
  -- and does not need to be. Any package in the profile can be the one - the
  -- Willowdale mapper registers anonymous handlers at script load - so the
  -- swap simply does not belong inside anyone's dispatch.
  --
  -- The tick changes nothing else: the uninstall and the install stay back to
  -- back INSIDE the timer, which is what the comment below is about.
  local swapId = tempTimer(0, function() swapNow(path, version) end)
  if swapId then mdwui.addTimer(swapId) end
end

-- The swap itself, always entered from a timer (see installDownloaded).
--
-- MDW first, because MDW is not the package being removed and so can do the
-- swap back to back and tell us what Mudlet actually said. The failure this
-- package spent a day on - an install offered before the uninstall had
-- finished, accepted, then silently ignored - cannot happen this way, and a
-- refusal is known HERE rather than twenty seconds later from a watchdog.
--
-- Except while Mudlet saves the profile, when neither half can happen yet (see
-- RETRY_DELAYS) - and an MDW-first update arrives here a second after
-- installing MDW started a save. MDW then answers "retrying" or "queued" and
-- finishes the swap on its own once the save ends, so this says so and arms a
-- watchdog in case the new package never arrives.
function swapNow(path, version)
  if mdw and type(mdw.swapPackage) == "function" then
    local swapped, note = mdw.swapPackage(mdwui.packageName, path)
    if not swapped then
      mdwui.sayBad(string.format("Update failed - %s. The package is saved at:",
        plain(tostring(note or "unknown reason"))))
      line(string.format("  <%s>%s", P.text, plain(path)))
      mdwui.offerManualInstall(path)
    elseif note == "retrying" or note == "queued" then
      mdwui.say("Mudlet is saving the profile - the update installs as soon as it has finished.")
      -- A BARE timer, not mdwui.addTimer: this copy's own uninstall, which MDW
      -- has not been let run yet, kills every registered one - and a failure
      -- after that uninstall is exactly what this is for. It reads
      -- updateInstalled when it fires, so a swap that completes leaves it silent.
      tempTimer(PENDING_WATCHDOG_SECONDS, function()
        mdwui.updateWatchdog(path, "Mudlet was saving the profile, and the new package never arrived after it.")
      end)
    end
    -- Success needs nothing said here: the new package's own sysInstallPackage
    -- handler reports it, and it has the version to name.
    return
  end

  -- Fallback for an MDW without swapPackage. The version gate stops this
  -- package BUILDING under an older MDW, but `ui update install` still works
  -- there - which is exactly how a player gets themselves out of that state.
  --
  -- Our own sysUninstallPackage cleanup runs INSIDE this call: it kills our
  -- timers and deletes our handlers. Both timers below are therefore created
  -- after it, or killAllTimers would take the install with it.
  uninstallPackage(mdwui.packageName)
  -- tempTimer(1) is the ordinary Mudlet idiom for letting the client settle
  -- before the next command, and it is what both the mapper package and the
  -- old UI use for exactly this swap. The swap is closed by sysInstallPackage
  -- setting updateInstalled, which is what silences the watchdog below.
  local installId = tempTimer(INSTALL_WAIT_SECONDS, function()
    mdwui.state.installAttempted = true
    mdwui.state.installReturned = installPackage(path)
  end)
  if installId then mdwui.addTimer(installId) end
  local watchId = tempTimer(WATCHDOG_SECONDS, function() mdwui.updateWatchdog(path) end)
  if watchId then mdwui.addTimer(watchId) end
end

---------------------------------------------------------------------------
-- SERVER-DRIVEN LIFECYCLE (Client.GUI)
---------------------------------------------------------------------------

--- The game drives the package's lifecycle over Client.GUI. Two shapes share
-- that message and they must not be confused:
--
--   { version, url }      Mudlet's OWN native install path - it downloads and
--                         installs the package itself. We must not touch it.
--   { mudletui = "..." }  a command aimed at THIS package: "remove" or
--                         "update".
--
-- Hence the guard on the mudletui key first: this handler runs on every
-- Client.GUI, including the install one that arrives on login, and doing
-- anything there would fight Mudlet for its own installer.
--
-- The key is `mudletui`, not a Willowdale name - it is the wire name from the
-- server's Go struct, so it stays exactly as sent (the guide's rule: never
-- rename a GMCP field).
--
-- Mudlet REPLACES gmcp.Client.GUI on every Client.GUI message rather than
-- merging into it, which is what makes the guard safe to run on every event:
-- a "remove" cannot linger in the table and fire again on the mapper's
-- install message.
--
-- Neither command arrives at all for a player who has turned off Mudlet's
-- "Allow server to install script packages": that setting gates the whole
-- Client.GUI branch BEFORE the message reaches the GMCP table, so there is no
-- event to handle and nothing this package can do about it. `ui update` and
-- the admin menu's remove are the ways out, and neither goes through GMCP.
function mdwui.onClientGui()
  local gui = gmcp and gmcp.Client and gmcp.Client.GUI
  local command = type(gui) == "table" and gui.mudletui or nil
  if type(command) ~= "string" then return end

  if command == "remove" then
    mdwui.say("The game asked to remove the UI - uninstalling now.")
    -- Deferred a tick for the same reason the update swap defers its install:
    -- this handler belongs to the package being torn down, and uninstallPackage
    -- deletes the very handler we are standing in. Let the event finish first.
    local id = tempTimer(0, function()
      -- MDW's own full uninstall, not just ours. It removes every registered
      -- game package (we are in mdw.gamePackages), restores the main console
      -- font and background, deletes the saved layout, and then removes MDW.
      -- Removing only our own package would leave behind the framework THIS
      -- PACKAGE INSTALLED (ensureMdw), its layout file and the font it applied
      -- - "remove the UI" means the interface, not the half of it that happens
      -- to carry our name. The ordinary sysUninstallPackage path still leaves
      -- MDW running, because that one is not a request to remove the UI.
      if mdw and mdw.uninstall then
        mdw.uninstall()
      else
        uninstallPackage(mdwui.packageName)
      end
    end)
    if id then mdwui.addTimer(id) end
  elseif command == "update" then
    -- Manual, not the silent session check: the game asked on the player's
    -- behalf, so an answer is owed even when there is nothing to install.
    mdwui.checkForUpdate(true)
  end
end

---------------------------------------------------------------------------
-- BOOTSTRAPPING MDW
--
-- Mudlet resolves no dependencies: the mfile's "dependencies" field is read
-- by the package exporter and by nothing else. A player who installs this
-- package alone would therefore meet buildUI's version gate and one line of
-- explanation instead of a UI, so the package installs its own framework.
--
-- MDW never updates itself, by design - a framework swap is only safe when
-- the thing built on it says so - which makes the pin ours to hold and ours
-- to move: mdwui.minMdwVersion and mdwui.mdwUrl travel together.
---------------------------------------------------------------------------

--- Printed on every failure path: a player behind a proxy that eats GitHub
-- can still finish the job by hand.
local function sayManualMdw()
  line(string.format("  <%s>Install MDW by hand from: %s", P.dim, plain(mdwui.mdwUrl)))
end

--- Install MDW when it is missing or older than this package needs. NEVER
-- downgrades - a player on a newer MDW than our minimum is left alone - which
-- is what makes this safe to call from any trigger, as often as one fires.
function mdwui.ensureMdw()
  -- requiredMdwVersion, not minMdwVersion: a pending update can need a HIGHER
  -- MDW than this package pins, and the whole point of asking first is to have
  -- that one in place before the swap.
  local needed = mdwui.requiredMdwVersion()
  if mdwui.mdwReady() then return false end
  -- One attempt per session PER REQUIREMENT. This used to be a plain "have we
  -- fetched this session" boolean, and mdwui.state survives a package swap by
  -- design - so a session that had ever bootstrapped MDW could never bootstrap
  -- it again, however the requirement changed underneath it. A live client hit
  -- exactly that: an update raised minMdwVersion to 0.5.1, the build gate
  -- refused, and the bootstrap returned here in silence because it had fetched
  -- 0.5.0 hours earlier in the same session. The UI was left uninstallable
  -- from its own update.
  --
  -- Keyed on the version being asked for, a NEW requirement gets a fresh
  -- attempt, while a dead network still cannot turn one failure into a retry
  -- loop: the pin does not change until the player takes another update.
  if mdwui.state.mdwFetchedFor == needed then return false end
  -- The updater and the bootstrap share one downloader guard so neither can
  -- land on the other's file. The overlap is nearly impossible in practice -
  -- the update check waits for the first Char.Info and ten seconds more - but
  -- the two do write to the same profile directory.
  if busy() then return false end
  -- Set before the downloader check, not after it: a Mudlet with no
  -- downloadFile will not grow one mid-session, so that line is worth saying
  -- exactly as often as the fetch itself - once.
  mdwui.state.mdwFetchedFor = needed
  -- MDW installed as a MODULE is not ours to swap. getPackages() does not
  -- list modules, so the check below would read "absent" and installPackage
  -- would leave a package named MDW beside the module - two copies of the
  -- mdw singleton fighting over one UI, which is the whole reason MDW and
  -- this package stay separate in the first place. A module is a deliberate
  -- choice, so it stays the player's to update.
  if getModulePath and getModulePath("MDW") then
    mdwui.say(string.format("%s needs MDW %s or newer, and MDW is installed here as a module.",
      mdwui.packageName, needed))
    sayManualMdw()
    return false
  end
  if not downloadFile then
    mdwui.say(string.format("%s needs MDW %s, and this Mudlet cannot download it.",
      mdwui.packageName, needed))
    sayManualMdw()
    return false
  end
  mdwui.state.mdwFile = homeDir() .. "/MDW.mpackage"
  mdwui.state.updateBusyAt = os.time()
  mdwui.sayTopic(string.format("%s needs the MDW framework (%s or newer) - fetching it now...",
    mdwui.packageName, needed))
  downloadFile(mdwui.state.mdwFile, string.format(mdwui.mdwUrlFormat, needed))
  return true
end

--- The MDW version this client needs right now: normally its own pin, but a
-- pending update can require a HIGHER one. The requirement travels in the feed
-- because the pin lives INSIDE the package being installed - a running 0.1.13
-- cannot know what 0.1.14 will demand, and finding out by installing it is
-- exactly the order that leaves a player with a UI that will not start.
function mdwui.requiredMdwVersion()
  local wanted = mdwui.state.updateMdw
  if type(wanted) == "string" and wanted ~= ""
    and mdwui.versionAtLeast(wanted, mdwui.minMdwVersion)
    and not mdwui.versionAtLeast(mdwui.minMdwVersion, wanted) then
    return wanted
  end
  return mdwui.minMdwVersion
end

--- Is the MDW that is running new enough for what we need right now?
function mdwui.mdwReady()
  return mdwui.versionAtLeast(mdw and mdw.version, mdwui.requiredMdwVersion())
end

--- The MDW package landed. Verified FIRST, like the self-update above and for
-- a sharper reason: uninstalling MDW takes the whole UI down with it, so a
-- GitHub error page must never cost a player the MDW they are already
-- running.
-- Forward declaration, as with swapNow above.
local installMdwNow

local function installMdw(path)
  local ok, why = verified(path)
  if not ok then
    mdwui.sayBad(string.format("MDW download failed - %s. Nothing was changed.", why))
    sayManualMdw()
    os.remove(path)
    mdwui.state.mdwFile = nil
    return
  end
  mdwui.say("Installing MDW - the UI builds itself when it lands.")
  -- A TICK OUT OF THE EVENT DISPATCH FIRST, for the reason spelled out in
  -- installDownloaded: this runs from a sysDownloadDone handler, and installing
  -- a package registers that package's handlers into the table Mudlet is in the
  -- middle of walking. The uninstall and install stay adjacent inside the timer.
  local id = tempTimer(0, function() installMdwNow(path) end)
  if id then mdwui.addTimer(id) end
end

-- @param step which RETRY_DELAYS entry the next attempt waits; nil starts
function installMdwNow(path, step)
  step = step or 1
  -- Absent is the ordinary case (this package installed on its own); present
  -- means it is merely too old, and Mudlet refuses to install over a package
  -- name it already holds. getPackages is Mudlet 4.12+.
  if getPackages and table.contains(getPackages(), "MDW") then
    -- MDW's uninstall saves the layout and tears its UI down, which runs our
    -- own mdw.onTeardown hook and kills our timers. That is survivable here
    -- precisely because THIS package is not the one being removed - our code
    -- is still running, which is the whole reason a package built on MDW is
    -- what moves MDW.
    uninstallPackage("MDW")
    -- Checked, not trusted, for mdw.swapPackage's reason: Mudlet refuses every
    -- uninstall while it saves the profile, raising nothing, and the install
    -- below would then be refused over the copy it still holds. Wait it out on
    -- the same ladder - on BARE timers, because an MDW teardown in between would
    -- take registered ones, and the framework upgrade with them.
    if table.contains(getPackages(), "MDW") then
      local delay = RETRY_DELAYS[step]
      if not delay then
        mdwui.sayBad("MDW could not be replaced - Mudlet would not uninstall the old copy.")
        sayManualMdw()
        return
      end
      tempTimer(delay, function() installMdwNow(path, step + 1) end)
      return
    end
  end
  -- So: no wait and no timer. This is the mirror of mdw.swapPackage - the same
  -- back-to-back uninstall and install, in the direction MDW cannot do for
  -- itself - and the answer is read here rather than guessed at. Uninstalling
  -- MDW took the whole UI with it, so a refusal that went unnoticed would
  -- leave a player with nothing and nothing said.
  if not installPackage(path) then
    mdwui.sayBad("MDW could not be installed - Mudlet refused the package.")
    sayManualMdw()
    return
  end
  -- Nothing to activate afterwards: MDW's install runs setup -> onReady ->
  -- buildUI, and this package only ever seeded mdw.onReady, so the UI builds
  -- itself. The downloaded file is dropped when MDW reports in on
  -- sysInstallPackage.
end

---------------------------------------------------------------------------
-- EVENTS (registered with the rest of the package's in Init.lua)
---------------------------------------------------------------------------

--- sysDownloadDone(event, savedPath). Every download in the profile raises
-- it - the mapper's, MDW's - so all three branches are keyed on the exact
-- path we asked for.
function mdwui.onDownloadDone(_, savedPath)
  local path = tostring(savedPath or "")
  if path == mdwui.state.updateFeedPath then
    mdwui.state.updateBusyAt = nil
    readFeed(path)
  elseif path == mdwui.state.updateFile then
    mdwui.state.updateBusyAt = nil
    installDownloaded(path)
  elseif path == mdwui.state.mdwFile then
    mdwui.state.updateBusyAt = nil
    installMdw(path)
  end
end

--- sysDownloadError(event, errorMessage, savedPath). The URL goes out with
-- the failure: a player behind a proxy can still fetch the file by hand.
function mdwui.onDownloadError(_, errorMessage, savedPath)
  local path = tostring(savedPath or "")
  if path == mdwui.state.mdwFile then
    -- The in-flight state goes, the once-per-session flag stays: this player
    -- has no network for GitHub, and saying so again at the next profile load
    -- would not change that.
    mdwui.state.updateBusyAt = nil
    mdwui.state.mdwFile = nil
    mdwui.sayBad(string.format("MDW download failed: %s",
      plain(errorMessage or "unknown error")))
    sayManualMdw()
    return
  end
  local isFeed = (path == mdwui.state.updateFeedPath)
  if not (isFeed or path == mdwui.state.updateFile) then return end
  mdwui.state.updateBusyAt = nil
  mdwui.state.updateManual = false
  mdwui.say(string.format("%s download failed: %s",
    isFeed and "Release list" or "Update", plain(errorMessage or "unknown error")))
  line(string.format("  <%s>%s", P.dim,
    plain(isFeed and mdwui.releasesUrl or (mdwui.state.updateUrl or ""))))
end

--- sysInstallPackage(event, packageName) - the far side of the swap. Mudlet
-- runs a package's scripts as it installs it, so this handler belongs to the
-- NEW copy of the package; mdwui.state survives in the Lua state, which is
-- how the watchdog created by the old one learns it can stay quiet.
function mdwui.onInstallPackage(_, package)
  -- The bootstrap's far side. MDW has already run setup -> onReady ->
  -- buildUI by the time this arrives, so there is nothing to do but release
  -- the guard and drop the file.
  if package == "MDW" then
    mdwui.state.updateBusyAt = nil
    if mdwui.state.mdwFile then
      os.remove(mdwui.state.mdwFile)
      mdwui.state.mdwFile = nil
    end
    -- An update held back until MDW was new enough: now it is, so carry on.
    --
    -- Called straight out, NOT from a tempTimer. MDW handles this same event
    -- by re-running setup, whose teardown fires our own mdw.onTeardown hook -
    -- and that kills our timers. A deferred resume is therefore destroyed
    -- before it can fire, and the update simply stops with no UI and nothing
    -- said. Nothing here re-enters Mudlet's installer either: installUpdate
    -- only starts a download.
    if mdwui.state.updateAfterMdw then
      mdwui.state.updateAfterMdw = nil
      mdwui.installUpdate()
    end
    return
  end
  if package ~= mdwui.packageName then return end
  mdwui.state.updateInstalled = true
  mdwui.state.updateBusyAt = nil
  -- The offer is spent: an install line still on the screen from before the
  -- swap would otherwise re-download the version now running.
  mdwui.state.updateVersion = nil
  mdwui.state.updateMdw = nil
  if mdwui.state.updateFile then
    -- updateFile set means this install is OUR swap finishing, not a player
    -- installing the package by hand - so this is the one place that can
    -- honestly say the update is over. Say so: the swap prints "Installing..."
    -- and then, on success, printed nothing at all, which reads exactly like
    -- the failure it replaced. A player should not have to guess whether to
    -- keep waiting.
    mdwui.say(string.format("%s %s installed - done.", mdwui.packageName, mdwui.version))
    os.remove(mdwui.state.updateFile)
    mdwui.state.updateFile = nil
  end
  -- By now the UI should be back twice over: Mudlet ran the new scripts and
  -- their late-join rebuilt through mdw.runReadyCallbacks, and MDW 0.6.4+
  -- re-asserts a registered game package's onReady on this same event.
  --
  -- Neither is enough. A live client came back with its header, top bar and
  -- prompt gauges - and empty docks - every time the update also replaced MDW.
  --
  -- Nor can the half-state be DETECTED from here: the previous attempt asked
  -- whether mdw.widgets["Comm"] existed, and it did. The registry entry is
  -- there while the widget is not on screen, so the check passed and said
  -- nothing while the player looked at an empty dock.
  --
  -- So stop trying to be clever about it and always do the thing that works,
  -- which is what the player has been typing by hand every single time:
  -- mdw.rebuild, a full MDW setup. It is idempotent, it costs a fraction of a
  -- second, and it is the only sequence observed to produce a whole UI after a
  -- swap. It also puts MDW's own build messages back on screen, so an update
  -- visibly finishes rather than going quiet.
  if mdw.rebuild then
    mdw.rebuild()
  end
  --
  -- This package can be installed into a profile that has no MDW at all, and
  -- this event is the first moment it can find out. Deferred by a tick, since
  -- Mudlet's installer must not be re-entered from inside its own event.
  local bootstrapId = tempTimer(0, function() mdwui.ensureMdw() end)
  if bootstrapId then mdwui.addTimer(bootstrapId) end
end
