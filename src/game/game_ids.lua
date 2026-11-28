-- Looks up the game's ids by the names of its constants, so nothing depends on numbers that can change between game
-- builds. Debug builds keep a list of the names the game doesn't know, for the log.

local GameIDs = {}

GameIDs.unknownNames = nil -- the names the game didn't know, collected only in debug builds

-- Looks up one name, noting it as unknown if the game doesn't know it.
local function lookUpID(ids, name)
    local value = ids[name]
    if value ~= nil and value >= 0 then return value end
    -- Only when the game no longer has a constant by this name.
    if GameIDs.unknownNames ~= nil then GameIDs.unknownNames[#GameIDs.unknownNames + 1] = name end
    return nil
end

-- GameIDs.interface, .variable (a player variable's id, as variable change events report it), .sprite and
-- .component (which combines its interface and its place within it) each look up one name in the game's table.
local LOOKUPS = { interface = "Interface", variable = "VarPlayer", sprite = "Sprite", component = "Component" }
for name, kind in pairs(LOOKUPS) do
    GameIDs[name] = function(constant) return lookUpID(id[kind], constant) end
end

-- A player variable's current value.
function GameIDs.playerValue(name)
    local variable = var.VarPlayer[name]
    return variable and variable.value
end

-- A component's id within its own interface.
function GameIDs.staticID(name)
    local value = GameIDs.component(name)
    return value ~= nil and value & 0xFFFF or nil
end

-- The ids of a box's numbered parts that the game knows, along with how many it knows.
function GameIDs.numberedStaticIDs(prefix, suffix, count)
    local statics, found = {}, 0
    for number = 1, count do
        statics[number] = GameIDs.staticID(prefix .. number .. suffix)
        if statics[number] ~= nil then found = found + 1 end
    end
    return statics, found
end

-- Keeps only the specs whose interface the game knows, giving each its interface id.
function GameIDs.withInterfaces(specs)
    local knownSpecs = {}
    for _, spec in ipairs(specs) do
        spec.interfaceID = GameIDs.interface(spec.name)
        if spec.interfaceID ~= nil then knownSpecs[#knownSpecs + 1] = spec end
    end
    return knownSpecs
end

return GameIDs
