-- The game's ids by their constants' names (id.Interface, id.Component), looked up once where each is
-- needed, so nothing depends on a number that can change between game builds. A name the game doesn't know
-- reads as -1: it's left out (nil here), and kept in GameIDs.unknown for the debug log.

local GameIDs = {}

GameIDs.unknown = {} -- names the game didn't know, in the order they were asked for

local function known(table, name)
    local value = table[name]
    if value ~= nil and value >= 0 then return value end
    GameIDs.unknown[#GameIDs.unknown + 1] = name
    return nil
end

-- An interface's id (id.Interface), or nil.
function GameIDs.interface(name)
    return known(id.Interface, name)
end

-- A component's combined id (id.Component: (interface << 16) | static), or nil.
function GameIDs.component(name)
    return known(id.Component, name)
end

-- A component's static id within its interface (the low 16 bits of its combined id), or nil.
function GameIDs.staticID(name)
    local value = GameIDs.component(name)
    return value ~= nil and value & 0xFFFF or nil
end

-- The static id of a part some interfaces have and others don't, or nil, without reporting it as unknown.
function GameIDs.optionalStaticID(name)
    local value = id.Component[name]
    return value ~= nil and value >= 0 and value & 0xFFFF or nil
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
