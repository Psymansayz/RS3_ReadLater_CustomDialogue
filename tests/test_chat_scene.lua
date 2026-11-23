local LABEL = 4
ui = { ComponentType = { LABEL = LABEL, MODEL = 5 }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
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
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
local me = "Mage" .. string.char(194, 160) .. "Lady"
Player = { GetEntity = function() return { displayName = me } end }
NPCList = { ByName = function(n) return ({ snotgut = true, scrambles = true, bob = true })[n:lower()] and { {} } or {} end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local Documents = require("src/game/documents")
local function poll() C.pollFast(C.boxOnScreen()) C.poll() Chatbox.tick() Documents.poll() end -- (as main.lua's server tick)
local dialogue, chat = {}, {}
C.onLine = function(line, startNew, separate) dialogue[#dialogue + 1] = { line = line, startNew = startNew } end
local scene = { name = "scene" }
Chatbox.onChatLine = function(line, group) chat[#chat + 1] = { line = line, group = group } return scene end
local function msg(t, text, sender, filtered)
  Chatbox.onChatMessage({ chatType = t, chatMessage = text, senderNameSimple = sender or "", senderNameUnfiltered = sender or "",
    senderNameFiltered = filtered or ("Hardcore Ironwoman " .. (sender or "")) })
end
-- You speak in a dialogue box: you're a speaker of that (still open) conversation.
interfaces[1191] = { [4] = label(me, 0), [10] = label("I'll help.", 20) }; poll()
interfaces = {}; poll()
-- A chatbox scene starts; you walk about; your scripted line comes.
msg(0, "Snotgut: AAAGGGGHHH!")
for _ = 1, 5 do C.onMiniMenuEntrySelected({ actionEntryType = 0, actionType = 23, fullText = "Walk here" }) end
msg(2, "Stop shouting!", me)
assert(#dialogue == 1, "not into the dialogue conversation (and no new conversation started)")
assert(chat[#chat].line.text == "Stop shouting!" and chat[#chat].group == scene, "into the scene in progress")
msg(0, "Scrambles: You stop complaining and run!")
assert(chat[#chat].group == scene, "the scene carries on")
-- Chatbox lines are only grouped with chatbox lines: Bob's chatbox line goes to the scene, even with a dialogue box
-- with him on screen.
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Hi.", 20) }; poll()
local before = #dialogue
msg(0, "Bob: Over here!")
assert(#dialogue == before and chat[#chat].line.text == "Over here!" and chat[#chat].group == scene,
  "into the scene, not the dialogue on screen")
-- And clicking about during it doesn't make his next chatbox line a new scene.
C.onMiniMenuEntrySelected({ actionEntryType = 0, actionType = 23, fullText = "Walk here" })
msg(0, "Bob: Still here!")
assert(#dialogue == before and chat[#chat].line.text == "Still here!" and chat[#chat].group == scene,
  "the scene carries on")
interfaces = {}; poll()
-- The scene ends 50 server ticks after its last NPC line, however often the player's lines come.
for _ = 1, 4 do
  for _ = 1, 15 do poll() end
  msg(2, "Still talking.", me)
end
assert(Chatbox.conversation() == nil, "the player's lines don't keep the scene going")
local taken = #chat
msg(2, "After the scene.", me)
assert(#chat == taken, "the scene over: not taken")
print("ok")
