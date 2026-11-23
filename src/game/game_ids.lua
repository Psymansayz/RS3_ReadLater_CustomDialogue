-- The game's ids by their constants' names (id.Interface, id.Component), looked up once where each is
-- needed, so nothing depends on a number that can change between game builds. A name the game doesn't know
-- reads as -1: it's left out (nil here), and kept in GameIDs.unknown for the debug log (debug builds set it).

local GameIDs = {}

GameIDs.unknown = nil -- debug builds: {} at load, then the names the game didn't know, in the order asked for

-- optional: a name some interfaces have and others don't, not reported as unknown when it's missing.
local function known(names, name, optional)
    local value = names[name]
    if value ~= nil and value >= 0 then return value end
    if not optional and GameIDs.unknown ~= nil then GameIDs.unknown[#GameIDs.unknown + 1] = name end
    return nil
end

-- An interface's id (id.Interface), or nil.
function GameIDs.interface(name)
    return known(id.Interface, name)
end

-- A player variable's id (id.VarPlayer: what Event.VarTransmit reports as event.var.id), or nil.
function GameIDs.variable(name)
    return known(id.VarPlayer, name)
end

-- A player variable's value (var.VarPlayer), or nil if the game doesn't know it by this name (it reads nil).
function GameIDs.playerValue(name)
    local variable = var.VarPlayer[name]
    return variable and variable.value
end

-- A sprite's id (id.Sprite), or nil.
function GameIDs.sprite(name)
    return known(id.Sprite, name)
end

-- A component's combined id (id.Component: (interface << 16) | static), or nil.
function GameIDs.component(name, optional)
    return known(id.Component, name, optional)
end

-- A component's static id within its interface (the low 16 bits of its combined id), or nil. optional: as known.
function GameIDs.staticID(name, optional)
    local value = GameIDs.component(name, optional)
    return value ~= nil and value & 0xFFFF or nil
end

-- The static ids of a box's numbered parts (prefix .. n .. suffix, n from 1 to count, all optional names): n -> static
-- id for the ones the game knows, and how many it knows.
function GameIDs.numberedStatics(prefix, suffix, count)
    local statics, found = {}, 0
    for number = 1, count do
        statics[number] = GameIDs.staticID(prefix .. number .. suffix, true)
        if statics[number] ~= nil then found = found + 1 end
    end
    return statics, found
end

-- The specs whose interface (spec.name, an id.Interface name) the game knows, each given its interfaceID.
function GameIDs.withInterfaces(specs)
    local found = {}
    for _, spec in ipairs(specs) do
        spec.interfaceID = GameIDs.interface(spec.name)
        if spec.interfaceID ~= nil then found[#found + 1] = spec end
    end
    return found
end

return GameIDs
