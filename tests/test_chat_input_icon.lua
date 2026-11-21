-- The chat icon read from the chatbox's input line at login (CHATDEFAULT__PLAYER_NAME), before the player sends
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
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local Documents = require("src/game/documents")
local function poll() C.poll() Chatbox.tick() Documents.poll() end -- (as main.lua's server tick)
local saved = false
Chatbox.chatIconKnown = function() return saved end
Chatbox.onChatIconSeen = function() saved = true end
local chat = {}
Chatbox.onChatLine = function(line, group) chat[#chat + 1] = line return group or {} end
local function say(text, filtered)
    Chatbox.onChatMessage({ chatType = 2, chatMessage = text, senderNameSimple = me, senderNameUnfiltered = me,
        senderNameFiltered = filtered })
end

-- Not loaded yet: nothing known, tried again on the next tick.
poll()
assert(not saved, "no input line yet")
-- Loaded, but not showing the name yet: read again on the next tick.
inputText = ""
poll()
assert(not saved, "a blank input line")
-- The input line with an icon before the name (seen in game): known at once, before anything is sent.
inputText = "<img=11>Psyman Plays <col=fadc02>the Totally Quackers</col><img=3>:"
poll()
assert(saved, "the icon in the chat input: known")
-- So an icon-less line of theirs is scripted, taken even with no scene or dialogue going.
say("Well, I never.", "Psyman Plays <col=fadc02>the Totally Quackers</col>")
assert(#chat == 1 and chat[1].text == "Well, I never.", "scripted, taken")
-- A typed one carries the icon: not taken.
say("hello", "<img=11>Psyman Plays <col=fadc02>the Totally Quackers</col>")
assert(#chat == 1, "typed, not taken")
-- An image after the name isn't a chat icon (icons come before the name).
say("Hm.", "Psyman Plays <col=fadc02>the Totally Quackers</col><img=3>")
assert(#chat == 2, "an image after the name: still scripted")

-- "Restore default settings" forgets it: the input line read again on the next tick (still showing the icon here).
saved = false
Chatbox.forgetChatIcon()
poll()
assert(saved, "read again after being forgotten")

-- Once read, the input line isn't read again for this character.
local reads = 0
local get = ui.Interfaces.GetComponent
ui.Interfaces.GetComponent = function(self, i, s) if i == INPUT then reads = reads + 1 end return get(self, i, s) end
poll()
poll()
assert(reads == 0, "read once only")
ui.Interfaces.GetComponent = get
-- Leaving the game forgets it for this session (the saved flag stays: chatIconKnown).
C.forgetCharacter() Chatbox.forget()
saved = false
poll()
assert(saved, "read again after logging back in")

-- Another character, whose input line shows only the image every account has (after the name): not known for them.
require("src/game/player").forget() -- (as main.lua does when the character changes)
package.loaded["src/game/capture"], package.loaded["src/game/chatbox"] = nil, nil
C, Chatbox = require("src/game/capture"), require("src/game/chatbox")
saved = false
Chatbox.chatIconKnown = function() return saved end
Chatbox.onChatIconSeen = function() saved = true end
me = "Magelady1000"
inputText = "Magelady1000<img=3>:"
poll()
assert(not saved, "no icon before the name: not known")
print("ok")
