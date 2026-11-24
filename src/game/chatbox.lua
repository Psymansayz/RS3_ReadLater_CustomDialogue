-- Captures dialogue that the game prints into the chatbox instead of showing in a dialogue box. These lines arrive
-- through chat message events, which need the optional chat access permission, and are only read, never changed.
-- NPC lines look like ordinary game messages of the form "Name: text", so a line only counts when the name belongs to
-- a nearby NPC or someone already speaking. The player's own scripted lines are taken only during such a scene, and
-- nobody else's chat is ever taken.
-- Lines that keep coming are grouped into a chatbox scene, which ends after about 30 seconds without an NPC line.
-- The wait is counted in server ticks because plugins have no clock to check between messages.

local Capture = require("src/game/capture")
local Dev = require("src/dev")
local GameIDs = require("src/game/game_ids")
local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")

local Chatbox = {}

Chatbox.enabled = true
-- Whether the optional chat access permission has been granted.
Chatbox.hasAccess = false
-- Called with each chatbox line and the current scene's conversation, returning the conversation the line joined.
Chatbox.onChatLine = nil
-- Called when a chatbox scene starts or ends.
Chatbox.onSceneChanged = nil
local playerName = GamePlayer.name

local CHAT_GAME_MESSAGE, CHAT_PUBLIC, CHAT_NPC = ChatType.GENERAL, ChatType.PUBLIC, ChatType.NPC_CHAT
local CHAT_GROUP_TICKS = 50
local chatGroup = nil -- The scene in progress and how many ticks it has been quiet.

-- Splits a game message into an NPC's name and text, or returns nil if it isn't an NPC's line.
local function npcLine(text)
    local name, rest = text:match("^([^:]+):%s+(.+)$")
    if name == nil or #name > Capture.MAX_SPEAKER_LENGTH then return nil end
    if Capture.isSpeaking(name) then return name, rest end
    local ok, found = pcall(function() return NPCList.ByName(name) end)
    if ok and type(found) == "table" and #found > 0 then return name, rest end
    return nil
end

-- Whether the player's typed chat carries an icon, which means their lines without one are scripted by the game.
Chatbox.onChatIconSeen = nil -- Called when the player's typed chat is first seen with an icon.
local playerHasIcon = false

-- Remembers that the character's typed chat carries an icon, as saved from an earlier session.
function Chatbox.knowChatIcon()
    playerHasIcon = true
end

-- Whether a tagged name has a chat icon before the player's name, or nil if the name isn't in it.
local function hasIcon(tagged, name)
    local spaced = tagged:gsub("\194?\160", " ")
    local at = name ~= "" and spaced:find(name, 1, true) or nil
    if at == nil then return nil end
    local before = spaced:sub(1, at - 1):lower()
    return before:find("<sprite=", 1, true) ~= nil or before:find("<img=", 1, true) ~= nil
end

-- The chat input line shows the player's name as their chat will carry it, so an icon there is known before they type.
-- Some icons don't show there, and those are learned from the first typed line instead.
local CHAT_INPUT_NAME = GameIDs.component("CHATDEFAULT__PLAYER_NAME")
local chatInputChecked = false -- Whether the chat input has shown the player's name, so it needn't be read again.

-- Forgets the chat icon so it is looked for again, used when the settings are restored to defaults.
function Chatbox.forgetChatIcon()
    playerHasIcon, chatInputChecked = false, false
end
local function checkChatInputIcon()
    if CHAT_INPUT_NAME == nil or playerHasIcon or chatInputChecked then return end
    local label = ui.Interfaces:GetComponent(CHAT_INPUT_NAME)
    if label == nil or type(label.content) ~= "string" then return end
    local icon = hasIcon(label.content, playerName)
    if icon == nil then return end -- The input line isn't showing their name yet.
    chatInputChecked = true
    if icon then
        if Chatbox.onChatIconSeen then Chatbox.onChatIconSeen() end
        playerHasIcon = true
        if Dev.log then Dev.log("chat icon shown in the chat input: your icon-less lines are scripted") end
    end
end

local lastChatConversation = nil -- The latest scene's conversation, kept after it ends.

-- The saved conversation of the chatbox scene in progress, if any.
function Chatbox.conversation()
    return chatGroup and chatGroup.conversation or nil
end

-- The latest chatbox scene's conversation, in progress or not.
function Chatbox.lastConversation()
    return lastChatConversation
end

-- Runs every server tick to check the chat input for an icon and to end a scene that has gone quiet.
function Chatbox.tick()
    checkChatInputIcon()
    if chatGroup == nil then return end
    chatGroup.quiet = chatGroup.quiet + 1
    if chatGroup.quiet >= CHAT_GROUP_TICKS then
        chatGroup = nil
        if Chatbox.onSceneChanged then Chatbox.onSceneChanged() end
    end
end

-- Turns a chat message into a dialogue line when it belongs to a chatbox scene.
function Chatbox.onChatMessage(event)
    local chatType, raw = event.chatType, event.chatMessage
    local sender, filtered = TextClean.plain(event.senderNameSimple), event.senderNameFiltered
    if Dev.log then
        -- The console hides anything in angle brackets, so tags are shown with { instead.
        local function shown(text) return (tostring(text):gsub("<", "{")) end
        Dev.log(("chat message type %s from '%s' (unfiltered '%s', filtered '%s'): %s"):format(
            tostring(chatType), sender, shown(event.senderNameUnfiltered), shown(filtered), shown(raw)))
    end
    if not Chatbox.enabled then return end
    local text = TextClean.plain(raw)
    if text == "" then return end

    local line
    if chatType == CHAT_GAME_MESSAGE or (chatType == CHAT_NPC and sender == "") then
        local name, rest = npcLine(text)
        if name == nil then return end
        line = { role = "npc", speaker = name, text = rest, source = "chat" }
    elseif chatType == CHAT_NPC then
        line = { role = "npc", speaker = sender, text = text, source = "chat" }
    elseif chatType == CHAT_PUBLIC and sender ~= "" and sender == playerName then
        -- The event doesn't say whether the player typed a line, so a chat icon is taken to mean it was typed.
        if hasIcon(filtered, sender) then
            if not playerHasIcon and Chatbox.onChatIconSeen then Chatbox.onChatIconSeen() end
            playerHasIcon = true
            return
        end
        -- Without a known icon, typed and scripted lines look the same, so they are only taken during a scene.
        if not (playerHasIcon or chatGroup ~= nil) then return end
        line = { role = "player", speaker = sender, text = text, source = "chat" }
    else
        return
    end
    -- Keeps the game's colouring, without the name in front; chat can come from players, so only safe tags stay.
    local markup = TextClean.safeMarkup(raw)
    if markup ~= nil then
        markup = markup:gsub("^" .. line.speaker:gsub("%p", "%%%0") .. ":%s*", "", 1)
        line.markup = markup
    end

    -- Chatbox lines are only grouped with other chatbox lines, joining the scene in progress or starting a new one.
    local group = chatGroup and chatGroup.conversation or nil
    if Chatbox.onChatLine then
        local conversation = Chatbox.onChatLine(line, group)
        local started = chatGroup == nil or chatGroup.conversation ~= conversation
        -- Only NPC lines keep a scene going.
        local quiet = (not started and line.role ~= "npc") and chatGroup.quiet or 0
        chatGroup = conversation and { conversation = conversation, quiet = quiet } or nil
        if conversation then lastChatConversation = conversation end
        if started and chatGroup and Chatbox.onSceneChanged then Chatbox.onSceneChanged() end
    end
end

-- Ends the scene in progress when a cutscene starts or ends.
function Chatbox.endScene()
    chatGroup = nil
end

return Chatbox
