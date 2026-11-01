-- The game's own interface settings, read from its variables (var.VarPlayer): the interface lock,
-- interface transparency and "click-through chatbox". Each read fails safe if its variable can't be read
-- (the game's variables are the one boundary here, so those reads are guarded).
--
-- The game reports a change through Event.VarTransmit: changed(varID) says which of these the variable
-- with that id touches (ids are resolved once from id.VarPlayer; nothing compares a name at runtime).

local GameSettings = {}

-- Workaround: toggling the lock makes VarTransmit report TOPLEVEL_V2_SKINS_VARP (seen in game: 25
-- unlocked, 27 locked), not the lock's own varbit TOPLEVEL_V2_CUSTOMIZATION_LOCK; so the lock is read
-- from the varbit, or failing that from bit value 2 of the skins variable, and both ids mean "lock".
local LOCK_VAR = "TOPLEVEL_V2_CUSTOMIZATION_LOCK"
local SKINS_VAR = "TOPLEVEL_V2_SKINS_VARP"
local LOCK_BIT = 2
-- "Click-through chatbox": bit value 16 of TOPLEVEL_V2_SKINS_VARP (seen in game: 9 <-> 25 as it was toggled).
local CHATBOX_CLICKTHROUGH_BIT = 16
-- Interface transparency: 0 (opaque) to 255 (most transparent).
local TRANSPARENCY_VAR = "TOPLEVEL_V2_TRANSPARENCY"

local function varID(name)
    local ok, result = pcall(function() return id.VarPlayer[name] end)
    return ok and type(result) == "number" and result or nil
end
local LOCK_ID, SKINS_ID, TRANSPARENCY_ID = varID(LOCK_VAR), varID(SKINS_VAR), varID(TRANSPARENCY_VAR)

local function value(name)
    local ok, result = pcall(function() return var.VarPlayer[name].value end)
    if ok and type(result) == "number" then return math.tointeger(result) or math.floor(result) end
    return nil
end

-- Whether the game's interface is locked (unlocked if neither variable can be read).
function GameSettings.interfaceLocked()
    local lock = value(LOCK_VAR)
    if lock ~= nil then return lock ~= 0 end
    local skins = value(SKINS_VAR)
    return skins ~= nil and (skins & LOCK_BIT) ~= 0
end

-- Interface transparency, 0 (opaque) to 1 (most transparent); 0 if it can't be read.
function GameSettings.transparency()
    local raw = value(TRANSPARENCY_VAR)
    if raw == nil then return 0 end
    return math.max(0, math.min(255, raw)) / 255
end

-- Whether "click-through chatbox" is on, or nil if it can't be read.
function GameSettings.chatboxClickThrough()
    local skins = value(SKINS_VAR)
    if skins == nil then return nil end
    return (skins & CHATBOX_CLICKTHROUGH_BIT) ~= 0
end

-- Which settings a VarTransmit of the variable with id `changedID` may have changed:
-- { lock, transparency, chatbox }.
function GameSettings.changed(changedID)
    return {
        lock = changedID == LOCK_ID or changedID == SKINS_ID,
        transparency = changedID == TRANSPARENCY_ID,
        chatbox = changedID == SKINS_ID,
    }
end

return GameSettings
