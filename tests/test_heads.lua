-- Capture: heads per box (several in CHAT_V2_PAIR), unnamed pair lines named from them, colours kept.
local LABEL, MODEL = 4, 5
ui = { ComponentType = { LABEL = LABEL, MODEL = MODEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
local function model(t, id1, anim) return { type = MODEL, visibleGlobal = true, modelType = t, modelID1 = id1, animID = anim,
  viewDistance = 2150, xyGlobal = { x = 0, y = 0 }, IterateDynamicComponents = function() end } end
function ui.Interfaces:GetInterface(i) return interfaces[i] and {} or nil end
-- A box's outer component (0) sits in the game's chat area (interface 1477), as boxes on screen do.
function ui.Interfaces:GetComponent(i, s)
    local control = interfaces[i] and interfaces[i][s] or nil
    if control == nil and s == 0 and interfaces[i] then control = { interfaceID = i, parent = { interfaceID = 1477 } } end
    -- (no dynamic children unless a test gives some, as the game's components have the method)
    if control ~= nil and control.IterateDynamicComponents == nil then
        control.IterateDynamicComponents = function() end
    end
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
Player = { GetEntity = function() return { displayName = "Mage Lady" } end }
local names = { [100] = "Snotgut", [200] = "Scrambles", [19785] = "Elen", [300] = "null" }
config = { NPC = { FromID = function(i) return { name = names[i] } end } }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local got = {}
C.onLine = function(line) got[#got + 1] = line end

interfaces[1184] = { [4] = label("Elen", 0), [8] = model(2, 19785, 9848), [10] = label("Bring me <col=ff0000>three</col> bones.", 20) }; C.poll()
assert(#C.heads.npc == 1 and C.heads.npc[1].speaker == "Elen" and C.heads.player == nil, "one NPC head")
assert(got[1].text == "Bring me three bones." and got[1].markup == "Bring me <col=ff0000>three</col> bones.", "colour kept as markup")

-- CHAT_V2_PAIR: no name, two heads, "Yes!" (generic layout)
interfaces = { [1187] = { [4] = label("Name", 0), [8] = model(2, 100, 1), [13] = model(2, 200, 2), [15] = label("Yes!", 20) } }; C.poll()
assert(#C.heads.npc == 1 and C.heads.npc[1].speaker == "Snotgut", "first NPC: the NPC panel")
assert(#C.heads.player == 1 and C.heads.player[1].speaker == "Scrambles", "second NPC: the player's panel")
local yes = got[#got]
assert(yes.text == "Yes!" and yes.role == "npc" and yes.speaker == "Snotgut and Scrambles", "named from the heads: " .. tostring(yes.speaker))
assert(yes.markup == nil, "no colour: no markup")

-- A pair where one NPC's data name is "null": that one goes unnamed.
interfaces = { [1187] = { [4] = label("Name", 0), [8] = model(2, 300, 1), [13] = model(2, 200, 2), [15] = label("No!", 20) } }; C.poll()
local no = got[#got]
assert(no.speaker == "Scrambles" and no.role == "npc", "only the named one: " .. tostring(no.speaker))
assert(C.heads.npc[1].speaker == nil and C.heads.player[1].speaker == "Scrambles", "the null head has no name (not Scrambles twice)")
-- An NPC and the player in one box: each by its type.
interfaces = { [1187] = { [4] = label("Name", 0), [8] = model(2, 100, 1), [13] = model(3, 8, 2), [15] = label("Go!", 20) } }; C.poll()
assert(#C.heads.npc == 1 and C.heads.npc[1].speaker == "Snotgut" and #C.heads.player == 1 and C.heads.player[1].speaker == "Mage Lady")
-- Every head "null": no name at all.
interfaces = { [1187] = { [4] = label("Name", 0), [8] = model(2, 300, 1), [15] = label("Hm.", 20) } }; C.poll()
assert(got[#got].speaker == "" and C.heads.npc[1].speaker == nil, "no name shown")

interfaces = { [1191] = { [4] = label("Mage Lady", 0), [8] = model(3, 8, 37930), [10] = label("Hi.", 20) } }; C.poll()
assert(#C.heads.player == 1 and C.heads.npc == nil, "your head")
interfaces = {}; C.poll()
assert(C.heads.npc == nil and C.heads.player == nil, "nobody talking")
print("ok")
