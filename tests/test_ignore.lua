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
Player = { GetEntity = function() return { displayName = "Hero" } end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
C.enabled.messages = false
local got = {}
C.onLine = function(line, startNew) got[#got + 1] = (startNew and "NEW " or "") .. line.text end
local function close() interfaces = {}; for _ = 1, 10 do C.poll() end end
interfaces[1189] = { [3] = label("You find a coin.", 0) }; C.poll(); close()          -- alone: ignored
interfaces[1184] = { [4] = label("Xenia", 0), [10] = label("Take this.", 20) }; C.poll(); interfaces[1184] = nil
interfaces[1189] = { [3] = label("Xenia gives you a lamp.", 0) }; C.poll(); close()   -- in a conversation: kept
print(table.concat(got, " | "))
assert(#got == 2 and got[1] == "NEW Take this." and got[2] == "Xenia gives you a lamp.")
print("ok")
