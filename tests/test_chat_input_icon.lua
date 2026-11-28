-- The chat icon read once at load from the chatbox's input line (CHATDEFAULT__PLAYER_NAME), before the player sends
-- anything; and the icon check only looking before the player's name.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL, MODEL = 5 }, Interfaces = {} }
local INPUT = (137 << 16) | 9 -- (the input line's name label, a made-up id)
local inputText = nil
function ui.Interfaces:GetInterface() return nil end
function ui.Interfaces:GetComponent(i, s)
    if i == INPUT and s == nil then
        return inputText and { type = LABEL, visibleGlobal = true, content = inputText } or nil
    end
    return nil
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
local me = "Psyman Plays"
Player = { GetEntity = function() return { displayName = me } end }
NPCList = { ByName = function() return {} end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2,
    CHATDEFAULT__PLAYER_NAME = INPUT }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
-- (the default fonts, which restoring the defaults snaps the sizes to)
id.Font = setmetatable({ NOTOSANS_20 = 120, CINZEL_18PT_BOLD = 118 }, { __index = function() return -1 end })
config = { Font = { FromID = function() return { baseline = 0 } end } }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
Chatbox.hasAccess = true -- (chat access granted, as main.lua reports it)
Chatbox.onSceneChanged = function() end
local Documents = require("src/game/documents")
local function poll() C.readBox(C.boxOnScreen()) C.onServerTick() Chatbox.onServerTick() Documents.onServerTick() end -- (as main.lua's server tick)
local Settings = require("src/data/settings")
Settings.onChanged = function() end
local function saved() return Settings.values.chatIcon end -- (saved as a setting, per character)
local chat = {}
Chatbox.onChatLine = function(line, group) chat[#chat + 1] = line return group or {} end
local function say(text, filtered)
    Chatbox.onChatMessage({ chatType = 2, chatMessage = text, senderNameSimple = me, senderNameUnfiltered = me,
        senderNameFiltered = filtered })
end

-- Read once at load (plugins only start in game): an icon before the name (seen in game) is known at once, before
-- anything is sent.
inputText = "<img=11>Psyman Plays <col=fadc02>the Totally Quackers</col><img=3>:"
Chatbox.detectIconInChatInput()
assert(saved(), "the icon in the chat input: known")
-- So an icon-less line of theirs is scripted, taken even with no scene or dialogue going.
say("Well, I never.", "Psyman Plays <col=fadc02>the Totally Quackers</col>")
assert(#chat == 1 and chat[1].text == "Well, I never.", "scripted, taken")
-- A typed one carries the icon: not taken.
say("hello", "<img=11>Psyman Plays <col=fadc02>the Totally Quackers</col>")
assert(#chat == 1, "typed, not taken")
-- An image after the name isn't a chat icon (icons come before the name).
say("Hm.", "Psyman Plays <col=fadc02>the Totally Quackers</col><img=3>")
assert(#chat == 2, "an image after the name: still scripted")

-- "Restore default settings" forgets it, and the next typed line teaches it again.
Settings.restoreDefaults()
assert(not saved(), "forgotten with the other settings")
say("hi", "<img=11>Psyman Plays")
assert(saved() and #chat == 2, "learned again from a typed line")

-- The server tick never reads the input line.
local reads = 0
local get = ui.Interfaces.GetComponent
ui.Interfaces.GetComponent = function(self, i, s) if i == INPUT then reads = reads + 1 end return get(self, i, s) end
poll()
poll()
assert(reads == 0, "not read on the tick")
ui.Interfaces.GetComponent = get
-- Another character, whose input line shows only the image every account has (after the name): not known for them.
-- (a new session: the plugin starts again once in game)
package.loaded["src/game/capture"], package.loaded["src/game/chatbox"] = nil, nil
package.loaded["src/game/player"] = nil
me = "Magelady1000"
Settings.values.chatIcon = false -- (that character's own settings, loaded fresh)
C, Chatbox = require("src/game/capture"), require("src/game/chatbox")
inputText = "Magelady1000<img=3>:"
Chatbox.detectIconInChatInput()
assert(not saved(), "no icon before the name: not known")
print("ok")
