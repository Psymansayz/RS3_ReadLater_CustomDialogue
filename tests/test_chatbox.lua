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
Player = { GetEntity = function() return { displayName = "Mage\194\160Lady" } end }
local nearby = { snotgut = true, scrambles = true, ["talent scout"] = true }
NPCList = { ByName = function(n) return nearby[n:lower()] and { {} } or {} end }
local clock = 1000
os = nil -- not available to plugins
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local Documents = require("src/game/documents")
local function poll() C.pollFast(C.boxOnScreen()) C.poll() Chatbox.tick() Documents.poll() end -- (as main.lua's server tick)
local dialogue, chat, groups = {}, {}, {}
C.onLine = function(line) dialogue[#dialogue + 1] = line end
Chatbox.onChatLine = function(line, group)
  chat[#chat + 1] = line
  local conv = group or { n = #groups + 1 }
  if not group then groups[#groups + 1] = conv end
  conv.count = (conv.count or 0) + 1
  return conv
end
local function msg(t, text, sender, filtered) Chatbox.onChatMessage({ chatType = t, chatMessage = text, senderNameSimple = sender or "", timestamp = clock,
  senderNameUnfiltered = sender or "", senderNameFiltered = filtered or ("Hardcore Ironwoman " .. (sender or "")) }) end

msg(2, "Where?", "Mage\194\160Lady")
assert(#chat == 0, "your public chat outside a scene: not taken")
msg(0, "Talent scout: Look, a shooting star!")
assert(chat[1].speaker == "Talent scout" and chat[1].text == "Look, a shooting star!" and chat[1].role == "npc")
msg(2, "Oh no!", "Mage\194\160Lady")
assert(chat[2].role == "player" and chat[2].speaker == "Mage Lady" and chat[2].text == "Oh no!", "your line in the scene")
msg(2, "hello all", "SomeoneElse")
assert(#chat == 2, "other players' chat: never")
msg(0, "News: Earthy001 has just achieved 120 Attack!")
msg(0, "You find a chicken! Bah!")
msg(109, "You neatly slot the stone shape into the pedestal.")
assert(#chat == 2, "game messages that aren't nearby NPCs: not taken")
msg(0, "Snotgut: Quiet, stupid human!")
msg(0, "Scrambles: Shut up human!")
assert(#chat == 4 and #groups == 1 and groups[1].count == 4, "one scene, one panel")
assert(Chatbox.conversation() == groups[1] and Chatbox.lastConversation() == groups[1], "the scene in progress")
msg(0, "Snotgut: Say <col=ff0000>sorry</col>!")
assert(chat[5].text == "Say sorry!" and chat[5].markup == "Say <col=ff0000>sorry</col>!", "colours kept, name taken off: " .. tostring(chat[5].markup))
local changed = 0
Chatbox.onSceneChanged = function() changed = changed + 1 end
for _ = 1, 49 do poll() end
assert(Chatbox.conversation() == groups[1], "still going after 49 quiet ticks")
poll()
assert(Chatbox.conversation() == nil and Chatbox.lastConversation() == groups[1] and changed >= 1, "over after 50 ticks: reader told")
msg(2, "Anyone?", "Mage\194\160Lady")
assert(#chat == 5, "scene over: your chat isn't taken")
msg(0, "Scrambles: Much later.")
assert(#groups == 2, "a pause starts a new panel")
-- Talking to Bob in a dialogue box: Bob's chatbox line stays chatbox dialogue (the scene), never the box's.
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Hi.", 20) }; poll()
local before = #dialogue
msg(0, "Bob: Over here!")
assert(#dialogue == before and chat[#chat].text == "Over here!", "a chatbox line, not the box's conversation")
-- With an icon it's real typed chat: never taken, and from then on icon-less lines are scripted.
local me = "Mage" .. string.char(194, 160) .. "Lady"
msg(2, "brb", me, "<sprite=1234,0> <col=c0a060>Hardcore Ironwoman</col> " .. me) -- typed: the icon's sprite in front
assert(#chat == 7, "typed chat (icon) not taken")
interfaces = {} -- Bob's box closes
for _ = 1, 40 do poll() end -- no scene and no dialogue going
msg(2, "Ouch!", me, "<col=c0a060>Hardcore Ironwoman</col> " .. me) -- scripted: the title's colour first
assert(chat[#chat].text == "Ouch!" and chat[#chat].role == "player", "scripted (no icon) taken even outside a scene")
local taken = #chat
Chatbox.enabled = false
msg(0, "Snotgut: Ignored.")
assert(#chat == taken, "setting off")
print("ok")
