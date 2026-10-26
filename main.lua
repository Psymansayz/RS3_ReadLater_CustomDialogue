-- Read Later: saves the text of dialogue and books as you play, and shows it in a reader window
-- with adjustable font, size, colours and spacing.

local Settings = require("src/settings")
local History = require("src/history")
local Capture = require("src/capture")
local Reader = require("src/reader")
local TextClean = require("src/text_clean")
local OptionButtons = require("src/option_buttons")
local ChatHeads = require("src/chat_heads")
local WindowStyle = require("src/window_style")

local DEBUG = true -- adds Watch and Probe buttons to the Settings tab (src/probe.lua)

local GAME_STATE_GAME = 30

local PrettyUI = prettyui
local launcher = nil
local Probe = nil

local function characterName()
    local ok, name = pcall(function() return Player.GetEntity().displayName end)
    return ok and TextClean.plain(name) or ""
end

-- History is kept per character. The plugin runs from client start, through the lobby and across
-- character switches, so the history is (re)loaded whenever the current name differs from the
-- loaded one. Returns false while no character is available.
local character = nil

local function useCurrentCharacter()
    local name = characterName()
    if name == "" then return false end
    if name ~= character then
        character = name
        History.load(name)
        if DEBUG then print("[read_later] history for '" .. name .. "': " .. #History.conversations .. " conversations") end
        Reader.historyReloaded()
    end
    return true
end

Capture.onLine = function(line, startNew, separate)
    if not useCurrentCharacter() then return end
    if DEBUG then
        print("[read_later] captured " .. line.role .. (startNew and " (new conversation)" or "") .. ": "
            .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text)
    end
    History.addLine(line, startNew, separate)
    Reader.dialogueChanged()
end

Reader.conversationInProgress = Capture.inConversation
Reader.chatConversation = Capture.chatConversation
Reader.lastChatConversation = Capture.lastChatConversation
Reader.boxOnScreen = function()
    local ok, box = pcall(Capture.boxOnScreen)
    return ok and box or nil
end
Capture.onConversationChanged = function() Reader.dialogueChanged() end -- shows or hides its X

Capture.chatIconKnown = function() return useCurrentCharacter() and History.chatIcon end
Capture.onChatIconSeen = function() if useCurrentCharacter() then History.setChatIcon() end end

Capture.onChatLine = function(line, group)
    if DEBUG then print("[read_later] chatbox dialogue: " .. (line.speaker ~= "" and line.speaker .. ": " or "") .. line.text) end
    if not useCurrentCharacter() then return nil end
    local conversation = group and History.appendTo(group, line) or History.addLine(line, false, true)
    Reader.dialogueChanged()
    return conversation
end

-- "Replace native dialogue UI" works only with the game's legacy dialogue boxes (not with its "use full
-- screen dialogue boxes", which can't be laid under the reader).
local function replaceNativeUI()
    local v = Settings.values
    return v.pickOptionsInReader == true and v.gameFullScreenDialogue ~= true
end

-- The game's dialogue style (full-screen boxes or legacy): "replace native dialogue UI" off and locked
-- with full-screen boxes; remembered across logins.
local function setFullScreenDialogue(fullScreen)
    if (Settings.values.gameFullScreenDialogue == true) == fullScreen then return end
    Settings.set("gameFullScreenDialogue", fullScreen)
    if fullScreen and Settings.values.pickOptionsInReader then Settings.set("pickOptionsInReader", false) end
    OptionButtons.enabled = replaceNativeUI()
    Reader.dialogueStyleChanged()
    -- Our windows in the layer the style calls for (WindowStyle.behindGame): made again there.
    WindowStyle.behindGame = fullScreen
    Reader.rebuild()
    ChatHeads.rebuild()
    if DEBUG then print("[read_later] the game's full-screen dialogue boxes are " .. (fullScreen and "on" or "off")) end
end

-- The window kept above the game's interfaces (WindowStyle.onTop): the one the dialogue is picked in,
-- with "replace native dialogue UI" on (the game's box laid under it); none with it off. The reader's
-- windows are made again when that changes.
WindowStyle.onTop = function(key) return OptionButtons.enabled and key == Reader.targetKey() end
local onTopKey = false -- (not known yet)
local function checkOnTop()
    local key = OptionButtons.enabled and Reader.targetKey() or nil
    if onTopKey ~= false and key ~= onTopKey then Reader.rebuild() end
    onTopKey = key
end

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
    if not useCurrentCharacter() then return end
    local changed, key = History.setBookPage(title, number, paragraphs, more, source)
    if changed then Reader.bookChanged(key) end
end

Settings.load()
-- With the game's full-screen dialogue boxes, our windows stay in the game area, below the game's own
-- interfaces: the top plugin layer is only needed to cover the game's legacy dialogue box (for
-- "replace native dialogue UI", not used with full-screen boxes), and there they'd sit over them.
WindowStyle.behindGame = Settings.values.gameFullScreenDialogue == true
Reader.init(PrettyUI)
-- The game's "click-through chatbox" toggled: the reader follows it, until its own setting is chosen.
WindowStyle.onSkinsChanged = function() Reader.clickThroughChanged() end
-- "Hide title bars" toggled: the reader and the chat head panels made again, with or without them.
Reader.onTitleBarsChanged = function()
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
ChatHeads.debug = DEBUG
OptionButtons.enabled = replaceNativeUI()
OptionButtons.debug = DEBUG
-- Debug: true leaves the game's moved dialogue boxes visible under the reader, to see where they go.
OptionButtons.showMoved = false

if DEBUG then
    Probe = require("src/probe")
    Probe.start()
    pcall(function() PersistentDB:Delete("debug:fonts") end) -- the font list Probe.saveFonts left, once read
    Reader.onProbe = function() Probe.open(PrettyUI) end
    Reader.onWatch = function(on) Probe.watch(on) end
    -- Chat head cameras, matched by eye (to be hard-coded in src/chat_heads.lua).
    Reader.headCameras = ChatHeads.cameras
    Reader.onHeadCamera = function()
        local function list(c)
            return ("{ yaw = %d, pitch = %d, size = %.2f, shift = %d, height = %d }"):format(c.yaw, c.pitch, c.size, c.shift, c.height)
        end
        print("[read_later] chat head cameras: npc = " .. list(ChatHeads.cameras.npc) .. ", player = " .. list(ChatHeads.cameras.player))
        ChatHeads.refreshCameras()
    end
    Capture.debug = true
    print("[read_later] watching for documents in: " .. table.concat(Capture.documentNames(), ", "))
end

-- Leaving the game (lobby, login screen, world hop) saves everything and closes the window, which
-- has no game screen to sit on; it reopens when the game screen is back.
Event.GameStateChanged.Subscribe("read_later_state", function(e)
    if e.newState == GAME_STATE_GAME then
        useCurrentCharacter()
        checkFullScreenSetting()
        Reader.restore()
    elseif e.oldState == GAME_STATE_GAME then
        History.flush()
        Settings.flush()
        Reader.destroy()
        ChatHeads.destroy()
    end
end)

-- Dialogue and books only exist in game, so capture needs no login check.
Event.ServerLogic.Subscribe("read_later_capture", function()
    local v = Settings.values
    Capture.enabled.dialogue = v.captureDialogue
    Capture.enabled.choices = v.captureDialogue -- (option lists are part of the dialogue)
    Capture.enabled.books = v.captureBooks
    Capture.enabled.messages = v.captureMessages
    Capture.enabled.narration = v.captureNarration
    -- Chatbox dialogue: as chosen, while the chat access permission is granted (the choice itself kept, so
    -- it applies again once it's granted again).
    local okAccess, access = pcall(function() return Plugin.HasPermission(PluginPermissions.chatAccess) end)
    Capture.enabled.chatbox = v.captureChatbox ~= false and okAccess and access == true
    OptionButtons.enabled = replaceNativeUI()
    local ok, err = pcall(Capture.poll)
    if not ok then print("[read_later] capture error: " .. tostring(err)) end
    -- Old conversations past the number kept are deleted (Settings > History); at the most, the
    -- history itself drops the oldest past its 200.
    local keep = tonumber(v.conversationsKept) or Settings.KEEP_MAX
    if keep < Settings.KEEP_MAX then
        local okPrune, pruned = pcall(History.prune, math.max(0, math.floor(keep)), function(conversation)
            -- Kept while it can still go on (a few seconds, or until the player does something else).
            return (conversation == History.currentConversation() and Capture.conversationGoing())
                or conversation == Capture.chatConversation()
        end)
        if okPrune and pruned then Reader.dialogueChanged() end
    end
    ChatHeads.enabled = v.chatHeadPanels ~= false
    ChatHeads.alwaysVisible.npc = v.chatHeadsAlwaysNpc == true
    ChatHeads.alwaysVisible.player = v.chatHeadsAlwaysPlayer == true
    ChatHeads.headsOnly = v.chatHeadsOnly == true
    ChatHeads.followScreen = v.chatHeadsFollow == true
    local okHeads, headsErr = pcall(ChatHeads.update, Capture.heads, Capture.dialogueShowing)
    if not okHeads then print("[read_later] chat head error: " .. tostring(headsErr)) end
end)

local layersSaved = false
local scrollInfoSaved = false

Event.Draw.Subscribe("read_later_draw", function(e)
    pcall(WindowStyle.tick) -- (windows without title bars: their move grips kept in place)
    -- Debug, once the game screen is up: the game's layers saved, to find one behind its full-screen dialogue.
    if DEBUG and not layersSaved then
        local ok, saved = pcall(Probe.saveLayers)
        layersSaved = not ok or saved == true
    end
    -- Debug, once: how the chatbox lets clicks through but keeps the wheel (Probe.saveScrollInfo).
    if DEBUG and not scrollInfoSaved then
        local ok, saved = pcall(Probe.saveScrollInfo)
        scrollInfoSaved = not ok or saved == true
        if not ok then print("[read_later] couldn't save the chatbox's scroll setup: " .. tostring(saved)) end
    end
    -- A dialogue box about to change is read every frame for a moment (Capture.requestPoll).
    local okFast, polled = pcall(Capture.pollFast)
    if not okFast then
        print("[read_later] capture error: " .. tostring(polled))
    elseif polled then
        pcall(ChatHeads.update, Capture.heads, Capture.dialogueShowing)
    end
    if OptionButtons.enabled then
        local okBox, box = pcall(Capture.boxOnScreen)
        OptionButtons.seen(okBox and box or nil) -- a new box under the reader before its text is read
    end
    Reader.tick(e.timeDeltaSecs)
    local okHeads, headsErr = pcall(ChatHeads.tick, e.timeDeltaSecs)
    if not okHeads then print("[read_later] chat head error: " .. tostring(headsErr)) end
    checkOnTop()
    History.tick(e.timeDeltaSecs)
    Settings.tick(e.timeDeltaSecs)
end)

-- Which dialogue option was picked: by click or by number key.
Event.MiniMenuEntrySelected.Subscribe("read_later_choice", function(e)
    local ok, err = pcall(Capture.onMiniMenuEntrySelected, e.entry)
    if not ok then print("[read_later] choice error: " .. tostring(err)) end
end)

-- Chatbox dialogue (only received with the optional chatAccess permission). Read, never changed.
-- Subscribed again whenever the permission is granted, so granting it needs no reload.
local function hasChatAccess()
    local ok, granted = pcall(function() return Plugin.HasPermission(PluginPermissions.chatAccess) end)
    return ok and granted == true
end

local function subscribeChat()
    Event.ChatMessage.Subscribe("read_later_chat", function(e)
        local ok, err = pcall(Capture.onChatMessage, e)
        if not ok then print("[read_later] chat capture error: " .. tostring(err)) end
    end)
end

subscribeChat()
if DEBUG then print("[read_later] chat access: " .. (hasChatAccess() and "granted" or "not granted")) end

Event.OptionalPermissionChanged.Subscribe("read_later_permissions", function(e)
    local ok, name, enabled = pcall(function() return e.permissionName, e.enabled end)
    if not ok or name ~= "chatAccess" then return end
    if DEBUG then print("[read_later] chat access " .. (enabled and "granted" or "revoked")) end
    if enabled then subscribeChat() end
    Reader.chatAccessChanged() -- the setting greyed out, or back as it was
end)

Event.KeyDown.Subscribe("read_later_choice", function(e)
    if not e.isRepeat then pcall(Capture.onKeyDown, e.gameKey) end
end)

-- The game sets this var as a dialogue box changes: read it at once rather than on the next tick.
local DIALOGUE_UPDATE_VAR = "CHAT_V3_UPDATE_INTERFACE"

Event.VarTransmit.Subscribe("read_later_vars", function(e)
    WindowStyle.onVarTransmit(e) -- lock and transparency, for the reader and the chat head panels
    local ok, name = pcall(function() return e.var.configName end)
    if ok and name == DIALOGUE_UPDATE_VAR then Capture.requestPoll() end
    if ok and name == Capture.FULL_SCREEN_VAR then checkFullScreenSetting() end
end)

-- Ribbon icon page in the client's Plugins window: a way back to the reader after closing it.
Event.ContentLayerReady.Subscribe("read_later_content", function(e)
    if launcher ~= nil then pcall(function() launcher:Destroy() end) end
    local parent = e.component
    launcher = PrettyUI.SimpleView.new(parent, { width = parent.width, height = parent.height })
    launcher:AddTitle("Read Later")
    launcher:AddText("Dialogue and books you read are saved here to read again later.")
    launcher:AddText(#History.conversations .. " conversations, " .. #History.books .. " books saved for this character.")
    launcher:AddSimpleButton("Open reader", function() Reader.show() end)
end)

useCurrentCharacter()
checkFullScreenSetting()
Reader.restore() -- waits for the game screen

function PluginShutdown()
    Event.GameStateChanged.Unsubscribe("read_later_state")
    Event.ServerLogic.Unsubscribe("read_later_capture")
    Event.Draw.Unsubscribe("read_later_draw")
    Event.MiniMenuEntrySelected.Unsubscribe("read_later_choice")
    Event.ChatMessage.Unsubscribe("read_later_chat")
    Event.OptionalPermissionChanged.Unsubscribe("read_later_permissions")
    Event.KeyDown.Unsubscribe("read_later_choice")
    Event.VarTransmit.Unsubscribe("read_later_vars")
    Event.ContentLayerReady.Unsubscribe("read_later_content")
    History.flush()
    Settings.flush()
    Reader.destroy()
    ChatHeads.destroy()
    OptionButtons.finish(true) -- every moved game button, and the dialogue box, back in place
    if launcher ~= nil then pcall(function() launcher:Destroy() end) launcher = nil end
    if Probe ~= nil then Probe.shutdown() end
end
