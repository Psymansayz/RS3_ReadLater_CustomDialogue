-- The capture and chatbox tests' shared stand-in for the game's interfaces: ui.Interfaces' GetInterface and
-- GetComponent answering from `interfaces` (interface id -> static id -> component), with a box's outer part
-- (0) made when the test gives none: in the game's chat area (interface 1477), shown while any of its parts is,
-- as boxes on screen are. Also id.Interface, id.Component, id.VarPlayer (and the game's names for them:
-- tests/interface_names), ui.ComponentType and, given a name, Player.
-- Usage: local interfaces = require("tests/box_fixture")({ player = "Hero" })
-- Options:
--   boxes()          the test's own `interfaces`, for a test that replaces the table (interfaces = {})
--   player           the player's name (no Player without it)
--   outer(i, parts)  the outer part of a box the test gave no part 0 (default: as above)
--   onRead(i, s)     told of each component read
--   noDynamic        components left without IterateDynamicComponents (default: a no-op one added, as the
--                    game's components have the method, unless a test gives some)
return function(o)
    o = o or {}
    ui = { ComponentType = { LABEL = 4, MODEL = 5 }, Interfaces = {} }
    local own = {}
    local boxes = o.boxes or function() return own end
    function ui.Interfaces:GetInterface(i)
        return boxes()[i] and { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } or nil
    end
    -- (a box shows while any of its parts does)
    local function anyShown(parts)
        for _, part in pairs(parts) do
            if part.visibleGlobal == true then return true end
        end
        return false
    end
    local outer = o.outer or function(i, parts)
        return { interfaceID = i, parent = { interfaceID = 1477 }, visibleGlobal = anyShown(parts),
            width = 506, height = 130 }
    end
    function ui.Interfaces:GetComponent(i, s)
        if s == nil then return { width = 1920, height = 1080 } end -- the game area (by its combined id)
        if o.onRead then o.onRead(i, s) end
        local interfaces = boxes()
        local control = interfaces[i] and interfaces[i][s] or nil
        if control == nil and s == 0 and interfaces[i] then control = outer(i, interfaces[i]) end
        if not o.noDynamic and control ~= nil and control.IterateDynamicComponents == nil then
            control.IterateDynamicComponents = function() end
        end
        return control
    end
    id = { Interface = setmetatable({}, { __index = function() return nil end,
        __pairs = function() return next, {}, nil end }) }
    if o.player or Player == nil then
        Player = { GetEntity = function() return { displayName = o.player or "" } end }
    end
    id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
    id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
    require("tests/interface_names") -- (the game's interface ids by name)
    return own
end
