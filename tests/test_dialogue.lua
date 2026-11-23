-- Mock: CHAT_V2_LEFT (known layout) and CHAT_V3 (generic), plus a CHAT_V3_OVERLAY that stays loaded but empty.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, x, y)
  return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = x, y = y },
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
Player = { GetEntity = function() return { displayName = "Hero" } end }

id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
C.debug = require("src/debug/capture_debug") -- (its debug log)
local got = {}
C.onLine = function(line, startNew) got[#got + 1] = line; print(("%s | %s | %s | new=%s"):format(line.role, line.speaker, line.text, tostring(startNew))) end

interfaces[1184] = { [4] = label("Bob", 10, 10), [10] = label("Hello <br>there.", 10, 30) }
-- (the overlay reports itself shown, at 0x0, as boxes left loaded can: seen in game)
interfaces[416] = { [0] = { interfaceID = 416, parent = { interfaceID = 1477 }, visibleGlobal = true, width = 0, height = 0 },
  [2] = { type = 99, visibleGlobal = true, width = 0, height = 0, IterateDynamicComponents = function() end } }
C.pollFast(C.boxOnScreen()) C.poll()
-- Between lines the text part hides; some of the game's components have no IterateDynamicComponents at all
-- (false here: GetComponent above would add one). The read must not fail, and the next line is read.
interfaces[1184][10] = { type = LABEL, visibleGlobal = false, IterateDynamicComponents = false }
C.pollFast(C.boxOnScreen()) C.poll()
interfaces[1184][10] = label("Bye.", 10, 30)
C.pollFast(C.boxOnScreen()) C.poll()
assert(#got == 2 and got[2].text == "Bye.", "the line after a hidden text part is read")
interfaces[1184] = nil
interfaces[327] = { [7] = label("Hero", 10, 10), [12] = label("Hi Bob.", 10, 30), [20] = label("Click here to continue", 10, 60) }
C.pollFast(C.boxOnScreen()) C.poll(); C.pollFast(C.boxOnScreen()) C.poll()
interfaces[327] = { [12] = label("A strange wind blows.", 10, 30) }
C.pollFast(C.boxOnScreen()) C.poll()
interfaces[327] = nil
for _ = 1, 10 do C.pollFast(C.boxOnScreen()) C.poll() end -- the empty overlay must not keep the conversation open
interfaces[387] = { [8] = label("Select an Option", 10, 0), [5] = label("1.", 0, 20), [6] = label("Yes", 10, 20), [10] = label("No", 10, 40) } -- (8: its prompt)
C.pollFast(C.boxOnScreen()) C.poll()
assert(#got == 5, "expected 5 lines, got " .. #got)
assert(got[3].role == "player" and got[4].role == "narration" and got[5].role == "choice" and #got[5].options == 2)
print("ok")
