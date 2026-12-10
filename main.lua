-- Read Later saves the text of dialogue and books as you play, and shows it in a reader window with adjustable
-- font, size, colours and spacing. This file is the entry point. From top to bottom it loads the character's
-- settings and history, connects the modules to each other, subscribes to the game's events, reads the game's state
-- once, and last defines what happens at shutdown.

-- Whether this is a debug build, which installs the tools in src/debug.
local DEBUG = true
-- Debug builds collect the names the game doesn't recognise.
if DEBUG then require("src/game/game_ids").unknownNames = {} end

local Settings = require("src/data/settings")
local History = require("src/data/history")
local Capture = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local Cutscene = require("src/game/cutscene")
local BoxState = require("src/game/box_state")
local Documents = require("src/game/documents")
local Reader = require("src/ui/reader")
local ReaderState = require("src/ui/reader_state")
local OptionButtons = require("src/game/option_buttons")
local ChatHeads = require("src/ui/chat_heads")
local WindowStyle = require("src/ui/window_style")
local Later = require("src/later")
local GamePlayer = require("src/game/player")

local Dev = require("src/dev")
local Debug = DEBUG and require("src/debug/debug") or nil

-- Wraps an event handler: if it throws, print the error once per distinct message and carry on.
local reported = {}
local function guarded(tag, handler)
    return function(...)
        local ok, result = pcall(handler, ...)
        if ok then return result end
        local message = tag .. ": " .. tostring(result)
        if reported[message] then return end
        reported[message] = true
        print("[read_later] " .. message)
    end
end

local PrettyUI = prettyui

-- Loading the character's data

-- The character whose settings and history are loaded, which can't change while the plugin runs.
local character = GamePlayer.name
Settings.load(character)
History.load(character)

-- Deletes the oldest ended conversations beyond the number the player keeps, then saves the ones that have ended.
-- Pruning first means a conversation that won't be kept is never written. notEnded is given a conversation and
-- returns whether it hasn't ended yet.
local function pruneAndSave(notEnded)
    if History.prune(Settings.values.conversationsKept, notEnded) then Reader.dialogueChanged() end
    History.save(notEnded)
end
local function saveEnded() pruneAndSave(ReaderState.notEnded) end

-- Connecting the modules

-- A line read from a dialogue box is added to the history and shown.
Capture.onLine = function(line, startNew)
    if Dev.log then
        Dev.log("captured " .. line.role .. (startNew and " (new conversation)" or "") .. ": "
            .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text)
    end
    History.addLine(line, startNew)
    if startNew then saveEnded() end -- A new conversation ends the one before it.
    Reader.dialogueChanged()
end

-- A line changed in place, such as an options line getting its picked option, is saved and shown again.
Capture.onLineChanged = function(line)
    History.lineChanged(line)
    Reader.dialogueChanged()
end

Capture.onConversationChanged = Reader.conversationChanged
Capture.onConversationEnded = saveEnded
-- Tells the windows that show chat heads when the heads on screen change.
Capture.onHeadsChanged = function(heads)
    ChatHeads.headsChanged(heads)
    Reader.headsChanged(heads)
end

-- A chatbox scene starting or ending saves what has ended. Each of its lines joins the scene's conversation.
Chatbox.onSceneChanged = function()
    saveEnded()
    Reader.conversationChanged()
end
Chatbox.onChatLine = function(line, sceneConversation)
    if Dev.log then
        Dev.log("chatbox dialogue: " .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text)
    end
    -- If the scene's conversation has been deleted, the line starts a new one.
    local conversation = sceneConversation and History.appendTo(sceneConversation, line)
        or History.addLine(line, false, true) -- (not a new current conversation, but one of its own)
    Reader.dialogueChanged()
    return conversation
end

-- A cutscene starting or ending ends the conversation in progress and the chatbox scene, hides or shows the chat
-- head panels and our windows, and saves and shows what has ended.
Cutscene.onChanged = function()
    Capture.cutsceneChanged()
    ChatHeads.cutsceneChanged()
    Reader.cutsceneChanged()
    Chatbox.endScene()
    saveEnded()
    Reader.dialogueChanged()
end

-- Books are saved page by page as their document window is read. A page saved under the name of what opened it is
-- taken back out when the window turns out to have a title of its own, and saved again under that.
Documents.onBookPage = function(title, number, paragraphs, more, openedFrom)
    local changed, key = History.setBookPage(title, number, paragraphs, more, openedFrom)
    if changed then Reader.bookChanged(key) end
end
Documents.onPageWithdrawn = function(title, openedFrom, paragraphs)
    if History.removePage(title, openedFrom, paragraphs) then Reader.bookChanged(nil) end
end
-- Both pages of a spread, and any page taken back out, are written in one save.
Documents.onRead = History.saveBooksAndIndex
Documents.onScanEnded = Reader.scanEnded

-- Whether a window should sit above the game's interfaces, which is true for the one the player picks dialogue in.
WindowStyle.onTopLayer = function(key) return key ~= nil and key == Reader.replaceTargetKey() end

-- Starting up

Reader.init(PrettyUI)

if Debug then Debug.install() end
if Dev.log then Dev.log("history for '" .. character .. "': " .. #History.conversations .. " conversations") end

-- Whether the player has granted the optional chat access permission.
Chatbox.hasAccess = Plugin.HasPermission(PluginPermissions.chatAccess) == true

-- Lets the modules that react to settings changes update. key is the setting that changed, "fullScreenDialogue" for
-- the game's option, or nothing when any of them may have changed.
local function syncModules(key)
    ChatHeads.settingsChanged()
    Reader.settingsChanged(key)
    local sessionChanged = History.sessionOnly ~= Settings.values.sessionOnlyDialogue
    if sessionChanged then
        History.setSessionOnly(Settings.values.sessionOnlyDialogue)
        Reader.dialogueChanged()
    end
    if sessionChanged or key == "conversationsKept" then saveEnded() end
end
Settings.onChanged = syncModules
syncModules()
-- The chat input line shows the player's name as their chat will carry it, so it is read once, now, to learn
-- whether their typed chat has an icon before they type anything.
guarded("chat input", Chatbox.detectIconInChatInput)()

-- Subscribing to the game's events

-- The work done once per server tick, each step guarded separately so one module's error doesn't stop the others.
local serverTickSteps = {
    guarded("capture", Capture.onServerTick),
    guarded("cutscene", Cutscene.onServerTick),
    guarded("chatbox", Chatbox.onServerTick),
    guarded("documents", Documents.onServerTick),
}

Event.ServerLogic.Subscribe("read_later_server_tick", function()
    BoxState.onServerTick() -- This only records that a tick happened, so it needs no guard.
    for _, step in ipairs(serverTickSteps) do step() end
end)

-- The work done every frame, which reads the dialogue box on screen and keeps the windows up to date.
-- Each step is guarded separately, as on the server tick.
-- Later runs first, so work asked for during this frame waits for the next one.
local frameSteps = {
    guarded("frame: later", Later.onFrame),
    guarded("frame: dialogue box", Capture.onFrame),
    guarded("frame: reader", Reader.onFrame),
    guarded("frame: chat heads", ChatHeads.onFrame),
}

Event.Draw.Subscribe("read_later_draw", function(event)
    for _, step in ipairs(frameSteps) do step(event.timeDeltaSecs) end
end)

-- Notes which dialogue option was picked, or what was acted on in case it opens a book.
Event.MiniMenuEntrySelected.Subscribe("read_later_mini_menu", guarded("options", function(event)
    -- Capture returns true when the click did something in the game rather than on a dialogue box.
    local actedInGame = Capture.onMiniMenuEntrySelected(event.entry)
    if actedInGame then Documents.acted(event.entry) end
end))

-- Notes the keys that continue dialogue or pick options, once per press.
Event.KeyDown.Subscribe("read_later_keys", guarded("key", function(event)
    if not event.isRepeat then Capture.onKeyDown(event.gameKey) end
end))

-- Listens for chatbox messages, again each time the permission is granted so no reload is needed.
Event.ChatMessage.Subscribe("read_later_chat", guarded("chat", Chatbox.onChatMessage))
if Dev.log then Dev.log("chat access: " .. (Chatbox.hasAccess and "granted" or "not granted")) end

Event.OptionalPermissionChanged.Subscribe("read_later_permissions", guarded("permissions", function(event)
    if event.permissionName ~= "chatAccess" then return end
    Chatbox.hasAccess = event.enabled == true
    if Dev.log then Dev.log("chat access " .. (Chatbox.hasAccess and "granted" or "revoked")) end
    if Chatbox.hasAccess then Event.ChatMessage.Subscribe("read_later_chat", guarded("chat", Chatbox.onChatMessage)) end
    Reader.chatAccessChanged()
end))

-- Follows the game variables for cutscenes and the full-screen dialogue setting.
Event.VarTransmit.Subscribe("read_later_vars", guarded("vars", function(event)
    local variable = event.var.id
    Cutscene.onVarTransmit(variable)
    if variable == Settings.FULL_SCREEN_VARIABLE then Settings.checkFullScreen() end
end))

-- The plugin's page in the client's Plugins window, which offers a way back to the reader after closing it. The
-- view made for it is kept in launcher, so it can be destroyed when the page is made again and at shutdown.
local launcher = nil
Event.ContentLayerReady.Subscribe("read_later_content", guarded("ribbon page", function(event)
    if launcher ~= nil then launcher:Destroy() end
    local parent = event.component
    launcher = PrettyUI.SimpleView.new(parent, { categoryID = "auto", width = parent.width,
        height = parent.height })
    launcher:AddTitle("Read Later")
    launcher:AddText("Dialogue and books you read are saved here to read again later.")
    launcher:AddText(#History.conversations .. " conversations, " .. #History.books
        .. " books saved for this character.")
    launcher:AddSimpleButton("Open reader", function() Reader.show() end)
end))

-- Reading the game's state

-- Plugins only start in game, so the game's state is read and the reader reopened once, at load.
Settings.checkFullScreen()
Cutscene.read()
Reader.restore()

-- Shutting down

function PluginShutdown()
    Event.ServerLogic.Unsubscribe("read_later_server_tick")
    Event.Draw.Unsubscribe("read_later_draw")
    Event.MiniMenuEntrySelected.Unsubscribe("read_later_mini_menu")
    Event.ChatMessage.Unsubscribe("read_later_chat")
    Event.OptionalPermissionChanged.Unsubscribe("read_later_permissions")
    Event.KeyDown.Unsubscribe("read_later_keys")
    Event.VarTransmit.Unsubscribe("read_later_vars")
    Event.ContentLayerReady.Unsubscribe("read_later_content")
    -- Saves everything, ending every conversation, and closes the windows.
    pruneAndSave(function() return false end)
    Settings.flush()
    Reader.destroy()
    ChatHeads.destroy()
    OptionButtons.finish(true) -- Puts the game's moved buttons and dialogue box back.
    if launcher ~= nil then launcher:Destroy() end
    if Debug then Debug.shutdown() end
end
