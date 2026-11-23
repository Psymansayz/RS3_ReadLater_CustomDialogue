-- Read Later: saves the text of dialogue and books as you play, and shows it in a reader window
-- with adjustable font, size, colours and spacing.

-- Debug builds install the tools in src/debug (logging, the discovery probe, debug settings). The release
-- (the main branch) has neither this flag nor src/debug.
local DEBUG = true
-- (debug builds list the names the game doesn't know, from the first module that looks one up)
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

-- An error escaping an event handler is printed once per distinct message: a failing frame handler would
-- otherwise fill the console (about 1000 lines are kept) before its first line could be read. The modules let
-- errors through, but where they make a PrettyUI window (a boundary: the reader, the current dialogue window, the
-- chat head panels, a confirmation), which they report and go on without.
local reported = {}
local function guarded(tag, handler)
    return function(...)
        local ok, err = pcall(handler, ...)
        if ok then return err end -- (the handler's result: nil if it failed)
        local message = tag .. ": " .. tostring(err)
        if reported[message] then return end
        reported[message] = true
        print("[read_later] " .. message)
    end
end

local PrettyUI = prettyui
local launcher = nil

-- History and settings are kept per character. The character is chosen at login, before plugins load, and the
-- lobby and a world hop restart the plugin, so its name is read once, here, and its settings and history loaded
-- before anything is made.
local character = GamePlayer.name()
-- TEMPORARY (dev): confirms the name is always known when the plugin loads. Remove once never seen.
if character == "" then print("[read_later] CHARNAME|the character's name was empty when the plugin loaded") end
Settings.load(character)
History.load(character)
if History.chatIcon then Chatbox.knowChatIcon() end
local inGame = false -- set by Event.GameStateChanged: the chat head panels wait for it, as the reader does

Capture.onLine = function(line, startNew)
    if Dev.log then
        Dev.log("captured " .. line.role .. (startNew and " (new conversation)" or "") .. ": "
            .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text)
    end
    History.addLine(line, startNew)
    Reader.dialogueChanged()
end

Capture.onConversationChanged = function() Reader.conversationChanged() end -- shows or hides its X
Chatbox.onSceneChanged = function() Reader.conversationChanged() end
-- A cutscene started or ended: the conversation in progress over, in the boxes and the chatbox. (The windows follow
-- Cutscene.playing themselves: Reader.tick, ChatHeads.tick.)
Cutscene.onChanged = function(playing)
    Capture.cutsceneChanged(playing)
    Chatbox.endScene()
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

-- The window kept above the game's interfaces (WindowStyle.onTop): the one the dialogue is picked in,
-- while the game's box is replaced (laid under it); none otherwise. The reader's
-- windows are made again when that changes (Reader.targetChanged, from the settings it depends on).
WindowStyle.onTop = function(key) return key == Reader.replaceTarget() end

-- The game's dialogue style (full-screen boxes or legacy), as the game reports it (on entering the game, and
-- whenever its variable is transmitted): the Dialogue box mode back to the game's own, and locked, with
-- full-screen boxes (the windows made again if the one kept on top changes: Reader.settingsChanged).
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

Reader.init(PrettyUI)
ChatHeads.init(PrettyUI)
-- A chat head panel closed with its X: no longer always shown (that panel's setting off).
ChatHeads.onClosed = function(kind)
    local key = kind == "npc" and "chatHeadsAlwaysNpc" or "chatHeadsAlwaysPlayer"
    if Settings.values[key] then Settings.set(key, false) end -- (its checkbox follows: Reader.settingsChanged)
end

if Debug then Debug.install() end
if Dev.log then Dev.log("history for '" .. character .. "': " .. #History.conversations .. " conversations") end

-- The optional chat access permission, as last reported (Event.OptionalPermissionChanged keeps it current).
Chatbox.hasAccess = Plugin.HasPermission(PluginPermissions.chatAccess) == true

-- The settings other modules keep a copy of, given to them at load and whenever a setting or the chat access
-- permission changes (Settings.onChanged), not polled. The Dialogue box mode before any window is made
-- (which one is kept on top depends on it).
-- key: the setting changed (Settings.set), or nil when any may have.
local function syncModules(key)
    local values = Settings.values
    Capture.enabled = values.readDialogueBoxes
    Documents.enabled = values.captureBooks
    -- Chatbox dialogue: as chosen, while the chat access permission is granted (the choice itself kept, so
    -- it applies again once it's granted again).
    Chatbox.enabled = values.captureChatbox and Chatbox.hasAccess
    ChatHeads.settingsChanged() -- (transparency, "always show"; and the heads again if the panels were turned on)
    OptionButtons.enabled = Settings.replacing()
    Reader.settingsChanged(key) -- (the windows' smallest sizes depend on some settings)
end
Settings.onChanged = syncModules
syncModules()

-- Everything saved and the windows closed: on leaving the game and on unloading.
local function saveAndClose()
    History.flush()
    Settings.flush()
    Reader.destroy()
    ChatHeads.destroy()
end

-- In the game (on entering it, or loading while in it): the game's dialogue style and whether a cutscene plays
-- read, and the reader opened again if it was open.
local function enterGame()
    inGame = true
    checkFullScreenSetting()
    Cutscene.read()
    Reader.restore()
end

-- Leaving the game without the plugin stopping (reconnecting, loading) saves everything and closes the windows,
-- which have no game screen to sit on; they reopen when the game screen is back. (The lobby and a world hop stop
-- the plugin: PluginShutdown.)
Event.GameStateChanged.Subscribe("read_later_state", guarded("game state", function(event)
    if event.newState == GameState.GAME then
        enterGame()
    elseif event.oldState == GameState.GAME then
        inGame = false
        saveAndClose()
    end
end))

-- Once per server tick: the dialogue's timing (the boxes themselves are read per frame, below), a cutscene told in
-- pictures, books and chatbox scenes, as the settings allow. Dialogue and books only exist in game, so capture needs
-- no login check. Each step is guarded on its own, so one module's error doesn't stop the others.
local captureStep = guarded("capture", Capture.poll)
local cutsceneStep = guarded("cutscene", Cutscene.poll) -- (one told in pictures: its interface open)
local chatboxStep = guarded("chatbox", Chatbox.tick)
local documentsStep = guarded("documents", Documents.poll)

-- Old conversations past the number kept are deleted (Settings > History), except one that can still go on
-- (ReaderState.stillGoing); at the most, the history itself drops the oldest past its 200.
local pruneStep = guarded("prune", function()
    local keep = Settings.values.conversationsKept
    if keep >= Settings.KEEP_MAX or #History.conversations <= keep then return end -- (nothing past it to delete)
    if History.prune(keep, ReaderState.stillGoing) then Reader.dialogueChanged() end
end)

-- The chat head panels and Native + told about the heads only when they or whether dialogue shows changed (after a
-- frame's read).
Capture.onHeadsChanged = function(heads, dialogueShowing)
    ChatHeads.update(heads, dialogueShowing)
    Reader.headsChanged(heads)
end

Event.ServerLogic.Subscribe("read_later_capture", function()
    if not inGame then return end -- (no dialogue, books or chat heads in the lobby)
    BoxState.serverTick() -- (the boxes looked for in the frames after it)
    captureStep()
    cutsceneStep()
    chatboxStep()
    documentsStep()
    pruneStep()
end)

-- Every frame. What runs here, and why it can't wait for a server tick:
--   * the dialogue boxes are looked for in the frames just after a server tick, and a box on screen is looked at
--     and read every frame (Capture.frame), kept in BoxState for everything that follows the box;
--   * the reader and the chat head panels follow the mouse (drags, resizes, hovers) and the game's box
--     under them is kept in place (Reader.tick, ChatHeads.tick);
--   * work put off a moment (Later): the delayed saves, windows made again outside a click; nothing while none waits.
-- Each step is guarded on its own, as on the server tick.
local laterStep = guarded("draw: later", Later.tick)
local boxStep = guarded("draw: dialogue box", Capture.frame)
local readerStep = guarded("draw: reader", Reader.tick)
local chatHeadsTickStep = guarded("draw: chat heads", ChatHeads.tick)

Event.Draw.Subscribe("read_later_draw", function(event)
    local deltaSeconds = event.timeDeltaSecs
    laterStep(deltaSeconds) -- (first: what's asked for during this frame waits for the next)
    boxStep(deltaSeconds, inGame)
    readerStep(deltaSeconds, inGame)
    if inGame then chatHeadsTickStep() end
end)

-- Which dialogue option was picked: by click or by number key. Anything else done in the game: what was acted on, for a
-- document it opens.
Event.MiniMenuEntrySelected.Subscribe("read_later_choice", guarded("choice", function(event)
    if Capture.onMiniMenuEntrySelected(event.entry) then Documents.acted(event.entry) end
end))

Event.KeyDown.Subscribe("read_later_keys", guarded("key", function(event)
    if event.isRepeat then return end
    Capture.onKeyDown(event.gameKey)
end))

-- Chatbox dialogue (only received with the optional chatAccess permission). Read, never changed.
-- Subscribed again whenever the permission is granted, so granting it needs no reload.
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
    Reader.chatAccessChanged() -- the setting greyed out, or back as it was
end))

-- The game's variables as they change: the cutscene flags, the full-screen dialogue setting. (PrettyUI follows the
-- interface lock and transparency itself.)
Event.VarTransmit.Subscribe("read_later_vars", guarded("vars", function(event)
    local variable = event.var.id
    Cutscene.onVarTransmit(variable)
    if variable == DialogueStyle.VARIABLE then checkFullScreenSetting() end
end))

-- Ribbon icon page in the client's Plugins window: a way back to the reader after closing it.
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

if character ~= "" then enterGame() end -- (loaded in the game: a player only exists there)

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
    OptionButtons.finish(true) -- every moved game button, and the dialogue box, back in place
    if launcher ~= nil then
        launcher:Destroy()
        launcher = nil
    end
    if Debug then Debug.shutdown() end
end
