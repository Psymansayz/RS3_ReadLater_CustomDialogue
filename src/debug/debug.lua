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

-- TEMPORARY, once at load:
--   INTLOG|: whether PersistentDB gives whole numbers back as integers (then settings.lua's and history.lua's
--     math.tointeger conversions can go);
--   FONTLOG|: any named font that can't be measured (none: resolveNamed's fallback sizes can go).
local function logChecks()
    pcall(function()
        local stored = PersistentDB:GetStructuredData("settings")
        if type(stored) ~= "table" then return end
        local parts = {}
        for key, value in pairs(stored) do
            if type(value) == "number" then
                parts[#parts + 1] = key .. "=" .. tostring(value) .. " " .. math.type(value)
            end
        end
        table.sort(parts)
        Debug.log("INTLOG|saved settings' numbers: " .. table.concat(parts, ", "))
    end)
    local Settings = require("src/data/settings")
    local failed = {}
    for _, family in ipairs(Settings.FAMILIES) do
        for _, names in ipairs({ family.named or {}, family.namedBold or {} }) do
            for _, name in ipairs(names) do
                local font = Settings.gameFont(name)
                local ok, height = pcall(function()
                    local fontConfig = font.config
                    return fontConfig:GetStringHeightAndLineCount("Ag", 1000, fontConfig.baseline, false, false, false)
                end)
                if not (ok and type(height) == "number" and height > 0) then failed[#failed + 1] = name end
            end
        end
    end
    Debug.log("FONTLOG|named fonts that can't be measured: " .. (#failed > 0 and table.concat(failed, ", ") or "none"))
end

-- modules: { Capture, OptionButtons, ChatHeads, Reader, PrettyUI }
function Debug.install(modules)
    modules.Capture.debug = require("src/debug/capture_debug")
    modules.OptionButtons.debug = require("src/debug/option_buttons_debug")
    modules.ChatHeads.debug = { log = function(message) Debug.log("chat heads: " .. message) end }
    modules.Reader.debug = require("src/debug/reader_debug").new(modules.PrettyUI, modules.ChatHeads, Probe)
    Debug.log("watching for documents in: " .. table.concat(modules.Capture.documentNames(), ", "))
    -- (interfaces and parts the game no longer knows by these names: left out, or read generically)
    local unknown = require("src/game/game_ids").unknown or {}
    if #unknown > 0 then Debug.log("names the game doesn't know: " .. table.concat(unknown, ", ")) end
    InterfaceLog.install(modules.Capture) -- TEMPORARY
    CutsceneLog.install() -- TEMPORARY
    logChecks() -- TEMPORARY
end

function Debug.shutdown()
    Probe.shutdown()
    InterfaceLog.shutdown() -- TEMPORARY
    CutsceneLog.shutdown() -- TEMPORARY
end

return Debug
