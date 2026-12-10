local LABEL = 4
local function label(text, y, s)
  return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, height = 20, interfaceID = 1188, staticID = s,
    IterateDynamicComponents = function() end }
end
local interfaces = require("tests/box_fixture")({ player = "Mage Lady" })
local C = require("src/game/capture")
require("tests/callback_stubs")()
local lines, made = {}, 0
C.onLine = function(line) lines[#lines + 1] = line end
C.onLineChanged = function() made = made + 1 end
local function choice(opts)
  local t = { [3] = label("Select an Option", 0, 3) }
  for i, o in ipairs(opts) do t[4 + i * 2] = label(o, 20 * i, 4 + i * 2); t[5 + i * 2] = label(i .. ".", 20 * i, 5 + i * 2) end
  interfaces[1188] = t; C.readBox(C.boxOnScreen()) C.onServerTick()
end
local function close() interfaces[1188] = nil; C.readBox(C.boxOnScreen()) C.onServerTick() end
local B = require("src/game/option_buttons")
require("src/data/settings").values.dialogueMode = "reader"
choice({ "Who are you?", "Where am I?", "Bye" })
assert(#lines == 1, "captured once")
local t = interfaces[1188]
-- Scrolled: the buttons (and the labels in them) move about, out of order.
t[6].xyGlobal = { x = 0, y = 500 }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#lines == 1, "reordered: not again")
-- One scrolled out of view, hidden.
t[8].visibleGlobal = false; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#lines == 1, "one hidden: not again")
-- All hidden for a moment: still open.
for _, k in ipairs({ 6, 8, 10 }) do t[k].visibleGlobal = false end C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#lines == 1 and B.isOpenAndReplacing(lines[1]), "all hidden: still the same box")
for _, k in ipairs({ 6, 8, 10 }) do t[k].visibleGlobal = true end C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#lines == 1, "back: not again")
-- A different options box on the same interface still counts, read once the server tick that rebuilds it comes
-- (options taken already are read again only just after a tick).
choice({ "Tell me more", "Bye" })
assert(#lines == 1, "options taken: not read again away from a tick")
require("src/game/box_state").onServerTick()
C.readBox(C.boxOnScreen())
assert(#lines == 2, "a new box is captured")
close()
-- With the setting off, a reordered box is the game's own business, as before.
require("src/data/settings").values.dialogueMode = "native"
choice({ "A", "B" })
assert(#lines == 3)
print("ok")
