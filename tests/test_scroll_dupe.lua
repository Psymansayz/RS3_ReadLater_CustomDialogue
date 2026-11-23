local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y, s)
  return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, height = 20, interfaceID = 1188, staticID = s,
    IterateDynamicComponents = function() end }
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
    -- (no dynamic children unless a test gives some, as the game's components have the method)
    if control ~= nil and control.IterateDynamicComponents == nil then
        control.IterateDynamicComponents = function() end
    end
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
Player = { GetEntity = function() return { displayName = "Mage Lady" } end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local lines, made = {}, 0
C.onLine = function(line) lines[#lines + 1] = line end
C.onLineChanged = function() made = made + 1 end
local function choice(opts)
  local t = { [3] = label("Select an Option", 0, 3) }
  for i, o in ipairs(opts) do t[4 + i * 2] = label(o, 20 * i, 4 + i * 2); t[5 + i * 2] = label(i .. ".", 20 * i, 5 + i * 2) end
  interfaces[1188] = t; C.pollFast(C.boxOnScreen()) C.poll()
end
local function close() interfaces[1188] = nil; C.pollFast(C.boxOnScreen()) C.poll() end
local B = require("src/game/option_buttons")
B.enabled = true
choice({ "Who are you?", "Where am I?", "Bye" })
assert(#lines == 1, "captured once")
local t = interfaces[1188]
-- Scrolled: the buttons (and the labels in them) move about, out of order.
t[6].xyGlobal = { x = 0, y = 500 }; C.pollFast(C.boxOnScreen()) C.poll()
assert(#lines == 1, "reordered: not again")
-- One scrolled out of view, hidden.
t[8].visibleGlobal = false; C.pollFast(C.boxOnScreen()) C.poll()
assert(#lines == 1, "one hidden: not again")
-- All hidden for a moment: still open.
for _, k in ipairs({ 6, 8, 10 }) do t[k].visibleGlobal = false end C.pollFast(C.boxOnScreen()) C.poll()
assert(#lines == 1 and B.isOpen(lines[1]), "all hidden: still the same box")
for _, k in ipairs({ 6, 8, 10 }) do t[k].visibleGlobal = true end C.pollFast(C.boxOnScreen()) C.poll()
assert(#lines == 1, "back: not again")
-- A different options box on the same interface still counts.
choice({ "Tell me more", "Bye" })
assert(#lines == 2, "a new box is captured")
close()
-- With the setting off, a reordered box is the game's own business, as before.
B.enabled = false
choice({ "A", "B" })
assert(#lines == 3)
print("ok")
