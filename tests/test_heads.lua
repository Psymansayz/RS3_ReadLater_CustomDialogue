-- Capture: heads per box (several in CHAT_V2_PAIR), unnamed pair lines named from them, colours kept.
local LABEL, MODEL = 4, 5
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
local function model(t, id1, anim) return { type = MODEL, visibleGlobal = true, modelType = t, modelID1 = id1, animID = anim,
  viewDistance = 2150, xyGlobal = { x = 0, y = 0 }, IterateDynamicComponents = function() end } end
-- (the NPCs' names in the game's data: read only for the pair box, which never shows a name)
local names = { [100] = "Snotgut", [200] = "Scrambles", [19785] = "Elen", [300] = "null" }
config = { NPC = { FromID = function(i) return { name = names[i] } end } }
local interfaces = {}
require("tests/box_fixture")({ boxes = function() return interfaces end, player = "Mage Lady" })
local C = require("src/game/capture")
require("tests/callback_stubs")()
local got = {}
C.onLine = function(line) got[#got + 1] = line end
-- (the heads last told, and from the last test on, each telling)
local heads, told = {}, nil
C.onHeadsChanged = function(newHeads, showing)
  heads = newHeads
  if told then told[#told + 1] = { heads = newHeads, showing = showing } end
end

interfaces[1184] = { [4] = label("Elen", 0), [8] = model(2, 19785, 9848), [10] = label("Bring me <col=ff0000>three</col> bones.", 20) }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#heads.npc == 1 and heads.npc[1].modelID == 19785 and heads.player == nil, "one NPC head")
assert(heads.npc[1].speaker == nil, "no name from the model")
assert(got[1].speaker == "Elen" and got[1].text == "Bring me three bones."
    and got[1].markup == "Bring me <col=ff0000>three</col> bones.", "colour kept as markup")

-- CHAT_V2_PAIR: its title always empty in game, so its two speakers are named from its heads.
interfaces = { [1187] = { [4] = label("", 0), [8] = model(2, 100, 1), [13] = model(2, 200, 2), [15] = label("Yes!", 20) } }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#heads.npc == 1 and heads.npc[1].modelID == 100, "first NPC: the NPC panel")
assert(#heads.player == 1 and heads.player[1].modelID == 200, "second NPC: the player's panel")
local yes = got[#got]
assert(yes.text == "Yes!" and yes.role == "npc" and yes.speaker == "Snotgut and Scrambles", "named from the heads: " .. tostring(yes.speaker))
assert(yes.markup == nil, "no colour: no markup")
assert(yes.speakers and #yes.speakers == 2 and yes.speakers[1].name == "Snotgut" and yes.speakers[2].name == "Scrambles"
    and not yes.speakers[1].player, "each speaker named, in order, for their own colours")
-- Its text up before its heads: taken at once, unnamed, and named in place once they show (never taken twice).
local count, changed = #got, 0
C.onLineChanged = function() changed = changed + 1 end
interfaces = { [1187] = { [4] = label("", 0), [15] = label("Wait!", 20) } }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#got == count + 1 and got[#got].text == "Wait!" and got[#got].speaker == "" and got[#got].role == "npc",
    "taken at once, unnamed")
interfaces[1187][8] = model(2, 100, 1); C.readBox(C.boxOnScreen()) C.onServerTick()
interfaces[1187][13] = model(2, 200, 2); C.readBox(C.boxOnScreen()) C.onServerTick()
local wait = got[#got]
assert(#got == count + 1 and changed == 2 and wait.speaker == "Snotgut and Scrambles" and #wait.speakers == 2,
    "named in place as each head shows: " .. tostring(wait.speaker))
interfaces[1187][8], interfaces[1187][13] = nil, nil; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#got == count + 1 and wait.speaker == "Snotgut and Scrambles", "its heads gone: still named")
-- The same words again after a blank: a new line.
interfaces[1187][15] = label("", 20); C.readBox(C.boxOnScreen()) C.onServerTick()
interfaces[1187][15] = label("Wait!", 20); interfaces[1187][8] = model(2, 100, 1); C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#got == count + 2 and got[#got].speaker == "Snotgut", "said again: taken again")
-- One NPC's data name is "null": that one goes unnamed.
interfaces = { [1187] = { [4] = label("", 0), [8] = model(2, 300, 1), [13] = model(2, 200, 2), [15] = label("No!", 20) } }; C.readBox(C.boxOnScreen()) C.onServerTick()
local no = got[#got]
assert(no.speaker == "Scrambles" and no.role == "npc" and no.speakers == nil, "only the named one: " .. tostring(no.speaker))
-- An NPC and the player: each head by its type; the player's name told by the name.
interfaces = { [1187] = { [4] = label("", 0), [8] = model(2, 100, 1), [13] = model(3, 8, 2), [15] = label("Go!", 20) } }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#heads.npc == 1 and heads.npc[1].modelID == 100 and #heads.player == 1 and heads.player[1].modelID == -1, "by type")
local go = got[#got]
assert(go.speaker == "Snotgut and Mage Lady" and go.speakers and go.speakers[2].player, "the player among them: " .. tostring(go.speaker))
-- Every head "null": no name at all.
interfaces = { [1187] = { [4] = label("", 0), [8] = model(2, 300, 1), [15] = label("Hm.", 20) } }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(got[#got].speaker == "", "no name")
-- Any other box never takes a name from its heads: a speech box with an empty title stays unnamed.
interfaces = { [1184] = { [4] = label("", 0), [8] = model(2, 100, 1), [10] = label("Hmm.", 20) } }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(got[#got].speaker == "" and got[#got].text == "Hmm.", "not from the head: " .. tostring(got[#got].speaker))

-- The heads told (Capture.onHeadsChanged) after a read only when they, or whether dialogue shows, changed.
told = {}
interfaces = { [1191] = { [4] = label("Mage Lady", 0), [8] = model(3, 8, 37930), [10] = label("Hi.", 20) } }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#heads.player == 1 and heads.npc == nil, "your head")
assert(#told == 1 and told[1].heads == heads and told[1].showing == true, "the new heads told")
C.readBox(C.boxOnScreen())
assert(#told == 1, "the same heads: not told again")
-- The box gone: not told, since the heads clear with the box a moment later; the same heads in the next box are told.
interfaces = {}; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#told == 1, "the box gone: not told")
interfaces = { [1191] = { [4] = label("Mage Lady", 0), [8] = model(3, 8, 37930), [10] = label("Hi.", 20) } }; C.readBox(C.boxOnScreen()) C.onServerTick()
assert(#told == 2 and told[2].showing == true and #told[2].heads.player == 1, "the next box's heads told")
print("ok")
