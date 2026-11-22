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
local Documents = require("src/game/documents")
local Reader = require("src/ui/reader")
local OptionButtons = require("src/game/option_buttons")
local ChatHeads = require("src/ui/chat_heads")
local WindowStyle = require("src/ui/window_style")
local Later = require("src/later")
local GamePlayer = require("src/game/player")

local Debug = DEBUG and require("src/debug/debug") or nil

local function debugLog(message)
    if Debug then Debug.log(message) end
end

-- An error escaping an event handler is printed once per distinct message: a failing frame handler would
-- otherwise fill the console (about 1000 lines are kept) before its first line could be read. The modules let
-- errors through, but where they make a PrettyUI window (a boundary: the reader, the current dialogue window, the
-- chat head panels, a confirmation), which they report and go on without.
local reported = {}
local function guarded(tag, handler)
    return function(...)
        local ok, err = pcall(handler, ...)
        if ok then return end
        local message = tag .. ": " .. tostring(err)
        if reported[message] then return end
        reported[message] = true
        print("[read_later] " .. message)
    end
end

local PrettyUI = prettyui
local launcher = nil

-- History and settings are kept per character. The plugin runs from client start, through the lobby and across
-- character switches, so both are (re)loaded whenever the current name differs from the loaded one, and the
-- windows made again from the character's settings (settingsLoaded, below).
local character = nil -- (forgotten on leaving the game, and looked for on each server tick until known)
local inGame = false -- set by Event.GameStateChanged: the chat head panels wait for it, as the reader does
local settingsLoaded -- (below, once what it updates exists)

-- Returns false while no character is available.
local function useCurrentCharacter()
    local name = GamePlayer.name()
    if name == "" then return false end
    if name ~= character then
        character = name
        Settings.load(name)
        settingsLoaded()
        History.load(name)
        debugLog("history for '" .. name .. "': " .. #History.conversations .. " conversations")
        Reader.historyReloaded()
    end
    return true
end

-- The character is known for the rest of the session once found (it changes only through the lobby), so
-- the name is read only while it isn't.
local function characterKnown()
    return character ~= nil or useCurrentCharacter()
end

Capture.onLine = function(line, startNew)
    if not characterKnown() then return end
    if Debug then
        debugLog("captured " .. line.role .. (startNew and " (new conversation)" or "") .. ": "
            .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text)
    end
    History.addLine(line, startNew)
    Reader.dialogueChanged()
end

Reader.conversationInProgress = Capture.inConversation
Reader.chatConversation = Chatbox.conversation
Reader.lastChatConversation = Chatbox.lastConversation
Capture.onConversationChanged = function() Reader.conversationChanged() end -- shows or hides its X
Chatbox.onSceneChanged = function() Reader.conversationChanged() end
-- A cutscene started or ended: the chatbox scene in progress over (as the boxes' conversation is), and the windows
-- hidden but the one needed, or shown again.
Capture.onCutsceneChanged = function(playing)
    Chatbox.endScene()
    Reader.cutsceneChanged(playing)
    ChatHeads.cutsceneChanged(playing)
end

-- The game's dialogue box on screen this frame (its interface id, or nil): read once per frame (onDraw)
-- and shared by everything that asks, as the read scans every dialogue interface. The chat head panels
-- are told it on each frame's tick.
local boxOnScreen = nil
Reader.boxOnScreen = function() return boxOnScreen end

Chatbox.chatIconKnown = function() return characterKnown() and History.chatIcon end
Chatbox.onChatIconSeen = function() if characterKnown() then History.setChatIcon() end end

Chatbox.onChatLine = function(line, group)
    if Debug then debugLog("chatbox dialogue: " .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text) end
    if not characterKnown() then return nil end
    local conversation = group and History.appendTo(group, line) or History.addLine(line, false, true)
    Reader.dialogueChanged()
    return conversation
end

-- The window kept above the game's interfaces (WindowStyle.onTop): the one the dialogue is picked in,
-- while the game's box is replaced (laid under it); none otherwise. The reader's
-- windows are made again when that changes (Reader.targetChanged, from the settings it depends on).
WindowStyle.onTop = function(key) return OptionButtons.enabled and key == Reader.targetKey() end

-- The game's dialogue style (full-screen boxes or legacy), as the game reports it (on entering the game, and
-- whenever its variable is transmitted): the Dialogue box mode back to the game's own, and locked, with
-- full-screen boxes; remembered across logins.
local function checkFullScreenSetting()
    local fullScreen = Capture.readFullScreenSetting()
    if fullScreen == nil or Settings.values.gameFullScreenDialogue == fullScreen then return end
    Settings.set("gameFullScreenDialogue", fullScreen)
    -- Our windows in the layer the style calls for (WindowStyle.behindGame): made again there.
    WindowStyle.behindGame = fullScreen
    Reader.rebuild()
    debugLog("the game's full-screen dialogue boxes are " .. (fullScreen and "on" or "off"))
end

Capture.onLineChanged = function(line)
    History.touch(line)
    Reader.dialogueChanged()
end

Documents.onBookPage = function(title, number, paragraphs, more, source)
    if not characterKnown() then return end
    local changed, key = History.setBookPage(title, number, paragraphs, more, source)
    if changed then Reader.bookChanged(key) end
end

Settings.load()
-- With the game's full-screen dialogue boxes, our windows stay in the game area, below the game's own
-- interfaces: the top plugin layer is only needed to cover the game's legacy dialogue box (for
-- replacing the game's box, not used with full-screen boxes), and there they'd sit over them.
WindowStyle.behindGame = Settings.values.gameFullScreenDialogue
Reader.init(PrettyUI)
-- The settings restored: the reader and the chat head panels made again from them.
Reader.onRebuildAll = function()
    Reader.rebuild()
    ChatHeads.rebuild()
end
-- ... and the character's remembered chat icon forgotten (saved and in this session), to be found again.
Reader.onDefaultsRestored = function()
    if characterKnown() then History.clearChatIcon() end
    Chatbox.forgetChatIcon()
end
ChatHeads.init(PrettyUI)
-- A chat head panel closed with its X: no longer always shown (that panel's setting off).
ChatHeads.onClosed = function(kind)
    local key = kind == "npc" and "chatHeadsAlwaysNpc" or "chatHeadsAlwaysPlayer"
    if Settings.values[key] then Settings.set(key, false) end -- (its checkbox follows: Reader.settingsChanged)
end

if Debug then
    Debug.install({ Capture = Capture, Cutscene = Cutscene, OptionPicks = require("src/game/option_picks"),
        Chatbox = Chatbox, Documents = Documents, OptionButtons = OptionButtons, ChatHeads = ChatHeads, Reader = Reader,
        PrettyUI = PrettyUI })
end

-- The optional chat access permission, as last reported (Event.OptionalPermissionChanged keeps it current).
local chatAccess = Plugin.HasPermission(PluginPermissions.chatAccess) == true
Reader.hasChatAccess = function() return chatAccess end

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
    Chatbox.enabled = values.captureChatbox and chatAccess
    -- (no chat head panels with the game's full-screen dialogue boxes, which show their own heads, big, nor with
    -- Native +, which shows them in its box, nor with the boxes not read: Settings.chatHeadsOn)
    ChatHeads.enabled = Settings.chatHeadsOn()
    ChatHeads.alwaysVisible.npc = values.chatHeadsAlwaysNpc
    ChatHeads.alwaysVisible.player = values.chatHeadsAlwaysPlayer
    ChatHeads.followScreen = values.chatHeadsFollow
    ChatHeads.settingsChanged() -- (transparency, "always show"; and the heads again if the panels were turned on)
    OptionButtons.enabled = Settings.replacing()
    Reader.settingsChanged(key) -- (the windows' smallest sizes depend on some settings)
end
Settings.onChanged = syncModules
syncModules()

-- A character's own settings in place of those in use: everything that copies them told, and the windows made
-- again from them (opened if the reader was open for this character).
settingsLoaded = function()
    WindowStyle.behindGame = Settings.values.gameFullScreenDialogue
    syncModules()
    Reader.destroy()
    ChatHeads.rebuild()
    Reader.restore()
end

-- Everything saved and the windows closed: on leaving the game and on unloading.
local function saveAndClose()
    History.flush()
    Settings.flush()
    Reader.destroy()
    ChatHeads.destroy()
end

-- In the game (on entering it, or loading while in it): the character's history, the game's dialogue style and
-- whether a cutscene plays read, and the reader opened again if it was open.
local function enterGame()
    inGame = true
    useCurrentCharacter()
    checkFullScreenSetting()
    Cutscene.read()
    Reader.restore()
end

-- Leaving the game (lobby, login screen, world hop) saves everything and closes the window, which
-- has no game screen to sit on; it reopens when the game screen is back.
Event.GameStateChanged.Subscribe("read_later_state", guarded("game state", function(event)
    if event.newState == GameState.GAME then
        enterGame()
    elseif event.oldState == GameState.GAME then
        inGame = false
        character = nil -- (the next character's history loaded once its name is known)
        GamePlayer.forget()
        Capture.forgetCharacter()
        Chatbox.forget()
        saveAndClose()
    end
end))

-- Once per server tick: what the game's interfaces show (dialogue, books, chat heads), as the settings
-- allow. Dialogue and books only exist in game, so capture needs no login check. Each step is guarded on
-- its own, so one module's error doesn't stop the others.
local captureStep = guarded("capture", Capture.poll)
local chatboxStep = guarded("chatbox", Chatbox.tick)
local documentsStep = guarded("documents", Documents.poll)

-- A conversation is kept while it can still go on (a few seconds, or until the player does something else): not
-- pruned, nor deleted by Settings > History's "Clear dialogue".
local function stillGoing(conversation)
    return (conversation == History.currentConversation() and Capture.conversationGoing())
        or conversation == Chatbox.conversation()
end
Reader.stillGoing = stillGoing
-- Old conversations past the number kept are deleted (Settings > History); at the most, the history
-- itself drops the oldest past its 200.
local pruneStep = guarded("prune", function()
    local keep = Settings.values.conversationsKept
    if keep >= Settings.KEEP_MAX or #History.conversations <= keep then return end -- (nothing past it to delete)
    if History.prune(keep, stillGoing) then Reader.dialogueChanged() end
end)

-- The chat head panels told about the heads only when they or whether dialogue shows changed.
local function updateChatHeads()
    if Capture.takeHeadsChange() then
        ChatHeads.update(Capture.heads, Capture.dialogueShowing)
        Reader.headsChanged(Capture.heads)
    end
end
local chatHeadsStep = guarded("chat heads", updateChatHeads)

local characterStep = guarded("character", useCurrentCharacter)

-- TEMPORARY (BOXTICK): can a dialogue box show on a frame when the server tick before it saw no box loaded? (If
-- never, the per-frame check could wait for a tick that sees one.)
local boxTick = { loaded = false, frames = 0, shown = false }

Event.ServerLogic.Subscribe("read_later_capture", function()
    if not inGame then return end -- (no dialogue, books or chat heads in the lobby)
    if Debug then boxTick.loaded, boxTick.frames = Capture.anyBoxLoaded(), 0 end -- TEMPORARY (BOXTICK)
    if character == nil then characterStep() end
    captureStep()
    chatboxStep()
    documentsStep()
    pruneStep()
    chatHeadsStep()
end)

-- Every frame. What runs here, and why it can't wait for a server tick:
--   * a dialogue box on screen is read every frame (Capture.pollFast), and is told to the option buttons before
--     its text is read (OptionButtons.seen);
--   * the reader and the chat head panels follow the mouse (drags, resizes, hovers) and the game's box
--     under them is kept in place (Reader.tick, ChatHeads.tick);
--   * work put off a moment (Later): the delayed saves, windows made again outside a click; nothing while none waits.
-- Each step is guarded on its own, as on the server tick.
local laterStep = guarded("draw: later", Later.tick)
local fastPollStep = guarded("draw: fast poll", function()
    if Capture.pollFast(boxOnScreen ~= nil) then updateChatHeads() end
end)
local boxStep = guarded("draw: box on screen", function()
    if not Capture.enabled then return end
    boxOnScreen = Capture.boxOnScreen()
    if Debug then -- TEMPORARY (BOXTICK)
        boxTick.frames = boxTick.frames + 1
        if (boxOnScreen ~= nil) ~= boxTick.shown then
            boxTick.shown = boxOnScreen ~= nil
            debugLog(("BOXTICK|%s|interface %s|last tick saw a box loaded: %s|frames since that tick: %d"):format(
                boxTick.shown and "shown" or "gone", tostring(boxOnScreen), tostring(boxTick.loaded), boxTick.frames))
        end
    end
    if Debug then Capture.debugBoxLayouts() end
    if OptionButtons.enabled then OptionButtons.seen(boxOnScreen) end
end)
local readerStep = guarded("draw: reader", Reader.tick)
local chatHeadsTickStep = guarded("draw: chat heads", ChatHeads.tick)

Event.Draw.Subscribe("read_later_draw", function(event)
    local deltaSeconds = event.timeDeltaSecs
    laterStep(deltaSeconds) -- (first: what's asked for during this frame waits for the next)
    boxOnScreen = nil -- (if the read fails, or out of the game: no dialogue boxes there)
    if inGame then
        boxStep()
        fastPollStep()
    end
    readerStep(deltaSeconds, inGame)
    if inGame then chatHeadsTickStep(Reader.boxGoneFor()) end
end)

-- Which dialogue option was picked: by click or by number key.
Event.MiniMenuEntrySelected.Subscribe("read_later_choice", guarded("choice", function(event)
    Capture.onMiniMenuEntrySelected(event.entry)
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
debugLog("chat access: " .. (chatAccess and "granted" or "not granted"))

Event.OptionalPermissionChanged.Subscribe("read_later_permissions", guarded("permissions", function(event)
    if event.permissionName ~= "chatAccess" then return end
    chatAccess = event.enabled == true
    syncModules()
    debugLog("chat access " .. (chatAccess and "granted" or "revoked"))
    if chatAccess then subscribeChat() end
    Reader.chatAccessChanged() -- the setting greyed out, or back as it was
end))

-- The game's variables as they change: a dialogue box about to change (read at once), the full-screen
-- dialogue setting. (PrettyUI follows the interface lock and transparency itself.)
Event.VarTransmit.Subscribe("read_later_vars", guarded("vars", function(event)
    if Capture.onVarTransmit(event) then checkFullScreenSetting() end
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

if GamePlayer.name() ~= "" then enterGame() end -- (loaded in the game: a player only exists there)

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
