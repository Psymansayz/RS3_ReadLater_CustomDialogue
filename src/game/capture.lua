-- Reads the text of the game's dialogue boxes from its own interfaces, every frame while a box is up, and groups the
-- lines into conversations. Documents and chatbox dialogue are read by their own modules.
-- Interfaces and their parts are known by the game's names for them and turned into ids once at load. Boxes whose
-- parts are known are read by those parts; any other box is read generically from its visible labels. Labels that
-- still hold the game's placeholder text are skipped until the real text arrives.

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
Capture.onLine = nil      -- a new line was read, perhaps starting a new conversation
Capture.onLineChanged = nil -- a line already reported was updated
Capture.onConversationChanged = nil -- whether a conversation is in progress changed
Capture.onConversationEnded = nil -- new dialogue can no longer join the conversation
-- Called when the chat heads on screen, or whether any dialogue box shows, change.
Capture.onHeadsChanged = nil

-- Whether the game's dialogue boxes are read at all.
Capture.enabled = true
local PLACEHOLDERS = InterfaceText.PLACEHOLDERS
local partID = InterfaceText.partID
local labelText, isLoaded, visibleLabels = InterfaceText.labelText, InterfaceText.isLoaded, InterfaceText.visibleLabels

local NEW_CONVERSATION_TICKS = 8 -- how long without dialogue ends a conversation
-- How long without dialogue before a conversation counts as finished, though dialogue soon after can still reopen it.
local FINISHED_TICKS = 2

-- The boxes in which someone speaks, with the parts that hold the speaker, the text and the chat heads.
local DIALOGUE = {
    { name = "CHAT_V2_LEFT", role = "npc", speaker = "TITLE_TEXT", text = "CHAT_TEXT", heads = { "CHATHEAD_1" } },
    { name = "CHAT_V2_RIGHT", role = "player", speaker = "TITLE_TEXT", text = "CHAT_TEXT", heads = { "CHATHEAD_1" } },
    { name = "CHAT_V2_LEFT_OVERLAY", role = "npc", speaker = "TITLE_TEXT", text = "CHAT_TEXT",
        heads = { "CHATHEAD_1" } },
    { name = "CHAT_V2_RIGHT_OVERLAY", role = "player", speaker = "TITLE_TEXT", text = "CHAT_TEXT",
        heads = { "CHATHEAD_1" } },
    -- Two speakers at once, whose title is always empty, so they are named from their chat heads.
    { name = "CHAT_V2_PAIR", speaker = "TITLE_TEXT", text = "CHAT_TEXT", heads = { "CHATHEAD_LEFT", "CHATHEAD_RIGHT" },
        pair = true, namedByHeads = true },
    -- The game's full-screen dialogue boxes.
    { name = "CHAT_V3", heads = { "CHATHEAD_L", "CHATHEAD_R" }, fullScreen = true },
    { name = "CHAT_V3_OVERLAY", heads = { "CHATHEAD_L", "CHATHEAD_R" }, fullScreen = true },
    -- A cutscene's subtitles, which are read like a dialogue box but move on by themselves.
    { name = "CUTSCENE_SUBTITLE_PANEL", text = "TEXT", noContinue = true, subtitles = true },
}

-- Message and item boxes, which have no speaker, so all of their visible text is read.
local NARRATION = {
    { name = "MESBOX_V2" },
    { name = "OBJBOX_V2" },
    { name = "OBJBOX_OVERLAY_V2" },
}
local NARRATION_SKIP = {
    ["Click here to continue"] = true, ["Click to continue"] = true, ["Continue"] = true,
    ["Press space to continue"] = true,
}
-- Text an item box can show just before its real line, which replaces it if one follows.
local BOX_FILLER = {
    ["You have just been handed this item!"] = true,
}

-- The options boxes, with the part that holds each one's prompt and any other parts that aren't options.
local CHOICES = {
    { name = "CHOICE_V2", title = "BORDER" },
    { name = "CHOICE_V2_OVERLAY", title = "BORDER" },
    { name = "CHOICE_V2_FREM", title = "BORDER" },
    -- The full-screen options box stays shown all through a full-screen conversation, so it counts only with options.
    { name = "CHAT_V3_CHOICE", title = "TITLE_TEXT", skip = { "CHAT_RIGHT_NAME_TEXT" }, fullScreen = true },
    { name = "MULTICHOICE" },
}
local UNSAID = OptionPrompts.UNSAID -- prompts that say nothing worth keeping

-- Gives each box its interface id and leaves out the ones the game doesn't know.
DIALOGUE = GameIDs.withInterfaces(DIALOGUE)
NARRATION = GameIDs.withInterfaces(NARRATION)
CHOICES = GameIDs.withInterfaces(CHOICES)
for _, spec in ipairs(CHOICES) do spec.noContinue = true end -- options are picked, not continued

-- Finds the ids of each speech box's chat head parts, which are hidden when the box is laid under the reader.
for _, spec in ipairs(DIALOGUE) do
    spec.headIDs = {}
    for _, part in ipairs(spec.heads or {}) do
        local staticID = partID(spec, part)
        if staticID ~= nil then spec.headIDs[#spec.headIDs + 1] = staticID end
    end
    OptionButtons.setHeadParts(spec.interfaceID, spec.headIDs)
end

-- Finds the ids of each speech box's speaker and text parts, leaving the box to be read generically if any is unknown.
for _, spec in ipairs(DIALOGUE) do
    local speakerID, textID = partID(spec, spec.speaker), partID(spec, spec.text)
    if textID ~= nil and (speakerID ~= nil or spec.speaker == nil) then
        spec.speakerID, spec.textID = speakerID, textID
    end
end

-- Finds each box's continue button, which shows only while the box waits for the player, and the click layer and
-- pressed layer that are laid under the reader.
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

-- Finds each options box's pressed layers, which show the moment an option is picked, and its option text labels,
-- which are read instead of every part of the box.
local MAX_OPTIONS = OptionPrompts.MAX_OPTIONS
for _, spec in ipairs(CHOICES) do
    local pressedIDs, pressedFound = GameIDs.numberedStatics(spec.name .. "__OPTION_", "_HIT", MAX_OPTIONS)
    spec.pressedIDs = pressedFound > 0 and pressedIDs or nil
    local optionIDs, optionsFound = GameIDs.numberedStatics(spec.name .. "__OPTION_TEXT_", "", MAX_OPTIONS)
    spec.optionIDs = optionsFound == MAX_OPTIONS and optionIDs or nil
end

-- Finds the ids of each options box's labels that aren't options, starting with its prompt.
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

-- Whether a cutscene's subtitles are being shown, which keeps them in one conversation until the cutscene ends.
local subtitleScene = false

-- Every dialogue box: speech, then message boxes, then options.
local ALL_BOXES = {}
for _, list in ipairs({ DIALOGUE, NARRATION, CHOICES }) do
    for _, spec in ipairs(list) do ALL_BOXES[#ALL_BOXES + 1] = spec end
end

local DIALOGUE_INTERFACES = {} -- every box's interface id, for telling clicks that continue dialogue from others
for _, spec in ipairs(ALL_BOXES) do DIALOGUE_INTERFACES[spec.interfaceID] = true end

-- The longest text that can count as a speaker's name when a box is read generically.
local MAX_SPEAKER_LENGTH = 40
Capture.MAX_SPEAKER_LENGTH = MAX_SPEAKER_LENGTH

local serverTicks = 0 -- server ticks counted since the plugin started

-- Whether a box is attached to the game's interfaces, because a closed box can stay loaded and report itself visible.
local function attached(control)
    local parent = control.parent
    while parent ~= nil do
        if parent.interfaceID ~= control.interfaceID then return true end
        parent = parent.parent
    end
    return false
end

-- A box's first outer component, or its first one that shows, or nil.
local shown
local function outerPart(handle, shownOnly, fullScreen)
    for staticID = 0, 2 do
        local control = handle:GetComponent(staticID)
        if control ~= nil and (not shownOnly or shown(control, fullScreen)) then return control end
    end
    return nil
end

-- Whether a dialogue box is loaded and attached.
local function isAttachedBox(interface)
    local handle = ui.Interfaces:GetInterface(interface)
    local control = handle and outerPart(handle)
    return control ~= nil and attached(control)
end

-- Dialogue

-- The line last taken from each open box, so the same line is taken only once while the box shows it.
local taken = {}
local ticksSinceDialogue = NEW_CONVERSATION_TICKS
local conversationOpen = false

-- Whether a box's outer component shows, because a box the game opens unseen reports itself shown at no size or at
-- screen size.
local screen = nil -- the game area, read once per look
shown = function(control, fullScreen)
    if control.visibleGlobal ~= true or control.width <= 0 or control.height <= 0 then return false end
    if fullScreen then return true end
    screen = screen or ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
    return not Rects.isScreenSized(control, screen)
end

-- Whether the subtitle panel is showing a line, which once one has shown lasts until the cutscene ends so its window
-- doesn't blink between lines.
local SUBTITLE_GAP_TICKS = 3
local subtitleShownTick = nil -- when a subtitle's text last showed
local function subtitleShowing(spec)
    if subtitleScene then return true end
    if InterfaceText.shows(spec.interfaceID, spec.textID) then subtitleShownTick = serverTicks end
    return subtitleShownTick ~= nil and serverTicks - subtitleShownTick <= SUBTITLE_GAP_TICKS
end

local SUBTITLES = nil -- the subtitle panel, which is looked at only during a cutscene
for _, spec in ipairs(ALL_BOXES) do
    if spec.subtitles then SUBTITLES = spec end
end

-- Whether the subtitle panel is up, which needs a cutscene to be playing because it stays loaded after one is skipped.
local function subtitlesUp()
    return SUBTITLES ~= nil and Cutscene.playing and isAttachedBox(SUBTITLES.interfaceID)
        and subtitleShowing(SUBTITLES)
end

-- The interface id of the dialogue box on screen now, found by a quick look before its text is read, or nil.
function Capture.boxOnScreen()
    screen = nil
    for _, spec in ipairs(ALL_BOXES) do
        local handle = not spec.subtitles and ui.Interfaces:GetInterface(spec.interfaceID)
        if handle then
            local control = outerPart(handle, true, spec.fullScreen)
            if control ~= nil and attached(control) then return spec.interfaceID end
        end
    end
    return subtitlesUp() and SUBTITLES.interfaceID or nil
end

-- In debug builds, logs the parts of each dialogue box as it first shows, to learn layouts not yet known.
local function debugBoxLayouts(hooks)
    for _, spec in ipairs(ALL_BOXES) do
        if isLoaded(spec.interfaceID) then hooks.documentLayout(spec) end
    end
end

-- Whether a conversation is in progress, which a subtitled cutscene keeps going until it ends.
local function inConversation(cutscene)
    return conversationOpen and (ticksSinceDialogue < FINISHED_TICKS or (subtitleScene and cutscene))
end
function Capture.inConversation()
    return inConversation(Cutscene.playing)
end

-- Makes a change to the conversation's state and reports it if that started or ended a conversation, or closed it to
-- new dialogue.
local function changingConversation(change, was)
    if was == nil then was = Capture.inConversation() end
    local wasGoing = Capture.conversationGoing()
    change()
    if Capture.inConversation() ~= was and Capture.onConversationChanged then Capture.onConversationChanged() end
    if wasGoing and not Capture.conversationGoing() and Capture.onConversationEnded then
        Capture.onConversationEnded()
    end
end

local playerName = GamePlayer.name

-- The options box on screen, whose pick is learnt from clicks, keys, pressed buttons or the player's next line.
local openChoice = nil
local lastChoice = nil   -- the latest choice line, until the next line is captured

local function choose(line, index)
    if line.chosen ~= nil or line.options[index] == nil then return end
    line.chosen = index
    OptionButtons.picked(line)
    if Capture.onLineChanged then Capture.onLineChanged(line) end
end

-- The player's latest input since the last line, which decides whether the next box joins the conversation or starts
-- a new one.
local inputSinceLine = nil
local conversationNPC = nil -- first NPC to speak in the open conversation
local conversationSpeakers = {}

-- Whether new dialogue would join the conversation rather than start a new one.
function Capture.conversationGoing()
    if not conversationOpen then return false end
    return not (ticksSinceDialogue > 0 and inputSinceLine == "interaction")
end

-- Whether a box's line joins the open conversation or starts a new one.
local function placement()
    if not conversationOpen or inputSinceLine == "interaction" then return "new" end
    return "join"
end

-- Takes a newly read line into the conversation and reports it.
local function emit(interface, signature, line, place)
    -- The speaker and text are kept beside the line so the next reads can be compared with them field by field.
    taken[interface] = { signature = signature, line = line, speaker = line.speaker, text = line.text }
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

-- The interfaces that hold plugin windows, whose clicks aren't the player doing something in the game.
local pluginLayerIDs = {}
local PLUGIN_LAYERS = { id.Component.TOPLEVEL_V2__GAME_AREA, id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP }
for _, componentID in ipairs(PLUGIN_LAYERS) do
    if componentID >= 0 then pluginLayerIDs[componentID >> 16] = true end
end
local ACTION_CANCEL = MiniMenuActionType.CANCEL
-- Notes whether a click continued dialogue or was some other action, and returns true for such an action.
function Capture.onMiniMenuEntrySelected(entry)
    local entryType, action = entry.actionEntryType, entry.actionType
    if action == ACTION_CANCEL or entryType == ENTRY_MINIMENU or entryType == ENTRY_PLUGIN then return end
    local onDialogue = false
    if entryType == ENTRY_INTERFACE then
        local data = entry.componentData
        if data == nil or data.component == nil then return end
        local clicked = data.component.interfaceID
        if pluginLayerIDs[clicked] then return end
        onDialogue = DIALOGUE_INTERFACES[clicked] == true
    end
    changingConversation(function() inputSinceLine = onDialogue and "continue" or "interaction" end)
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

-- The option each number key picks.
local NUMBER_KEYS = {}
for number = 1, 9 do NUMBER_KEYS[GameKey["_" .. number]] = number end

-- Chooses the option a number key picked, if it still counts once the options box has gone.
local function takeKeyPick(line)
    local index = OptionPicks.takeKey(line, serverTicks)
    if index ~= nil then choose(line, index) end
end

-- Notes keys that continue dialogue or pick options.
function Capture.onKeyDown(gameKey)
    if ticksSinceDialogue > 0 then return end
    local number = NUMBER_KEYS[gameKey]
    if gameKey == GameKey.SPACE or number ~= nil then
        inputSinceLine = "continue"
    end
    if openChoice == nil then return end
    if Dev.log then Dev.log("key while choosing: " .. gameKey) end
    -- A box that shows its pressed button reveals the pick by itself.
    if number ~= nil and openChoice.pressedIDs == nil then
        OptionPicks.keyPressed(openChoice.line, number, serverTicks)
    end
end

-- Whether a label's text is worth reading.
local function isContent(text)
    return not PLACEHOLDERS[text] and not NARRATION_SKIP[text] and not text:match("^%d+%.?$")
end

-- TEMPORARY (LABELNAMES): what are the game's names for the text parts of the boxes read by scanning every part, so
-- that they can be read by name instead?
local labelNamesLogged = {}
local function constantName(constants, value)
    local ok, name = pcall(function() return constants.FromID(value) end)
    if not ok or name == nil or name == "" then return nil end
    return tostring(name)
end
local function logLabelNames(interface, allLabels, labels)
    if labelNamesLogged[interface] or #labels == 0 then return end
    labelNamesLogged[interface] = true
    local interfaceName = constantName(id.Interface, interface) or tostring(interface)
    for _, label in ipairs(allLabels) do
        local name = constantName(id.Component, (interface << 16) | label.staticID)
            or (interfaceName .. " static " .. label.staticID)
        print(("[read_later] LABELNAMES|%s|%s|static %d|%s|%s"):format(interfaceName,
            label.dynamic and ("dynamic child of " .. name) or name, label.staticID,
            isContent(label.text) and "read" or "skipped", label.text:sub(1, 40)))
    end
end

-- The visible labels worth reading.
local function contentLabels(interface, skip)
    local labels = {}
    local allLabels = visibleLabels(interface, skip)
    for _, label in ipairs(allLabels) do
        if isContent(label.text) then labels[#labels + 1] = label end
    end
    logLabelNames(interface, allLabels, labels)
    return labels
end

-- In debug builds, logs where the labels of an unverified layout sit.
local function debugLayout(spec, labels)
    if Dev.capture then Dev.capture.layout(spec, labels) end
end

local function joinedText(labels)
    local parts = {}
    for _, label in ipairs(labels) do parts[#parts + 1] = label.text end
    return table.concat(parts, " ")
end

-- The game's colouring of some labels joined into one line's markup, or nil if none is coloured.
local function joinedMarkup(labels)
    local parts, coloured = {}, false
    for _, label in ipairs(labels) do
        local markup = TextClean.markup(label.raw)
        if markup ~= nil then coloured = true end
        parts[#parts + 1] = markup or TextClean.escape(label.text)
    end
    return coloured and table.concat(parts, " ") or nil
end

-- Reads the speaker and text from a box of unknown layout, taking a short top label as the speaker.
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

-- The dialogue box's chat heads for the chat head panels to copy, made again whenever they change.
Capture.heads = {}
Capture.dialogueShowing = false -- whether any dialogue box was shown at the last read

-- Names a line's speakers from its box's chat heads, keeping each of a pair separately so the reader can colour them.
local function nameSpeakers(line, speaker, role, headNames)
    line.speaker, line.role, line.speakers = speaker, role, nil
    if speaker ~= "" then conversationSpeakers[speaker] = true end
    if headNames == nil or #headNames < 2 then return end
    line.speakers = {}
    for index, name in ipairs(headNames) do
        line.speakers[index] = { name = name, player = name == playerName }
    end
end

-- Reads a speech box, returning true while it shows or is about to show dialogue.
local function pollSpeech(spec)
    local speaker, text, raw, labels
    DialogueHeads.read(spec)
    if spec.textID ~= nil then
        text, raw = labelText(spec.interfaceID, spec.textID)
        if text == nil then
            -- The box is blank between lines, so a repeat of the last line counts as new speech.
            taken[spec.interfaceID] = nil
            DialogueHeads.addToPanels()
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
        -- Someone is speaking even before their heads show, so it is never narration.
        local fromHeads, headRole, names = DialogueHeads.speaker()
        if fromHeads then speaker, role, headNames = fromHeads, headRole, names else role = "npc" end
    end
    DialogueHeads.addToPanels()
    local earlier = taken[spec.interfaceID]
    if earlier ~= nil and earlier.speaker == speaker and earlier.text == text then return true end
    local signature = speaker .. "\n" .. text
    -- Heads can show after the text, so the line already taken is named now rather than taken again.
    if spec.namedByHeads and earlier ~= nil and earlier.text == text then
        if speaker ~= "" then
            nameSpeakers(earlier.line, speaker, role, headNames)
            earlier.signature, earlier.speaker = signature, speaker
            if Capture.onLineChanged then Capture.onLineChanged(earlier.line) end
        end
        return true
    end
    if speaker ~= "" and speaker == playerName then
        role = "player"
    elseif role == nil or (role == "player" and speaker ~= "") then
        -- Cutscenes put NPCs on the player's side of the box too, so anyone else named there is an NPC.
        role = speaker ~= "" and "npc" or "narration"
    end
    local markup = labels and joinedMarkup(labels) or TextClean.markup(raw)
    local line = { role = role, speaker = speaker, text = text, markup = markup }
    if role == "narration" then line.source = "dialogue" end
    if spec.namedByHeads then nameSpeakers(line, speaker, role, headNames) end
    if spec.subtitles then
        -- A cutscene's first subtitle starts a conversation of its own and the rest join it.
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
    if earlier ~= nil and earlier.text == text then return true end
    local markup = joinedMarkup(labels)
    -- The real line after the box's filler text replaces the filler rather than becoming a line of its own.
    if earlier ~= nil and BOX_FILLER[earlier.text] then
        earlier.signature, earlier.text, earlier.line.text, earlier.line.markup = text, text, text, markup
        if Capture.onLineChanged then Capture.onLineChanged(earlier.line) end
        return true
    end
    -- Message boxes are the game telling the player something, but during a cutscene they tell the story.
    local line = { role = "narration", source = Cutscene.playing and "dialogue" or "message", speaker = "",
        text = text, markup = markup }
    emit(spec.interfaceID, text, line)
    return true
end

-- Whether every text in one list is found in another, each counted once.
local function isSubset(some, all)
    local left = {}
    for _, text in ipairs(all) do left[text] = (left[text] or 0) + 1 end
    for _, text in ipairs(some) do
        if (left[text] or 0) == 0 then return false end
        left[text] = left[text] - 1
    end
    return true
end

-- Whether an options box shows an option's button pressed.
local function showsPressed(handle, staticID)
    local layer = handle:GetComponent(staticID)
    return layer ~= nil and InterfaceText.childShown(layer)
end

-- An options box's option labels from top to bottom, with their places, which only a click needs.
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

-- The text of an options box's options from top to bottom, leaving out those that say nothing.
local function optionTexts(spec)
    local options = {}
    if spec.optionIDs == nil then
        local labels = optionLabels(spec)
        if spec.titleID == nil then debugLayout(spec, labels) end
        for _, label in ipairs(labels) do
            if not UNSAID[label.text] then options[#options + 1] = label.text end
        end
        return options
    end
    local handle = ui.Interfaces:GetInterface(spec.interfaceID)
    for _, staticID in ipairs(handle and spec.optionIDs or {}) do
        local component = handle:GetComponent(staticID)
        local text = component and InterfaceText.visibleText(component)
        if text and isContent(text) and not UNSAID[text] then options[#options + 1] = text end
    end
    return options
end

local function sameTexts(some, others)
    if #some ~= #others then return false end
    for index = 1, #some do
        if some[index] ~= others[index] then return false end
    end
    return true
end

local function pollChoice(spec)
    local earlier = taken[spec.interfaceID]
    -- An options box's text changes only when the game rebuilds the box, which it does just after a server tick, so
    -- options already taken are read again only then. A box that goes or gives way to another is let go of by
    -- pollDialogue, so its next showing is read afresh.
    if earlier ~= nil and not BoxState.nearTick() then return true end
    local title = spec.titleID and labelText(spec.interfaceID, spec.titleID) or nil
    local options = optionTexts(spec)
    -- The reader moves this box's buttons as it scrolls, so labels that move or hide are still the same box.
    local live = openChoice ~= nil and openChoice.interfaceID == spec.interfaceID
        and OptionButtons.isLive(openChoice.line)
    if #options == 0 then return live end
    local prompt = (title ~= nil and not UNSAID[title]) and title or ""
    if earlier ~= nil and earlier.text == prompt and sameTexts(options, earlier.line.options) then return true end
    -- Fewer options than before are the same box only if the game hasn't rebuilt it.
    if live and prompt == openChoice.line.text and isSubset(options, openChoice.line.options)
        and not OptionButtons.rebuilt(openChoice.line) then
        return true
    end
    -- The options are the player's to say, so the line carries their name even if none is picked.
    local line = { role = "choice", speaker = playerName, text = prompt, options = options }
    if openChoice ~= nil then takeKeyPick(openChoice.line) end
    emit(spec.interfaceID, prompt .. "\n" .. table.concat(options, "\n"), line)
    openChoice = {
        interfaceID = spec.interfaceID,
        line = line,
        pressedIDs = spec.pressedIDs,
        pressedBefore = nil, -- the options already shown pressed when the box was read
        readLabels = function() return optionLabels(spec) end,
    }
    OptionButtons.begin(spec.interfaceID, line, spec.optionIDs)
    return true
end

-- Whether a box is waiting for the player to continue it rather than moving on by itself.
local function waitsToContinue(spec)
    return spec.continueButtonID == nil or InterfaceText.shows(spec.interfaceID, spec.continueButtonID) ~= nil
end

-- Counts a server tick with no dialogue up towards the end of the conversation.
local function quietTick()
    ticksSinceDialogue = ticksSinceDialogue + 1
    if conversationOpen and ticksSinceDialogue >= NEW_CONVERSATION_TICKS
        and not (subtitleScene and Cutscene.playing) then
        conversationOpen = false
    end
end

local function dialogueUp()
    ticksSinceDialogue = 0
end

-- Picks the option the game shows pressed in the open options box. An option already pressed when the box was read
-- is a leftover from the last box, so it counts only after it has shown unpressed.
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

-- Reads the dialogue box on screen and any cutscene subtitles, and notes what is shown for the rest of the plugin.
-- Every other box is let go of unread.
local function pollDialogue(onScreen)
    local anyOpen, shownInterface, shownContinue = false, nil, false
    local subtitles = nil -- the subtitle panel, which counts as the box shown only if no other is
    DialogueHeads.beginFrame()
    -- Boxes can stay loaded between conversations, so only shown dialogue counts and anything else is forgotten.
    local enabled = Capture.enabled
    local function check(spec, poll)
        -- The subtitle panel can hold an old line while hidden, so it is read only while it is up.
        if enabled and (spec.interfaceID == onScreen or (spec.subtitles and subtitlesUp())) and poll(spec) then
            anyOpen = true
            if spec.subtitles then
                subtitles = spec.interfaceID
            else
                shownInterface, shownContinue = spec.interfaceID, not spec.noContinue
                    and waitsToContinue(spec)
            end
        else
            taken[spec.interfaceID] = nil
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
    -- Tells the buttons laid under the reader which box is shown.
    local shownLine = shownInterface and taken[shownInterface]
    OptionButtons.showing(shownInterface, shownContinue, shownLine and shownLine.signature)
    if anyOpen then changingConversation(dialogueUp) end
    if DialogueHeads.changed(anyOpen) then
        Capture.heads = DialogueHeads.panels()
        if Capture.onHeadsChanged then Capture.onHeadsChanged(Capture.heads, anyOpen) end
    end
end

-- Ends the conversation in progress so the next line starts a new one.
local function endConversations()
    conversationOpen, conversationNPC, conversationSpeakers = false, nil, {}
    inputSinceLine, lastChoice = nil, nil
    ticksSinceDialogue = NEW_CONVERSATION_TICKS
end

-- Ends the conversation when a cutscene starts or ends, so the next line starts a new one.
function Capture.cutsceneChanged(playing)
    changingConversation(function()
        endConversations()
        subtitleScene = false
    end, inConversation(not playing))
end

-- Whether someone speaks in the conversation in progress.
function Capture.isSpeaking(name)
    return conversationSpeakers[name] == true or name == conversationNPC
end

-- Counts server ticks, including the quiet time that ends a conversation, so the frame rate doesn't change them.
function Capture.poll()
    serverTicks = serverTicks + 1
    if not Capture.dialogueShowing then changingConversation(quietTick) end
end

-- Reads the box on screen every frame while one is up, and once more after it goes, returning true if it read.
function Capture.pollFast(onScreen)
    if onScreen == nil and not Capture.dialogueShowing then return false end
    pollDialogue(onScreen)
    return true
end

-- Looks for the box on screen when one could have changed and reads it, returning true if it read the dialogue.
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
