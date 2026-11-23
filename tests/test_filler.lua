local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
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
local got, changed = {}, 0
C.onLine = function(line) got[#got + 1] = line end
C.onLineChanged = function() changed = changed + 1 end
-- The item box's filler, then its real line: the filler saved as shown, then replaced by the real line.
interfaces[1189] = { [3] = label("You have just been handed this item!", 0) }; C.pollFast(C.boxOnScreen()) C.poll()
assert(#got == 1 and got[1].text == "You have just been handed this item!", "shown as the game shows it")
interfaces[1189] = { [3] = label("Xenia gives you an ornamental helmet.", 0) }; C.pollFast(C.boxOnScreen()) C.poll()
assert(#got == 1 and changed == 1 and got[1].text == "Xenia gives you an ornamental helmet.",
    "replaced by the real line: " .. got[1].text)
interfaces[1189] = nil; for _ = 1, 10 do C.pollFast(C.boxOnScreen()) C.poll() end
-- The filler alone, continued: kept (it was all the box said); the next box is a line of its own.
interfaces[1189] = { [3] = label("You have just been handed this item!", 0) }; C.pollFast(C.boxOnScreen()) C.poll()
interfaces[1189] = nil; C.pollFast(C.boxOnScreen()) C.poll()
interfaces[1189] = { [3] = label("You feel lucky.", 0) }; C.pollFast(C.boxOnScreen()) C.poll()
assert(#got == 3 and got[2].text == "You have just been handed this item!" and got[3].text == "You feel lucky.",
    "the filler kept when no real line followed in its box")
print("ok")
