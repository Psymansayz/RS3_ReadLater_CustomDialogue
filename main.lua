-- Read Later saves the text of dialogue and books as you play, and shows it in a reader window with adjustable
-- font, size, colours and spacing. This file is the entry point: it loads the character's data, connects the
-- modules to each other and subscribes to the game's events.

-- Whether this is a debug build, which installs the extra tools in src/debug; the release has neither.
local DEBUG = true
-- Debug builds collect the names the game doesn't recognise.
if DEBUG then require("src/game/game_ids").unknown = {} end

local Settings = require("src/data/settings")
local History = require("src/data/history")
local Capture = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local Cutscene = require("src/game/cutscene")
local DialogueStyle = require("src/game/dialogue_style")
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

-- Wraps an event handler so its errors are printed once per distinct message instead of flooding the console.
local reported = {}
local function guarded(tag, handler)
    return function(...)
        local ok, err = pcall(handler, ...)
        if ok then return err end
        local message = tag .. ": " .. tostring(err)
        if reported[message] then return end
        reported[message] = true
        print("[read_later] " .. message)
    end
end

local PrettyUI = prettyui
local launcher = nil

-- The character whose settings and history are loaded, which can't change while the plugin runs.
local character = GamePlayer.name
Settings.load(character)
History.load(character)
if History.chatIcon then Chatbox.knowChatIcon() end
local inGame = false -- Whether the game screen is up, so the windows have somewhere to show.

-- Deletes the oldest finished conversations beyond the number the player keeps, then saves the ones that have ended.
-- Pruning first means a conversation that won't be kept is never written.
local function pruneAndSave(isGoing)
    local keep = Settings.values.conversationsKept
    if keep < Settings.KEEP_MAX and #History.conversations > keep and History.prune(keep, isGoing) then
        Reader.dialogueChanged()
    end
    History.save(isGoing)
end
local function saveEnded() pruneAndSave(ReaderState.stillGoing) end
-- Stopping ends every conversation, including one that new dialogue could still have joined.
local function nothingGoing() return false end

Capture.onLine = function(line, startNew)
    if Dev.log then
        Dev.log("captured " .. line.role .. (startNew and " (new conversation)" or "") .. ": "
            .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text)
    end
    History.addLine(line, startNew)
    if startNew then saveEnded() end -- A new conversation ends the one before it.
    Reader.dialogueChanged()
end

Capture.onConversationChanged = function() Reader.conversationChanged() end
Capture.onConversationEnded = saveEnded
Chatbox.onSceneChanged = function()
    saveEnded()
    Reader.conversationChanged()
end
-- A cutscene starting or ending ends the conversation in progress and shows or hides the chat head panels.
Cutscene.onChanged = function(playing)
    Capture.cutsceneChanged(playing)
    ChatHeads.cutsceneChanged()
    Chatbox.endScene()
    saveEnded()
end

Chatbox.onChatIconSeen = function() History.setChatIcon() end

Chatbox.onChatLine = function(line, group)
    if Dev.log then
        Dev.log("chatbox dialogue: " .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text)
    end
    local conversation = group and History.appendTo(group, line) or History.addLine(line, false, true)
    Reader.dialogueChanged()
    return conversation
end

-- Whether a window should sit above the game's interfaces, which is true for the one the player picks dialogue in.
WindowStyle.onTop = function(key) return key == Reader.replaceTarget() end

-- Copies the game's full-screen dialogue setting into the plugin's settings when it changes.
local function checkFullScreenSetting()
    local fullScreen = DialogueStyle.fullScreen()
    if fullScreen == nil or Settings.fullScreenDialogue == fullScreen then return end
    Settings.setFullScreenDialogue(fullScreen)
    if Dev.log then Dev.log("the game's full-screen dialogue boxes are " .. (fullScreen and "on" or "off")) end
end

Capture.onLineChanged = function(line)
    History.touch(line)
    Reader.dialogueChanged()
end

Documents.onBookPage = function(title, number, paragraphs, more, source)
    local changed, key = History.setBookPage(title, number, paragraphs, more, source)
    if changed then Reader.bookChanged(key) end
end
Documents.onRetitle = History.retitleBook
-- Both pages of a spread, and any new title, are written in one save.
Documents.onRead = History.saveBooks
Documents.onScanEnded = Reader.scanEnded

Reader.init(PrettyUI)
ChatHeads.init(PrettyUI)
-- Closing a chat head panel turns off its "always show" setting.
ChatHeads.onClosed = function(kind)
    local key = kind == "npc" and "chatHeadsAlwaysNpc" or "chatHeadsAlwaysPlayer"
    if Settings.values[key] then Settings.set(key, false) end
end

if Debug then Debug.install() end
if Dev.log then Dev.log("history for '" .. character .. "': " .. #History.conversations .. " conversations") end

-- Whether the player has granted the optional chat access permission.
Chatbox.hasAccess = Plugin.HasPermission(PluginPermissions.chatAccess) == true

-- Passes the current settings on to the modules that keep their own copy, given the changed setting's key or nil.
local function syncModules(key)
    local values = Settings.values
    Capture.enabled = values.readDialogueBoxes
    Documents.enabled = values.captureBooks
    -- The player's choice is kept, so chatbox capture resumes if the permission is granted again.
    Chatbox.enabled = values.captureChatbox and Chatbox.hasAccess
    ChatHeads.settingsChanged()
    OptionButtons.enabled = Settings.replacing()
    Reader.settingsChanged(key)
    if History.sessionOnly ~= values.sessionOnlyDialogue then
        History.setSessionOnly(values.sessionOnlyDialogue)
        Reader.dialogueChanged()
        saveEnded()
    elseif key == "conversationsKept" then
        saveEnded()
    end
end
Settings.onChanged = syncModules
syncModules()

-- Saves everything and closes the windows.
local function saveAndClose()
    pruneAndSave(nothingGoing)
    Settings.flush()
    Reader.destroy()
    ChatHeads.destroy()
end

-- Reads the game's state and reopens the reader when the game screen comes up.
local function enterGame()
    inGame = true
    checkFullScreenSetting()
    Cutscene.read()
    Reader.restore()
end

-- Closes the windows while the game screen is away and brings them back when it returns.
Event.GameStateChanged.Subscribe("read_later_state", guarded("game state", function(event)
    if event.newState == GameState.GAME then
        enterGame()
    elseif event.oldState == GameState.GAME then
        inGame = false
        saveAndClose()
    end
end))

-- The work done once per server tick, each step guarded separately so one module's error doesn't stop the others.
local captureStep = guarded("capture", Capture.poll)
local cutsceneStep = guarded("cutscene", Cutscene.poll)
local chatboxStep = guarded("chatbox", Chatbox.tick)
local documentsStep = guarded("documents", Documents.poll)

-- Tells the windows that show chat heads when the heads on screen change.
Capture.onHeadsChanged = function(heads, dialogueShowing)
    ChatHeads.update(heads, dialogueShowing)
    Reader.headsChanged(heads)
end

Event.ServerLogic.Subscribe("read_later_capture", function()
    if not inGame then return end
    BoxState.serverTick()
    captureStep()
    cutsceneStep()
    chatboxStep()
    documentsStep()
end)

-- The work done every frame, which reads the dialogue box on screen and keeps the windows following the mouse.
-- Each step is guarded separately, as on the server tick.
local laterStep = guarded("draw: later", Later.tick)
local boxStep = guarded("draw: dialogue box", Capture.frame)
local readerStep = guarded("draw: reader", Reader.tick)
local chatHeadsTickStep = guarded("draw: chat heads", ChatHeads.tick)

Event.Draw.Subscribe("read_later_draw", function(event)
    local deltaSeconds = event.timeDeltaSecs
    laterStep(deltaSeconds) -- Runs first, so work asked for during this frame waits for the next one.
    boxStep(deltaSeconds, inGame)
    readerStep(deltaSeconds, inGame)
    if inGame then chatHeadsTickStep() end
end)

-- Notes which dialogue option was picked, or what was acted on in case it opens a book.
Event.MiniMenuEntrySelected.Subscribe("read_later_choice", guarded("choice", function(event)
    if Capture.onMiniMenuEntrySelected(event.entry) then Documents.acted(event.entry) end
end))

Event.KeyDown.Subscribe("read_later_keys", guarded("key", function(event)
    if event.isRepeat then return end
    Capture.onKeyDown(event.gameKey)
end))

-- Listens for chatbox messages, again each time the permission is granted so no reload is needed.
local function subscribeChat()
    Event.ChatMessage.Subscribe("read_later_chat", guarded("chat", function(event)
        Chatbox.onChatMessage(event)
    end))
end

subscribeChat()
if Dev.log then Dev.log("chat access: " .. (Chatbox.hasAccess and "granted" or "not granted")) end

Event.OptionalPermissionChanged.Subscribe("read_later_permissions", guarded("permissions", function(event)
    if event.permissionName ~= "chatAccess" then return end
    Chatbox.hasAccess = event.enabled == true
    syncModules()
    if Dev.log then Dev.log("chat access " .. (Chatbox.hasAccess and "granted" or "revoked")) end
    if Chatbox.hasAccess then subscribeChat() end
    Reader.chatAccessChanged()
end))

-- Follows the game variables for cutscenes and the full-screen dialogue setting.
Event.VarTransmit.Subscribe("read_later_vars", guarded("vars", function(event)
    local variable = event.var.id
    Cutscene.onVarTransmit(variable)
    if variable == DialogueStyle.VARIABLE then checkFullScreenSetting() end
end))

-- The plugin's page in the client's Plugins window, which offers a way back to the reader after closing it.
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

enterGame() -- The plugin only runs while a character is logged in.

function PluginShutdown()
    Event.GameStateChanged.Unsubscribe("read_later_state")
    Event.ServerLogic.Unsubscribe("read_later_capture")
    Event.Draw.Unsubscribe("read_later_draw")
    Event.MiniMenuEntrySelected.Unsubscribe("read_later_choice")
    Event.ChatMessage.Unsubscribe("read_later_chat")
    Event.OptionalPermissionChanged.Unsubscribe("read_later_permissions")
    Event.KeyDown.Unsubscribe("read_later_keys")
    Event.VarTransmit.Unsubscribe("read_later_vars")
    Event.ContentLayerReady.Unsubscribe("read_later_content")
    saveAndClose()
    OptionButtons.finish(true) -- Puts the game's moved buttons and dialogue box back.
    if launcher ~= nil then
        launcher:Destroy()
        launcher = nil
    end
    if Debug then Debug.shutdown() end
end
