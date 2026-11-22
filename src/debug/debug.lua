-- Debug-only tools. main.lua installs them when DEBUG is on; nothing outside src/debug depends on this
-- folder, so a release build deletes it (and main.lua's few DEBUG lines).
--
-- Install sets the debug hooks of the plugin's modules (each module's `debug` field, nil otherwise)
-- and makes the discovery probe (src/debug/probe.lua) available from the reader's Settings page.

local Probe = require("src/debug/probe")

local Debug = {}

function Debug.log(message)
    print("[read_later] " .. message)
end

-- modules: { Capture, Cutscene, OptionPicks, Chatbox, Documents, OptionButtons, ChatHeads, Reader, PrettyUI }
function Debug.install(modules)
    local captureDebug = require("src/debug/capture_debug")
    modules.Capture.debug, modules.Chatbox.debug, modules.Documents.debug = captureDebug, captureDebug, captureDebug
    modules.Cutscene.log, modules.OptionPicks.log = captureDebug.log, captureDebug.log -- (capture's parts)
    modules.OptionButtons.debug = require("src/debug/option_buttons_debug")
    modules.ChatHeads.debug = { log = function(message) Debug.log("chat heads: " .. message) end }
    modules.Reader.debug = require("src/debug/reader_debug").new(modules.PrettyUI, modules.ChatHeads, Probe)
    local documentNames = modules.Documents.names()
    Debug.log("watching for documents in: " .. table.concat(documentNames, ", "))
    local watched = {}
    for _, entry in ipairs(documentNames) do watched[entry:match("^%S+")] = true end
    local unlisted = captureDebug.unlistedDocuments(watched)
    if #unlisted > 0 then
        Debug.log("DOCSCAN|named like documents, not in src/data/document_windows.lua: "
            .. table.concat(unlisted, ", "))
    end
    -- (interfaces and parts the game no longer knows by these names: left out, or read generically)
    local unknown = require("src/game/game_ids").unknown or {}
    if #unknown > 0 then Debug.log("names the game doesn't know: " .. table.concat(unknown, ", ")) end
end

function Debug.shutdown()
    Probe.shutdown()
end

return Debug
