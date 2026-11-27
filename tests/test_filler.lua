local LABEL = 4
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
local interfaces = require("tests/box_fixture")()
local C = require("src/game/capture")
require("tests/callback_stubs")()
local got, changed = {}, 0
C.onLine = function(line) got[#got + 1] = line end
C.onLineChanged = function() changed = changed + 1 end
-- The item box's filler, then its real line: the filler saved as shown, then replaced by the real line.
interfaces[1189] = { [3] = label("You have just been handed this item!", 0) }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#got == 1 and got[1].text == "You have just been handed this item!", "shown as the game shows it")
interfaces[1189] = { [3] = label("Xenia gives you an ornamental helmet.", 0) }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#got == 1 and changed == 1 and got[1].text == "Xenia gives you an ornamental helmet.",
    "replaced by the real line: " .. got[1].text)
interfaces[1189] = nil; for _ = 1, 10 do C.readBox(C.boxOnScreen()) C.onServerTick() end
-- The filler alone, continued: kept (it was all the box said); the next box is a line of its own.
interfaces[1189] = { [3] = label("You have just been handed this item!", 0) }; C.readBox(C.boxOnScreen()) C.onServerTick()
interfaces[1189] = nil; C.readBox(C.boxOnScreen()) C.onServerTick()
interfaces[1189] = { [3] = label("You feel lucky.", 0) }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#got == 3 and got[2].text == "You have just been handed this item!" and got[3].text == "You feel lucky.",
    "the filler kept when no real line followed in its box")
print("ok")
