local LABEL = 4
ui = { ComponentType = { LABEL = LABEL, MODEL = 5 }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
function ui.Interfaces:GetInterface(i) return interfaces[i] and {} or nil end
-- A box's outer component (0) sits in the game's chat area (interface 1477), as boxes on screen do.
function ui.Interfaces:GetComponent(i, s)
    local control = interfaces[i] and interfaces[i][s] or nil
    if control == nil and s == 0 and interfaces[i] then control = { interfaceID = i, parent = { interfaceID = 1477 } } end
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local got = {}
C.onLine = function(line) got[#got + 1] = line.text end
assert(C.pollFast(false) == false, "no dialogue: no reads per frame")
-- A box on screen: read every frame. It shows placeholders for a few frames, then its text.
interfaces[1184] = { [4] = label("Name", 0), [10] = label("", 20) }
for _ = 1, 3 do assert(C.pollFast(true) == true) end
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Hello!", 20) }
assert(C.pollFast(true) == true)
assert(got[1] == "Hello!", "captured between server ticks")
for _ = 1, 100 do assert(C.pollFast(true) == true, "every frame while the box is up") end
-- Gone: read for 30 more frames (for a box coming next), then it stops.
interfaces = {}
local frames = 0
while C.pollFast(false) do frames = frames + 1 end
assert(frames == 30, "30 frames after the box went, then it stops: " .. frames)
-- A server tick doesn't read the boxes: only frames do.
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Again!", 20) }
local before = #got
C.poll()
assert(#got == before, "a server tick: nothing read")
-- A box a frame's read found (Capture.dialogueShowing) is read every frame, even if the per-frame check misses it.
assert(C.pollFast(true) == true and got[#got] == "Again!", "read on a frame")
for _ = 1, 100 do assert(C.pollFast(false) == true, "dialogue found by a read") end
-- Fast reads don't move the conversation's timing: only server ticks do, and only with no box up.
interfaces = {}
for _ = 1, 40 do C.pollFast(false) end
assert(C.inConversation() == true, "fast reads don't end the conversation")
C.poll() C.poll()
assert(C.inConversation() == false, "two quiet server ticks do")
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Still here.", 20) }
C.pollFast(true)
for _ = 1, 10 do C.poll() end
assert(C.inConversation() == true, "a box up: the ticks don't end it")
-- "Dialogue boxes" turned off with a box showing: one read more lets it go, then nothing is read.
C.enabled = false
assert(C.pollFast(true) == true and C.dialogueShowing == false, "let go of")
assert(C.pollFast(true) == false, "then nothing read")
C.enabled = true
print("ok")
