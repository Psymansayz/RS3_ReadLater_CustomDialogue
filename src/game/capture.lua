-- Reads the text of the game's dialogue boxes from its own interfaces, every frame while a box is up, and groups the
-- lines into conversations. Documents and chatbox dialogue are read by their own modules.
-- The boxes and their parts are listed in src/game/dialogue_boxes.lua. Boxes whose parts are known are read by those
-- parts; any other box is read generically from its visible labels. Labels that still hold the game's placeholder
-- text are skipped until the real text arrives.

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
local DialogueBoxes = require("src/game/dialogue_boxes")
local Dev = require("src/dev")
local Settings = require("src/data/settings")

local Capture = {}

-- Callbacks set by main.lua.
Capture.onLine = nil -- a new line was read, perhaps starting a new conversation
Capture.onLineChanged = nil -- a line already reported was updated
Capture.onConversationChanged = nil -- whether a conversation is in progress changed
Capture.onConversationEnded = nil -- the conversation is no longer in progress and can't be joined
Capture.onHeadsChanged = nil -- the chat heads on screen changed

local labelText = InterfaceText.labelText

local NEW_CONVERSATION_TICKS = 8 -- how long without dialogue ends a conversation
-- How long without dialogue before a conversation counts as finished, though dialogue soon after can still reopen it.
local FINISHED_TICKS = 2

local CONTINUE_TEXTS = {
    ["Click here to continue"] = true, ["Click to continue"] = true, ["Continue"] = true,
    ["Press space to continue"] = true,
}
-- Text an item box can show just before its real line, which replaces it if one follows.
local BOX_FILLER = {
    ["You have just been handed this item!"] = true,
}

local UNSAID = OptionPrompts.UNSAID -- prompts that say nothing worth keeping

-- Whether this cutscene has shown a subtitle, which keeps its subtitles in one conversation until it ends.
local inSubtitledCutscene = false

local ALL_BOXES, SUBTITLE_PANEL = DialogueBoxes.all, DialogueBoxes.subtitles

-- The longest text that can count as a speaker's name.
Capture.MAX_SPEAKER_LENGTH = 40

local serverTicks = 0 -- server ticks counted since the plugin started

-- Whether a box is attached to the game's interfaces, because a closed box can stay loaded and report itself visible.
local function attached(component)
    local parent = component.parent
    while parent ~= nil do
        if parent.interfaceID ~= component.interfaceID then return true end
        parent = parent.parent
    end
    return false
end

-- Whether a box's outer component shows, because a box the game opens unseen reports itself shown at no size or at
-- screen size.
local screen = nil -- the game area, read once per look
local function shown(component, fullScreen)
    if component.visibleGlobal ~= true or component.width <= 0 or component.height <= 0 then return false end
    if fullScreen then return true end
    screen = screen or ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
    return not Rects.isScreenSized(component, screen)
end

-- A box's first outer component, or its first one that shows.
local function outerPart(handle, shownOnly, fullScreen)
    for staticID = 0, 2 do
        local component = handle:GetComponent(staticID)
        if component ~= nil and (not shownOnly or shown(component, fullScreen)) then return component end
    end
    return nil
end

-- Dialogue

-- The line last taken from each open box, so the same line is taken only once while the box shows it.
local takenLines = {}
local ticksSinceDialogue = NEW_CONVERSATION_TICKS
local conversationOpen = false

local SUBTITLE_GAP_TICKS = 3 -- how long a gap between subtitle lines may last
local subtitleShownTick = nil -- when a subtitle's text last showed

-- Whether the subtitle panel is up, which needs a cutscene to be playing because it stays loaded after one is skipped.
local function subtitlesUp()
    -- If the game has no subtitle panel, subtitles are never up.
    if SUBTITLE_PANEL == nil or not Cutscene.playing then return false end
    -- Whether the panel is loaded and attached.
    local handle = ui.Interfaces:GetInterface(SUBTITLE_PANEL.interfaceID)
    local component = handle and outerPart(handle)
    if component == nil or not attached(component) then return false end
    -- Once a subtitle is taken, the panel stays up until the cutscene ends so its window doesn't blink.
    if inSubtitledCutscene then return true end
    if InterfaceText.shownComponent(SUBTITLE_PANEL.interfaceID, SUBTITLE_PANEL.textID) then
        subtitleShownTick = serverTicks
    end
    return subtitleShownTick ~= nil and serverTicks - subtitleShownTick <= SUBTITLE_GAP_TICKS
end

-- The interface id of the dialogue box on screen now, found by a quick look before its text is read.
function Capture.boxOnScreen()
    screen = nil
    for _, spec in ipairs(ALL_BOXES) do
        local handle = not spec.subtitles and ui.Interfaces:GetInterface(spec.interfaceID)
        if handle then
            local component = outerPart(handle, true, spec.fullScreen)
            if component ~= nil and attached(component) then return spec.interfaceID end
        end
    end
    return subtitlesUp() and SUBTITLE_PANEL.interfaceID or nil
end

-- Whether a conversation is in progress: its dialogue box is up or went only a moment ago. A subtitled cutscene keeps
-- its conversation in progress until the cutscene ends.
function Capture.inConversation()
    return conversationOpen and (ticksSinceDialogue < FINISHED_TICKS or inSubtitledCutscene)
end

-- Makes a change and reports if it started or ended the conversation, or stopped it being joinable.
local function changingConversation(change)
    local wasInConversation = Capture.inConversation()
    local wasGoing = wasInConversation or Capture.conversationJoinable()
    change()
    local inConversation = Capture.inConversation()
    if inConversation ~= wasInConversation then Capture.onConversationChanged() end
    if wasGoing and not (inConversation or Capture.conversationJoinable()) then Capture.onConversationEnded() end
end

local playerName = GamePlayer.name

-- The options box on screen, whose pick is learnt from clicks, keys or pressed buttons.
local openOptions = nil
local lastOptionsLine = nil -- the latest options line, until the next line is captured

local function choose(line, index)
    if line.chosen ~= nil or line.options[index] == nil then return end
    line.chosen = index
    OptionButtons.optionPicked(line)
    Capture.onLineChanged(line)
end

-- Whether the player did something other than continue dialogue since the last line, so the next box starts anew.
local interactedSinceLine = false
local conversationSpeakers = {}

-- Whether new dialogue would join the conversation rather than start a new one. Only chatbox conversations can run
-- alongside another, so the player doing something else in the game ends a dialogue box's conversation at once, even
-- while its box is still up.
function Capture.conversationJoinable()
    return conversationOpen and not interactedSinceLine
end

-- Takes a newly read line into the conversation and reports it.
local function emit(interfaceID, signature, line, joinsLast)
    takenLines[interfaceID] = { signature = signature, line = line }
    if joinsLast == nil then joinsLast = Capture.conversationJoinable() end
    local startNew = not joinsLast
    if Dev.log and conversationOpen and startNew then Dev.log("new panel: " .. line.text) end
    if startNew then conversationSpeakers = {} end
    interactedSinceLine = false
    if line.speaker ~= "" and line.role ~= "options" then conversationSpeakers[line.speaker] = true end
    -- A player line repeating an option of the last options box shows which was picked.
    if lastOptionsLine ~= nil and lastOptionsLine.chosen == nil and line.role == "player" then
        for index, option in ipairs(lastOptionsLine.options) do
            if option == line.text then choose(lastOptionsLine, index) break end
        end
    end
    lastOptionsLine = line.role == "options" and line or nil
    conversationOpen = true
    Capture.onLine(line, startNew)
end

-- Clicks and keys

-- The interface that holds plugin windows, whose clicks aren't the player doing something in the game.
local PLUGIN_INTERFACE = GameIDs.interface("TOPLEVEL_V2")
-- Notes whether a click continued dialogue or was some other action, and returns true for such an action.
function Capture.onMiniMenuEntrySelected(entry)
    local entryType, action = entry.actionEntryType, entry.actionType
    if action == MiniMenuActionType.CANCEL or entryType == MiniMenuEntryType.MINIMENU
        or entryType == MiniMenuEntryType.PLUGIN then return end
    local onDialogue = false
    if entryType == MiniMenuEntryType.INTERFACE then
        local componentData = entry.componentData
        -- If the game reports an interface click without the component clicked, ignore the click.
        if componentData == nil or componentData.component == nil then return end
        local clickedInterface = componentData.component.interfaceID
        if clickedInterface == PLUGIN_INTERFACE then return end
        onDialogue = DialogueBoxes.byInterface[clickedInterface] ~= nil
    end
    changingConversation(function() interactedSinceLine = not onDialogue end)
    if Dev.log and conversationOpen then
        local text = TextClean.plain(entry.fullText)
        local component = entry.componentData and entry.componentData.component
        local where = component and " on " .. component.interfaceID .. "/" .. component.staticID or ""
        Dev.log((onDialogue and "continue" or "interaction") .. ": " .. text
            .. " (type " .. tostring(entryType) .. ")" .. where)
    end
    -- A box that shows its pressed button reveals the pick by itself, even for a button moved under our window.
    if onDialogue and openOptions ~= nil and openOptions.pressedIDs == nil then
        choose(openOptions.line, OptionPicks.fromClick(entry, openOptions))
    end
    return not onDialogue
end

-- The option each number key picks.
local NUMBER_KEYS = {}
for number = 1, 9 do NUMBER_KEYS[GameKey["_" .. number]] = number end

-- Notes keys that continue dialogue or pick options.
function Capture.onKeyDown(gameKey)
    if ticksSinceDialogue > 0 then return end
    local number = NUMBER_KEYS[gameKey]
    if gameKey == GameKey.SPACE or number ~= nil then interactedSinceLine = false end
    if openOptions == nil then return end
    if Dev.log then Dev.log("key while choosing: " .. gameKey) end
    -- A box that shows its pressed button reveals the pick by itself.
    if number ~= nil and openOptions.pressedIDs == nil then
        OptionPicks.keyPressed(openOptions.line, number, serverTicks)
    end
end

-- Reading each kind of box

-- Whether a label's text is worth reading.
local function isContent(text)
    return not InterfaceText.PLACEHOLDERS[text] and not CONTINUE_TEXTS[text] and not text:match("^%d+%.?$")
end

-- The visible labels worth reading.
local function contentLabels(interfaceID, skip)
    local labels = {}
    local allLabels = InterfaceText.visibleLabels(interfaceID, skip)
    for _, label in ipairs(allLabels) do
        if isContent(label.text) then labels[#labels + 1] = label end
    end
    if Dev.capture and #labels > 0 then Dev.capture.labelNames(interfaceID, allLabels, isContent) end
    return labels
end

local function joinedText(labels)
    local parts = {}
    for _, label in ipairs(labels) do parts[#parts + 1] = label.text end
    return table.concat(parts, " ")
end

-- The game's colouring of some labels joined into one line's markup.
local function joinedMarkup(labels)
    local parts, coloured = {}, false
    for _, label in ipairs(labels) do
        local markup = TextClean.markup(label.raw)
        if markup ~= nil then coloured = true end
        parts[#parts + 1] = markup or TextClean.escape(label.text)
    end
    return coloured and table.concat(parts, " ") or nil
end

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
local function readSpeechBox(spec)
    local speaker, text, raw, labels
    DialogueHeads.read(spec)
    if spec.textID ~= nil then
        text, raw = labelText(spec.interfaceID, spec.textID)
        if text == nil then
            -- The box is blank between lines, so a repeat of the last line counts as new speech.
            takenLines[spec.interfaceID] = nil
            DialogueHeads.addToSides()
            return true
        end
        speaker = spec.speakerID ~= nil and labelText(spec.interfaceID, spec.speakerID) or ""
    else
        -- Without a known text part, read the visible labels, taking a short top label as the speaker.
        labels = contentLabels(spec.interfaceID)
        if Dev.capture then Dev.capture.layout(spec, labels) end
        if #labels == 0 then return false end
        speaker = ""
        local first = labels[1].text
        if #labels > 1 and #first <= Capture.MAX_SPEAKER_LENGTH and not first:match("[%.!%?,]$") then
            speaker = first
            table.remove(labels, 1)
        end
        text = joinedText(labels)
    end
    local role = spec.role
    local headNames = nil
    if speaker == "" and spec.namedByHeads then
        -- Someone is speaking even before their heads show, so it is never narration.
        local fromHeads, headRole, names = DialogueHeads.speaker()
        if fromHeads then speaker, role, headNames = fromHeads, headRole, names else role = "npc" end
    end
    DialogueHeads.addToSides()
    local earlier = takenLines[spec.interfaceID]
    if earlier ~= nil and earlier.line.speaker == speaker and earlier.line.text == text then return true end
    local signature = speaker .. "\n" .. text
    -- Heads can show after the text, so the line already taken is named now rather than taken again.
    if spec.namedByHeads and earlier ~= nil and earlier.line.text == text then
        if speaker ~= "" then
            nameSpeakers(earlier.line, speaker, role, headNames)
            earlier.signature = signature
            Capture.onLineChanged(earlier.line)
        end
        return true
    end
    if speaker == playerName then
        role = "player"
    elseif role == nil or (role == "player" and speaker ~= "") then
        -- Cutscenes put NPCs on the player's side of the box too, so anyone else named there is an NPC.
        role = speaker ~= "" and "npc" or "narration"
    end
    local markup = labels and joinedMarkup(labels) or TextClean.markup(raw)
    local line = { role = role, speaker = speaker, text = text, markup = markup,
        source = spec.subtitles and "subtitle" or nil }
    if spec.namedByHeads then nameSpeakers(line, speaker, role, headNames) end
    -- A cutscene's first subtitle starts a conversation of its own and the rest join it.
    emit(spec.interfaceID, signature, line, spec.subtitles and inSubtitledCutscene)
    inSubtitledCutscene = inSubtitledCutscene or spec.subtitles == true
    return true
end

local function readMessageBox(spec)
    local labels = contentLabels(spec.interfaceID)
    if Dev.capture then Dev.capture.layout(spec, labels) end
    if #labels == 0 then return false end
    local text = joinedText(labels)
    local earlier = takenLines[spec.interfaceID]
    if earlier ~= nil and earlier.line.text == text then return true end
    local markup = joinedMarkup(labels)
    -- The real line after the box's filler text replaces the filler rather than becoming a line of its own.
    if earlier ~= nil and BOX_FILLER[earlier.line.text] then
        earlier.signature, earlier.line.text, earlier.line.markup = text, text, markup
        Capture.onLineChanged(earlier.line)
        return true
    end
    -- Message boxes are the game telling the player something, but during a cutscene they tell the story.
    local line = { role = Cutscene.playing and "narration" or "message", speaker = "",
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

-- An options box's option labels worth reading, from top to bottom.
local function optionLabels(spec)
    -- If any option label is unknown, read the options generically from the box's visible labels.
    if spec.optionIDs == nil then return contentLabels(spec.interfaceID, spec.skipIDs) end
    local handle = ui.Interfaces:GetInterface(spec.interfaceID)
    local labels = {}
    -- If the box has gone there are no labels; a missing option label is skipped.
    for _, staticID in ipairs(handle and spec.optionIDs or {}) do
        local component = handle:GetComponent(staticID)
        local label = component and InterfaceText.labelEntry(component, staticID)
        if label and isContent(label.text) then labels[#labels + 1] = label end
    end
    return labels
end

-- The text of an options box's options from top to bottom, leaving out those that say nothing.
local function optionTexts(spec)
    local labels = optionLabels(spec)
    if spec.optionIDs == nil and spec.promptID == nil and Dev.capture then
        Dev.capture.layout(spec, labels)
    end
    local options = {}
    for _, label in ipairs(labels) do
        if not UNSAID[label.text] then options[#options + 1] = label.text end
    end
    return options
end

local function readOptionsBox(spec)
    local earlier = takenLines[spec.interfaceID]
    -- The game changes an options box only by rebuilding it just after a server tick, so taken options are reread
    -- only then (readBox forgets a box that goes).
    if earlier ~= nil and not BoxState.nearTick() then return true end
    local shown = spec.promptID and labelText(spec.interfaceID, spec.promptID)
    local options = optionTexts(spec)
    -- The reader moves this box's buttons as it scrolls, so labels that move or hide are still the same box.
    local pickable = openOptions ~= nil and openOptions.interfaceID == spec.interfaceID
        and OptionButtons.isPickable(openOptions.line)
    if #options == 0 then return pickable end
    local prompt = (shown ~= nil and not UNSAID[shown]) and shown or ""
    local signature = prompt .. "\n" .. table.concat(options, "\n")
    if earlier ~= nil and earlier.signature == signature then return true end
    -- Fewer options than before are the same box only if the game hasn't rebuilt it.
    if pickable and prompt == openOptions.line.text and isSubset(options, openOptions.line.options)
        and not OptionButtons.rebuilt() then
        return true
    end
    -- The options are the player's to say, so the line carries their name even if none is picked.
    local line = { role = "options", speaker = playerName, text = prompt, options = options }
    -- Chooses the option a number key picked for the last box, if it still counts now that box has gone.
    if openOptions ~= nil then choose(openOptions.line, OptionPicks.takeKey(openOptions.line, serverTicks)) end
    emit(spec.interfaceID, signature, line)
    openOptions = {
        interfaceID = spec.interfaceID,
        line = line,
        pressedIDs = spec.pressedIDs,
        readLabels = function() return optionLabels(spec) end,
    }
    OptionButtons.begin(spec.interfaceID, line)
    return true
end

-- Each box is read by its kind's reader.
local READ_BOX = { speech = readSpeechBox, message = readMessageBox, options = readOptionsBox }

-- Each frame and server tick

-- Counts a server tick with no dialogue up towards the end of the conversation.
local function quietTick()
    ticksSinceDialogue = ticksSinceDialogue + 1
    if conversationOpen and ticksSinceDialogue >= NEW_CONVERSATION_TICKS and not inSubtitledCutscene then
        conversationOpen = false
    end
end

local function resetQuietTicks()
    ticksSinceDialogue = 0
end

-- Picks the option the game shows pressed in the open options box. An option already pressed when the box was read
-- is a leftover from the last box, so it counts only after it has shown unpressed.
local function pickPressed()
    local open = openOptions
    if open == nil or open.pressedIDs == nil or open.line.chosen ~= nil then return end
    local handle = ui.Interfaces:GetInterface(open.interfaceID)
    local first = open.pressedBefore == nil
    if first then open.pressedBefore = {} end
    for index, staticID in pairs(open.pressedIDs) do
        -- If the pressed layer is missing, the option counts as not pressed.
        local layer = handle:GetComponent(staticID)
        local pressed = layer ~= nil and InterfaceText.childShown(layer)
        if not pressed then
            open.pressedBefore[index] = nil
        elseif first then
            open.pressedBefore[index] = true
        elseif not open.pressedBefore[index] then
            choose(open.line, index)
            return
        end
    end
end

-- Reads the box on screen every frame while one is up, and once more after it goes.
function Capture.readBox(onScreen)
    if onScreen == nil and BoxState.readInterface == nil then return end
    local readInterface, readContinue = nil, false
    DialogueHeads.beginFrame()
    -- Reads the box on screen and any subtitles; other boxes, which can stay loaded, are forgotten.
    for _, spec in ipairs(ALL_BOXES) do
        -- The subtitle panel can hold an old line while hidden, so it is read only while it is up.
        if Settings.values.captureDialogueBoxes and (spec.interfaceID == onScreen or (spec.subtitles and subtitlesUp()))
            and READ_BOX[spec.kind](spec) then
            -- Notes the box read and whether it waits to be continued; the subtitle panel counts only if no
            -- other box was read.
            if not spec.subtitles or readInterface == nil then
                readInterface, readContinue = spec.interfaceID, not spec.noContinue
                    and (spec.continueButtonID == nil
                        or InterfaceText.shownComponent(spec.interfaceID, spec.continueButtonID) ~= nil)
            end
        else
            takenLines[spec.interfaceID] = nil
            if openOptions ~= nil and openOptions.interfaceID == spec.interfaceID then
                choose(openOptions.line, OptionPicks.takeKey(openOptions.line, serverTicks))
                openOptions = nil
                OptionButtons.finish()
            end
        end
    end
    pickPressed()

    -- Records which box was read, for the buttons laid under our window and the windows.
    local readLine = readInterface and takenLines[readInterface]
    BoxState.setRead(readInterface, readContinue, readLine and readLine.signature)
    local anyRead = readInterface ~= nil
    if anyRead then changingConversation(resetQuietTicks) end
    -- Heads are only reported while a box is read; they're cleared with the box, once it has been gone a moment.
    if DialogueHeads.changed(anyRead) and anyRead then Capture.onHeadsChanged(DialogueHeads.sides()) end
end

-- Ends the conversation when a cutscene starts or ends, so the next line starts a new one.
function Capture.cutsceneChanged()
    changingConversation(function()
        conversationOpen, conversationSpeakers = false, {}
        interactedSinceLine, lastOptionsLine = false, nil
        ticksSinceDialogue = NEW_CONVERSATION_TICKS
        inSubtitledCutscene = false
    end)
end

-- Whether someone speaks in the conversation in progress.
function Capture.isSpeaking(name)
    return conversationSpeakers[name] == true
end

-- Counts server ticks, including the quiet time that ends a conversation, so the frame rate doesn't change them.
function Capture.onServerTick()
    serverTicks = serverTicks + 1
    if BoxState.readInterface == nil then changingConversation(quietTick) end
end

-- Looks for the box on screen when one could have changed and reads it.
function Capture.onFrame(dt)
    BoxState.newFrame()
    local onScreen = nil
    if Settings.values.captureDialogueBoxes and (BoxState.onScreen ~= nil or BoxState.nearTick()) then
        if Dev.capture then Dev.capture.boxLayouts(ALL_BOXES) end
        onScreen = Capture.boxOnScreen()
    end
    BoxState.setOnScreen(onScreen, dt)
    Capture.readBox(onScreen)
end

return Capture
