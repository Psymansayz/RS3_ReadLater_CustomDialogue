local LABEL = 4
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
local interfaces = {}
require("tests/box_fixture")({ boxes = function() return interfaces end, noDynamic = true })
local C = require("src/game/capture")
require("tests/callback_stubs")()
local BoxState = require("src/game/box_state")
local got = {}
C.onLine = function(line) got[#got + 1] = line.text end

-- A frame and a server tick as main.lua runs them (Capture.onFrame: the look, counted, only when BoxState allows it,
-- then the read).
local looks = 0
local look = C.boxOnScreen
C.boxOnScreen = function()
    looks = looks + 1
    return look()
end
-- A read of the boxes is counted by its start.
local started = 0
local DialogueHeads = require("src/game/dialogue_heads")
local beginFrame = DialogueHeads.beginFrame
DialogueHeads.beginFrame = function() started = started + 1 beginFrame() end
local function frame()
    local before = started
    C.onFrame(0.016)
    return started > before
end
local function tick() BoxState.serverTick() C.onServerTick() end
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
C.onServerTick()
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
C.onServerTick() C.onServerTick()
assert(C.inConversation() == false, "two quiet server ticks do")
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Still here.", 20) }
tick()
frames(1)
for _ = 1, 10 do C.onServerTick() end
assert(C.inConversation() == true, "a box up: the ticks don't end it")
-- "Dialogue boxes" turned off with a box showing: one read more lets it go, then nothing is read.
require("src/data/settings").values.readDialogueBoxes = false
assert(frames(1) == 1 and C.dialogueShowing == false, "let go of")
assert(frames(10) == 0, "then nothing read")
require("src/data/settings").values.readDialogueBoxes = true
print("ok")
