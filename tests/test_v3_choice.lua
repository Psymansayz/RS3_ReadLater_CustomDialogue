-- The full-screen options box (CHAT_V3_CHOICE 387) stays shown all through a full-screen conversation
-- with just its prompt and the player's name: that isn't an options box until it has options.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y, s, children)
  return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, height = 20, width = 400,
    interfaceID = 387, staticID = s,
    IterateDynamicComponents = function(_, fn) for _, c in ipairs(children or {}) do if fn(c) then break end end end }
end
local function layer(s, children)
  local l = label(nil, 0, s, children)
  l.type = 20
  return l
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
id = { Component = {}, Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
Player = { GetEntity = function() return { displayName = "Mage Lady" } end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local lines = {}
C.onLine = function(line) lines[#lines + 1] = line end
C.enabled = true

-- Shown, but only the prompt and the name: not open, nothing captured.
interfaces[387] = { [8] = label("Choose an option . . .", 741, 8), [19] = label("Mage Lady", 711, 19), [22] = layer(22, {}) }
C.pollFast(C.boxOnScreen()) C.poll()
assert(#lines == 0, "no options: nothing captured (got " .. #lines .. ")")
assert(not C.dialogueShowing, "and no dialogue showing")

-- Its options come: an options line, without the generic prompt as its text.
local opts = { "Can we try out that testing dummy again?", "How's the guild coming along these days?", "So what's new around here?" }
local children = {}
for n, text in ipairs(opts) do
  children[#children + 1] = label(n .. ".", 500 + n * 65, 22)
  children[#children + 1] = label(text, 500 + n * 65, 22)
end
interfaces[387][22] = layer(22, children)
C.pollFast(C.boxOnScreen()) C.poll()
assert(#lines == 1 and lines[1].role == "choice", "an options line")
assert(#lines[1].options == 3 and lines[1].options[1] == opts[1] and lines[1].options[3] == opts[3],
  "the three options: " .. table.concat(lines[1].options, " | "))
assert(lines[1].text == "", "the generic prompt left out: '" .. tostring(lines[1].text) .. "'")
assert(C.dialogueShowing, "showing")
print("ok")
-- The game's setting itself: bit 23 of OPTION_TOGGLE3 (as seen in game: 8397073 on, 8465 off).
local DialogueStyle = require("src/game/dialogue_style")
var = { VarPlayer = { OPTION_TOGGLE3 = { value = 8397073 } } }
assert(DialogueStyle.fullScreen() == true, "on")
var.VarPlayer.OPTION_TOGGLE3.value = 8465
assert(DialogueStyle.fullScreen() == false, "off")
var.VarPlayer.OPTION_TOGGLE3.value = nil
assert(DialogueStyle.fullScreen() == nil, "not transmitted yet: nil")
print("ok setting")
