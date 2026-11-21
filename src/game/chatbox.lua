-- Chatbox dialogue: NPC lines the game prints into the chatbox instead of a dialogue box, from
-- Event.ChatMessage (only sent with the optional chatAccess permission). Read-only: the message is
-- never changed. The game sends these as plain game messages (type 0, no sender) reading
-- "Name: text"; plenty of other game messages are type 0 too ("You find a chicken!", "News: ..."),
-- so a line only counts when Name is an NPC near the player (or already speaking in the
-- conversation). The player's own lines in such a scene come as their public chat (type 2), and
-- are taken only while NPCs are talking in the chatbox; nobody else's chat is ever taken.
-- A line from someone in the conversation in progress joins it; others are grouped into a panel of
-- their own while they keep coming: a chatbox scene, which ends after CHAT_GROUP_TICKS server ticks (~30 s) without
-- an NPC line. (Such scenes often play like cutscenes, with long gaps between lines, and carry on around the
-- dialogue boxes they open.) Counted in ticks: plugins have no clock to check between messages.

local Capture = require("src/game/capture")
local GameIDs = require("src/game/game_ids")
local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")

local Chatbox = {}

Chatbox.enabled = true
-- Set by main.lua: function(line, group): a chatbox dialogue line, group the saved conversation of the scene in
-- progress to add it to (or nil: a new one); returns the conversation it went to.
Chatbox.onChatLine = nil
-- Set by main.lua: function(): a scene started or ended (Chatbox.conversation changed).
Chatbox.onSceneChanged = nil
-- Debug hooks (src/debug/capture_debug.lua), set only in debug builds.
Chatbox.debug = nil

local function log(message)
    if Chatbox.debug then Chatbox.debug.log(message) end
end

local playerName = GamePlayer.name

local CHAT_GAME_MESSAGE, CHAT_PUBLIC, CHAT_NPC = ChatType.GENERAL, ChatType.PUBLIC, ChatType.NPC_CHAT
local CHAT_GROUP_TICKS = 50
local chatGroup = nil -- the scene in progress: { conversation, quiet = server ticks since its last NPC line }

-- The NPC speaking in a "Name: text" game message (one in the conversation, or nearby), and the text; nil if it
-- isn't one.
local function npcLine(text)
    local name, rest = text:match("^([^:]+):%s+(.+)$")
    if name == nil or #name > Capture.MAX_SPEAKER_LENGTH then return nil end
    if Capture.isSpeaking(name) then return name, rest end
    local ok, found = pcall(function() return NPCList.ByName(name) end)
    if ok and type(found) == "table" and #found > 0 then return name, rest end
    return nil
end

-- Whether the player's own typed chat has been seen with an icon (then icon-less lines are scripted).
-- Saved per character by main.lua, so it is known from the first line of a session.
Chatbox.chatIconKnown = nil -- function(): true if this character's typed chat is known to carry an icon
Chatbox.onChatIconSeen = nil -- function(): this character's typed chat was just seen with an icon
local playerHasIcon = false

-- A chat icon in a tagged name (a chat line's filtered sender name, or the chat input's): a sprite or image tag before
-- the player's own name (plain, as GamePlayer.name gives it). Seen in game: the player's typed chat carries their
-- icon ("<sprite=..." or "<img=..."), while the game's scripted lines for them never do; icons always come before
-- titles and the name (titles, before or after the name, are on both kinds of line). Nil when the name isn't in it.
local function hasIcon(tagged, name)
    local spaced = tagged:gsub("\194?\160", " ") -- (the name's non-breaking space, as in the plain name)
    local at = name ~= "" and spaced:find(name, 1, true) or nil
    if at == nil then return nil end
    local before = spaced:sub(1, at - 1):lower()
    return before:find("<sprite=", 1, true) ~= nil or before:find("<img=", 1, true) ~= nil
end

-- The chatbox's input line shows the player's name as their typed chat will carry it, so a chat icon shown there is
-- known before they send anything. Read once per character, on the first server tick its label shows their name (it
-- may be blank or a placeholder before that: read again on the next tick). Seen in
-- game: "<img=11>Psyman Plays <col=...>the Totally Quackers</col><img=3>:" (the "<img=3>" after the name is on every
-- account, with no icon too: hasIcon only looks before the name). Some icons don't show there (an account whose typed
-- chat starts with a "<sprite=" showed none): those are learned from the first typed line instead.
local CHAT_INPUT_NAME = GameIDs.component("CHATDEFAULT__PLAYER_NAME")
local chatIconCheckedFor = nil -- the player whose input line was read

-- The chat icon forgotten ("Restore default settings", which clears the saved flag too): the chat input read again on
-- the next server tick, and typed lines watched for one again.
function Chatbox.forgetChatIcon()
    playerHasIcon, chatIconCheckedFor = false, nil
end
local function checkChatInputIcon()
    local me = playerName()
    if CHAT_INPUT_NAME == nil or me == "" or me == chatIconCheckedFor then return end
    local label = ui.Interfaces:GetComponent(CHAT_INPUT_NAME)
    if label == nil or type(label.content) ~= "string" then return end
    local icon = hasIcon(label.content, me)
    if icon == nil then return end -- (not showing their name yet)
    chatIconCheckedFor = me
    if icon then
        if Chatbox.onChatIconSeen then Chatbox.onChatIconSeen() end
        playerHasIcon = true
        if Chatbox.debug then log("chat icon shown in the chat input: your icon-less lines are scripted") end
    end
end

local lastChatConversation = nil -- the latest scene's conversation, kept after it ends

-- The saved conversation of the chatbox scene in progress, if any.
function Chatbox.conversation()
    return chatGroup and chatGroup.conversation or nil
end

-- The latest chatbox scene's conversation, in progress or not.
function Chatbox.lastConversation()
    return lastChatConversation
end

-- Every server tick: the chat input's icon read (once per character), and a scene with no NPC line for a while
-- over.
function Chatbox.tick()
    checkChatInputIcon()
    if chatGroup == nil then return end
    chatGroup.quiet = chatGroup.quiet + 1
    if chatGroup.quiet >= CHAT_GROUP_TICKS then
        chatGroup = nil
        if Chatbox.onSceneChanged then Chatbox.onSceneChanged() end
    end
end

-- The event's fields are plain values (strings, and the ChatType number), so they are read directly.
function Chatbox.onChatMessage(event)
    local chatType, raw = event.chatType, event.chatMessage
    local sender, filtered = TextClean.plain(event.senderNameSimple), event.senderNameFiltered
    if Chatbox.debug then
        -- (tags shown with { for <: the console hides anything in <...>, the chat icon's sprite and title colours too)
        local function shown(text) return (tostring(text):gsub("<", "{")) end
        log(("chat message type %s from '%s' (unfiltered '%s', filtered '%s'): %s"):format(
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
    elseif chatType == CHAT_PUBLIC and sender ~= "" and sender == playerName() then
        -- Workaround: the event doesn't say whether the player typed it or the game scripted it for them; only the
        -- chat icon tells (hasIcon). With an icon, it's typed: never taken.
        if hasIcon(filtered, sender) then
            if not playerHasIcon and Chatbox.onChatIconSeen then Chatbox.onChatIconSeen() end
            playerHasIcon = true
            return
        end
        -- Without an icon: scripted, if this character's typed chat is known to carry one (seen in the chat input or
        -- on a typed line, and saved: icons hardly ever change), so it's taken and can start a chatbox scene. If no
        -- icon has been seen (maybe the account has none, and then typed and scripted lines look the same), it's only
        -- taken inside a chatbox scene an NPC's line started.
        local iconKnown = playerHasIcon or Chatbox.chatIconKnown() == true
        if not (iconKnown or chatGroup ~= nil) then return end
        line = { role = "player", speaker = sender, text = text, source = "chat" }
    else
        return
    end
    -- The game's colouring, without the "Name: " in front.
    local markup = TextClean.markup(raw)
    if markup ~= nil then
        markup = markup:gsub("^" .. line.speaker:gsub("%p", "%%%0") .. ":%s*", "", 1)
        line.markup = markup
    end

    -- Where it goes: chatbox lines are only ever grouped with other chatbox lines, never with a dialogue box's: the
    -- chatbox scene in progress, which nothing the player does interrupts, or a new one (a scripted line of the
    -- player's can be its first line).
    local group = chatGroup and chatGroup.conversation or nil
    if Chatbox.onChatLine then
        local conversation = Chatbox.onChatLine(line, group)
        local started = chatGroup == nil or chatGroup.conversation ~= conversation
        -- (a scene ends CHAT_GROUP_TICKS after its last NPC line: the player's lines don't keep it going)
        local quiet = (not started and line.role ~= "npc") and chatGroup.quiet or 0
        chatGroup = conversation and { conversation = conversation, quiet = quiet } or nil
        if conversation then lastChatConversation = conversation end
        if started and chatGroup and Chatbox.onSceneChanged then Chatbox.onSceneChanged() end
    end
end

-- A cutscene started or ended: the scene in progress ends there (as the dialogue boxes' conversation does).
function Chatbox.endScene()
    chatGroup = nil
end

-- Leaving the game (the lobby, or another character next): this character's scene and chat icon forgotten.
function Chatbox.forget()
    chatGroup, lastChatConversation = nil, nil
    playerHasIcon, chatIconCheckedFor = false, nil
end

return Chatbox
