-- Reads the dialogue boxes' text from the game's own interfaces, every frame while a box is up (documents:
-- src/game/documents.lua; dialogue in the chatbox: src/game/chatbox.lua).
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
local Rects = require("src/game/rects")
local Cutscene = require("src/game/cutscene")
local OptionPicks = require("src/game/option_picks")
local OptionPrompts = require("src/data/option_prompts")
local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local OptionButtons = require("src/game/option_buttons")
local InterfaceText = require("src/game/interface_text")
local DialogueHeads = require("src/game/dialogue_heads")
local BoxState = require("src/game/box_state")
local Dev = require("src/dev")

local Capture = {}

-- Callbacks set by main.lua.
Capture.onLine = nil      -- function(line, startNew): startNew = the first line of a new conversation
Capture.onLineChanged = nil -- function(line): an already reported line changed (a choice's `chosen` option, or
-- its speakers named from its box's heads)
Capture.onConversationChanged = nil -- function(): Capture.inConversation() changed
-- function(heads, dialogueShowing): after a read, the box's chat heads (Capture.heads) or whether any dialogue box
-- shows changed (only then: the chat head panels and Native + follow them).
Capture.onHeadsChanged = nil

-- The game's dialogue boxes read, everything in them saved ("Dialogue boxes"; the Dialogue tab filters what it shows).
Capture.enabled = true
local PLACEHOLDERS = InterfaceText.PLACEHOLDERS
local partID = InterfaceText.partID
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
    -- The game's full-screen dialogue boxes (fullScreen: not in the chat area, and as big as the screen: shown).
    { name = "CHAT_V3", heads = { "CHATHEAD_L", "CHATHEAD_R" }, fullScreen = true },
    { name = "CHAT_V3_OVERLAY", heads = { "CHATHEAD_L", "CHATHEAD_R" }, fullScreen = true },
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
    { name = "CHAT_V3_CHOICE", title = "TITLE_TEXT", skip = { "CHAT_RIGHT_NAME_TEXT" }, fullScreen = true },
    { name = "MULTICHOICE" },
}
local UNSAID = OptionPrompts.UNSAID -- (titles that say nothing about the options: not kept as the line's text)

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
-- game uses them.) Its pressed layer (CLICK_CONTINUE_BUTTON_HIT) tells when the game shows the button pressed.
for _, list in ipairs({ DIALOGUE, NARRATION }) do
    for _, spec in ipairs(list) do
        spec.continueButtonID = GameIDs.staticID(spec.name .. "__CLICK_CONTINUE_BUTTON", true)
        local clickID = GameIDs.staticID(spec.name .. "__CLICK_CONTINUE", true)
        if clickID ~= nil then
            OptionButtons.setContinuePart(spec.interfaceID, clickID,
                GameIDs.staticID(spec.name .. "__CLICK_CONTINUE_BUTTON_HIT", true))
        end
    end
end

-- An options box's pressed buttons (spec.pressedIDs: option index -> the static id of its OPTION_<n>_HIT layer), for
-- the boxes that have them. Seen in game (CHOICE_V2): each option's row has ON, OVER (the mouse over it) and HIT
-- layers, and the game shows the picked option's HIT layer the moment it takes a click or a number key, until the box
-- goes; a number key it ignores (typed in the chatbox) shows nothing. The full-screen options box has none (its rows
-- look the same after a pick), so its number keys are told by the box going soon after (OptionPicks.keyPressed).
-- An options box's option texts (spec.optionIDs: the static ids of its OPTION_TEXT_1 to _5 labels, top first), for
-- the boxes the game names them in (all of them known, or none used). Seen in game (CHOICE_V2): each is a label
-- holding its option's text, the rows a box doesn't use hidden; they're read instead of every part of the box.
local MAX_OPTIONS = OptionPrompts.MAX_OPTIONS
for _, spec in ipairs(CHOICES) do
    local pressedIDs, pressedFound = GameIDs.numberedStatics(spec.name .. "__OPTION_", "_HIT", MAX_OPTIONS)
    spec.pressedIDs = pressedFound > 0 and pressedIDs or nil
    local optionIDs, optionsFound = GameIDs.numberedStatics(spec.name .. "__OPTION_TEXT_", "", MAX_OPTIONS)
    spec.optionIDs = optionsFound == MAX_OPTIONS and optionIDs or nil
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

-- A cutscene's subtitles are being shown: they go in one conversation (pollSpeech), until the cutscene ends.
local subtitleScene = false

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

-- A loaded box's first outer component (of static ids 0..2), or with shownOnly its first one that shows (shown), or
-- nil. handle: the box's interface (ui.Interfaces:GetInterface), its parts read through it.
local shown
local function outerPart(handle, shownOnly, fullScreen)
    for staticID = 0, 2 do
        local control = handle:GetComponent(staticID)
        if control ~= nil and (not shownOnly or shown(control, fullScreen)) then return control end
    end
    return nil
end

-- A dialogue box loaded and attached (its first outer component).
local function isAttachedBox(interface)
    local handle = ui.Interfaces:GetInterface(interface)
    local control = handle and outerPart(handle)
    return control ~= nil and attached(control)
end

-- Dialogue

-- The line last taken from each box, while it stays open: interfaceID -> { signature (of the text it was read as),
-- line }. Let go of when the box closes or blanks between lines, so a line said again is taken again.
local taken = {}
local ticksSinceDialogue = NEW_CONVERSATION_TICKS
local conversationOpen = false

-- Whether a box's outer component shows. Workaround: a box the game opens without showing (a message box between
-- two others) reports itself shown but empty (0x0) or as big as the screen: those don't count. A full-screen box
-- (spec.fullScreen) is as big as the screen when it shows, so only its visibility and size count.
local screen = nil -- the game area, read once per look (Capture.boxOnScreen)
shown = function(control, fullScreen)
    if control.visibleGlobal ~= true or control.width <= 0 or control.height <= 0 then return false end
    if fullScreen then return true end
    screen = screen or ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
    return not Rects.isScreenSized(control, screen)
end

-- A cutscene's subtitle panel counts while it's open during a cutscene, but only with no other box up (an options
-- box shown during a cutscene). Once it has shown a line it counts till the cutscene ends (subtitleScene), through
-- the pauses between lines and the cutscene's silent parts, so what stands in for it stays up as long as the
-- cutscene plays (as the current dialogue's window does). Before its first line, it counts while its text shows,
-- or showed within SUBTITLE_GAP_TICKS server ticks (the moment before the line is read).
-- Workaround: the panel stays loaded with its text hidden after a skipped cutscene, so it counts only while a
-- cutscene plays (Cutscene.playing).
local SUBTITLE_GAP_TICKS = 3
local subtitleShownTick = nil -- serverTicks when a subtitle's text last showed
local function subtitleShowing(spec)
    if subtitleScene then return true end
    if InterfaceText.shows(spec.interfaceID, spec.textID) then subtitleShownTick = serverTicks end
    return subtitleShownTick ~= nil and serverTicks - subtitleShownTick <= SUBTITLE_GAP_TICKS
end

-- (the subtitle panel looked at only during a cutscene; the boxes' parents walked only for one that shows)
local SUBTITLES = nil -- the subtitle panel's spec
for _, spec in ipairs(ALL_BOXES) do
    if spec.subtitles then SUBTITLES = spec end
end

-- Whether the subtitle panel is up: open (attached) while a cutscene plays, and showing a line (subtitleShowing).
local function subtitlesUp()
    return SUBTITLES ~= nil and Cutscene.playing and isAttachedBox(SUBTITLES.interfaceID)
        and subtitleShowing(SUBTITLES)
end

-- The dialogue box on screen now, by a quick look (its outer components shown and attached), before its text is
-- read: its interface id, or nil. Called on the frames after a server tick, and every frame while a box is up
-- (Capture.frame, into BoxState).
function Capture.boxOnScreen()
    screen = nil
    for _, spec in ipairs(ALL_BOXES) do
        local handle = not spec.subtitles and ui.Interfaces:GetInterface(spec.interfaceID)
        if handle then
            local control = outerPart(handle, true, spec.fullScreen)
            if control ~= nil and attached(control) then return spec.interfaceID end -- (detached: the whole box is)
        end
    end
    return subtitlesUp() and SUBTITLES.interfaceID or nil
end

-- Debug builds, every frame: each dialogue box's parts dumped once as it first shows (DOCLAYOUT, Dev.capture), for
-- layouts not yet known (issue #10: the item boxes).
local function debugBoxLayouts(hooks)
    for _, spec in ipairs(ALL_BOXES) do
        if isLoaded(spec.interfaceID) then hooks.documentLayout(spec) end
    end
end

-- Whether the conversation in progress is still going: dialogue was open within the last FINISHED_TICKS ticks,
-- or a cutscene told in subtitles is still playing (its subtitle panel hides between lines, sometimes for longer
-- than that, but the scene goes on till the cutscene ends).
-- cutscene: whether a cutscene is playing (Cutscene.playing, or as it was).
local function inConversation(cutscene)
    return conversationOpen and (ticksSinceDialogue < FINISHED_TICKS or (subtitleScene and cutscene))
end
function Capture.inConversation()
    return inConversation(Cutscene.playing)
end

-- Runs change() (something that changes the conversation's state), then tells Capture.onConversationChanged if
-- Capture.inConversation() changed with it. was: whether it was in a conversation before, if not as read now.
local function changingConversation(change, was)
    if was == nil then was = Capture.inConversation() end
    change()
    if Capture.inConversation() ~= was and Capture.onConversationChanged then Capture.onConversationChanged() end
end

local playerName = GamePlayer.name

-- Which option was picked. The open choice is matched against a click on its interface
-- (Capture.onMiniMenuEntrySelected) or a number key (Capture.onKeyDown); failing both, the
-- player's next line is matched against the options. A chosen line gets `chosen` (option index).
local openChoice = nil   -- { interfaceID, line, pressedIDs, readLabels } while the choice is shown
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

-- Takes `line`, read from interface as `signature` (taken: the polls skip a read whose signature is the one taken
-- last from that box, so a line is taken once while the box stays open). place: where the line goes, whatever
-- placement would say: "join" (chatbox lines: walking about during a scene isn't starting something new; a cutscene's
-- later subtitles) or "new" (its first subtitle).
local function emit(interface, signature, line, place)
    taken[interface] = { signature = signature, line = line }
    place = place or placement()
    if Dev.log and conversationOpen and place == "new" then Dev.log("new panel: " .. line.text) end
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
-- any other action, which begins a new interaction. Returns true for such an action in the game (not on a dialogue box,
-- a plugin window or the menu itself).
function Capture.onMiniMenuEntrySelected(entry)
    -- (the event's fields are plain values, read directly; its component, the game's, is checked for)
    local entryType, action = entry.actionEntryType, entry.actionType
    if action == ACTION_CANCEL or entryType == ENTRY_MINIMENU or entryType == ENTRY_PLUGIN then return end
    local onDialogue = false
    if entryType == ENTRY_INTERFACE then
        local data = entry.componentData
        if data == nil or data.component == nil then return end
        local clicked = data.component.interfaceID
        -- Plugin windows (this reader included) sit in the top-level interface; clicks there
        -- are not the player doing something in the game.
        if pluginLayerIDs[clicked] then return end
        onDialogue = DIALOGUE_INTERFACES[clicked] == true
    end
    if onDialogue then
        inputSinceLine = "continue"
    else
        inputSinceLine = "interaction"
    end
    if Dev.log and conversationOpen then
        local text = TextClean.plain(entry.fullText)
        local where = ""
        pcall(function()
            local component = entry.componentData.component
            where = " on " .. component.interfaceID .. "/" .. component.staticID
        end)
        Dev.log((onDialogue and "continue" or "interaction") .. ": " .. text
            .. " (type " .. tostring(entryType) .. ")" .. where)
    end
    if onDialogue and openChoice ~= nil then
        local index = OptionPicks.fromClick(entry, openChoice)
        if index ~= nil then choose(openChoice.line, index) end
    end
    return not onDialogue
end

-- The number keys 1 to 9 (GameKey._1 ...): key -> the option it picks.
local NUMBER_KEYS = {}
for number = 1, 9 do NUMBER_KEYS[GameKey["_" .. number]] = number end

-- A number key's pick, kept until the options box goes (OptionPicks.keyPressed), then chosen if it still counts.
local function takeKeyPick(line)
    local index = OptionPicks.takeKey(line, serverTicks)
    if index ~= nil then choose(line, index) end
end

-- Event.KeyDown: space continues a dialogue box, number keys pick options.
function Capture.onKeyDown(gameKey)
    if ticksSinceDialogue > 0 then return end -- no dialogue showing
    local number = NUMBER_KEYS[gameKey]
    if gameKey == GameKey.SPACE or number ~= nil then
        inputSinceLine = "continue"
    end
    if openChoice == nil then return end
    if Dev.log then Dev.log("key while choosing: " .. gameKey) end
    -- (a box showing its pressed button tells the pick itself: pickPressed)
    if number ~= nil and openChoice.pressedIDs == nil then
        OptionPicks.keyPressed(openChoice.line, number, serverTicks)
    end
end

-- Whether a label's text is worth reading: no placeholder, continue prompt or bare number ("1.").
local function isContent(text)
    return not PLACEHOLDERS[text] and not NARRATION_SKIP[text] and not text:match("^%d+%.?$")
end

-- Visible labels worth reading (isContent).
local function contentLabels(interface, skip)
    local labels = {}
    for _, label in ipairs(visibleLabels(interface, skip)) do
        if isContent(label.text) then labels[#labels + 1] = label end
    end
    return labels
end

-- Debug builds: where each label of a layout not yet verified sits (Dev.capture.layout).
local function debugLayout(spec, labels)
    if Dev.capture then Dev.capture.layout(spec, labels) end
end

-- Some labels' text joined into one line's.
local function joinedText(labels)
    local parts = {}
    for _, label in ipairs(labels) do parts[#parts + 1] = label.text end
    return table.concat(parts, " ")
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
    return speaker, joinedText(labels), labels
end

-- Chat heads: the dialogue box's head models (its spec.heads parts; CHAT_V2_PAIR shows two at once), noted every
-- poll for the chat head panels to copy (src/ui/chat_heads.lua), as src/game/dialogue_heads.lua reads them:
-- Capture.heads = { npc = { head... }, player = { head... } }. Who is speaking is read from the box's own text, not its
-- models, but for a box that never shows a name (namedByHeads).
Capture.heads = {}
Capture.dialogueShowing = false -- any dialogue box (speech, message, options) shown this poll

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
    local speaker, text, raw, labels
    local heads = DialogueHeads.read(spec)
    if spec.textID ~= nil then
        text, raw = labelText(spec.interfaceID, spec.textID)
        if text == nil then
            -- Blank or placeholder while the next line loads: a repeat of the last line is new speech.
            taken[spec.interfaceID] = nil
            DialogueHeads.sortForPanels(heads, Capture.heads) -- the heads stay up between lines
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
        local fromHeads, headRole, names = DialogueHeads.speaker(heads)
        if fromHeads then speaker, role, headNames = fromHeads, headRole, names else role = "npc" end
    end
    DialogueHeads.sortForPanels(heads, Capture.heads)
    local signature = speaker .. "\n" .. text
    local earlier = taken[spec.interfaceID]
    if earlier ~= nil and earlier.signature == signature then return true end
    -- A box named by its heads whose heads (or their names) show after its text: the line already taken is named
    -- now, not taken again. (Never unnamed again as its heads go.)
    if spec.namedByHeads and earlier ~= nil and earlier.line.text == text then
        if speaker ~= "" then
            nameSpeakers(earlier.line, speaker, role, headNames)
            earlier.signature = signature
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
    if spec.namedByHeads then nameSpeakers(line, speaker, role, headNames) end
    if spec.subtitles then
        -- A cutscene's subtitles: the first starts a conversation of its own, the rest join it, until the cutscene
        -- ends (subtitleScene). Captured with dialogue (source "subtitle": not left out with narration).
        line.source = "subtitle"
        emit(spec.interfaceID, signature, line, subtitleScene and "join" or "new")
        subtitleScene = true
        return true
    end
    emit(spec.interfaceID, signature, line)
    return true
end

local function pollNarration(spec)
    local labels = contentLabels(spec.interfaceID)
    debugLayout(spec, labels)
    if #labels == 0 then return false end
    local text = joinedText(labels)
    local earlier = taken[spec.interfaceID]
    if earlier ~= nil and earlier.signature == text then return true end
    local markup = joinedMarkup(labels)
    -- The real line after the box's filler (the filler's line taken last, the box still showing it): the filler's
    -- line becomes it (not a line of its own).
    if earlier ~= nil and BOX_FILLER[earlier.signature] then
        earlier.signature, earlier.line.text, earlier.line.markup = text, text, markup
        if Capture.onLineChanged then Capture.onLineChanged(earlier.line) end
        return true
    end
    -- From a message or item box: the game telling the player something, not a story beat. The game tells its
    -- stories in the same message box too (seen in game: a memory book's cutscene), and nothing in the box says
    -- which it is, so one shown during a cutscene counts as narration.
    local line = { role = "narration", source = Cutscene.playing and "dialogue" or "message", speaker = "",
        text = text, markup = markup }
    emit(spec.interfaceID, text, line)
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

-- Whether an options box shows an option's button pressed (its HIT layer's parts: spec.pressedIDs). handle: the box's
-- interface.
local function showsPressed(handle, staticID)
    local layer = handle:GetComponent(staticID)
    return layer ~= nil and InterfaceText.childShown(layer)
end

-- An options box's options as labels ({ staticID, text, raw, x, y, height }, top first): read from its option parts
-- (spec.optionIDs) where it has them, or from all of its labels but those that aren't options.
local function optionLabels(spec)
    if spec.optionIDs == nil then return contentLabels(spec.interfaceID, spec.skipIDs) end
    local handle = ui.Interfaces:GetInterface(spec.interfaceID)
    local labels = {}
    for _, staticID in ipairs(handle and spec.optionIDs or {}) do
        local component = handle:GetComponent(staticID)
        local label = component and InterfaceText.labelEntry(component, staticID)
        if label and isContent(label.text) then labels[#labels + 1] = label end
    end
    return labels
end

local function pollChoice(spec)
    local title = spec.titleID and labelText(spec.interfaceID, spec.titleID) or nil
    local labels = optionLabels(spec)
    if spec.titleID == nil then debugLayout(spec, labels) end
    local options = {}
    for _, label in ipairs(labels) do
        if not UNSAID[label.text] then
            options[#options + 1] = label.text
        end
    end
    -- Workaround: while the reader moves this box's buttons (the game's box replaced), its labels can
    -- move, reorder or hide with them as the reader scrolls: still the same options box, not a new one.
    -- (live: the reader moves them, none picked yet)
    local live = openChoice ~= nil and openChoice.interfaceID == spec.interfaceID
        and OptionButtons.isLive(openChoice.line)
    if #options == 0 then return live end
    local prompt = (title ~= nil and not UNSAID[title]) and title or ""
    local signature = prompt .. "\n" .. table.concat(options, "\n")
    local earlier = taken[spec.interfaceID]
    if earlier ~= nil and earlier.signature == signature then return true end
    -- (Fewer options than before only while the reader moves the old box's: a box the game rebuilt with fewer, as it
    -- can when the NPC is talked to again or straight after a pick, is a new options box.)
    if live and prompt == openChoice.line.text and isSubset(options, openChoice.line.options)
        and not OptionButtons.rebuilt(openChoice.line) then
        return true
    end
    -- The options are the player's to say, so the line carries their name even if none is picked.
    local line = { role = "choice", speaker = playerName(), text = prompt, options = options }
    if openChoice ~= nil then takeKeyPick(openChoice.line) end -- (one options box straight after another)
    if Dev.capture then Dev.capture.choiceNames(spec) end
    emit(spec.interfaceID, signature, line)
    openChoice = {
        interfaceID = spec.interfaceID,
        line = line,
        pressedIDs = spec.pressedIDs,
        pressedBefore = nil, -- (option index -> true: shown pressed as the box was read, noted by pickPressed)
        readLabels = function() return optionLabels(spec) end,
    }
    OptionButtons.begin(spec.interfaceID, line, spec.optionIDs)
    return true
end

-- Whether a box to continue is waiting for the player (its continue button shows), not moving on by itself.
local function waitsToContinue(spec)
    return spec.continueButtonID == nil or InterfaceText.shows(spec.interfaceID, spec.continueButtonID) ~= nil
end

-- A server tick with no dialogue up: one more towards the conversation's end (NEW_CONVERSATION_TICKS of them). A
-- subtitled cutscene's conversation goes on till the cutscene ends.
local function quietTick()
    ticksSinceDialogue = ticksSinceDialogue + 1
    if conversationOpen and ticksSinceDialogue >= NEW_CONVERSATION_TICKS
        and not (subtitleScene and Cutscene.playing) then
        conversationOpen = false
    end
end

-- A read with dialogue up: no quiet time (it's counted in server ticks only: Capture.poll).
local function dialogueUp()
    ticksSinceDialogue = 0
end

-- The open options box's option the game shows pressed, picked. One already pressed as the box was read (the last
-- box's pick, if the game filled the same box again straight after it) only counts once it has shown unpressed: the
-- first call for a box (choice.pressedBefore still nil, the read that took it) notes those.
local function pickPressed()
    local choice = openChoice
    if choice == nil or choice.pressedIDs == nil or choice.line.chosen ~= nil then return end
    local handle = ui.Interfaces:GetInterface(choice.interfaceID)
    if handle == nil then return end
    local first = choice.pressedBefore == nil
    if first then choice.pressedBefore = {} end
    for index, staticID in pairs(choice.pressedIDs) do
        local pressed = showsPressed(handle, staticID)
        if not pressed then
            choice.pressedBefore[index] = nil
        elseif first then
            choice.pressedBefore[index] = true
        elseif not choice.pressedBefore[index] then
            choose(choice.line, index)
            return
        end
    end
end

-- The dialogue box on screen read (Capture.pollFast; onScreen: its interface id, or nil), and a cutscene's subtitle
-- panel while one plays: its line captured, and what's shown noted for the rest of the plugin. Every other box is let
-- go of unread (seen in game: the read never found a box open but the one on screen). With the boxes not read
-- ("Dialogue boxes" off), whatever was read is let go of.
local function pollDialogue(onScreen)
    local anyOpen, shownInterface, shownContinue = false, nil, false
    local subtitles = nil -- the subtitle panel open: the box shown only if no other is (a message box in a cutscene)
    Capture.heads = {}
    -- Dialogue interfaces can stay loaded, hidden or empty, between conversations, so only shown
    -- dialogue counts as open, and anything else forgets the last line (saying it again is new speech).
    local enabled = Capture.enabled
    local function check(spec, poll)
        -- (the box on screen was found attached by the look. The subtitle panel stays loaded outside its lines, its
        -- text hidden, after a skipped cutscene and through a cutscene's silent parts, still holding a line from an
        -- earlier one: read only while it's up, subtitlesUp, even with another box on screen)
        if enabled and (spec.interfaceID == onScreen or (spec.subtitles and subtitlesUp())) and poll(spec) then
            anyOpen = true
            if spec.subtitles then
                subtitles = spec.interfaceID
            elseif shownInterface == nil then
                shownInterface, shownContinue = spec.interfaceID, not spec.noContinue
                    and waitsToContinue(spec)
            end
        else
            taken[spec.interfaceID] = nil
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
    pickPressed()

    if shownInterface == nil then shownInterface = subtitles end
    Capture.dialogueShowing = anyOpen
    -- Laid under the reader (the game's box replaced); a continue box's button under its panel.
    local shownLine = shownInterface and taken[shownInterface]
    OptionButtons.showing(shownInterface, shownContinue, shownLine and shownLine.signature)
    if anyOpen then changingConversation(dialogueUp) end
    if DialogueHeads.changed(Capture.heads, anyOpen) and Capture.onHeadsChanged then
        Capture.onHeadsChanged(Capture.heads, anyOpen)
    end
end

-- The conversations in progress ended: the next line starts a new one.
local function endConversations()
    conversationOpen, conversationNPC, conversationSpeakers = false, nil, {}
    inputSinceLine, lastChoice = nil, nil
    ticksSinceDialogue = NEW_CONVERSATION_TICKS
end

-- A cutscene started or ended (main.lua, from Cutscene.onChanged). It always starts or ends a conversation: whatever
-- is open (in the dialogue boxes, or a scene in the chatbox) ends there, and the next line starts a new one. (The
-- conversation was judged with the cutscene as it was: a subtitled cutscene's goes on till it ends.)
function Capture.cutsceneChanged(playing)
    changingConversation(function()
        endConversations()
        subtitleScene = false -- (the next cutscene's subtitles a conversation of their own)
    end, inConversation(not playing))
end

-- Whether name speaks in the conversation in progress (a chatbox line of theirs is dialogue: src/game/chatbox.lua).
function Capture.isSpeaking(name)
    return conversationSpeakers[name] == true or name == conversationNPC
end

-- Once per server tick: what's counted in server ticks (serverTicks, and the quiet time that ends a conversation,
-- so the frame rate doesn't change it). The boxes themselves are only read per frame (Capture.pollFast), while one is
-- up.
function Capture.poll()
    serverTicks = serverTicks + 1
    if not Capture.dialogueShowing then changingConversation(quietTick) end
end

-- The box on screen is read on every frame while it's up (seen by the look, Capture.boxOnScreen, which covers
-- every box, the full-screen ones and the subtitle panel too), so each line, and the box replacing it, is taken at
-- once; and once more after it goes, to let go of it. Nothing is read outside dialogue: boxes stay loaded between
-- dialogues (some reporting themselves shown at 0x0, seen in game), so being loaded doesn't say a box is up.
-- Called every frame with the box on screen (BoxState.onScreen: its interface id, or nil); returns true if it read
-- the dialogue this frame.
function Capture.pollFast(onScreen)
    if onScreen == nil and not Capture.dialogueShowing then return false end
    pollDialogue(onScreen)
    return true
end

-- Every frame (main.lua's Draw; dt: seconds since the last; inGame: the player is in the game, the only place with
-- dialogue boxes). The box on screen is looked for (Capture.boxOnScreen, a scan of every dialogue interface) at most
-- once per frame, and only in the frames after a server tick or while a box is up (BoxState.lookNow); kept in
-- BoxState for everything that follows the box, and read (Capture.pollFast). Returns true if it read the dialogue.
function Capture.frame(dt, inGame)
    BoxState.newFrame()
    local onScreen = nil
    if inGame and Capture.enabled and BoxState.lookNow() then
        if Dev.capture then debugBoxLayouts(Dev.capture) end
        onScreen = Capture.boxOnScreen()
    end
    BoxState.update(onScreen, dt)
    return inGame and Capture.pollFast(onScreen)
end

return Capture
