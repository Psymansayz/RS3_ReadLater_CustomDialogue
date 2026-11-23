local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y, visible)
  return { type = LABEL, visibleGlobal = visible ~= false, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end }
end
function ui.Interfaces:GetInterface(i)
    return interfaces[i] and { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } or nil
end
-- A box's outer component (0) sits in the game's chat area (interface 1477), as boxes on screen do.
-- (a box shows while any of its parts does)
local function anyShown(parts)
    for _, part in pairs(parts) do
        if part.visibleGlobal == true then return true end
    end
    return false
end
function ui.Interfaces:GetComponent(i, s)
    if s == nil then return { width = 1920, height = 1080 } end -- the game area (by its combined id)
    local control = interfaces[i] and interfaces[i][s] or nil
    if control == nil and s == 0 and interfaces[i] then
        control = { interfaceID = i, parent = { interfaceID = 1477 }, visibleGlobal = anyShown(interfaces[i]),
            width = 506, height = 130 }
    end
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
Player = { GetEntity = function() return { displayName = "Mage\194\160Lady" } end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local got = {}
C.onLine = function(line, startNew) got[#got + 1] = line; print(line.role, line.speaker, line.text, startNew) end
local function talk()
  interfaces[1191] = { [4] = label("Name", 0), [10] = label("", 20) } C.pollFast(C.boxOnScreen()) C.poll()
  interfaces[1191] = { [4] = label("Mage\194\160Lady", 0), [10] = label("Hi there.", 20) } C.pollFast(C.boxOnScreen()) C.poll() C.pollFast(C.boxOnScreen()) C.poll()
  interfaces[1184] = { [4] = label("Name", 0), [10] = label("", 20) } C.pollFast(C.boxOnScreen()) C.poll()
  interfaces[1184] = { [4] = label("Grand Exchange clerk", 0), [10] = label("Good day to you, madam. How can I help?", 20) } C.pollFast(C.boxOnScreen()) C.poll()
  -- conversation over, but both interfaces stay loaded and hidden
  interfaces[1191] = { [4] = label("Mage\194\160Lady", 0, false), [10] = label("Hi there.", 20, false) }
  interfaces[1184] = { [4] = label("Grand Exchange clerk", 0, false), [10] = label("Good day to you, madam. How can I help?", 20, false) }
  for _ = 1, 10 do C.pollFast(C.boxOnScreen()) C.poll() end
end
talk() talk()
assert(#got == 4, "expected 4 lines, got " .. #got)
assert(got[1].role == "player" and got[3].role == "player")
print("ok")
