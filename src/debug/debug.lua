-- Debug-only tools. main.lua installs them when DEBUG is on; nothing outside src/debug depends on this
-- folder, so a release build deletes it (and main.lua's few DEBUG lines).
--
-- Install sets the debug hooks of the plugin's modules (each module's `debug` field, nil otherwise)
-- and makes the discovery probe (src/debug/probe.lua) available from the reader's Settings page.

local Probe = require("src/debug/probe")
local InterfaceLog = require("src/debug/interface_log") -- TEMPORARY: a book window not watched
local CutsceneLog = require("src/debug/cutscene_log") -- TEMPORARY: telling a cutscene is playing

local Debug = {}

function Debug.log(message)
    print("[read_later] " .. message)
end

-- modules: { Capture, OptionButtons, ChatHeads, Reader, PrettyUI }
function Debug.install(modules)
    modules.Capture.debug = require("src/debug/capture_debug")
    modules.OptionButtons.debug = require("src/debug/option_buttons_debug")
    modules.ChatHeads.debug = { log = function(message) Debug.log("chat heads: " .. message) end }
    modules.Reader.debug = require("src/debug/reader_debug").new(modules.PrettyUI, modules.ChatHeads, Probe)
    Debug.log("watching for documents in: " .. table.concat(modules.Capture.documentNames(), ", "))
    -- (interfaces and parts the game no longer knows by these names: left out, or read generically)
    local unknown = require("src/game/game_ids").unknown
    if #unknown > 0 then Debug.log("names the game doesn't know: " .. table.concat(unknown, ", ")) end
    modules.Capture.debug.continueBoxNames() -- TEMPORARY
    InterfaceLog.install(modules.Capture) -- TEMPORARY
    CutsceneLog.install() -- TEMPORARY
end

function Debug.shutdown()
    Probe.shutdown()
    InterfaceLog.shutdown() -- TEMPORARY
    CutsceneLog.shutdown() -- TEMPORARY
end

return Debug
