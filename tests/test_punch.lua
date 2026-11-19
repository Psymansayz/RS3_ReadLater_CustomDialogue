local LABEL = 4
ui = { ComponentType = { LABEL = LABEL, MODEL = 5 }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
function ui.Interfaces:GetInterface(i) return interfaces[i] and {} or nil end
-- A box's outer component (0) sits in the game's chat area (interface 1477), as boxes on screen do.
function ui.Interfaces:GetComponent(i, s)
    local control = interfaces[i] and interfaces[i][s] or nil
    if control == nil and s == 0 and interfaces[i] then control = { interfaceID = i, parent = { interfaceID = 1477 } } end
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
local me = "Mage" .. string.char(194, 160) .. "Lady"
Player = { GetEntity = function() return { displayName = me } end }
NPCList = { ByName = function(n) return n == "Snotgut" and { {} } or {} end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
C.chatIconKnown = function() return false end -- (main.lua always sets it)
local dialogue, chat, groups = {}, {}, {}
C.onLine = function(line, startNew) dialogue[#dialogue + 1] = { line = line, startNew = startNew } end
C.onChatLine = function(line, group)
  chat[#chat + 1] = line
  local conv = group or { n = #groups + 1 }
  if not group then groups[#groups + 1] = conv end
  return conv
end
local function msg(text, t) C.onChatMessage({ chatType = t or 2, chatMessage = text, senderNameSimple = t and "" or me,
  senderNameUnfiltered = me, senderNameFiltered = "Hardcore Ironwoman " .. me }) end
-- A dialogue ends, then the game has the player say a line in the chatbox: it starts a scene (chatbox lines never
-- join a dialogue box's conversation).
interfaces[1184] = { [4] = label("Snotgut", 0), [10] = label("You play Punch The Hungry Sheeps?", 20) }; C.poll()
interfaces = {}; C.poll()
C.dialogueShowing = false
local boxLines = #dialogue
msg("Puuuunch!")
assert(#dialogue == boxLines and #chat == 1 and chat[1].text == "Puuuunch!" and #groups == 1, "starts a scene")
assert(C.chatConversation() == groups[1], "the scene in progress")
msg("Snotgut: Snotgut hungry.", 0)
assert(#chat == 2 and #groups == 1, "the NPC joins it")
-- Long after, with no scene and no icon known: can't tell it from typed chat, so not taken.
for _ = 1, 110 do C.poll() end -- (past the scene's 100 quiet ticks)
msg("hello")
assert(#chat == 2, "not taken")
-- A later session: the saved flag says typed chat has an icon, so the first icon-less line counts.
local saved = false
C.chatIconKnown = function() return saved end
C.onChatIconSeen = function() saved = true end
C.onChatMessage({ chatType = 2, chatMessage = "typed", senderNameSimple = me, senderNameUnfiltered = me,
  senderNameFiltered = " Hardcore Ironwoman " .. me })
assert(saved and #chat == 2, "typed chat: flag saved, line not taken")
package.loaded["src/game/capture"] = nil
C = require("src/game/capture")
C.chatIconKnown = function() return saved end
C.onChatLine = function(line, group) chat[#chat + 1] = line return group or {} end
msg("Puuuunch!")
assert(#chat == 3, "known scripted from the saved flag")
print("ok")
