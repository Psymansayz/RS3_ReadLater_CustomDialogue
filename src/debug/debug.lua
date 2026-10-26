-- Debug-only tools. main.lua installs them when DEBUG is on; nothing outside src/debug depends on this
-- folder, so a release build deletes it (and main.lua's few DEBUG lines).
--
-- Install sets the debug hooks of the plugin's modules (each module's `debug` field, nil otherwise),
-- starts the discovery probe, and once the game screen is up saves the game's layer names and the
-- chatbox's scroll setup (src/debug/probe.lua).

local Probe = require("src/debug/probe")

local Debug = {}

local DRAW_EVENT = "read_later_debug"

function Debug.log(message)
    print("[read_later] " .. message)
end

-- modules: { Capture, OptionButtons, ChatHeads, Reader, PrettyUI, WindowStyle }
function Debug.install(modules)
    Probe.start()
    pcall(function() PersistentDB:Delete("debug:fonts") end) -- the font list Probe.saveFonts left, once read
    modules.Capture.debug = require("src/debug/capture_debug")
    modules.OptionButtons.debug = require("src/debug/option_buttons_debug")
    modules.ChatHeads.debug = { log = function(message) Debug.log("chat heads: " .. message) end }
    if modules.WindowStyle then modules.WindowStyle.debug = { log = function(message) Debug.log("windows: " .. message) end } end
    modules.Reader.debug = require("src/debug/reader_debug").new(modules.PrettyUI, modules.ChatHeads, Probe)
    Debug.log("watching for documents in: " .. table.concat(modules.Capture.documentNames(), ", "))

    -- Once each: the game's layers (to find one behind its full-screen dialogue) and how the chatbox lets
    -- clicks through but keeps the wheel. Retried each frame until the game screen is up.
    local layersSaved, scrollInfoSaved = false, false
    Event.Draw.Subscribe(DRAW_EVENT, function()
        if not layersSaved then
            local ok, saved = pcall(Probe.saveLayers)
            layersSaved = not ok or saved == true
        end
        if not scrollInfoSaved then
            local ok, saved = pcall(Probe.saveScrollInfo)
            scrollInfoSaved = not ok or saved == true
            if not ok then Debug.log("couldn't save the chatbox's scroll setup: " .. tostring(saved)) end
        end
    end)
end

function Debug.shutdown()
    Event.Draw.Unsubscribe(DRAW_EVENT)
    Probe.shutdown()
end

return Debug
