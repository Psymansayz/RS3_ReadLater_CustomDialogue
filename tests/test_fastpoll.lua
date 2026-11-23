local LABEL = 4
ui = { ComponentType = { LABEL = LABEL, MODEL = 5 }, Interfaces = {} }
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
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local BoxState = require("src/game/box_state")
local got = {}
C.onLine = function(line) got[#got + 1] = line.text end

-- A frame and a server tick as main.lua runs them: the look (counted) only when BoxState allows it, then the read.
local looks = 0
local function frame()
    BoxState.newFrame()
    local onScreen = nil
    if BoxState.lookNow() then
        looks = looks + 1
        onScreen = C.enabled and C.boxOnScreen() or nil
    end
    BoxState.update(onScreen, 0.016)
    return C.pollFast(BoxState.onScreen)
end
local function tick() BoxState.serverTick() C.poll() end
local function frames(count)
    local reads = 0
    for _ = 1, count do if frame() then reads = reads + 1 end end
    return reads
end

-- No box, no server tick: not even looked for.
assert(frames(100) == 0 and looks == 0, "no dialogue: nothing looked at or read")
-- A server tick: looked for in the 8 frames after it only.
tick()
assert(frames(20) == 0 and looks == 8, "looked for in 8 frames after a tick: " .. looks)
-- A box shown between ticks waits for the next (the game shows its boxes on a tick, seen in game).
interfaces[1184] = { [4] = label("Name", 0), [10] = label("", 20) }
looks = 0
assert(frames(20) == 0 and looks == 0, "not looked for between ticks")
tick()
-- On screen: looked at and read every frame. It shows placeholders for a few frames, then its text.
assert(frames(3) == 3 and BoxState.onScreen == 1184, "found on the frame after the tick, and read")
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Hello!", 20) }
assert(frames(1) == 1 and got[1] == "Hello!", "captured between server ticks")
looks = 0
assert(frames(100) == 100 and looks == 100, "every frame while the box is up")
-- A server tick doesn't read the boxes: only frames do.
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Again!", 20) }
C.poll()
assert(#got == 1, "a server tick: nothing read")
assert(frames(1) == 1 and got[2] == "Again!", "read on the next frame")
-- Only the box on screen is read: another left loaded and showing text isn't.
interfaces[1191] = { [4] = label("Hero", 0), [10] = label("Not read.", 20) }
frames(5)
assert(#got == 2, "only the box on screen read")
interfaces[1191] = nil
-- Gone: read once more to let go of it, then nothing is looked at or read until the next tick.
interfaces = {}
assert(frames(1) == 1 and not C.dialogueShowing, "let go of on the frame it went")
looks = 0
assert(frames(100) == 0 and looks == 0, "then nothing")
-- Fast reads don't move the conversation's timing: only server ticks do, and only with no box up.
assert(C.inConversation() == true, "fast reads don't end the conversation")
C.poll() C.poll()
assert(C.inConversation() == false, "two quiet server ticks do")
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Still here.", 20) }
tick()
frames(1)
for _ = 1, 10 do C.poll() end
assert(C.inConversation() == true, "a box up: the ticks don't end it")
-- "Dialogue boxes" turned off with a box showing: one read more lets it go, then nothing is read.
C.enabled = false
assert(frames(1) == 1 and C.dialogueShowing == false, "let go of")
assert(frames(10) == 0, "then nothing read")
C.enabled = true
print("ok")
