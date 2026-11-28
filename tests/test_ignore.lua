local LABEL = 4
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
local interfaces = {}
require("tests/box_fixture")({ boxes = function() return interfaces end, player = "Hero" })
local C = require("src/game/capture")
require("tests/callback_stubs")()
-- The box on screen as main.lua looks for it: not with the boxes not read.
local function look() return require("src/data/settings").values.readDialogueBoxes and C.boxOnScreen() or nil end
local got = {}
C.onLine = function(line, startNew) got[#got + 1] = (startNew and "NEW " or "") .. line.text end
local function close() interfaces = {}; for _ = 1, 10 do C.readBox(look()) C.onServerTick() end end
interfaces[1189] = { [3] = label("You find a coin.", 0) }; C.readBox(look()) C.onServerTick(); close()          -- alone: its own
interfaces[1184] = { [4] = label("Xenia", 0), [10] = label("Take this.", 20) }; C.readBox(look()) C.onServerTick(); interfaces[1184] = nil
interfaces[1189] = { [3] = label("Xenia gives you a lamp.", 0) }; C.readBox(look()) C.onServerTick(); close()   -- in a conversation: kept
print(table.concat(got, " | "))
assert(#got == 3 and got[1] == "NEW You find a coin." and got[2] == "NEW Take this."
    and got[3] == "Xenia gives you a lamp.", "always captured (the Dialogue tab filters what it shows)")

-- The dialogue boxes not read ("Dialogue boxes" off): turned off mid-conversation, what was read is let go of and
-- the conversation ends as if the box had gone; nothing is read from then on.
interfaces[1184] = { [4] = label("Xenia", 0), [10] = label("Hello again.", 20) }; C.readBox(look()) C.onServerTick()
assert(#got == 4 and C.inConversation(), "read")
require("src/data/settings").values.readDialogueBoxes = false
local reads, starts = 0, 0
local DialogueHeads = require("src/game/dialogue_heads")
local beginFrame = DialogueHeads.beginFrame
DialogueHeads.beginFrame = function() starts = starts + 1 beginFrame() end -- (each read of the boxes starts with it)
local get = ui.Interfaces.GetComponent
ui.Interfaces.GetComponent = function(self, i, s) reads = reads + 1 return get(self, i, s) end
for _ = 1, 10 do C.readBox(look()) C.onServerTick() end
assert(not C.inConversation() and not C.dialogueShowing, "the conversation over")
assert(#got == 4 and reads == 0, "nothing read: " .. reads)
C.readBox(look())
assert(starts == 1, "no reads per frame either: " .. starts) -- (only the one that let go of the box)
interfaces[1184][10] = label("Something new.", 20); C.readBox(look()) C.onServerTick()
assert(#got == 4 and reads == 0, "still nothing read")
ui.Interfaces.GetComponent = get
require("src/data/settings").values.readDialogueBoxes = true
C.readBox(look()) C.onServerTick()
assert(#got == 5 and got[5] == "NEW Something new.", "read again once turned back on")
print("ok")
