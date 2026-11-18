-- TEMPORARY (dev only): what changes as a cutscene starts and ends, to find a way to tell one is playing (and hide
-- the plugin's windows that aren't needed then). Printed as "[read_later] CUTSCENE|t<tick> ..." lines:
--   * each part of the game's top-level interface (the one holding the HUD and the game area) that hides or shows,
--     checked once per server tick, by its game name;
--   * each variable transmitted whose name has a word a cutscene's might (CUTSCENE, CAMERA, HUD, FADE...), with its
--     old and new value (all of them would drown the log: combat and skills change constantly).
--   * the varbits the game defines on CUTSCENE_VAR (its bits' names), found by looking through every varbit id over
--     the first server ticks ("varbits on CUTSCENE_VAR: NAME (b<id>) mask ... bits a-b");
--   * each change of CUTSCENE_VAR: its value in binary, the bits turned on and off, and each of those varbits;
--   * each change of one of those varbits on its own.
-- Remove once found.

local CutsceneLog = {}

local EVENT_ID = "read_later_cutscene_log"
local MAX_PART = 1200 -- (static ids looked at in the top-level interface)
local VAR_WORDS = { "CUTSCENE", "CAMERA", "HUD", "FADE", "TOPLEVEL", "HIDE", "MINIMAP", "CINEMATIC", "MOVIE",
    "SCENE", "LETTERBOX", "INTERFACE", "OVERLAY" }
local tick = 0
local shown = nil -- static id -> true / false (hidden), as of the last tick

local function out(message)
    print(("[read_later] CUTSCENE|t%d %s"):format(tick, message))
end

-- The varbits on CUTSCENE_VAR: looked for VARBITS_PER_TICK ids at a time (varbit ids reach about LAST_VARBIT_ID;
-- the API gives varbit n the id -n - 1, as WikiVarProbe found).
local LAST_VARBIT_ID, VARBITS_PER_TICK = 70000, 5000
local cutsceneVar = nil -- (its id, found at install)
local nextVarbit = 0
local cutsceneBits = {} -- { name, number, mask, variable }

local function bitsOf(value)
    local set = {}
    for bit = 0, 31 do
        if value & (1 << bit) ~= 0 then set[#set + 1] = bit end
    end
    return table.concat(set, ",")
end

local function binary(value)
    local digits = {}
    for bit = 15, 0, -1 do digits[#digits + 1] = value & (1 << bit) ~= 0 and "1" or "0" end
    return table.concat(digits)
end

local function scanVarbits()
    if nextVarbit > LAST_VARBIT_ID or cutsceneVar == nil or cutsceneVar < 0 then return end
    local last = math.min(LAST_VARBIT_ID, nextVarbit + VARBITS_PER_TICK - 1)
    for number = nextVarbit, last do
        local ok, variable = pcall(var.VarPlayer.FromID, -number - 1)
        if ok and variable ~= nil then
            pcall(function()
                if variable.isVarBit and variable.baseVar.id == cutsceneVar then
                    cutsceneBits[#cutsceneBits + 1] = { name = tostring(variable.configName), number = number,
                        mask = variable.varBitMask, variable = variable }
                end
            end)
        end
    end
    nextVarbit = last + 1
    if nextVarbit > LAST_VARBIT_ID then
        local listed = {}
        for _, bit in ipairs(cutsceneBits) do
            listed[#listed + 1] = ("%s (b%d) mask %s bits %s"):format(bit.name, bit.number, tostring(bit.mask),
                bit.mask and bitsOf(bit.mask) or "?")
        end
        out(("varbits on CUTSCENE_VAR (%d): %s"):format(#cutsceneBits,
            #listed > 0 and table.concat(listed, "; ") or "none"))
    end
end

local function cutsceneVarChanged(old, new)
    old, new = math.tointeger(old) or 0, math.tointeger(new) or 0
    local on, off = (old ~ new) & new, (old ~ new) & old
    local values = {}
    for _, bit in ipairs(cutsceneBits) do
        local ok, value = pcall(function() return bit.variable.value end)
        values[#values + 1] = bit.name .. "=" .. tostring(ok and value or "?")
    end
    out(("CUTSCENE_VAR %d -> %d (%s -> %s) on: %s off: %s | %s"):format(old, new, binary(old), binary(new),
        on ~= 0 and bitsOf(on) or "-", off ~= 0 and bitsOf(off) or "-", table.concat(values, " ")))
end


local function partName(interfaceID, staticID)
    local ok, name = pcall(function() return id.Component.FromID((interfaceID << 16) | staticID) end)
    return ok and name ~= nil and tostring(name) or ("?" .. staticID)
end

local function hasWord(name)
    for _, word in ipairs(VAR_WORDS) do
        if name:find(word, 1, true) then return true end
    end
    return false
end

function CutsceneLog.install()
    cutsceneVar = id.VarPlayer ~= nil and id.VarPlayer.CUTSCENE_VAR or nil -- (dev tool: the tests have no variables)
    local area = id.Component.TOPLEVEL_V2__GAME_AREA
    if area == nil or area < 0 then return end
    local toplevel = area >> 16
    Event.ServerLogic.Subscribe(EVENT_ID, function()
        tick = tick + 1
        scanVarbits()
        local now = {}
        for staticID = 0, MAX_PART do
            local ok, visible = pcall(function()
                local component = ui.Interfaces:GetComponent(toplevel, staticID)
                if component == nil then return nil end
                return component.hidden ~= true
            end)
            if ok and visible ~= nil then now[staticID] = visible end
        end
        if shown ~= nil then -- (the first tick only learns how things are)
            for staticID, visible in pairs(now) do
                if shown[staticID] ~= nil and shown[staticID] ~= visible then
                    out((visible and "shown " or "hidden ") .. partName(toplevel, staticID))
                end
            end
        end
        shown = now
    end)
    Event.VarTransmit.Subscribe(EVENT_ID, function(event)
        pcall(function()
            local name = tostring(event.var.configName)
            if event.var.id == cutsceneVar then
                cutsceneVarChanged(event.oldValue, event.newValue)
                return
            end
            if event.var.isVarBit and event.var.baseVar.id == cutsceneVar then
                out(("its varbit %s %s -> %s"):format(name, tostring(event.oldValue), tostring(event.newValue)))
                return
            end
            if event.oldValue ~= event.newValue and hasWord(name) then
                out(("var %s (%s) %s -> %s"):format(name, tostring(event.var.id), tostring(event.oldValue),
                    tostring(event.newValue)))
            end
        end)
    end)
    out("logging the top-level interface's parts hiding and showing, and cutscene-like variables")
end

function CutsceneLog.shutdown()
    Event.ServerLogic.Unsubscribe(EVENT_ID)
    Event.VarTransmit.Unsubscribe(EVENT_ID)
end

return CutsceneLog
