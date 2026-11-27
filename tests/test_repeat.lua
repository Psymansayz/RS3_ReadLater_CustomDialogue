local LABEL = 4
local function label(text, y, visible)
  return { type = LABEL, visibleGlobal = visible ~= false, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end }
end
local interfaces = require("tests/box_fixture")({ player = "Mage\194\160Lady", noDynamic = true })
local C = require("src/game/capture")
require("tests/callback_stubs")()
local got = {}
C.onLine = function(line, startNew) got[#got + 1] = line; print(line.role, line.speaker, line.text, startNew) end
local function talk()
  interfaces[1191] = { [4] = label("Name", 0), [10] = label("", 20) } C.readBox(C.boxOnScreen()) C.onServerTick()
  interfaces[1191] = { [4] = label("Mage\194\160Lady", 0), [10] = label("Hi there.", 20) } C.readBox(C.boxOnScreen()) C.onServerTick() C.readBox(C.boxOnScreen()) C.onServerTick()
  interfaces[1184] = { [4] = label("Name", 0), [10] = label("", 20) } C.readBox(C.boxOnScreen()) C.onServerTick()
  interfaces[1184] = { [4] = label("Grand Exchange clerk", 0), [10] = label("Good day to you, madam. How can I help?", 20) } C.readBox(C.boxOnScreen()) C.onServerTick()
  -- conversation over, but both interfaces stay loaded and hidden
  interfaces[1191] = { [4] = label("Mage\194\160Lady", 0, false), [10] = label("Hi there.", 20, false) }
  interfaces[1184] = { [4] = label("Grand Exchange clerk", 0, false), [10] = label("Good day to you, madam. How can I help?", 20, false) }
  for _ = 1, 10 do C.readBox(C.boxOnScreen()) C.onServerTick() end
end
talk() talk()
assert(#got == 4, "expected 4 lines, got " .. #got)
assert(got[1].role == "player" and got[3].role == "player")
print("ok")
