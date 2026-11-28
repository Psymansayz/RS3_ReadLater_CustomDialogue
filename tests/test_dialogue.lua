-- Mock: CHAT_V2_LEFT (known layout) and CHAT_V3 (generic), plus a CHAT_V3_OVERLAY that stays loaded but empty.
local LABEL = 4
local function label(text, x, y)
  return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = x, y = y },
    IterateDynamicComponents = function() end }
end
local interfaces = require("tests/box_fixture")({ player = "Hero" })
local C = require("src/game/capture")
require("tests/callback_stubs")()
require("src/dev").log, require("src/dev").capture = print, require("src/debug/capture_debug") -- (its debug log)
local got = {}
C.onLine = function(line, startNew) got[#got + 1] = line; print(("%s | %s | %s | new=%s"):format(line.role, line.speaker, line.text, tostring(startNew))) end

interfaces[1184] = { [4] = label("Bob", 10, 10), [10] = label("Hello <br>there.", 10, 30) }
-- (the overlay reports itself shown, at 0x0, as boxes left loaded can: seen in game)
interfaces[416] = { [0] = { interfaceID = 416, parent = { interfaceID = 1477 }, visibleGlobal = true, width = 0, height = 0 },
  [2] = { type = 99, visibleGlobal = true, width = 0, height = 0, IterateDynamicComponents = function() end } }
C.readBox(C.boxOnScreen()) C.onServerTick()
-- Between lines the text part hides; some of the game's components have no IterateDynamicComponents at all
-- (false here: GetComponent above would add one). The read must not fail, and the next line is read.
interfaces[1184][10] = { type = LABEL, visibleGlobal = false, IterateDynamicComponents = false }
C.readBox(C.boxOnScreen()) C.onServerTick()
interfaces[1184][10] = label("Bye.", 10, 30)
C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#got == 2 and got[2].text == "Bye.", "the line after a hidden text part is read")
interfaces[1184] = nil
interfaces[327] = { [7] = label("Hero", 10, 10), [12] = label("Hi Bob.", 10, 30), [20] = label("Click here to continue", 10, 60) }
C.readBox(C.boxOnScreen()) C.onServerTick(); C.readBox(C.boxOnScreen()) C.onServerTick()
interfaces[327] = { [12] = label("A strange wind blows.", 10, 30) }
C.readBox(C.boxOnScreen()) C.onServerTick()
interfaces[327] = nil
for _ = 1, 10 do C.readBox(C.boxOnScreen()) C.onServerTick() end -- the empty overlay must not keep the conversation open
interfaces[387] = { [8] = label("Select an Option", 10, 0), [5] = label("1.", 0, 20), [6] = label("Yes", 10, 20), [10] = label("No", 10, 40) } -- (8: its prompt)
C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#got == 5, "expected 5 lines, got " .. #got)
assert(got[3].role == "player" and got[4].role == "narration" and got[5].role == "options" and #got[5].options == 2)
print("ok")
