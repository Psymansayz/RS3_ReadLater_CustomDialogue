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
NPCList = { ByName = function(n) return n == "Snotgut" and { {} } or {} end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local Documents = require("src/game/documents")
local function poll() C.pollFast(C.boxOnScreen()) C.poll() Chatbox.tick() Documents.poll() end -- (as main.lua's server tick)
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
C.dialogueShowing = false
local boxLines = #dialogue
msg("Puuuunch!")
assert(#dialogue == boxLines and #chat == 0 and Chatbox.conversation() == nil, "no scene yet: not taken")
-- An NPC's line starts the scene; the player's next line joins it.
msg("Snotgut: Snotgut hungry.", 0)
assert(#chat == 1 and #groups == 1 and Chatbox.conversation() == groups[1], "the NPC starts a scene")
msg("Puuuunch!")
assert(#chat == 2 and #groups == 1 and chat[2].text == "Puuuunch!", "the player joins it")
-- Long after, with no scene and no icon known: can't tell it from typed chat, so not taken.
for _ = 1, 60 do poll() end -- (past the scene's 50 quiet ticks)
msg("hello")
assert(#chat == 2, "not taken")
-- A later session: the saved flag says typed chat has an icon, so the first icon-less line counts.
local saved = false
Chatbox.onChatIconSeen = function() saved = true end
Chatbox.onChatMessage({ chatType = 2, chatMessage = "typed", senderNameSimple = me, senderNameUnfiltered = me,
  senderNameFiltered = "<sprite=1234,0> Hardcore Ironwoman " .. me })
assert(saved and #chat == 2, "typed chat: flag saved, line not taken")
package.loaded["src/game/capture"], package.loaded["src/game/chatbox"] = nil, nil
C, Chatbox = require("src/game/capture"), require("src/game/chatbox")
if saved then Chatbox.knowChatIcon() end -- (as main.lua gives it back from the saved history)
Chatbox.onChatLine = function(line, group) chat[#chat + 1] = line return group or {} end
msg("Puuuunch!")
assert(#chat == 3, "known scripted from the saved flag")
print("ok")
