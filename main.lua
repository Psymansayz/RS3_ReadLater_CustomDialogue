-- Read Later: saves the text of dialogue and books as you play, and shows it in a reader window
-- with adjustable font, size, colours and spacing.

local Settings = require("src/data/settings")
local History = require("src/data/history")
local Capture = require("src/game/capture")
local Reader = require("src/ui/reader")
local OptionButtons = require("src/game/option_buttons")
local ChatHeads = require("src/ui/chat_heads")
local WindowStyle = require("src/ui/window_style")
local GamePlayer = require("src/game/player")

-- Debug builds install the tools in src/debug (logging, the discovery probe, debug settings). The release
-- (the main branch) has neither this flag nor src/debug.
local DEBUG = true
local Debug = DEBUG and require("src/debug/debug") or nil

local function debugLog(message)
    if Debug then Debug.log(message) end
end

-- An error escaping an event handler is printed once per distinct message: a failing frame handler would
-- otherwise fill the console (about 1000 lines are kept) before its first line could be read. This is the
-- only place errors are caught; the modules let them through.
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

-- History is kept per character. The plugin runs from client start, through the lobby and across
-- character switches, so the history is (re)loaded whenever the current name differs from the
-- loaded one. Returns false while no character is available.
local character = nil -- (forgotten on leaving the game, and looked for on each server tick until known)
local inGame = false -- set by Event.GameStateChanged: the chat head panels wait for it, as the reader does

local function useCurrentCharacter()
    local name = GamePlayer.name()
    if name == "" then return false end
    if name ~= character then
        character = name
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

Capture.onLine = function(line, startNew, separate)
    if not characterKnown() then return end
    if Debug then
        debugLog("captured " .. line.role .. (startNew and " (new conversation)" or "") .. ": "
            .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text)
    end
    History.addLine(line, startNew, separate)
    Reader.dialogueChanged()
end

Reader.conversationInProgress = Capture.inConversation
Reader.chatConversation = Capture.chatConversation
Reader.lastChatConversation = Capture.lastChatConversation
Capture.onConversationChanged = function() Reader.dialogueChanged() end -- shows or hides its X
-- A cutscene started or ended: the windows hidden but the one needed, or shown again.
Capture.onCutsceneChanged = function(playing)
    Reader.cutsceneChanged(playing)
    ChatHeads.inCutscene = playing -- (its panels follow on the next frame: ChatHeads.tick)
end

-- The game's dialogue box on screen this frame (its interface id, or nil): read once per frame (onDraw)
-- and shared by everything that asks, as the read scans every dialogue interface. The chat head panels
-- are told it on each frame's tick.
local boxOnScreen = nil
Reader.boxOnScreen = function() return boxOnScreen end

Capture.chatIconKnown = function() return characterKnown() and History.chatIcon end
Capture.onChatIconSeen = function() if characterKnown() then History.setChatIcon() end end

Capture.onChatLine = function(line, group)
    if Debug then debugLog("chatbox dialogue: " .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text) end
    if not characterKnown() then return nil end
    local conversation = group and History.appendTo(group, line) or History.addLine(line, false, true)
    Reader.dialogueChanged()
    return conversation
end

-- "Replace native dialogue UI". Settings keep it off while the game uses its full screen dialogue boxes,
-- which can't be laid under the reader.
local function replaceNativeUI()
    return Settings.values.pickOptionsInReader
end

-- The game's dialogue style (full-screen boxes or legacy): "replace native dialogue UI" off and locked
-- with full-screen boxes; remembered across logins.
local function setFullScreenDialogue(fullScreen)
    if (Settings.values.gameFullScreenDialogue == true) == fullScreen then return end
    Settings.set("gameFullScreenDialogue", fullScreen)
    if fullScreen and Settings.values.pickOptionsInReader then Settings.set("pickOptionsInReader", false) end
    OptionButtons.enabled = replaceNativeUI()
    -- Our windows in the layer the style calls for (WindowStyle.behindGame): made again there.
    WindowStyle.behindGame = fullScreen
    Reader.rebuild()
    debugLog("the game's full-screen dialogue boxes are " .. (fullScreen and "on" or "off"))
end

-- The window kept above the game's interfaces (WindowStyle.onTop): the one the dialogue is picked in,
-- with "replace native dialogue UI" on (the game's box laid under it); none with it off. The reader's
-- windows are made again when that changes (Reader.targetChanged, from the settings it depends on).
WindowStyle.onTop = function(key) return OptionButtons.enabled and key == Reader.targetKey() end

-- The setting read as the game reports it; failing that, told by which kind of box the game shows.
local function checkFullScreenSetting()
    local fullScreen = Capture.readFullScreenSetting()
    if fullScreen ~= nil then setFullScreenDialogue(fullScreen) end
end

Capture.onDialogueStyle = function(fullScreen)
    if Capture.readFullScreenSetting() == nil then setFullScreenDialogue(fullScreen) end
end

Capture.onChoiceMade = function(line)
    History.touch(line)
    Reader.dialogueChanged()
end

Capture.onBookPage = function(title, number, paragraphs, more, source)
    if not characterKnown() then return end
    local changed, key = History.setBookPage(title, number, paragraphs, more, source)
    if changed then Reader.bookChanged(key) end
end

Settings.load()
-- With the game's full-screen dialogue boxes, our windows stay in the game area, below the game's own
-- interfaces: the top plugin layer is only needed to cover the game's legacy dialogue box (for
-- "replace native dialogue UI", not used with full-screen boxes), and there they'd sit over them.
WindowStyle.behindGame = Settings.values.gameFullScreenDialogue == true
Reader.init(PrettyUI)
-- The settings restored: the reader and the chat head panels made again from them.
Reader.onRebuildAll = function()
    OptionButtons.enabled = replaceNativeUI() -- (before the windows are made: which one is on top)
    Reader.rebuild()
    ChatHeads.rebuild()
end
ChatHeads.init(PrettyUI)
-- A chat head panel closed with its X: no longer always shown (that panel's setting off).
ChatHeads.onClosed = function(kind)
    local key = kind == "npc" and "chatHeadsAlwaysNpc" or "chatHeadsAlwaysPlayer"
    if Settings.values[key] == true then
        Settings.set(key, false)
        Reader.settingChanged(key)
    end
end
OptionButtons.enabled = replaceNativeUI()

if Debug then
    Debug.install({ Capture = Capture, OptionButtons = OptionButtons, ChatHeads = ChatHeads, Reader = Reader,
        PrettyUI = PrettyUI })
end

-- The optional chat access permission, as last reported (Event.OptionalPermissionChanged keeps it current).
local function hasChatAccess()
    return Plugin.HasPermission(PluginPermissions.chatAccess) == true
end
local chatAccess = hasChatAccess()
Reader.hasChatAccess = function() return chatAccess end

-- Leaving the game (lobby, login screen, world hop) saves everything and closes the window, which
-- has no game screen to sit on; it reopens when the game screen is back.
Event.GameStateChanged.Subscribe("read_later_state", guarded("game state", function(event)
    if event.newState == GameState.GAME then
        inGame = true
        useCurrentCharacter()
        checkFullScreenSetting()
        Capture.readCutscene()
        Reader.restore()
    elseif event.oldState == GameState.GAME then
        inGame = false
        character = nil -- (the next character's history loaded once its name is known)
        History.flush()
        Settings.flush()
        Reader.destroy()
        ChatHeads.destroy()
    end
end))

-- Once per server tick: what the game's interfaces show (dialogue, books, chat heads), as the settings
-- allow. Dialogue and books only exist in game, so capture needs no login check. Each step is guarded on
-- its own, so one module's error doesn't stop the others.
local captureStep = guarded("capture", function()
    local values = Settings.values
    Capture.enabled.dialogue = values.captureDialogue
    Capture.enabled.choices = values.captureDialogue -- (option lists are part of the dialogue)
    Capture.enabled.books = values.captureBooks
    Capture.enabled.messages = values.captureMessages
    Capture.enabled.narration = values.captureNarration
    -- Chatbox dialogue: as chosen, while the chat access permission is granted (the choice itself kept, so
    -- it applies again once it's granted again).
    Capture.enabled.chatbox = values.captureChatbox ~= false and chatAccess
    Capture.poll()
end)

-- Old conversations past the number kept are deleted (Settings > History); at the most, the history
-- itself drops the oldest past its 200.
local pruneStep = guarded("prune", function()
    local keep = Settings.settledKeep()
    if keep >= Settings.KEEP_MAX then return end
    local pruned = History.prune(keep, function(conversation)
        -- Kept while it can still go on (a few seconds, or until the player does something else).
        return (conversation == History.currentConversation() and Capture.conversationGoing())
            or conversation == Capture.chatConversation()
    end)
    if pruned then Reader.dialogueChanged() end
end)

local chatHeadsStep = guarded("chat heads", function()
    local values = Settings.values
    -- (none with the game's full-screen dialogue boxes, which show their own heads, big)
    ChatHeads.enabled = values.chatHeadPanels ~= false and values.gameFullScreenDialogue ~= true
    ChatHeads.alwaysVisible.npc = values.chatHeadsAlwaysNpc == true
    ChatHeads.alwaysVisible.player = values.chatHeadsAlwaysPlayer == true
    ChatHeads.followScreen = values.chatHeadsFollow == true
    ChatHeads.update(Capture.heads, Capture.dialogueShowing)
end)

local characterStep = guarded("character", useCurrentCharacter)

Event.ServerLogic.Subscribe("read_later_capture", function()
    if inGame and character == nil then characterStep() end
    captureStep()
    pruneStep()
    if inGame then chatHeadsStep() end
end)

-- Every frame. What runs here, and why it can't wait for a server tick:
--   * a dialogue box about to change is read every frame for a moment (Capture.pollFast, after
--     Capture.requestPoll), and the box on screen is told before its text is read (OptionButtons.seen);
--   * the reader and the chat head panels follow the mouse (drags, resizes, hovers) and the game's box
--     under them is kept in place (Reader.tick, ChatHeads.tick);
--   * the delayed saves of the history and the settings (History.tick, Settings.tick).
-- Each step is guarded on its own, as on the server tick.
local fastPollStep = guarded("draw: fast poll", function()
    if Capture.pollFast() and inGame then ChatHeads.update(Capture.heads, Capture.dialogueShowing) end
end)
local boxStep = guarded("draw: box on screen", function()
    boxOnScreen = Capture.boxOnScreen()
    if OptionButtons.enabled then OptionButtons.seen(boxOnScreen) end
end)
-- Switching "replace native dialogue UI" during a dialogue moves the game's box between the reader and the
-- chatbox mid-line, so it's locked while a box is up. It's freed only once no box has been up for a moment,
-- so the checkbox doesn't flicker between one box and the next.
local boxGoneFor = math.huge
local replaceLockStep = guarded("draw: replace lock", function(deltaSeconds)
    boxGoneFor = boxOnScreen ~= nil and 0 or boxGoneFor + deltaSeconds
    Reader.setReplaceLocked(boxGoneFor < WindowStyle.HIDE_DELAY)
end)
local readerStep = guarded("draw: reader", Reader.tick)
local chatHeadsTickStep = guarded("draw: chat heads", ChatHeads.tick)
local historyStep = guarded("draw: history", History.tick)
local settingsStep = guarded("draw: settings", Settings.tick)

Event.Draw.Subscribe("read_later_draw", function(event)
    local deltaSeconds = event.timeDeltaSecs
    fastPollStep()
    boxOnScreen = nil -- (if the read fails)
    boxStep()
    replaceLockStep(deltaSeconds)
    readerStep(deltaSeconds, inGame)
    if inGame then chatHeadsTickStep(deltaSeconds, boxOnScreen ~= nil) end
    historyStep(deltaSeconds)
    settingsStep(deltaSeconds)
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
        Capture.onChatMessage(event)
    end))
end

subscribeChat()
debugLog("chat access: " .. (chatAccess and "granted" or "not granted"))

Event.OptionalPermissionChanged.Subscribe("read_later_permissions", guarded("permissions", function(event)
    if event.permissionName ~= "chatAccess" then return end
    chatAccess = event.enabled == true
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

inGame = useCurrentCharacter() -- (a player only exists in game)
checkFullScreenSetting()
if inGame then Capture.readCutscene() end
Reader.restore() -- waits for the game screen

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
    History.flush()
    Settings.flush()
    Reader.destroy()
    ChatHeads.destroy()
    OptionButtons.finish(true) -- every moved game button, and the dialogue box, back in place
    if launcher ~= nil then
        launcher:Destroy()
        launcher = nil
    end
    if Debug then Debug.shutdown() end
end
