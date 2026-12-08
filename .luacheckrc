-- Luacheck configuration for WillowdaleMudletUI (WillowdaleMUD UI for Mudlet).
-- Mudlet runs Lua 5.1 / LuaJIT and injects a large global API surface.

std = "lua51+luajit"
max_line_length = 150

globals = {
  "mdwui",
  "mdw", -- seeded (mdw = mdw or {}) so load order vs the MDW package is free
}

read_globals = {
  "ansi2decho",
  -- Main-console output for the `ui` command (results, listings, and the
  -- overview's clickable command lines). Named colours there, not the
  -- widgets' decho triplets - see Commands.lua's header.
  "cecho",
  "cechoLink",
  "echo",
  -- The alias's capture groups (src/aliases/ui.lua).
  "matches",
  -- Mudlet's JSON decoder (LuaGlobal.lua aliases yajl.to_value); read
  -- guarded, so an older Mudlet without it degrades instead of erroring.
  "json_to_value",
  "deleteNamedEventHandler",
  "getMudletHomeDir", "getMainWindowSize", "getConnectionInfo",
  -- The self-updater (Update.lua): Mudlet's asynchronous downloader and
  -- the package/module installers. downloadFile is read guarded, the rest are
  -- only ever reached after it answered.
  "downloadFile",
  "installPackage",
  "uninstallPackage",
  -- The MDW bootstrap asks whether MDW is installed before uninstalling it
  -- (getPackages is Mudlet 4.12+, hence the guard at the call site).
  "getPackages",
  -- Client-side audio mute (Music.lua's Sound menu). Both are pcall-wrapped
  -- at the call site: the key is newer than the oldest Mudlet this package
  -- runs on, and an unknown one must read as "not muted", not throw.
  "getConfig",
  "setConfig",
  -- Mudlet's TableUtils.lua extends the stdlib table with contains().
  table = { fields = { "contains" } },
  "getModulePath",
  "reloadModule",
  -- The post-build typeface assertion (Init.lua): getFont reports the family
  -- Qt actually resolved to, which is how a fallback is spotted. Read guarded.
  "getFont",
  -- Native key folder toggle (numpad walking ships in src/keys); read guarded.
  "enableKey",
  "disableKey",
  "killTimer",
  -- Seconds with millisecond resolution, for the combat feedback's
  -- sub-second expiries (os.time() has whole seconds); read guarded.
  "getEpoch",
  "registerNamedEventHandler",
  "send",
  "sendGMCP",
  "tempTimer",
  gmcp = { other_fields = true },
  -- Sibling Willowdale package (version-exposure convention); read guarded,
  -- never assumed installed.
  mapper = { other_fields = true },
}

ignore = {
  "212", -- Unused argument (project convention: prefix with _ when intentional)
}

-- The test stub IS the Mudlet API: it defines the global surface everything
-- else reads, so global warnings (1xx) are noise there.
files["tests/**/*.lua"] = {
  ignore = { "1" },
}

-- gmcp is Mudlet's to write everywhere else. Init.lua's Engine.Reset handler
-- replaces the whole table at a character login, as the game's GMCP guide
-- prescribes (8.16), and this file alone is allowed to.
files["src/scripts/Init.lua"] = {
  globals = { gmcp = { other_fields = true } },
}
