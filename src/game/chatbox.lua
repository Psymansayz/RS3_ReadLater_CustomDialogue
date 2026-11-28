-- Captures dialogue that the game prints into the chatbox instead of showing in a dialogue box. These lines arrive
-- through chat message events, which need the optional chat access permission, and are only read, never changed.
-- NPC lines look like ordinary game messages of the form "Name: text", so a line only counts when the name belongs to
-- a nearby NPC or someone already speaking. The player's scripted lines are taken during a scene or once their chat
-- icon is known, and nobody else's chat is ever taken.
-- Lines that keep coming are grouped into a chatbox scene, which ends after about 30 seconds without an NPC line.
-- The wait is counted in server ticks because plugins have no clock to check between messages.

local Capture = require("src/game/capture")
local Dev = require("src/dev")
local GameIDs = require("src/game/game_ids")
local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local Settings = require("src/data/settings")

local Chatbox = {}

-- Whether the optional chat access permission has been granted.
Chatbox.hasAccess = false
-- Called with each chatbox line and the current scene's conversation, returning the conversation the line joined.
Chatbox.onChatLine = nil
-- Called when a chatbox scene starts or ends.
Chatbox.onSceneChanged = nil
local playerName = GamePlayer.name

local SCENE_QUIET_TICKS = 50

-- Splits a game message into an NPC's name and text.
local function splitNpcLine(text)
    local name, speech = text:match("^([^:]+):%s+(.+)$")
    if name == nil or #name > Capture.MAX_SPEAKER_LENGTH then return nil end
    if Capture.isSpeaking(name) or #NPCList.ByName(name) > 0 then return name, speech end
    return nil
end

-- Whether a tagged name has a chat icon before the player's name.
local function hasIcon(tagged, name)
    local spaced = tagged:gsub("\194?\160", " ")
    -- If the name isn't in the tagged text, nothing comes before it, so no icon is found.
    local before = spaced:sub(1, (spaced:find(name, 1, true) or 1) - 1):lower()
    return before:find("<sprite=", 1, true) ~= nil or before:find("<img=", 1, true) ~= nil
end

-- The chat input line shows the player's name as their chat will carry it, so an icon there is known before they type.
-- Some icons don't show there, and those are learned from the first typed line instead. Plugins only start in game,
-- so the input line is read once, at load.
function Chatbox.detectIconInChatInput()
    -- If the input's name part is unknown or not loaded, leave the icon to be learnt from a typed line.
    local inputID = GameIDs.component("CHATDEFAULT__PLAYER_NAME")
    if inputID == nil or Settings.values.chatIcon then return end
    local label = ui.Interfaces:GetComponent(inputID)
    if label ~= nil and hasIcon(label.content, playerName) then Settings.set("chatIcon", true) end
end

local lastChatConversation = nil -- The latest scene's conversation, kept after it ends.
local quietTicks = nil -- How many ticks the scene in progress has been quiet, or nil with no scene.

-- The saved conversation of the chatbox scene in progress.
function Chatbox.sceneConversation()
    return quietTicks and lastChatConversation
end

-- The latest chatbox scene's conversation, in progress or not.
function Chatbox.lastSceneConversation()
    return lastChatConversation
end

-- Runs every server tick to end a scene that has gone quiet.
function Chatbox.onServerTick()
    if quietTicks == nil then return end
    quietTicks = quietTicks + 1
    if quietTicks >= SCENE_QUIET_TICKS then
        quietTicks = nil
        Chatbox.onSceneChanged()
    end
end

-- Turns a chat message into a dialogue line when it belongs to a chatbox scene.
function Chatbox.onChatMessage(event)
    local chatType, raw = event.chatType, event.chatMessage
    local taggedSender = event.senderNameFiltered
    if Dev.log then
        -- The console hides anything in angle brackets, so tags are shown with { instead.
        local function shown(text) return (tostring(text):gsub("<", "{")) end
        Dev.log(("chat message type %s from '%s' (unfiltered '%s', filtered '%s'): %s"):format(tostring(chatType),
            TextClean.plain(event.senderNameSimple), shown(event.senderNameUnfiltered), shown(taggedSender),
            shown(raw)))
    end
    -- The player's choice is kept, so chatbox capture resumes if the permission is granted again.
    if not (Settings.values.captureChatbox and Chatbox.hasAccess) then return end
    local sender = TextClean.plain(event.senderNameSimple)
    local text = TextClean.plain(raw)
    if text == "" then return end

    local line
    if chatType == ChatType.GENERAL or (chatType == ChatType.NPC_CHAT and sender == "") then
        local name, speech = splitNpcLine(text)
        if name == nil then return end
        line = { role = "npc", speaker = name, text = speech, source = "chat" }
    elseif chatType == ChatType.NPC_CHAT then
        line = { role = "npc", speaker = sender, text = text, source = "chat" }
    elseif chatType == ChatType.PUBLIC and sender == playerName then
        -- The event doesn't say whether the player typed a line, so a chat icon is taken to mean it was typed.
        -- Lines without one are then known to be scripted by the game.
        if hasIcon(taggedSender, sender) then
            if not Settings.values.chatIcon then Settings.set("chatIcon", true) end
            return
        end
        -- Without a known icon, typed and scripted lines look the same, so they are only taken during a scene.
        if not (Settings.values.chatIcon or quietTicks ~= nil) then return end
        line = { role = "player", speaker = sender, text = text, source = "chat" }
    else
        return
    end
    -- Keeps the game's colouring, without the name in front; chat can come from players, so only safe tags stay.
    local markup = TextClean.safeMarkup(raw)
    if markup then line.markup = (markup:gsub("^" .. line.speaker:gsub("%p", "%%%0") .. ":%s*", "", 1)) end

    -- Chatbox lines are only grouped with other chatbox lines, joining the scene in progress or starting a new one.
    local inProgress = Chatbox.sceneConversation()
    local conversation = Chatbox.onChatLine(line, inProgress)
    local started = conversation ~= inProgress
    -- Only NPC lines keep a scene going.
    if started or line.role == "npc" then quietTicks = 0 end
    lastChatConversation = conversation
    if started then Chatbox.onSceneChanged() end
end

-- Ends the scene in progress when a cutscene starts or ends.
function Chatbox.endScene()
    quietTicks = nil
end

return Chatbox
