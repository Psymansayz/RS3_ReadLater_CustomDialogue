-- Debug-only tools. main.lua installs them when DEBUG is on; nothing outside src/debug depends on this
-- folder, so a release build deletes it (and main.lua's few DEBUG lines).
--
-- Install fills the debug hooks the plugin's modules look up (src/dev.lua, empty otherwise), which also makes the
-- discovery probe (src/debug/probe.lua) available from the reader's Settings page.

local Dev = require("src/dev")
local Probe = require("src/debug/probe")

local Debug = {}

function Debug.log(message)
    print("[read_later] " .. message)
end

function Debug.install()
    Dev.log = Debug.log
    Dev.capture = require("src/debug/capture_debug")
    Dev.optionButtons = require("src/debug/option_buttons_debug")
    Dev.reader = require("src/debug/reader_debug")
    local documentNames = require("src/game/documents").names()
    Debug.log("watching for documents in: " .. table.concat(documentNames, ", "))
    local watched = {}
    for _, entry in ipairs(documentNames) do watched[entry:match("^%S+")] = true end
    local unlisted = Dev.capture.unlistedDocuments(watched)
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
