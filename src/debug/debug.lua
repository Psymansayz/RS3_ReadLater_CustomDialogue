-- Debug-only tools, which main.lua installs when DEBUG is on. Nothing outside src/debug depends on this folder, so a
-- release build can delete it along with main.lua's few DEBUG lines.
--
-- Installing fills in the debug hooks the other modules look up in src/dev.lua, and makes the discovery probe
-- (src/debug/probe.lua) available from the reader's Settings page.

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
    local FontSizes = require("src/debug/font_sizes")
    FontSizes.measureUnsized(Debug.log)
    local documentNames, watched = {}, {}
    local DocumentWindows = require("src/data/document_windows")
    for _, list in ipairs({ DocumentWindows.common, DocumentWindows.scanned }) do
        for _, name in ipairs(list) do
            local interfaceID = id.Interface[name] -- (read directly, so unknown names aren't noted twice)
            if interfaceID ~= nil and interfaceID >= 0 then
                documentNames[#documentNames + 1] = name .. " (" .. interfaceID .. ")"
                watched[name] = true
            end
        end
    end
    Debug.log("watching for documents in: " .. table.concat(documentNames, ", "))
    local unlisted = Dev.capture.unlistedDocuments(watched)
    if #unlisted > 0 then
        Debug.log("DOCSCAN|named like documents, not in src/data/document_windows.lua: "
            .. table.concat(unlisted, ", "))
    end
    -- Report names the game no longer knows, since those parts are skipped or read generically.
    local unknown = require("src/game/game_ids").unknownNames or {}
    if #unknown > 0 then Debug.log("names the game doesn't know: " .. table.concat(unknown, ", ")) end
    FontSizes.logUnoffered(Debug.log)
end

function Debug.shutdown()
    Probe.shutdown()
end

return Debug
