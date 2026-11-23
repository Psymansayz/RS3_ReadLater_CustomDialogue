-- Looks up the game's ids by the names of its constants, so nothing depends on numbers that can change between game
-- builds. A name the game doesn't know gives nil, and debug builds keep a list of such names for the log.

local GameIDs = {}

GameIDs.unknown = nil -- the names the game didn't know, collected only in debug builds

-- Looks up one name, noting it as unknown unless it is optional.
local function known(names, name, optional)
    local value = names[name]
    if value ~= nil and value >= 0 then return value end
    if not optional and GameIDs.unknown ~= nil then GameIDs.unknown[#GameIDs.unknown + 1] = name end
    return nil
end

function GameIDs.interface(name)
    return known(id.Interface, name)
end

-- A player variable's id, as variable change events report it.
function GameIDs.variable(name)
    return known(id.VarPlayer, name)
end

-- A player variable's current value, or nil if the game doesn't know it.
function GameIDs.playerValue(name)
    local variable = var.VarPlayer[name]
    return variable and variable.value
end

function GameIDs.sprite(name)
    return known(id.Sprite, name)
end

-- A component's id, which combines its interface and its place within it.
function GameIDs.component(name, optional)
    return known(id.Component, name, optional)
end

-- A component's id within its own interface.
function GameIDs.staticID(name, optional)
    local value = GameIDs.component(name, optional)
    return value ~= nil and value & 0xFFFF or nil
end

-- The ids of a box's numbered parts that the game knows, along with how many it knows.
function GameIDs.numberedStatics(prefix, suffix, count)
    local statics, found = {}, 0
    for number = 1, count do
        statics[number] = GameIDs.staticID(prefix .. number .. suffix, true)
        if statics[number] ~= nil then found = found + 1 end
    end
    return statics, found
end

-- Keeps only the specs whose interface the game knows, giving each its interface id.
function GameIDs.withInterfaces(specs)
    local found = {}
    for _, spec in ipairs(specs) do
        spec.interfaceID = GameIDs.interface(spec.name)
        if spec.interfaceID ~= nil then found[#found + 1] = spec end
    end
    return found
end

return GameIDs
