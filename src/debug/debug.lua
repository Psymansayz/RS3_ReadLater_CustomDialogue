-- Debug-only tools. main.lua installs them when DEBUG is on; nothing outside src/debug depends on this
-- folder, so a release build deletes it (and main.lua's few DEBUG lines).
--
-- Install sets the debug hooks of the plugin's modules (each module's `debug` field, nil otherwise)
-- and makes the discovery probe (src/debug/probe.lua) available from the reader's Settings page.

local Probe = require("src/debug/probe")
local InterfaceLog = require("src/debug/interface_log") -- TEMPORARY: a book window not watched

local Debug = {}

function Debug.log(message)
    print("[read_later] " .. message)
end

-- TEMPORARY, once at load: DOCARROWLOG|: every watched document window's parts whose names suggest a next page
-- arrow (from the game's names, so no window needs opening), to add to src/data/document_arrows.lua. Only the
-- first MAX_ARROW_SCAN parts of each are named.
local MAX_ARROW_SCAN = 150
local ARROW_WORDS = { "ARROW", "NEXT", "PAGE", "FORWARD" }
local function logDocumentArrows(documentNames)
    local found = {}
    for _, entry in ipairs(documentNames) do
        local name, interfaceID = entry:match("^(.-) %((%d+)%)$")
        interfaceID = tonumber(interfaceID)
        local parts = {}
        for staticID = 0, MAX_ARROW_SCAN do
            local ok, part = pcall(function() return id.Component.FromID((interfaceID << 16) | staticID) end)
            part = ok and part ~= nil and tostring(part) or nil
            if part ~= nil then
                for _, word in ipairs(ARROW_WORDS) do
                    if part:find(word, 1, true) then
                        parts[#parts + 1] = part:gsub("^" .. name .. "__", "") .. " (" .. staticID .. ")"
                        break
                    end
                end
            end
        end
        if #parts > 0 then found[#found + 1] = name .. ": " .. table.concat(parts, ", ") end
    end
    Debug.log("DOCARROWLOG|" .. (#found > 0 and table.concat(found, "; ") or "no arrow-like parts found"))
end

-- modules: { Capture, OptionButtons, ChatHeads, Reader, PrettyUI }
function Debug.install(modules)
    modules.Capture.debug = require("src/debug/capture_debug")
    modules.OptionButtons.debug = require("src/debug/option_buttons_debug")
    modules.ChatHeads.debug = { log = function(message) Debug.log("chat heads: " .. message) end }
    modules.Reader.debug = require("src/debug/reader_debug").new(modules.PrettyUI, modules.ChatHeads, Probe)
    local documentNames = modules.Capture.documentNames()
    Debug.log("watching for documents in: " .. table.concat(documentNames, ", "))
    logDocumentArrows(documentNames) -- TEMPORARY
    -- (interfaces and parts the game no longer knows by these names: left out, or read generically)
    local unknown = require("src/game/game_ids").unknown or {}
    if #unknown > 0 then Debug.log("names the game doesn't know: " .. table.concat(unknown, ", ")) end
    InterfaceLog.install(modules.Capture) -- TEMPORARY
end

function Debug.shutdown()
    Probe.shutdown()
    InterfaceLog.shutdown() -- TEMPORARY
end

return Debug
