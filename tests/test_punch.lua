local LABEL = 4
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
local me = "Mage" .. string.char(194, 160) .. "Lady"
NPCList = { ByName = function(n) return n == "Snotgut" and { {} } or {} end }
local interfaces = {}
require("tests/box_fixture")({ boxes = function() return interfaces end, player = me, noDynamic = true })
local C = require("src/game/capture")
require("tests/callback_stubs")()
local Chatbox = require("src/game/chatbox")
Chatbox.hasAccess = true -- (chat access granted, as main.lua reports it)
Chatbox.onSceneChanged = function() end
local Documents = require("src/game/documents")
local function poll() C.readBox(C.boxOnScreen()) C.onServerTick() Chatbox.onServerTick() Documents.onServerTick() end -- (as main.lua's server tick)
local dialogue, chat, groups = {}, {}, {}
C.onLine = function(line, startNew) dialogue[#dialogue + 1] = { line = line, startNew = startNew } end
Chatbox.onChatLine = function(line, group)
  chat[#chat + 1] = line
  local conv = group or { n = #groups + 1 }
  if not group then groups[#groups + 1] = conv end
  return conv
end
local function msg(text, t) Chatbox.onChatMessage({ chatType = t or 2, chatMessage = text, senderNameSimple = t and "" or me,
  senderNameUnfiltered = me, senderNameFiltered = "Hardcore Ironwoman " .. me }) end
-- No icon known (the account may have none): a line of the player's can't be told from typed chat, so it's only taken
-- inside a scene an NPC started. Just after a dialogue, before any NPC chat: not taken, and no scene started.
interfaces[1184] = { [4] = label("Snotgut", 0), [10] = label("You play Punch The Hungry Sheeps?", 20) }; poll()
interfaces = {}; poll()
local boxLines = #dialogue
msg("Puuuunch!")
assert(#dialogue == boxLines and #chat == 0 and Chatbox.sceneConversation() == nil, "no scene yet: not taken")
-- An NPC's line starts the scene; the player's next line joins it.
msg("Snotgut: Snotgut hungry.", 0)
assert(#chat == 1 and #groups == 1 and Chatbox.sceneConversation() == groups[1], "the NPC starts a scene")
msg("Puuuunch!")
assert(#chat == 2 and #groups == 1 and chat[2].text == "Puuuunch!", "the player joins it")
-- Long after, with no scene and no icon known: can't tell it from typed chat, so not taken.
for _ = 1, 60 do poll() end -- (past the scene's 50 quiet ticks)
msg("hello")
assert(#chat == 2, "not taken")
-- A later session: the saved flag says typed chat has an icon, so the first icon-less line counts.
local Settings = require("src/data/settings")
Settings.onChanged = function() end
Chatbox.onChatMessage({ chatType = 2, chatMessage = "typed", senderNameSimple = me, senderNameUnfiltered = me,
  senderNameFiltered = "<sprite=1234,0> Hardcore Ironwoman " .. me })
assert(Settings.values.chatIcon and #chat == 2, "typed chat: flag saved, line not taken")
package.loaded["src/game/capture"], package.loaded["src/game/chatbox"] = nil, nil
C, Chatbox = require("src/game/capture"), require("src/game/chatbox")
Chatbox.hasAccess = true
Chatbox.onSceneChanged = function() end
Chatbox.onChatLine = function(line, group) chat[#chat + 1] = line return group or {} end
msg("Puuuunch!")
assert(#chat == 3, "known scripted from the saved flag")
print("ok")
