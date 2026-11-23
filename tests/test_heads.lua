-- Capture: heads per box (several in CHAT_V2_PAIR), unnamed pair lines named from them, colours kept.
local LABEL, MODEL = 4, 5
ui = { ComponentType = { LABEL = LABEL, MODEL = MODEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
local function model(t, id1, anim) return { type = MODEL, visibleGlobal = true, modelType = t, modelID1 = id1, animID = anim,
  viewDistance = 2150, xyGlobal = { x = 0, y = 0 }, IterateDynamicComponents = function() end } end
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
Player = { GetEntity = function() return { displayName = "Mage Lady" } end }
-- (the NPCs' names in the game's data: read only for the pair box, which never shows a name)
local names = { [100] = "Snotgut", [200] = "Scrambles", [19785] = "Elen", [300] = "null" }
config = { NPC = { FromID = function(i) return { name = names[i] } end } }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local got = {}
C.onLine = function(line) got[#got + 1] = line end

interfaces[1184] = { [4] = label("Elen", 0), [8] = model(2, 19785, 9848), [10] = label("Bring me <col=ff0000>three</col> bones.", 20) }; C.pollFast(C.boxOnScreen()) C.poll()
assert(#C.heads.npc == 1 and C.heads.npc[1].id == 19785 and C.heads.player == nil, "one NPC head")
assert(C.heads.npc[1].speaker == nil, "no name from the model")
assert(got[1].speaker == "Elen" and got[1].text == "Bring me three bones."
    and got[1].markup == "Bring me <col=ff0000>three</col> bones.", "colour kept as markup")

-- CHAT_V2_PAIR: its title always empty in game, so its two speakers are named from its heads.
interfaces = { [1187] = { [4] = label("", 0), [8] = model(2, 100, 1), [13] = model(2, 200, 2), [15] = label("Yes!", 20) } }; C.pollFast(C.boxOnScreen()) C.poll()
assert(#C.heads.npc == 1 and C.heads.npc[1].id == 100, "first NPC: the NPC panel")
assert(#C.heads.player == 1 and C.heads.player[1].id == 200, "second NPC: the player's panel")
local yes = got[#got]
assert(yes.text == "Yes!" and yes.role == "npc" and yes.speaker == "Snotgut and Scrambles", "named from the heads: " .. tostring(yes.speaker))
assert(yes.markup == nil, "no colour: no markup")
assert(yes.speakers and #yes.speakers == 2 and yes.speakers[1].name == "Snotgut" and yes.speakers[2].name == "Scrambles"
    and not yes.speakers[1].player, "each speaker named, in order, for their own colours")
-- Its text up before its heads: taken at once, unnamed, and named in place once they show (never taken twice).
local count, changed = #got, 0
C.onLineChanged = function() changed = changed + 1 end
interfaces = { [1187] = { [4] = label("", 0), [15] = label("Wait!", 20) } }; C.pollFast(C.boxOnScreen()) C.poll()
assert(#got == count + 1 and got[#got].text == "Wait!" and got[#got].speaker == "" and got[#got].role == "npc",
    "taken at once, unnamed")
interfaces[1187][8] = model(2, 100, 1); C.pollFast(C.boxOnScreen()) C.poll()
interfaces[1187][13] = model(2, 200, 2); C.pollFast(C.boxOnScreen()) C.poll()
local wait = got[#got]
assert(#got == count + 1 and changed == 2 and wait.speaker == "Snotgut and Scrambles" and #wait.speakers == 2,
    "named in place as each head shows: " .. tostring(wait.speaker))
interfaces[1187][8], interfaces[1187][13] = nil, nil; C.pollFast(C.boxOnScreen()) C.poll()
assert(#got == count + 1 and wait.speaker == "Snotgut and Scrambles", "its heads gone: still named")
-- The same words again after a blank: a new line.
interfaces[1187][15] = label("", 20); C.pollFast(C.boxOnScreen()) C.poll()
interfaces[1187][15] = label("Wait!", 20); interfaces[1187][8] = model(2, 100, 1); C.pollFast(C.boxOnScreen()) C.poll()
assert(#got == count + 2 and got[#got].speaker == "Snotgut", "said again: taken again")
-- One NPC's data name is "null": that one goes unnamed.
interfaces = { [1187] = { [4] = label("", 0), [8] = model(2, 300, 1), [13] = model(2, 200, 2), [15] = label("No!", 20) } }; C.pollFast(C.boxOnScreen()) C.poll()
local no = got[#got]
assert(no.speaker == "Scrambles" and no.role == "npc" and no.speakers == nil, "only the named one: " .. tostring(no.speaker))
-- An NPC and the player: each head by its type; the player's name told by the name.
interfaces = { [1187] = { [4] = label("", 0), [8] = model(2, 100, 1), [13] = model(3, 8, 2), [15] = label("Go!", 20) } }; C.pollFast(C.boxOnScreen()) C.poll()
assert(#C.heads.npc == 1 and C.heads.npc[1].id == 100 and #C.heads.player == 1 and C.heads.player[1].id == -1, "by type")
local go = got[#got]
assert(go.speaker == "Snotgut and Mage Lady" and go.speakers and go.speakers[2].player, "the player among them: " .. tostring(go.speaker))
-- Every head "null": no name at all.
interfaces = { [1187] = { [4] = label("", 0), [8] = model(2, 300, 1), [15] = label("Hm.", 20) } }; C.pollFast(C.boxOnScreen()) C.poll()
assert(got[#got].speaker == "", "no name")
-- Any other box never takes a name from its heads: a speech box with an empty title stays unnamed.
interfaces = { [1184] = { [4] = label("", 0), [8] = model(2, 100, 1), [10] = label("Hmm.", 20) } }; C.pollFast(C.boxOnScreen()) C.poll()
assert(got[#got].speaker == "" and got[#got].text == "Hmm.", "not from the head: " .. tostring(got[#got].speaker))

interfaces = { [1191] = { [4] = label("Mage Lady", 0), [8] = model(3, 8, 37930), [10] = label("Hi.", 20) } }; C.pollFast(C.boxOnScreen()) C.poll()
assert(#C.heads.player == 1 and C.heads.npc == nil, "your head")
interfaces = {}; C.pollFast(C.boxOnScreen()) C.poll()
assert(C.heads.npc == nil and C.heads.player == nil, "nobody talking")
print("ok")
