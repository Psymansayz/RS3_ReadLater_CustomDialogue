local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
function ui.Interfaces:GetInterface(i) return interfaces[i] and {} or nil end
-- A box's outer component (0) sits in the game's chat area (interface 1477), as boxes on screen do.
function ui.Interfaces:GetComponent(i, s)
    local control = interfaces[i] and interfaces[i][s] or nil
    if control == nil and s == 0 and interfaces[i] then control = { interfaceID = i, parent = { interfaceID = 1477 } } end
    -- (no dynamic children unless a test gives some, as the game's components have the method)
    if control ~= nil and control.IterateDynamicComponents == nil then
        control.IterateDynamicComponents = function() end
    end
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local got = {}
C.onLine = function(line) got[#got + 1] = line.text end
interfaces[1189] = { [3] = label("You have just been handed this item!", 0) }; C.poll()
interfaces[1189] = { [3] = label("Xenia gives you an ornamental helmet.", 0) }; C.poll()
assert(#got == 1 and got[1] == "Xenia gives you an ornamental helmet.", table.concat(got, " | "))
print("ok")
