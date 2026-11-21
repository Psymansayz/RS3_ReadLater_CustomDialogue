-- Reads the dialogue boxes' text from the game's own interfaces, once per server tick, and every frame while a box is
-- up (documents: src/game/documents.lua; dialogue in the chatbox: src/game/chatbox.lua).
-- Interfaces and their parts are known by the game's names for them (id.Interface, id.Component: the part
-- names below follow the interface's, "CHAT_V2_LEFT__TITLE_TEXT"), turned into ids once at load (GameIDs).
-- An interface the game doesn't know is left out; a part it doesn't know leaves that box read generically.
-- Known layouts:
--   CHAT_V2_LEFT, CHAT_V2_RIGHT   a line:    TITLE_TEXT = speaker, CHAT_TEXT = text
--   CHOICE_V2 (and its overlay and FREM versions)   options: BORDER = title (in a dynamic child), options and
--                                 "1." numbers elsewhere
--   Other dialogue interfaces (CHAT_V2 overlays, CHAT_V3, message boxes, ...) are read generically.
-- Before text arrives, labels hold placeholders ("Name", "(Text)", "X"); those reads are skipped.
-- The game's components are read directly: seen in game, a part that's missing, or of a box that isn't loaded,
-- reads nil, and a closed box's components can still be read. Anything unexpected is reported by main's guard.

local GameIDs = require("src/game/game_ids")
local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local OptionButtons = require("src/game/option_buttons")
local InterfaceText = require("src/game/interface_text")
local Documents = require("src/game/documents")

local Capture = {}

-- Callbacks set by main.lua.
Capture.onLine = nil      -- function(line, startNew): startNew = the first line of a new conversation
Capture.onLineChanged = nil -- function(line): an already reported line changed (a choice's `chosen` option, or
-- its speakers named from its box's heads)
Capture.onConversationChanged = nil -- function(): Capture.inConversation() changed
Capture.onCutsceneChanged = nil -- function(playing): a cutscene started or ended (Capture.inCutscene)

-- messages / narration: game messages and narration that would start a conversation of their own.
-- (boxes: the game's dialogue boxes read, everything in them saved; the Dialogue tab filters what it shows)
Capture.enabled = { boxes = true }
-- Debug hooks (src/debug/capture_debug.lua), set only in debug builds: log(message), layout(spec,
-- labels).
Capture.debug = nil

local function log(message)
    if Capture.debug then Capture.debug.log(message) end
end

local PLACEHOLDERS = InterfaceText.PLACEHOLDERS
local partID, get, findLabel = InterfaceText.partID, InterfaceText.get, InterfaceText.findLabel
local labelText, isLoaded, visibleLabels = InterfaceText.labelText, InterfaceText.isLoaded, InterfaceText.visibleLabels

local NEW_CONVERSATION_TICKS = 8 -- ~5 s with no dialogue open ends a conversation
-- A conversation counts as finished (it can be deleted) sooner: once no dialogue has been open for
-- this many ticks (~1.2 s). Dialogue coming back within NEW_CONVERSATION_TICKS reopens it.
local FINISHED_TICKS = 2

-- Speech. Specs with speaker and text parts (their static ids found at load: speakerID, textID) have a
-- verified layout; the others are read generically
-- (see readGenericSpeech) until their layout is known. In debug builds, generic reads log each label's
-- static id so the layout can be pinned down.
local DIALOGUE = {
    -- (heads: the parts holding its chat heads, by name; the overlays have the same parts as their boxes, seen in the
    -- game's part names)
    { name = "CHAT_V2_LEFT", role = "npc", speaker = "TITLE_TEXT", text = "CHAT_TEXT", heads = { "CHATHEAD_1" } },
    { name = "CHAT_V2_RIGHT", role = "player", speaker = "TITLE_TEXT", text = "CHAT_TEXT", heads = { "CHATHEAD_1" } },
    { name = "CHAT_V2_LEFT_OVERLAY", role = "npc", speaker = "TITLE_TEXT", text = "CHAT_TEXT",
        heads = { "CHATHEAD_1" } },
    { name = "CHAT_V2_RIGHT_OVERLAY", role = "player", speaker = "TITLE_TEXT", text = "CHAT_TEXT",
        heads = { "CHATHEAD_1" } },
    -- Two speakers at once (pair). Seen in game: its title is always empty, the game showing only the two heads, so
    -- its speakers are named from its heads (namedByHeads: the one box whose names come from its models).
    { name = "CHAT_V2_PAIR", speaker = "TITLE_TEXT", text = "CHAT_TEXT", heads = { "CHATHEAD_LEFT", "CHATHEAD_RIGHT" },
        pair = true, namedByHeads = true },
    { name = "CHAT_V3", heads = { "CHATHEAD_L", "CHATHEAD_R" } },
    { name = "CHAT_V3_OVERLAY", heads = { "CHATHEAD_L", "CHATHEAD_R" } },
    -- A cutscene's subtitles: not a dialogue box, but text to read and replace as one (seen in game: one text part,
    -- TEXT, with a copy for its drop shadow; nobody named; hidden for a moment between lines while it stays open).
    -- Never continued (noContinue): the game moves it on by itself. Every line of one cutscene in one
    -- conversation (subtitles).
    { name = "CUTSCENE_SUBTITLE_PANEL", text = "TEXT", noContinue = true, subtitles = true },
}

-- Message and item boxes have no speaker: every visible label is read, minus the continue prompt.
local NARRATION = {
    { name = "MESBOX_V2" },
    { name = "OBJBOX_V2" },
    { name = "OBJBOX_OVERLAY_V2" },
}
local NARRATION_SKIP = {
    ["Click here to continue"] = true, ["Click to continue"] = true, ["Continue"] = true,
    ["Press space to continue"] = true,
}
-- What an item box can show a moment before its real line: saved as shown (it may be all the box ever says, and
-- is continued like any other), and replaced by the real line if one follows in the same box.
local BOX_FILLER = {
    ["You have just been handed this item!"] = true,
}

local CHOICES = {
    -- (title: the part holding the prompt; skip: other parts that aren't options)
    { name = "CHOICE_V2", title = "BORDER" },
    -- (the same layout, by their parts' names; not seen in game yet)
    { name = "CHOICE_V2_OVERLAY", title = "BORDER" },
    { name = "CHOICE_V2_FREM", title = "BORDER" },
    -- Full-screen options (seen in game): the prompt, the player's name, and the options made as dynamic
    -- labels in CHOICE_BUTTONS_DRAW (with their numbers).
    -- Workaround: it stays loaded and shown, without options, all through a full-screen conversation,
    -- so only options count.
    { name = "CHAT_V3_CHOICE", title = "TITLE_TEXT", skip = { "CHAT_RIGHT_NAME_TEXT" } },
    { name = "MULTICHOICE" },
}
local CHOICE_DEFAULT_TITLE = "Select an Option"
-- Prompts that say nothing about the options (not kept as the line's text).
local DEFAULT_TITLES = { [CHOICE_DEFAULT_TITLE] = true, ["Choose an option . . ."] = true }

-- Each box given its interface id, from its name; the ones the game doesn't know left out.
DIALOGUE = GameIDs.withInterfaces(DIALOGUE)
NARRATION = GameIDs.withInterfaces(NARRATION)
CHOICES = GameIDs.withInterfaces(CHOICES)
for _, spec in ipairs(CHOICES) do spec.noContinue = true end -- (an options box is picked from, not continued)

-- Each speech box's chat head parts (spec.headIDs), their static ids found by name (a name the game doesn't know is
-- left out, and reported in debug builds); the box under the reader has them hidden (OptionButtons.setHeadParts).
for _, spec in ipairs(DIALOGUE) do
    spec.headIDs = {}
    for _, part in ipairs(spec.heads or {}) do
        local staticID = partID(spec, part)
        if staticID ~= nil then spec.headIDs[#spec.headIDs + 1] = staticID end
    end
    OptionButtons.setHeadParts(spec.interfaceID, spec.headIDs)
end

-- Speech boxes with a known layout: their parts' static ids (all known, or the box is read generically). A box
-- that names nobody (no speaker part) has only its text.
for _, spec in ipairs(DIALOGUE) do
    local speakerID, textID = partID(spec, spec.speaker), partID(spec, spec.text)
    if textID ~= nil and (speakerID ~= nil or spec.speaker == nil) then
        spec.speakerID, spec.textID = speakerID, textID
    end
end

-- A box's continue button (its CLICK_CONTINUE_BUTTON part, for the boxes that have one), which shows only while
-- the box waits to be continued. Seen in game: some boxes move on by themselves, that part (and its hover and
-- press states) hidden, though the click layer (CLICK_CONTINUE) still shows. The click layer is the one laid under
-- the reader (OptionButtons.setContinuePart). (Neither is looked for under any other names: a box with no click layer
-- isn't clicked to continue; the full-screen boxes' never matter, as nothing is laid under the reader while the
-- game uses them.)
for _, list in ipairs({ DIALOGUE, NARRATION }) do
    for _, spec in ipairs(list) do
        spec.continueButtonID = GameIDs.staticID(spec.name .. "__CLICK_CONTINUE_BUTTON", true)
        local clickID = GameIDs.staticID(spec.name .. "__CLICK_CONTINUE", true)
        if clickID ~= nil then OptionButtons.setContinuePart(spec.interfaceID, clickID) end
    end
end

-- The labels of an options box that aren't options, by static id (spec.skipIDs): its prompt (spec.titleID)
-- and any others it lists.
for _, spec in ipairs(CHOICES) do
    spec.titleID = partID(spec, spec.title)
    if spec.titleID ~= nil then
        spec.skipIDs = { [spec.titleID] = true }
        for _, part in ipairs(spec.skip or {}) do
            local staticID = partID(spec, part)
            if staticID ~= nil then spec.skipIDs[staticID] = true end
        end
    end
end

-- The game's "use full screen dialogue boxes" setting: bit 23 of the variable OPTION_TOGGLE3 (seen in
-- game: it went 8397073 <-> 8465 as the setting was toggled, set while on, and read on every login). Returns nil
-- if the game doesn't know the variable by this name.
local FULL_SCREEN_BIT = 1 << 23

-- A player variable's value, or nil if the game doesn't know it by this name (it reads nil).
local function flag(name)
    local variable = var.VarPlayer[name]
    return variable and variable.value
end

function Capture.readFullScreenSetting()
    local value = flag("OPTION_TOGGLE3")
    if value == nil then return nil end
    return value & FULL_SCREEN_BIT ~= 0
end

-- The full-screen setting's variable, watched through Event.VarTransmit (resolved once here; compared by id).
local FULL_SCREEN_VAR = GameIDs.variable("OPTION_TOGGLE3")

-- A cutscene playing (Capture.inCutscene), from the flags the game holds in CUTSCENE_VAR: CUTSCENE_STATUS (set by
-- full cutscenes) or CUTSCENE_HIDETOPLEVELFEATURES (the game hiding its own interfaces: seen in every cutscene so
-- far, and alone with CUTSCENE_AID_OLD in one told in dialogue boxes that left STATUS unset), unless
-- CUTSCENE_KEEP_UI asks for the interface to stay (not seen set yet). The game transmits the whole CUTSCENE_VAR, so a
-- change of it is when the flags are read. Capture.onCutsceneChanged, if set, is called as a cutscene starts or
-- ends.
local CUTSCENE_VAR = GameIDs.variable("CUTSCENE_VAR")
Capture.inCutscene = false

-- Cutscenes that don't set CUTSCENE_VAR: one told in still pictures (IMAGE_SEQUENCE, seen in game replaying
-- "Opening cutscene"). One counts while its interface is open, checked once per server tick (Capture.poll).
local IMAGE_SEQUENCE = GameIDs.interface("IMAGE_SEQUENCE")
local cutsceneVarSet, cutsceneInterfaceOpen = false, false

-- A cutscene's subtitles are being shown: they go in one conversation (pollSpeech), until the cutscene ends.
local subtitleScene = false

-- A cutscene starting or ending always starts or ends a conversation: whatever is open (in the dialogue boxes, or a
-- scene in the chatbox) ends there, and the next line starts a new one. (Below, with the state it ends.)
local endConversations

local function updateCutscene()
    local playing = cutsceneVarSet or cutsceneInterfaceOpen
    if playing == Capture.inCutscene then return end
    local wasInConversation = Capture.inConversation()
    endConversations()
    Capture.inCutscene = playing
    subtitleScene = false -- (the next cutscene's subtitles a conversation of their own)
    if Capture.onCutsceneChanged then Capture.onCutsceneChanged(playing) end
    -- (a subtitled cutscene's conversation goes on till it ends: Capture.inConversation)
    if Capture.inConversation() ~= wasInConversation and Capture.onConversationChanged then
        Capture.onConversationChanged()
    end
end

-- Whether a cutscene is playing now, read from the game (unknown counts as none).
function Capture.readCutscene()
    local status, hidesInterface = flag("CUTSCENE_STATUS"), flag("CUTSCENE_HIDETOPLEVELFEATURES")
    local keepsInterface = flag("CUTSCENE_KEEP_UI")
    cutsceneVarSet = (status == 1 or hidesInterface == 1) and keepsInterface ~= 1
    if Capture.debug then
        log(("cutscene flags: status %s, hides the interface %s, keeps it %s"):format(tostring(status),
            tostring(hidesInterface), tostring(keepsInterface)))
    end
    updateCutscene()
end

-- Event.VarTransmit. Returns true if the full-screen dialogue setting may have changed.
function Capture.onVarTransmit(event)
    local changed = event.var.id
    if changed == CUTSCENE_VAR then Capture.readCutscene() end
    return changed == FULL_SCREEN_VAR
end

-- Every dialogue box: speech, then message boxes, then options.
local ALL_BOXES = {}
for _, list in ipairs({ DIALOGUE, NARRATION, CHOICES }) do
    for _, spec in ipairs(list) do ALL_BOXES[#ALL_BOXES + 1] = spec end
end

local DIALOGUE_INTERFACES = {} -- interfaceID -> true, for telling "continue" clicks from others
for _, spec in ipairs(ALL_BOXES) do DIALOGUE_INTERFACES[spec.interfaceID] = true end

-- A generic speaker is the top label when it is short and doesn't read like a sentence (a chatbox line's speaker too:
-- src/game/chatbox.lua).
local MAX_SPEAKER_LENGTH = 40
Capture.MAX_SPEAKER_LENGTH = MAX_SPEAKER_LENGTH

local serverTicks = 0 -- Capture.poll calls (one per server tick)

-- A box's component in the game's interface tree: its parents lead out of its own interface (into the chat area
-- that holds it).
-- Workaround: a box the game has closed can stay loaded but detached from its chat area, still reporting
-- itself and its text visible; it counted as shown until the next dialogue, so the current dialogue's
-- window never hid. A detached box's parents end inside it.
local function attached(control)
    local parent = control.parent
    while parent ~= nil do
        if parent.interfaceID ~= control.interfaceID then return true end
        parent = parent.parent
    end
    return false
end

-- A dialogue box loaded and attached (its first outer component, of static ids 0..2).
local function isAttachedBox(interface)
    if not isLoaded(interface) then return false end
    for staticID = 0, 2 do
        local control = get(interface, staticID)
        if control ~= nil then return attached(control) end
    end
    return false
end

-- Dialogue

local lastSeen = {}          -- interfaceID -> signature of the last captured text
local ticksSinceDialogue = NEW_CONVERSATION_TICKS
local conversationOpen = false

-- Whether a box's outer component shows. Workaround: a box the game opens without showing (a message box between
-- two others) reports itself shown but empty (0x0) or as big as the screen: those don't count.
local function shown(control)
    if control.visibleGlobal ~= true or control.width <= 0 or control.height <= 0 then return false end
    local screen = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
    return not (control.width >= screen.width * 0.9 and control.height >= screen.height * 0.9)
end

-- A cutscene's subtitle panel counts while it's open during a cutscene, but only with no other box up (an options
-- box shown during a cutscene). Once it has shown a line it counts till the cutscene ends (subtitleScene), through
-- the pauses between lines and the cutscene's silent parts, so what stands in for it stays up as long as the
-- cutscene plays (as the current dialogue's window does). Before its first line, it counts while its text shows,
-- or showed within SUBTITLE_GAP_TICKS server ticks (the moment before the line is read).
-- Workaround: the panel stays loaded with its text hidden after a skipped cutscene, so it counts only while a
-- cutscene plays (Capture.inCutscene).
local SUBTITLE_GAP_TICKS = 3
local subtitleShownTick = nil -- serverTicks when a subtitle's text last showed
local function subtitleShowing(spec)
    if subtitleScene then return true end
    local text = get(spec.interfaceID, spec.textID)
    if text ~= nil and text.visibleGlobal == true then subtitleShownTick = serverTicks end
    return subtitleShownTick ~= nil and serverTicks - subtitleShownTick <= SUBTITLE_GAP_TICKS
end

-- (the subtitle panel looked at only during a cutscene; the boxes' parents walked only for one that shows)
local SUBTITLES = nil -- the subtitle panel's spec
for _, spec in ipairs(ALL_BOXES) do
    if spec.subtitles then SUBTITLES = spec end
end

-- The dialogue box on screen now, by a quick look (its outer components shown and attached), before its text is
-- read: its interface id, or nil. Called every frame (OptionButtons.seen).
function Capture.boxOnScreen()
    for _, spec in ipairs(ALL_BOXES) do
        if not spec.subtitles and isLoaded(spec.interfaceID) then
            for staticID = 0, 2 do
                local control = get(spec.interfaceID, staticID)
                if control ~= nil and shown(control) then
                    if attached(control) then return spec.interfaceID end
                    break -- (detached: the whole box is)
                end
            end
        end
    end
    if SUBTITLES ~= nil and Capture.inCutscene and isAttachedBox(SUBTITLES.interfaceID)
        and subtitleShowing(SUBTITLES) then
        return SUBTITLES.interfaceID
    end
    return nil
end

-- Debug builds, every frame: each dialogue box's parts dumped once as it first shows (DOCLAYOUT, Capture.debug), for
-- layouts not yet known (issue #10: the item boxes).
function Capture.debugBoxLayouts()
    for _, spec in ipairs(ALL_BOXES) do
        if isLoaded(spec.interfaceID) then Capture.debug.documentLayout(spec) end
    end
end

-- Whether the conversation in progress is still going: dialogue was open within the last FINISHED_TICKS ticks,
-- or a cutscene told in subtitles is still playing (its subtitle panel hides between lines, sometimes for longer
-- than that, but the scene goes on till the cutscene ends).
function Capture.inConversation()
    return conversationOpen and (ticksSinceDialogue < FINISHED_TICKS or (subtitleScene and Capture.inCutscene))
end

local playerName = GamePlayer.name

-- Which option was picked. The open choice is matched against a click on its interface
-- (Capture.onMiniMenuEntrySelected) or a number key (Capture.onKeyDown); failing both, the
-- player's next line is matched against the options. A chosen line gets `chosen` (option index).
local openChoice = nil   -- { interfaceID, line, readLabels } while the choice is shown
local lastChoice = nil   -- the latest choice line, until the next line is captured

local function choose(line, index)
    if line.chosen ~= nil or line.options[index] == nil then return end
    line.chosen = index
    OptionButtons.picked(line)
    if Capture.onLineChanged then Capture.onLineChanged(line) end
end

-- What belongs to a conversation: the game shows one dialogue box at a time, so a box that follows another while
-- the conversation is open is part of it, whatever it says. Only the player doing something else since (clicking an
-- NPC, object, item, the ground...) starts a new one, as does a box after none has been up for a while.
-- The player's latest input since the previous line was captured: nil (none), "continue" (of a dialogue
-- box) or "interaction" (any other action). Only the latest counts: a continue and then another action
-- is a new interaction, while another action and then a continue still answers the box.
local inputSinceLine = nil
local conversationNPC = nil -- first NPC to speak in the open conversation
local conversationSpeakers = {}

-- Whether the conversation can still go on: new dialogue would join it. Over once no box has been
-- up for a few seconds, or at once when the player does something else with no box up (walks off,
-- talks to someone else...): the next box would start a new conversation.
function Capture.conversationGoing()
    if not conversationOpen then return false end
    return not (ticksSinceDialogue > 0 and inputSinceLine == "interaction")
end

-- Where a box's line goes: "join" the open conversation, or "new" (a new conversation from here on).
local function placement()
    if not conversationOpen or inputSinceLine == "interaction" then return "new" end
    return "join"
end

-- place: where the line goes, whatever placement would say: "join" (chatbox lines: walking about during a scene
-- isn't starting something new; a cutscene's later subtitles) or "new" (its first subtitle).
local function emit(line, place)
    place = place or placement()
    if Capture.debug and conversationOpen and place == "new" then log("new panel: " .. line.text) end
    local startNew = place == "new"
    if startNew then
        conversationNPC = nil
        conversationSpeakers = {}
    end
    inputSinceLine = nil
    if line.speaker ~= "" and line.role ~= "choice" then
        conversationSpeakers[line.speaker] = true
    end
    if conversationNPC == nil and line.role == "npc" and line.speaker ~= "" then conversationNPC = line.speaker end
    if lastChoice ~= nil and lastChoice.chosen == nil and line.role == "player" then
        for index, option in ipairs(lastChoice.options) do
            if option == line.text then choose(lastChoice, index) break end
        end
    end
    lastChoice = line.role == "choice" and line or nil
    conversationOpen = true
    if Capture.onLine then Capture.onLine(line, startNew) end
end

-- Captures `line`, read from the interface as `signature`; the polls skip a signature equal to
-- lastSeen[interface], so a line is captured once while the interface stays open. place: as for emit.
local function capture(interface, signature, line, place)
    lastSeen[interface] = signature
    emit(line, place)
end

-- Which option of the open choice a click picked.
local function pickFromClick(entry)
    local entryText = nil
    pcall(function() entryText = TextClean.plain(entry.fullText) end)
    local ok, clicked, interfaceID, staticID, y, height, text = pcall(function()
        local component = entry.componentData.component
        local content = component.type == ui.ComponentType.LABEL and component.content or nil
        return component, component.interfaceID, component.staticID, component.xyGlobal.y, component.height,
            content
    end)
    if Capture.debug then
        local dynamicID = ok and pcall(function() return clicked.dynamicID end) and clicked.dynamicID or "?"
        log(("click while choosing: '%s' on %s/%s (dynamic %s) y=%s height=%s text=%s"):format(
            tostring(entryText), tostring(ok and interfaceID), tostring(ok and staticID), tostring(dynamicID),
            tostring(ok and y), tostring(ok and height), tostring(ok and text)))
    end
    text = ok and text and TextClean.plain(text) or nil

    -- 0. One of the game's option buttons moved into the reader (Settings > pick options in the reader).
    local moved = ok and OptionButtons.indexOf(clicked) or nil
    if moved then
        choose(openChoice.line, moved)
        return
    end

    -- 1. The clicked label is the option, or the menu entry's text is (or ends with) it; the
    -- longest such option wins, so "No" doesn't beat "Not now".
    local options = openChoice.line.options
    local named, namedLength = nil, 0
    for index, option in ipairs(options) do
        local inEntry = entryText ~= nil and (entryText == option
            or (#entryText > #option and entryText:sub(-#option - 1) == " " .. option))
        if (option == text or inEntry) and #option > namedLength then
            named, namedLength = index, #option
        end
    end
    if named then
        choose(openChoice.line, named)
        return
    end
    -- 2. The one option whose label sits within the clicked component's rows (an option's button).
    -- Workaround: the list is laid out again after its text arrives, so positions from when it was
    -- captured can be stale: they are read now. A click spanning several options is left to the
    -- next-line match.
    if not ok or interfaceID ~= openChoice.interfaceID then return end
    local within = nil
    for _, label in ipairs(openChoice.readLabels()) do
        local middle = label.y + label.height / 2
        if middle >= y and middle <= y + height then
            for index, option in ipairs(options) do
                if option == label.text then within = within == nil and index or false end
            end
        end
    end
    if Capture.debug and not within then
        local parts = {}
        for _, label in ipairs(openChoice.readLabels()) do parts[#parts + 1] = label.y .. "='" .. label.text .. "'" end
        log("no option at that row; labels now: " .. table.concat(parts, " | "))
    end
    if within then choose(openChoice.line, within) end
end

local ENTRY_INTERFACE, ENTRY_MINIMENU, ENTRY_PLUGIN = MiniMenuEntryType.INTERFACE, MiniMenuEntryType.MINIMENU,
    MiniMenuEntryType.PLUGIN

-- Interfaces holding plugin windows (the game area and the top plugin layer).
-- The components' ids are combined ((interface << 16) | static); an unknown name reads -1.
local pluginLayerIDs = {}
local PLUGIN_LAYERS = { id.Component.TOPLEVEL_V2__GAME_AREA, id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP }
for _, componentID in ipairs(PLUGIN_LAYERS) do
    if componentID >= 0 then pluginLayerIDs[componentID >> 16] = true end
end
local ACTION_CANCEL = MiniMenuActionType.CANCEL
-- Event.MiniMenuEntrySelected: a click continuing a dialogue box (and maybe picking an option), or
-- any other action, which begins a new interaction.
function Capture.onMiniMenuEntrySelected(entry)
    local okType, entryType, action = pcall(function() return entry.actionEntryType, entry.actionType end)
    if not okType then return end
    if action == ACTION_CANCEL or entryType == ENTRY_MINIMENU or entryType == ENTRY_PLUGIN then return end
    local onDialogue = false
    if entryType == ENTRY_INTERFACE then
        local ok, clicked = pcall(function() return entry.componentData.component.interfaceID end)
        if not ok then return end
        -- Plugin windows (this reader included) sit in the top-level interface; clicks there
        -- are not the player doing something in the game.
        if pluginLayerIDs[clicked] then return end
        onDialogue = DIALOGUE_INTERFACES[clicked] == true
    end
    if onDialogue then
        inputSinceLine = "continue"
    else
        inputSinceLine = "interaction"
        Documents.acted(entry, entryType) -- (a document it opens named after it)
    end
    if Capture.debug and conversationOpen then
        local text = ""
        pcall(function() text = TextClean.plain(entry.fullText) end)
        local where = ""
        pcall(function()
            local component = entry.componentData.component
            where = " on " .. component.interfaceID .. "/" .. component.staticID
        end)
        log((onDialogue and "continue" or "interaction") .. ": " .. text
            .. " (type " .. tostring(entryType) .. ")" .. where)
    end
    if onDialogue and openChoice ~= nil then pickFromClick(entry) end
end

-- The number keys 1 to 9 (GameKey._1 ...): key -> the option it picks.
local NUMBER_KEYS = {}
for number = 1, 9 do NUMBER_KEYS[GameKey["_" .. number]] = number end

-- Workaround: the game ignores a number key while the player types in the chatbox or a text field, and that
-- can't be told from the key itself; so a number key pressed with options up only counts as their pick once the
-- options box goes within KEY_PICK_TICKS server ticks of it (the game answering it). A click on an option, or the
-- player's next line saying one, picks first.
local KEY_PICK_TICKS = 3
local keyPick = nil -- { line, index, at = serverTicks }

local function takeKeyPick(line)
    local pick = keyPick
    keyPick = nil
    if pick ~= nil and pick.line == line and serverTicks - pick.at <= KEY_PICK_TICKS then choose(line, pick.index) end
end

-- Event.KeyDown: space continues a dialogue box, number keys pick options.
function Capture.onKeyDown(gameKey)
    if ticksSinceDialogue > 0 then return end -- no dialogue showing
    local number = NUMBER_KEYS[gameKey]
    if gameKey == GameKey.SPACE or number ~= nil then
        inputSinceLine = "continue"
    end
    if openChoice == nil then return end
    if Capture.debug then log("key while choosing: " .. gameKey) end
    if number ~= nil then keyPick = { line = openChoice.line, index = number, at = serverTicks } end
end

-- Visible labels worth reading: no placeholders, continue prompts or bare numbers ("1.").
local function contentLabels(interface, skip)
    local labels = {}
    for _, label in ipairs(visibleLabels(interface, skip)) do
        local text = label.text
        if not PLACEHOLDERS[text] and not NARRATION_SKIP[text] and not text:match("^%d+%.?$") then
            labels[#labels + 1] = label
        end
    end
    return labels
end

-- Debug builds: where each label of a layout not yet verified sits (Capture.debug.layout).
local function debugLayout(spec, labels)
    if Capture.debug then Capture.debug.layout(spec, labels) end
end

-- The game's colouring of some labels' text joined into one line's markup, or nil if none is coloured.
local function joinedMarkup(labels)
    local parts, coloured = {}, false
    for _, label in ipairs(labels) do
        local markup = TextClean.markup(label.raw)
        if markup ~= nil then coloured = true end
        parts[#parts + 1] = markup or TextClean.escape(label.text)
    end
    return coloured and table.concat(parts, " ") or nil
end

-- Speaker, text and the text's labels (for its markup) from an unknown layout: the top label is the
-- speaker when it is short and has no sentence ending, and everything below it is the text.
local function readGenericSpeech(spec)
    local labels = contentLabels(spec.interfaceID)
    debugLayout(spec, labels)
    if #labels == 0 then return nil end
    local speaker = ""
    local first = labels[1].text
    if #labels > 1 and #first <= MAX_SPEAKER_LENGTH and not first:match("[%.!%?,]$") then
        speaker = first
        table.remove(labels, 1)
    end
    local parts = {}
    for _, label in ipairs(labels) do parts[#parts + 1] = label.text end
    return speaker, table.concat(parts, " "), labels
end

-- Chat heads: the dialogue box's head models (its spec.heads parts; CHAT_V2_PAIR shows two at once), noted every
-- poll for the chat head panels to copy (src/ui/chat_heads.lua). Capture.heads = { npc = { head... },
-- player = { head... } }, each head the model's plain values; sorted by the model's type, not by the box. Who is
-- speaking is read from the box's own text, not its models, but for a box that never shows a name (namedByHeads).
Capture.heads = {}
Capture.dialogueShowing = false -- any dialogue box (speech, message, options) shown this poll
local NPC_HEAD, PLAYER_HEAD = ui.ModelType.NPC_HEAD, ui.ModelType.PLAYER_HEAD

-- The heads shown in a speech box (counting those hidden under the reader, OptionButtons.hidesHead), as
-- { kind = "npc" / "player", values }: each model's plain values, for the chat head panels.
-- Workaround: copying the game's engine objects onto the plugin's models crashed the game; so only plain values
-- are passed on, never the game's own objects.
local function readHeads(spec)
    local heads = {}
    for _, staticID in ipairs(spec.headIDs) do
        local control = get(spec.interfaceID, staticID)
        local hiddenHere = control ~= nil and OptionButtons.hidesHead(spec.interfaceID, staticID)
        if control ~= nil and (control.visibleGlobal == true or hiddenHere) then
            local values = { modelType = control.modelType, id = control.modelID1, anim = control.animID,
                view = control.viewDistance, ortho = control.orthographic == true }
            if values.modelType == PLAYER_HEAD then
                heads[#heads + 1] = { kind = "player", values = values }
            elseif values.modelType == NPC_HEAD then
                heads[#heads + 1] = { kind = "npc", values = values }
            end
        end
    end
    return heads
end

-- For the chat head panels: every head in the box.
-- Which panel each head goes to: by its type, except that in a box of NPCs only (two talking at
-- once, CHAT_V2_PAIR) the second goes to the player's panel, so the two face each other; any more
-- stay with the first.
local function noteHeads(heads)
    local hasPlayer = false
    for _, head in ipairs(heads) do
        if head.kind == "player" then hasPlayer = true end
    end
    local npcs = 0
    for _, head in ipairs(heads) do
        local panel = head.kind
        if panel == "npc" then
            npcs = npcs + 1
            if npcs == 2 and not hasPlayer then panel = "player" end
        end
        local list = Capture.heads[panel] or {}
        Capture.heads[panel] = list
        -- (the player's own head: the local player, -1; the box's id is an index into the box's players)
        local values = head.values
        list[#list + 1] = { modelType = values.modelType, id = values.modelType == PLAYER_HEAD and -1 or values.id,
            anim = values.anim, view = values.view, ortho = values.ortho }
    end
end

local function readNpcName(npcID)
    return config.NPC.FromID(npcID).name
end

-- An NPC's display name from the game's data, or nil. Kept by NPC id once looked up (a display name doesn't change
-- during a session): id -> name, or false for none.
-- Workaround: NPCs without a real name (some quest stand-ins) carry the placeholder "null": no name.
local npcNames = {}
local function npcName(npcID)
    local known = npcNames[npcID]
    if known ~= nil then return known or nil end
    local ok, name = pcall(readNpcName, npcID)
    name = ok and type(name) == "string" and TextClean.plain(name) or ""
    if name == "" or name:lower() == "null" then name = false end
    npcNames[npcID] = name
    return name or nil
end

-- The speakers of a box that never shows a name (spec.namedByHeads): its heads' names, joined ("Scrambles and
-- Snotgut"), the role (the player only if theirs is the only head) and the names; nil if none has a name.
local function speakerFromHeads(heads)
    local names, onlyPlayer = {}, #heads > 0
    for _, head in ipairs(heads) do
        local name = head.kind == "player" and playerName() or npcName(head.values.id)
        if name ~= nil and name ~= "" then names[#names + 1] = name end
        if head.kind ~= "player" then onlyPlayer = false end
    end
    if #names == 0 then return nil end
    local speaker = #names == 1 and names[1]
        or table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
    return speaker, onlyPlayer and "player" or "npc", names
end

-- The line last taken from each box named by its heads: { signature, line }, to be named once its heads show.
local namedFromHeads = {}

-- A line's speaker, named from its box's heads. A pair box's speakers ("Scrambles and Snotgut", or the player and an
-- NPC) are also kept one by one (line.speakers = { { name, player } }), for the reader to colour each as its own.
local function nameSpeakers(line, speaker, role, headNames)
    line.speaker, line.role, line.speakers = speaker, role, nil
    if speaker ~= "" then conversationSpeakers[speaker] = true end
    if headNames == nil or #headNames < 2 then return end
    line.speakers = {}
    for index, name in ipairs(headNames) do
        line.speakers[index] = { name = name, player = name == playerName() }
    end
end

-- Returns true while the interface shows (or is about to show) dialogue.
local function pollSpeech(spec)
    -- A cutscene's subtitle panel stays loaded outside its lines, its text hidden (after a skipped cutscene, through
    -- a cutscene's silent parts, still holding a line from an earlier one): open only while a line shows, or
    -- showed a moment ago (between two lines).
    if spec.subtitles and not (Capture.inCutscene and subtitleShowing(spec)) then return false end
    local speaker, text, raw, labels
    local heads = readHeads(spec)
    if spec.textID ~= nil then
        text, raw = labelText(spec.interfaceID, spec.textID)
        if text == nil then
            -- Blank or placeholder while the next line loads: a repeat of the last line is new speech.
            lastSeen[spec.interfaceID] = nil
            noteHeads(heads) -- the heads stay up between lines
            return true
        end
        speaker = spec.speakerID ~= nil and labelText(spec.interfaceID, spec.speakerID) or ""
    else
        speaker, text, labels = readGenericSpeech(spec)
        if text == nil then return false end
    end
    local role = spec.role
    local headNames = nil
    if speaker == "" and spec.namedByHeads then
        -- (unnamed until its heads show: still someone speaking, never narration)
        local fromHeads, headRole, names = speakerFromHeads(heads)
        if fromHeads then speaker, role, headNames = fromHeads, headRole, names else role = "npc" end
    end
    noteHeads(heads)
    local signature = speaker .. "\n" .. text
    if lastSeen[spec.interfaceID] == signature then return true end
    -- A box named by its heads whose heads (or their names) show after its text: the line already taken is named
    -- now, not taken again. (Never unnamed again as its heads go.)
    local earlier = namedFromHeads[spec.interfaceID]
    if earlier ~= nil and lastSeen[spec.interfaceID] == earlier.signature and earlier.line.text == text then
        if speaker ~= "" then
            nameSpeakers(earlier.line, speaker, role, headNames)
            earlier.signature = signature
            lastSeen[spec.interfaceID] = signature
            if Capture.onLineChanged then Capture.onLineChanged(earlier.line) end
        end
        return true
    end
    if speaker ~= "" and speaker == playerName() then
        role = "player"
    elseif role == nil or (role == "player" and speaker ~= "") then
        -- (the player's side of the box with someone else named: an NPC, as cutscenes put them there too, seen
        -- with Saradomin, Armadyl and Bandos in CHAT_V2_RIGHT)
        role = speaker ~= "" and "npc" or "narration"
    end
    local markup = labels and joinedMarkup(labels) or TextClean.markup(raw)
    local line = { role = role, speaker = speaker, text = text, markup = markup }
    if role == "narration" then line.source = "dialogue" end -- speakerless text in a dialogue box
    if spec.namedByHeads then
        nameSpeakers(line, speaker, role, headNames)
        namedFromHeads[spec.interfaceID] = { signature = signature, line = line }
    end
    if spec.subtitles then
        -- A cutscene's subtitles: the first starts a conversation of its own, the rest join it, until the cutscene
        -- ends (subtitleScene). Captured with dialogue (source "subtitle": not left out with narration).
        line.source = "subtitle"
        capture(spec.interfaceID, signature, line, subtitleScene and "join" or "new")
        subtitleScene = true
        return true
    end
    capture(spec.interfaceID, signature, line)
    return true
end

-- The filler line last taken from each message or item box, while the box still shows it: { text, line }.
local fillerShown = {}

local function pollNarration(spec)
    local labels = contentLabels(spec.interfaceID)
    debugLayout(spec, labels)
    if #labels == 0 then return false end
    local parts = {}
    for _, label in ipairs(labels) do parts[#parts + 1] = label.text end
    local text = table.concat(parts, " ")
    if lastSeen[spec.interfaceID] == text then return true end
    local markup = joinedMarkup(labels)
    -- The real line after the box's filler: the filler's line becomes it (not a line of its own).
    local filler = fillerShown[spec.interfaceID]
    fillerShown[spec.interfaceID] = nil
    if filler ~= nil and lastSeen[spec.interfaceID] == filler.text then
        filler.line.text, filler.line.markup = text, markup
        lastSeen[spec.interfaceID] = text
        if Capture.onLineChanged then Capture.onLineChanged(filler.line) end
        return true
    end
    -- From a message or item box: the game telling the player something, not a story beat. The game tells its
    -- stories in the same message box too (seen in game: a memory book's cutscene), and nothing in the box says
    -- which it is, so one shown during a cutscene counts as narration.
    local line = { role = "narration", source = Capture.inCutscene and "dialogue" or "message", speaker = "",
        text = text, markup = markup }
    capture(spec.interfaceID, text, line)
    if BOX_FILLER[text] then fillerShown[spec.interfaceID] = { text = text, line = line } end
    return true
end

-- Whether every one of `some` is among `all` (each counted once).
local function isSubset(some, all)
    local left = {}
    for _, text in ipairs(all) do left[text] = (left[text] or 0) + 1 end
    for _, text in ipairs(some) do
        if (left[text] or 0) == 0 then return false end
        left[text] = left[text] - 1
    end
    return true
end

local function pollChoice(spec)
    local title = spec.titleID and labelText(spec.interfaceID, spec.titleID) or nil
    local labels = contentLabels(spec.interfaceID, spec.skipIDs)
    if spec.titleID == nil then debugLayout(spec, labels) end
    local options = {}
    for _, label in ipairs(labels) do
        if not DEFAULT_TITLES[label.text] then
            options[#options + 1] = label.text
        end
    end
    -- Workaround: while the reader moves this box's buttons (the game's box replaced), its labels can
    -- move, reorder or hide with them as the reader scrolls: still the same options box, not a new one.
    local moving = openChoice ~= nil and openChoice.interfaceID == spec.interfaceID
        and OptionButtons.isOpen(openChoice.line)
    if moving and #options == 0 and OptionButtons.isLive(openChoice.line) then return true end
    if #options == 0 then return false end
    local prompt = (title ~= nil and not DEFAULT_TITLES[title]) and title or ""
    local signature = prompt .. "\n" .. table.concat(options, "\n")
    if lastSeen[spec.interfaceID] == signature then return true end
    -- (Fewer options than before only while the reader moves the old box's: a box the game rebuilt with fewer, as it
    -- can when the NPC is talked to again, is a new options box.)
    if moving and prompt == openChoice.line.text and isSubset(options, openChoice.line.options)
        and not OptionButtons.rebuilt(openChoice.line) then
        return true
    end
    -- The options are the player's to say, so the line carries their name even if none is picked.
    local line = { role = "choice", speaker = playerName(), text = prompt, options = options }
    if openChoice ~= nil then takeKeyPick(openChoice.line) end -- (one options box straight after another)
    capture(spec.interfaceID, signature, line)
    openChoice = {
        interfaceID = spec.interfaceID,
        line = line,
        readLabels = function() return contentLabels(spec.interfaceID, spec.skipIDs) end,
    }
    OptionButtons.begin(spec.interfaceID, line)
    return true
end

-- Whether a box to continue is waiting for the player (its continue button shows), not moving on by itself.
local function waitsToContinue(spec)
    if spec.continueButtonID == nil then return true end
    local button = get(spec.interfaceID, spec.continueButtonID)
    return button ~= nil and button.visibleGlobal == true
end

-- Whether the heads (Capture.heads) or Capture.dialogueShowing changed since the chat head panels were last told
-- (Capture.takeHeadsChange): they're told only then, not on every frame's read.
local headsSignature, headsChanged = nil, true
local function headsPart(parts, list)
    for _, head in ipairs(list or {}) do
        parts[#parts + 1] = ("%s,%s,%s,%s,%s"):format(tostring(head.modelType), tostring(head.id),
            tostring(head.anim), tostring(head.view), tostring(head.ortho))
    end
end
local function noteHeadsChange()
    local parts = { tostring(Capture.dialogueShowing), "npc" }
    headsPart(parts, Capture.heads.npc)
    parts[#parts + 1] = "player"
    headsPart(parts, Capture.heads.player)
    local signature = table.concat(parts, ";")
    if signature ~= headsSignature then headsSignature, headsChanged = signature, true end
end
function Capture.takeHeadsChange()
    local changed = headsChanged
    headsChanged = false
    return changed
end

-- serverTick: a regular poll (once per server tick), which also keeps the conversation's timing;
-- fast reads between ticks (Capture.pollFast) only read what is shown.
local function pollDialogue(serverTick)
    local anyOpen, shownInterface, shownContinue = false, nil, false
    local subtitles = nil -- the subtitle panel open: the box shown only if no other is (a message box in a cutscene)
    Capture.heads = {}
    -- Dialogue interfaces can stay loaded, hidden or empty, between conversations, so only shown
    -- dialogue counts as open, and anything else forgets the last line (saying it again is new speech).
    local enabled = Capture.enabled.boxes
    local function check(spec, poll)
        if enabled and (Capture.inCutscene or not spec.subtitles) and isAttachedBox(spec.interfaceID)
            and poll(spec) then
            anyOpen = true
            if spec.subtitles then
                subtitles = spec.interfaceID
            elseif shownInterface == nil then
                shownInterface, shownContinue = spec.interfaceID, not spec.noContinue
                    and waitsToContinue(spec)
            end
        else
            lastSeen[spec.interfaceID] = nil
            if InterfaceText.partsKnown(spec.interfaceID) and not isLoaded(spec.interfaceID) then
                InterfaceText.forgetParts(spec.interfaceID)
            end
            if openChoice ~= nil and openChoice.interfaceID == spec.interfaceID then
                takeKeyPick(openChoice.line)
                openChoice = nil
                OptionButtons.finish()
            end
        end
    end
    for _, spec in ipairs(DIALOGUE) do check(spec, pollSpeech) end
    for _, spec in ipairs(NARRATION) do check(spec, pollNarration) end
    for _, spec in ipairs(CHOICES) do check(spec, pollChoice) end

    if shownInterface == nil then shownInterface = subtitles end
    Capture.dialogueShowing = anyOpen
    noteHeadsChange()
    -- Laid under the reader (the game's box replaced); a continue box's button under its panel.
    OptionButtons.showing(shownInterface, shownContinue, shownInterface and lastSeen[shownInterface])
    local wasInConversation = Capture.inConversation()
    if anyOpen then
        ticksSinceDialogue = 0
    elseif serverTick then -- quiet time is counted in server ticks only
        ticksSinceDialogue = ticksSinceDialogue + 1
        if conversationOpen and ticksSinceDialogue >= NEW_CONVERSATION_TICKS
            and not (subtitleScene and Capture.inCutscene) then
            conversationOpen = false
        end
    end
    if Capture.inConversation() ~= wasInConversation and Capture.onConversationChanged then
        Capture.onConversationChanged()
    end
end

-- Leaving the game (the lobby, or another character next): what was kept about this character's conversations
-- forgotten. Their history is saved and the next one's loaded, but these would still point at this
-- character's conversations, and the lobby stops the server ticks that would have ended them.
endConversations = function()
    conversationOpen, conversationNPC, conversationSpeakers = false, nil, {}
    inputSinceLine, lastChoice = nil, nil
    ticksSinceDialogue = NEW_CONVERSATION_TICKS
end

function Capture.forgetCharacter()
    conversationOpen, conversationNPC, conversationSpeakers = false, nil, {}
    inputSinceLine, lastChoice, subtitleScene = nil, nil, false
    ticksSinceDialogue = NEW_CONVERSATION_TICKS
    lastSeen, namedFromHeads, fillerShown = {}, {}, {}
end

-- Whether name speaks in the conversation in progress (a chatbox line of theirs is dialogue: src/game/chatbox.lua).
function Capture.isSpeaking(name)
    return conversationSpeakers[name] == true or name == conversationNPC
end

function Capture.poll()
    serverTicks = serverTicks + 1
    local open = IMAGE_SEQUENCE ~= nil and isLoaded(IMAGE_SEQUENCE)
    if open ~= cutsceneInterfaceOpen then
        cutsceneInterfaceOpen = open
        if Capture.debug then log("cutscene interface " .. (open and "open" or "closed")) end
        updateCutscene()
    end
    -- With the boxes not read, polled only until what was read is let go of and the conversation is over.
    if Capture.enabled.boxes or Capture.dialogueShowing or conversationOpen then pollDialogue(true) end
end

-- Fast reads: while dialogue is up (a box seen on screen by main.lua's per-frame check, or found by the last read)
-- it is read on every frame, so each line, and the box replacing it, shows at once rather than on the next server
-- tick (0.6 s). They go on for FAST_POLL_FRAMES after it went, for a box coming next. Nothing is read per frame
-- outside dialogue.
local FAST_POLL_FRAMES = 30
local fastPolls = 0

-- Called every frame with whether a box is on screen; returns true if it read the dialogue this frame.
function Capture.pollFast(boxShown)
    if not Capture.enabled.boxes then return false end
    if boxShown or Capture.dialogueShowing then fastPolls = FAST_POLL_FRAMES end
    if fastPolls <= 0 then return false end
    fastPolls = fastPolls - 1
    pollDialogue(false)
    return true
end

return Capture
