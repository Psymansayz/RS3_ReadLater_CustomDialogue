-- Reads dialogue and book text from the game's own interfaces, once per server tick.
-- Interfaces are known by id (fixed, seen in game with the probe, src/debug/probe.lua); their id.Interface
-- names are kept beside them for the debug log only:
--   CHAT_V2_LEFT (1184)   NPC line:     4 = speaker, 10 = text
--   CHAT_V2_RIGHT (1191)  player line:  4 = speaker, 10 = text
--   CHOICE_V2 (1188)      options:      3 = title (in a dynamic child), options and "1." numbers elsewhere
--   BOOK_BIG (960)        book:         79 = title (in a dynamic child), 77/78 = page numbers, 30-59 = lines
--   MESSAGESCROLL (220)   scroll:       read generically (see Documents below)
--   Other dialogue interfaces (CHAT_V2 overlays, CHAT_V3, message boxes, ...) are read generically.
-- Before text arrives, labels hold placeholders ("Name", "(Text)", "X"); those reads are skipped.
-- Every read of the game's components is guarded (pcall): they can change or go under us between frames.

local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local OptionButtons = require("src/game/option_buttons")

local Capture = {}

-- Callbacks set by main.lua.
Capture.onLine = nil      -- function(line, startNew, separate): separate = a panel of its own that
                          -- doesn't interrupt the conversation in progress
Capture.onBookPage = nil  -- function(title, pageNumber, paragraphs, more, source): more = the book goes
                          -- on past this view (its next page arrow showing), nil if that can't be told;
                          -- source = what it was opened from ("obj:<id>", "loc:<id>"), nil if not known
Capture.onChoiceMade = nil -- function(line): an already reported choice line got its `chosen` option
Capture.onConversationChanged = nil -- function(): Capture.inConversation() changed
Capture.onChatLine = nil -- function(line, group): a chatbox dialogue line outside a conversation;
                         -- group is the saved conversation to add it to (or nil: a new one), and
                         -- the conversation it went to is returned

-- messages / narration: game messages and narration that would start a conversation of their own.
Capture.enabled = { dialogue = true, choices = true, books = true, messages = true, narration = true, chatbox = true }
-- Debug hooks (src/debug/capture_debug.lua), set only in debug builds: log(message), layout(spec,
-- labels), style(interfaceID, kind, label).
Capture.debug = nil

local function log(message)
    if Capture.debug then Capture.debug.log(message) end
end

local SPEAKER_ID = 4
local TEXT_ID = 10
local NEW_CONVERSATION_TICKS = 8 -- ~5 s with no dialogue open ends a conversation
-- A conversation counts as finished (it can be deleted) sooner: once no dialogue has been open for
-- this many ticks (~1.2 s). Dialogue coming back within NEW_CONVERSATION_TICKS reopens it.
local FINISHED_TICKS = 2

local PLACEHOLDERS = { ["Name"] = true, ["(Text)"] = true, ["X"] = true }

-- Speech. Specs with speakerID/textID have a verified layout; the others are read generically
-- (see readGenericSpeech) until their layout is known. In debug builds, generic reads log each label's
-- static id so the layout can be pinned down.
local DIALOGUE = {
    { interfaceID = 1184, name = "CHAT_V2_LEFT", role = "npc", speakerID = SPEAKER_ID, textID = TEXT_ID },
    { interfaceID = 1191, name = "CHAT_V2_RIGHT", role = "player", speakerID = SPEAKER_ID, textID = TEXT_ID },
    { interfaceID = 1192, name = "CHAT_V2_LEFT_OVERLAY", role = "npc" },
    { interfaceID = 1131, name = "CHAT_V2_RIGHT_OVERLAY", role = "player" },
    { interfaceID = 1187, name = "CHAT_V2_PAIR" },
    { interfaceID = 327, name = "CHAT_V3" },
    { interfaceID = 416, name = "CHAT_V3_OVERLAY" },
}

-- Message and item boxes have no speaker. Their component ids are a guess (unverified): every
-- visible label is read, minus the continue prompt.
local NARRATION = {
    { interfaceID = 1186, name = "MESBOX_V2" },
    { interfaceID = 1189, name = "OBJBOX_V2" },
    { interfaceID = 1190, name = "OBJBOX_OVERLAY_V2" },
}
local NARRATION_SKIP = {
    ["Click here to continue"] = true, ["Click to continue"] = true, ["Continue"] = true,
    ["Press space to continue"] = true,
}

local CHOICES = {
    { interfaceID = 1188, name = "CHOICE_V2", titleID = 3 },
    -- Full-screen options (seen in game): 8 the prompt, 19 the player's name, the options made as
    -- dynamic labels in 22 (with their numbers).
    -- Workaround: it stays loaded and shown, without options, all through a full-screen conversation,
    -- so only options count.
    { interfaceID = 387, name = "CHAT_V3_CHOICE", titleID = 8, skipIDs = { [19] = true } },
    { interfaceID = 1692, name = "MULTICHOICE" },
}
local CHOICE_DEFAULT_TITLE = "Select an Option"
-- Prompts that say nothing about the options (not kept as the line's text).
local DEFAULT_TITLES = { [CHOICE_DEFAULT_TITLE] = true, ["Choose an option . . ."] = true }

-- The labels of an options box that aren't options: its prompt and any others it lists.
local function choiceSkip(spec)
    local skip = {}
    if spec.titleID then skip[spec.titleID] = true end
    for staticID in pairs(spec.skipIDs or {}) do skip[staticID] = true end
    return next(skip) and skip or nil
end

-- The game's full-screen dialogue boxes (its "use full screen dialogue boxes" setting): CHAT_V3,
-- CHAT_V3_CHOICE and CHAT_V3_OVERLAY, by the ids seen in game. One of them shown means the setting is
-- on; any other dialogue box shown, that it's off.
local FULL_SCREEN_BOXES = { [327] = true, [387] = true, [416] = true }
local reportedStyle = nil -- the style last reported to Capture.onDialogueStyle

-- The game's "use full screen dialogue boxes" setting: bit 23 of the variable OPTION_TOGGLE3 (seen in
-- game: it went 8397073 <-> 8465 as the setting was toggled, set while on). Returns nil if it can't be
-- read (not transmitted yet).
local FULL_SCREEN_BIT = 1 << 23

function Capture.readFullScreenSetting()
    local ok, value = pcall(function() return var.VarPlayer.OPTION_TOGGLE3.value end)
    if not ok or type(value) ~= "number" then return nil end
    return (math.tointeger(value) or math.floor(value)) & FULL_SCREEN_BIT ~= 0
end

-- The variables watched through Event.VarTransmit, by id (resolved once here from id.VarPlayer; compared
-- by id, never by name): CHAT_V3_UPDATE_INTERFACE (8180), which the game sets as a dialogue box changes,
-- so the box is read at once rather than on the next tick; and OPTION_TOGGLE3, the full-screen setting.
local function varID(name, fallback)
    local ok, value = pcall(function() return id.VarPlayer[name] end)
    return ok and type(value) == "number" and value or fallback
end
local DIALOGUE_UPDATE_VAR = varID("CHAT_V3_UPDATE_INTERFACE", 8180)
local FULL_SCREEN_VAR = varID("OPTION_TOGGLE3", nil)

-- Event.VarTransmit. Returns true if the full-screen dialogue setting may have changed.
function Capture.onVarTransmit(event)
    local changed = event.var.id
    if changed == DIALOGUE_UPDATE_VAR then Capture.requestPoll() end
    return changed == FULL_SCREEN_VAR
end

local DIALOGUE_INTERFACES = {} -- interfaceID -> true, for telling "continue" clicks from others
for _, list in ipairs({ DIALOGUE, NARRATION, CHOICES }) do
    for _, spec in ipairs(list) do DIALOGUE_INTERFACES[spec.interfaceID] = true end
end

-- A generic speaker is the top label when it is short and doesn't read like a sentence.
local MAX_SPEAKER_LENGTH = 40

local MAX_SCAN_ID = 120

-- Component helpers. All reads are guarded: built-in components can change under us.

local function get(interface, staticID)
    local ok, component = pcall(function() return ui.Interfaces:GetComponent(interface, staticID) end)
    return ok and component or nil
end

local function isVisibleLabel(component)
    local ok, result = pcall(function()
        return component.type == ui.ComponentType.LABEL and component.visibleGlobal == true
    end)
    return ok and result
end

local function rawContent(component)
    local ok, text = pcall(function() return component.content end)
    return ok and type(text) == "string" and text or nil
end

local function globalPos(component)
    local ok, x, y = pcall(function() local p = component.xyGlobal return p.x, p.y end)
    if ok then return x, y end
    return 0, 0
end

local function dynamicChildren(component)
    local children = {}
    pcall(function()
        component:IterateDynamicComponents(function(child)
            children[#children + 1] = child
            return false
        end)
    end)
    return children
end

-- The visible label at staticID, or the first visible label among its dynamic children.
local function findLabel(interface, staticID)
    local component = get(interface, staticID)
    if component == nil then return nil end
    if isVisibleLabel(component) then return component end
    for _, child in ipairs(dynamicChildren(component)) do
        if isVisibleLabel(child) then return child end
    end
    return nil
end

-- Clean text of a visible label, or nil if missing, hidden or a placeholder.
local function labelText(interface, staticID)
    local label = findLabel(interface, staticID)
    if label == nil then return nil end
    local text = TextClean.plain(rawContent(label))
    if text == "" or PLACEHOLDERS[text] then return nil end
    return text
end

local function isLoaded(interface)
    local ok, loaded = pcall(function() return ui.Interfaces:GetInterface(interface) ~= nil end)
    return ok and loaded
end

-- A dialogue box loaded and in the game's interface tree: its first outer component's parents lead out
-- of its own interface (into the chat area that holds it).
-- Workaround: a box the game has closed can stay loaded but detached from its chat area, still reporting
-- itself and its text visible; it counted as shown until the next dialogue, so the current dialogue's
-- window never hid. A detached box's parents end inside it.
local function isAttachedBox(interface)
    if not isLoaded(interface) then return false end
    local ok, attached = pcall(function()
        for staticID = 0, 2 do
            local control = ui.Interfaces:GetComponent(interface, staticID)
            if control ~= nil then
                local parent = control.parent
                while parent ~= nil do
                    if parent.interfaceID ~= interface then return true end
                    parent = parent.parent
                end
                return false
            end
        end
        return false
    end)
    return ok and attached
end

-- Every visible label in an interface (static ids 0..MAX_SCAN_ID and their dynamic children),
-- skipping the static ids in `skip`, as { staticID, text, x, y, height } in reading order.
local function visibleLabels(interface, skip)
    local labels = {}
    local function add(component, staticID)
        if not isVisibleLabel(component) then return end
        local text = TextClean.plain(rawContent(component))
        if text == "" then return end
        local x, y = globalPos(component)
        local okHeight, height = pcall(function() return component.height end)
        labels[#labels + 1] = {
            staticID = staticID, text = text, x = x, y = y, raw = rawContent(component),
            height = okHeight and type(height) == "number" and height or 0,
        }
    end
    for staticID = 0, MAX_SCAN_ID do
        if not (skip and skip[staticID]) then
            local component = get(interface, staticID)
            if component ~= nil then
                add(component, staticID)
                for _, child in ipairs(dynamicChildren(component)) do add(child, staticID) end
            end
        end
    end
    table.sort(labels, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        return a.x < b.x
    end)
    return labels
end

-- Dialogue

local lastSeen = {}          -- interfaceID -> signature of the last captured text
local ticksSinceDialogue = NEW_CONVERSATION_TICKS
local conversationOpen = false

-- The dialogue box on screen now, by a quick look (its outer components shown), before its text
-- is read: its interface id, or nil. Called every frame (OptionButtons.seen).
-- Workaround: a box the game opens without showing (a message box between two others) reports itself
-- shown but empty (0x0) or as big as the screen: those don't count, nor do detached ones (isAttachedBox).
function Capture.boxOnScreen()
    local okScreen, screenWidth, screenHeight = pcall(function()
        local area = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
        return area.width, area.height
    end)
    if not okScreen then screenWidth, screenHeight = math.huge, math.huge end
    for _, list in ipairs({ DIALOGUE, NARRATION, CHOICES }) do
        for _, spec in ipairs(list) do
            if isAttachedBox(spec.interfaceID) then
                for staticID = 0, 2 do
                    local control = get(spec.interfaceID, staticID)
                    local ok, shown = pcall(function()
                        return control ~= nil and control.visibleGlobal == true
                            and control.width > 0 and control.height > 0
                            and not (control.width >= screenWidth * 0.9 and control.height >= screenHeight * 0.9)
                    end)
                    if ok and shown then return spec.interfaceID end
                end
            end
        end
    end
    return nil
end

-- Whether the conversation in progress is still going: dialogue was open within the last
-- FINISHED_TICKS ticks.
function Capture.inConversation()
    return conversationOpen and ticksSinceDialogue < FINISHED_TICKS
end

local playerName = GamePlayer.name

-- Which option was picked. The open choice is matched against a click on its interface
-- (Capture.onMiniMenuEntrySelected) or a number key (Capture.onKeyDown); failing both, the
-- player's next line is matched against the options. A chosen line gets `chosen` (option index)
-- and the player's name as its speaker.
local openChoice = nil   -- { interfaceID, line, readLabels } while the choice is shown
local lastChoice = nil   -- the latest choice line, until the next line is captured

local function choose(line, index)
    if line.chosen ~= nil or line.options[index] == nil then return end
    line.chosen = index
    line.speaker = playerName()
    OptionButtons.picked(line)
    log("chose " .. index .. ": " .. line.options[index])
    if Capture.onChoiceMade then Capture.onChoiceMade(line) end
end

-- What belongs to a conversation is told by the player's input, not by timing: unrelated
-- messages and other dialogue can follow with no delay at all.
--   * The player continued the previous box (clicked it, picked an option, space or a number key):
--     the next box answers that, so it joins.
--   * The player did something else since (clicked an NPC, object, item, the ground...): a new
--     interaction, so a new panel.
--   * Neither: the game showed the box on its own. It joins only if one of the conversation's
--     speakers is still talking (auto-advancing dialogue) or it is a message naming its NPC
--     ("Xenia gives you..."); anything else is unrelated: its own panel.
local inputCount = 0        -- player inputs seen so far
local lastContinue = 0      -- inputCount at the latest "continue" of a dialogue box
local lastInteraction = 0   -- inputCount at the latest other action
local inputAtLastLine = 0   -- inputCount when the previous line was captured
local conversationNPC = nil -- first NPC to speak in the open conversation
local conversationSpeakers = {}

-- Whether the conversation can still go on: new dialogue would join it. Over once no box has been
-- up for a few seconds, or at once when the player does something else with no box up (walks off,
-- talks to someone else...): the next box would start a new conversation.
function Capture.conversationGoing()
    if not conversationOpen then return false end
    local broken = ticksSinceDialogue > 0 and lastInteraction > inputAtLastLine and lastInteraction > lastContinue
    return not broken
end

local function noteContinue()
    inputCount = inputCount + 1
    lastContinue = inputCount
end

local function noteInteraction()
    inputCount = inputCount + 1
    lastInteraction = inputCount
end

-- Where `line` goes: "join" the open conversation, "new" (a new conversation from here on) or
-- "separate" (a panel of its own, after which the open conversation carries on).
local function placement(line)
    if not conversationOpen then return "new" end
    if lastInteraction > inputAtLastLine and lastInteraction > lastContinue then return "new" end
    if lastContinue > inputAtLastLine then return "join" end
    if line.role ~= "narration" and conversationSpeakers[line.speaker] then return "join" end
    if line.role == "narration" and conversationNPC ~= nil and line.text:find(conversationNPC, 1, true) then
        return "join"
    end
    return "separate"
end

-- forceJoin: the line joins the open conversation whatever the player did since (chatbox lines:
-- walking about during a scene isn't starting something new).
local function emit(line, forceJoin)
    local place = forceJoin and "join" or placement(line)
    -- Speakerless text outside a conversation is a panel of its own; skip it if that kind is off.
    if place ~= "join" and line.role == "narration"
        and not Capture.enabled[line.source == "dialogue" and "narration" or "messages"] then
        return
    end
    if Capture.debug and conversationOpen and place ~= "join" then
        log("" .. place .. " panel: " .. line.text)
    end
    if place == "separate" then
        -- Not part of the conversation: leave its state alone.
        if Capture.onLine then Capture.onLine(line, false, true) end
        return
    end
    local startNew = place == "new"
    if startNew then
        conversationNPC = nil
        conversationSpeakers = {}
    end
    inputAtLastLine = inputCount
    if line.speaker ~= nil and line.speaker ~= "" and line.role ~= "choice" then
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

-- Captures `line` once per distinct signature while the interface stays open. Returns true if it did.
local function captureOnce(interface, signature, line)
    if lastSeen[interface] == signature then return false end
    lastSeen[interface] = signature
    emit(line)
    return true
end

-- Which option of the open choice a click picked.
local function pickFromClick(entry)
    local entryText = nil
    pcall(function() entryText = TextClean.plain(entry.fullText) end)
    local ok, interfaceID, staticID, y, height, text = pcall(function()
        local component = entry.componentData.component
        local content = component.type == ui.ComponentType.LABEL and component.content or nil
        return component.interfaceID, component.staticID, component.xyGlobal.y, component.height, content
    end)
    if Capture.debug then
        log(("click while choosing: '%s' on %s/%s y=%s height=%s text=%s"):format(
            tostring(entryText), tostring(ok and interfaceID), tostring(ok and staticID),
            tostring(ok and y), tostring(ok and height), tostring(ok and text)))
    end
    text = ok and text and TextClean.plain(text) or nil

    -- 0. One of the game's option buttons moved into the reader (Settings > pick options in the reader).
    local okComponent, clicked = pcall(function() return entry.componentData.component end)
    local moved = okComponent and OptionButtons.indexOf(clicked) or nil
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
    if not ok or interfaceID ~= openChoice.interfaceID or type(y) ~= "number" then return end
    if type(height) ~= "number" then height = 0 end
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

local ENTRY_INTERFACE, ENTRY_MINIMENU, ENTRY_PLUGIN = 1, 6, 10 -- MiniMenuEntryType

-- Interfaces holding plugin windows (the game area and the top plugin layer).
local pluginLayerIDs = nil
local function isPluginLayer(interfaceID)
    if pluginLayerIDs == nil then
        pluginLayerIDs = {}
        for _, name in ipairs({ "TOPLEVEL_V2__GAME_AREA", "TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP" }) do
            pcall(function() pluginLayerIDs[ui.Interfaces:GetComponent(id.Component[name]).interfaceID] = true end)
        end
    end
    return pluginLayerIDs[interfaceID] == true
end
local ACTION_CANCEL = 1006 -- MiniMenuActionType.CANCEL
local ENTRY_OBJ, ENTRY_LOC = 2, 3 -- MiniMenuEntryType

-- What the player last acted on (an item read from the inventory or the floor, a bookcase searched...),
-- for a document it opens to be named after it: { name, at = serverTicks then }, nil after an action
-- on nothing named. A document opening more than SUBJECT_TICKS server ticks (about 10 s) after it
-- wasn't opened by it. (Counted in ticks: the game's Lua has no os library, so no clock.)
local lastSubject = nil
local SUBJECT_TICKS = 17
local serverTicks = 0 -- Capture.poll calls (one per server tick)

-- Its name, and which thing it is ("obj:<id>" for an item, "loc:<id>" for a thing in the world, nil
-- if not known): two different items can share a name ("Notes"), and their documents are kept apart.
local function subjectOf(entry, entryType)
    local name, source = nil, nil
    local function from(kind, read)
        if name ~= nil and name ~= "" then return end
        pcall(function()
            local config = read()
            name = config.name
            if config.id ~= nil then source = kind .. ":" .. tostring(config.id) end
        end)
    end
    from("obj", function() return entry.componentData.objConfig end) -- an item in an interface (the inventory)
    from("obj", function() return entry.objData.config end)           -- on the floor
    from("loc", function() return entry.locData.config end)           -- in the world
    local namedEntry = entryType == ENTRY_INTERFACE or entryType == ENTRY_OBJ or entryType == ENTRY_LOC
    if (name == nil or name == "") and namedEntry then
        pcall(function() name = TextClean.plain(entry.subjectText) end)
    end
    name = type(name) == "string" and TextClean.plain(name) or ""
    if name == "" then return nil end
    return name, source
end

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
        if isPluginLayer(clicked) then return end
        onDialogue = DIALOGUE_INTERFACES[clicked] == true
    end
    if onDialogue then
        noteContinue()
    else
        noteInteraction()
        local name, source = subjectOf(entry, entryType)
        lastSubject = name and { name = name, source = source, at = serverTicks } or nil
    end
    Capture.requestPoll() -- the next box (or a first one) may be on its way
    if Capture.debug and conversationOpen then
        local text = ""
        pcall(function() text = TextClean.plain(entry.fullText) end)
        local where = ""
        pcall(function()
            local component = entry.componentData.component
            where = " on " .. component.interfaceID .. "/" .. component.staticID
        end)
        log("" .. (onDialogue and "continue" or "interaction") .. ": " .. text
            .. " (type " .. tostring(entryType) .. ")" .. where)
    end
    if onDialogue and openChoice ~= nil then pickFromClick(entry) end
end

local GAME_KEY_1, GAME_KEY_9 = 16, 24 -- GameKey._1 .. GameKey._9
local GAME_KEY_SPACE = 83

-- Event.KeyDown: space continues a dialogue box, number keys pick options.
function Capture.onKeyDown(gameKey)
    if type(gameKey) ~= "number" or ticksSinceDialogue > 0 then return end -- no dialogue showing
    local isNumber = gameKey >= GAME_KEY_1 and gameKey <= GAME_KEY_9
    if gameKey == GAME_KEY_SPACE or isNumber then
        noteContinue()
        Capture.requestPoll()
    end
    if openChoice == nil then return end
    if Capture.debug then log("key while choosing: " .. gameKey) end
    if gameKey >= GAME_KEY_1 and gameKey <= GAME_KEY_9 then choose(openChoice.line, gameKey - GAME_KEY_1 + 1) end
end

-- Visible labels worth reading: no placeholders, continue prompts, box filler ("You have just been
-- handed this item!", shown before the real line) or bare numbers ("1.").
local function contentLabels(interface, skip)
    local labels = {}
    for _, label in ipairs(visibleLabels(interface, skip)) do
        local text = label.text
        if not PLACEHOLDERS[text] and not NARRATION_SKIP[text] and not TextClean.BOX_FILLER[text]
            and not text:match("^%d+%.?$") then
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

-- Speaker, text and markup from an unknown layout: the top label is the speaker when it is short and
-- has no sentence ending, and everything below it is the text.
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
    return speaker, table.concat(parts, " "), joinedMarkup(labels)
end

-- Chat heads: the dialogue box's model components (CHAT_V2_LEFT/RIGHT have one, static 8; a box
-- like CHAT_V2_PAIR shows two at once), noted every poll for the chat head panels to copy
-- (src/ui/chat_heads.lua). Capture.heads = { npc = { head... }, player = { head... } }, each head
-- { component, speaker }; sorted by the model's type, not by the box.
Capture.heads = {}
Capture.dialogueShowing = false -- any dialogue box (speech, message, options) shown this poll
local NPC_HEAD, PLAYER_HEAD = 2, 3 -- ui.ModelType values
local headStatics = {} -- interfaceID -> static ids of its model components (their type doesn't change)

local function headComponents(spec)
    local MODEL = ui.ComponentType.MODEL
    local statics = headStatics[spec.interfaceID]
    if statics == nil then
        statics = {}
        for staticID = 0, MAX_SCAN_ID do
            local control = get(spec.interfaceID, staticID)
            local ok, isModel = pcall(function() return control ~= nil and control.type == MODEL end)
            if ok and isModel then statics[#statics + 1] = staticID end
        end
        headStatics[spec.interfaceID] = statics
    end
    local shown = {}
    for _, staticID in ipairs(statics) do
        local control = get(spec.interfaceID, staticID)
        local ok, visible = pcall(function() return control.visibleGlobal == true end)
        if ok and visible then shown[#shown + 1] = control end
    end
    return shown
end

-- An NPC's display name from the game's data, or nil.
-- Workaround: NPCs without a real name (some quest stand-ins) carry the placeholder "null": no name.
local function npcName(npcID)
    local ok, name = pcall(function() return config.NPC.FromID(npcID).name end)
    if not ok or type(name) ~= "string" then return nil end
    name = TextClean.plain(name)
    if name == "" or name:lower() == "null" then return nil end
    return name
end

-- The heads in a speech box, as { kind = "npc" / "player", component, name }.
local function readHeads(spec)
    local heads = {}
    for _, component in ipairs(headComponents(spec)) do
        local ok, modelType, id1 = pcall(function() return tonumber(component.modelType), component.modelID1 end)
        if ok then
            if modelType == PLAYER_HEAD then
                heads[#heads + 1] = { kind = "player", component = component, name = playerName() }
            elseif modelType == NPC_HEAD then
                heads[#heads + 1] = { kind = "npc", component = component, name = npcName(id1) }
            end
        end
    end
    return heads
end

-- For the chat head panels: every head in the box, the line's speaker as the fallback name.
-- Which panel each head goes to: by its type, except that in a box of NPCs only (two talking at
-- once, CHAT_V2_PAIR) the second goes to the player's panel, so the two face each other; any more
-- stay with the first.
local function noteHeads(heads, speaker)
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
        -- The line's speaker stands in for an unnamed head only when it is the box's one head; beside
        -- others it could be one of theirs.
        local name = head.name
        if name == nil and #heads == 1 and speaker ~= "" then name = speaker end
        list[#list + 1] = { component = head.component, speaker = name }
    end
end

-- The speaker of a line whose box names nobody (CHAT_V2_PAIR's "Yes!"): its heads' names, joined,
-- and the role: the player only if theirs is the only head.
local function speakerFromHeads(heads)
    local names, onlyPlayer = {}, #heads > 0
    for _, head in ipairs(heads) do
        if head.name ~= nil and head.name ~= "" then names[#names + 1] = head.name end
        if head.kind ~= "player" then onlyPlayer = false end
    end
    if #names == 0 then return nil end
    local speaker = #names == 1 and names[1]
        or table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
    return speaker, onlyPlayer and "player" or "npc"
end

-- Debug builds: the font, size and colour of a dialogue box's text (Capture.debug.style).
local function logStyle(interfaceID, kind, label)
    if Capture.debug then Capture.debug.style(interfaceID, kind, label) end
end

-- Returns true while the interface shows (or is about to show) dialogue.
local function pollSpeech(spec)
    local speaker, text, markup
    local heads = readHeads(spec)
    if spec.textID ~= nil then
        text = labelText(spec.interfaceID, spec.textID)
        if text == nil then
            -- Blank or placeholder while the next line loads: a repeat of the last line is new speech.
            lastSeen[spec.interfaceID] = nil
            noteHeads(heads, nil) -- the heads stay up between lines
            return true
        end
        speaker = labelText(spec.interfaceID, spec.speakerID) or ""
        local label = findLabel(spec.interfaceID, spec.textID)
        markup = label and TextClean.markup(rawContent(label))
        logStyle(spec.interfaceID, "text", label)
        if speaker ~= "" then logStyle(spec.interfaceID, "speaker", findLabel(spec.interfaceID, spec.speakerID)) end
    else
        speaker, text, markup = readGenericSpeech(spec)
        if text == nil then return false end
    end
    local role = spec.role
    if speaker == "" then
        -- Nobody named, but heads show who is talking (two at once in CHAT_V2_PAIR).
        local fromHeads, headRole = speakerFromHeads(heads)
        if fromHeads then speaker, role = fromHeads, headRole end
    end
    if speaker ~= "" and speaker == playerName() then
        role = "player"
    elseif role == nil then
        role = speaker ~= "" and "npc" or "narration"
    end
    local line = { role = role, speaker = speaker, text = text, markup = markup }
    if role == "narration" then line.source = "dialogue" end -- speakerless text in a dialogue box
    noteHeads(heads, speaker)
    captureOnce(spec.interfaceID, speaker .. "\n" .. text, line)
    return true
end

local function pollNarration(spec)
    local labels = contentLabels(spec.interfaceID)
    debugLayout(spec, labels)
    if #labels == 0 then return false end
    local parts = {}
    for _, label in ipairs(labels) do parts[#parts + 1] = label.text end
    local text = table.concat(parts, " ")
    -- From a message or item box: the game telling the player something, not a story beat.
    captureOnce(spec.interfaceID, text, {
        role = "narration", source = "message", speaker = "", text = text, markup = joinedMarkup(labels),
    })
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
    local labels = contentLabels(spec.interfaceID, choiceSkip(spec))
    if spec.titleID == nil then debugLayout(spec, labels) end
    local options = {}
    for _, label in ipairs(labels) do
        if not DEFAULT_TITLES[label.text] then
            options[#options + 1] = label.text
            if #options == 1 then logStyle(spec.interfaceID, "option", get(spec.interfaceID, label.staticID)) end
        end
    end
    -- Workaround: while the reader moves this box's buttons ("replace native dialogue UI"), its labels can
    -- move, reorder or hide with them as the reader scrolls: still the same options box, not a new one.
    local moving = openChoice ~= nil and openChoice.interfaceID == spec.interfaceID
        and OptionButtons.isOpen(openChoice.line)
    if moving and #options == 0 and OptionButtons.isLive(openChoice.line) then
        OptionButtons.tick()
        return true
    end
    if #options == 0 then return false end
    -- The options are the player's to say, so the line carries their name even if none is picked.
    local line = { role = "choice", speaker = playerName(), text = "", options = options }
    if title ~= nil and not DEFAULT_TITLES[title] then line.text = title end
    if moving and line.text == openChoice.line.text and isSubset(options, openChoice.line.options) then
        if Capture.debug and #options ~= #openChoice.line.options then
            log("options box laid out again under the reader: not captured again")
        end
        OptionButtons.tick()
        return true
    end
    if captureOnce(spec.interfaceID, line.text .. "\n" .. table.concat(options, "\n"), line) then
        local skip = choiceSkip(spec)
        openChoice = {
            interfaceID = spec.interfaceID,
            line = line,
            readLabels = function() return contentLabels(spec.interfaceID, skip) end,
        }
        OptionButtons.begin(spec.interfaceID, line)
    elseif openChoice ~= nil and openChoice.interfaceID == spec.interfaceID then
        OptionButtons.tick()
    end
    return true
end

-- serverTick: a regular poll (once per server tick), which also keeps the conversation's timing;
-- fast polls between ticks (see Capture.requestPoll) only read what is shown.
local function pollDialogue(serverTick)
    local anyOpen, shownInterface, shownContinue = false, nil, false
    Capture.heads = {}
    -- Dialogue interfaces can stay loaded, hidden or empty, between conversations, so only shown
    -- dialogue counts as open, and anything else forgets the last line (saying it again is new speech).
    local function check(spec, enabled, poll)
        if enabled and isAttachedBox(spec.interfaceID) and poll(spec) then
            anyOpen = true
            if shownInterface == nil then
                shownInterface, shownContinue = spec.interfaceID, poll ~= pollChoice
            end
            -- Which kind of dialogue box the game shows (its full-screen setting): told when it changes.
            local fullScreen = FULL_SCREEN_BOXES[spec.interfaceID] == true
            if fullScreen ~= reportedStyle then
                reportedStyle = fullScreen
                log("the game shows " .. (fullScreen and "full-screen" or "legacy") .. " dialogue boxes")
                if Capture.onDialogueStyle then Capture.onDialogueStyle(fullScreen) end
            end
        else
            lastSeen[spec.interfaceID] = nil
            if openChoice ~= nil and openChoice.interfaceID == spec.interfaceID then
                openChoice = nil
                OptionButtons.finish()
            end
        end
    end
    for _, spec in ipairs(DIALOGUE) do check(spec, Capture.enabled.dialogue, pollSpeech) end
    for _, spec in ipairs(NARRATION) do check(spec, Capture.enabled.dialogue, pollNarration) end
    for _, spec in ipairs(CHOICES) do check(spec, Capture.enabled.choices, pollChoice) end

    Capture.dialogueShowing = anyOpen
    -- Laid under the reader ("replace native dialogue UI"); a continue box's button under its panel.
    OptionButtons.showing(shownInterface, shownContinue, shownInterface and lastSeen[shownInterface])
    local wasInConversation = Capture.inConversation()
    if anyOpen then
        ticksSinceDialogue = 0
    elseif serverTick then -- quiet time is counted in server ticks only
        ticksSinceDialogue = ticksSinceDialogue + 1
        if conversationOpen and ticksSinceDialogue >= NEW_CONVERSATION_TICKS then conversationOpen = false end
    end
    if Capture.inConversation() ~= wasInConversation and Capture.onConversationChanged then
        Capture.onConversationChanged()
    end
end

-- Documents: books, scrolls and the like.
-- BOOK_BIG has a known layout. Every other document window is read generically: all visible
-- labels, minus the frame title and buttons, split into pages by x and sorted into lines by y.
-- The frame title of these windows sits in dynamic child 0.14 (seen on BOOK_BIG and MESSAGESCROLL).

local KNOWN_DOCUMENTS = {
    -- (75: its next page arrow, bottom right: shown while there are more pages, not on the last ones.
    -- Seen in its layout at pages 1-2, 3-4 and 5-6 of two books.)
    { interfaceID = 960, name = "BOOK_BIG", titleID = 79, pageNumberIDs = { 77, 78 }, firstLine = 30, lastLine = 59,
        nextPageID = 75 },
    { interfaceID = 220, name = "MESSAGESCROLL" },
}

-- Other interfaces are watched when their name contains one of these words and none of the excluded
-- ones: a scan of the interface names once, on the first poll (a few hundred names; the set changes with
-- game updates, so it isn't saved data). A generic read only counts once it holds MIN_DOCUMENT_CHARS of
-- text, so menus that merely share a word with books are ignored.
local DOCUMENT_WORDS = { "BOOK", "SCROLL", "PARCHMENT", "LETTER", "JOURNAL", "DIARY", "TOME" }
local DOCUMENT_EXCLUDE = { "ABILITY_BOOK", "SPELLBOOK", "TOPLEVEL", "DROPDOWN", "TOOLTIP", "BOOKCASE", "SCROLLBAR" }
local MIN_DOCUMENT_CHARS = 40
local MAX_DOCUMENT_SCAN_ID = 200
local MAX_DOCUMENT_GAP = 60
local TITLE_CATEGORY, TITLE_DYNAMIC = 0, 14
local GENERIC_TITLES = { ["Scroll"] = true, ["Book"] = true, ["Message"] = true, ["Note"] = true, ["Letter"] = true }
local BUTTON_TEXT = {
    ["Close"] = true, ["Next"] = true, ["Previous"] = true, ["Prev"] = true, ["Back"] = true,
    ["Continue"] = true, ["Click here to continue"] = true,
}
local SHORT_TITLE_LENGTH = 40

local documents = nil              -- specs being watched, built on the first poll
local lastDocumentSignature = {}   -- interfaceID -> signature of the last captured view

local function containsAny(name, words)
    for _, word in ipairs(words) do
        if string.find(name, word, 1, true) then return true end
    end
    return false
end

-- The known documents, then every interface whose name has a document word in it (the game's id table
-- is the boundary: its iteration is guarded).
local function buildDocuments()
    documents = {}
    local watched = {}
    for _, spec in ipairs(KNOWN_DOCUMENTS) do
        watched[spec.interfaceID] = true
        documents[#documents + 1] = spec
    end
    pcall(function()
        -- (iterating id.Interface yields number -> name; either order is accepted)
        for k, v in pairs(id.Interface) do
            local value, name = k, v
            if type(k) ~= "number" then value, name = v, k end
            name = tostring(name)
            if type(value) == "number" and not watched[value]
                and containsAny(name, DOCUMENT_WORDS) and not containsAny(name, DOCUMENT_EXCLUDE) then
                watched[value] = true
                documents[#documents + 1] = { name = name, interfaceID = value }
            end
        end
    end)
    table.sort(documents, function(a, b) return a.interfaceID < b.interfaceID end)
end

-- Names of the watched document interfaces, for the debug log.
function Capture.documentNames()
    if documents == nil then buildDocuments() end
    local names = {}
    for _, spec in ipairs(documents) do names[#names + 1] = spec.name .. " (" .. spec.interfaceID .. ")" end
    return names
end

-- Joins wrapped lines into paragraphs. Blank lines end a paragraph; "-- Heading --" lines
-- (possibly wrapped over several lines) become their own heading paragraph.
local function paragraphs(lines)
    local result = {}
    local current = nil
    local heading = false

    local function flush()
        if current ~= nil then
            local text = current
            if heading then text = text:gsub("^%-%- *", ""):gsub(" *%-%-$", "") end
            if text ~= "" then result[#result + 1] = { text = text, heading = heading or nil } end
        end
        current = nil
        heading = false
    end

    for _, line in ipairs(lines) do
        if line == "" then
            flush()
        else
            if line:match("^%-%-") and not heading then
                flush()
                heading = true
            end
            if current == nil then
                current = line
            elseif current:match("%a%-$") and not current:match("%-%-$") then
                current = current .. line -- word hyphenated across lines
            else
                current = current .. " " .. line
            end
            if heading and line:match("%-%-$") then flush() end
        end
    end
    flush()
    return result
end

-- Known layout. Returns title, lines { text, x, y }, numbers { number, x }; nil while loading.
local function readKnownDocument(spec)
    local title = labelText(spec.interfaceID, spec.titleID)
    if title == nil then return nil end
    local lines = {}
    for staticID = spec.firstLine, spec.lastLine do
        local component = get(spec.interfaceID, staticID)
        if component ~= nil and isVisibleLabel(component) then
            local text = TextClean.plain(rawContent(component))
            if PLACEHOLDERS[text] then return nil end
            local x, y = globalPos(component)
            lines[#lines + 1] = { text = text, x = x, y = y }
        end
    end
    local numbers = {}
    for _, staticID in ipairs(spec.pageNumberIDs or {}) do
        local component = findLabel(spec.interfaceID, staticID)
        local value = component and tonumber(TextClean.plain(rawContent(component)))
        if value then
            local x = globalPos(component)
            numbers[#numbers + 1] = { number = math.tointeger(value) or value, x = x }
        end
    end
    -- More pages after these: its next page arrow showing (nil if it has none known).
    local more = nil
    if spec.nextPageID ~= nil then
        local arrow = get(spec.interfaceID, spec.nextPageID)
        local ok, shown = pcall(function() return arrow.visibleGlobal end)
        more = ok and shown == true
    end
    return title, lines, numbers, more
end

-- Unknown layout. Same results as readKnownDocument, or nil while loading or too short to be a document.
local function readGenericDocument(spec)
    local title = nil
    local lines, numbers = {}, {}
    local chars = 0
    local function add(component, isTitle)
        if not isVisibleLabel(component) then return true end
        local text = TextClean.plain(rawContent(component))
        -- Workaround: an "X" label in a document window is its close button, not the placeholder a dialogue
        -- box shows; so it is skipped, not taken as "still loading".
        if text == "X" then return true end
        if PLACEHOLDERS[text] then return false end
        local x, y = globalPos(component)
        if isTitle then
            if title == nil and text ~= "" then title = text end
        elseif BUTTON_TEXT[text] then
            return true
        elseif text:match("^%d+$") then
            numbers[#numbers + 1] = { number = math.tointeger(tonumber(text)), x = x }
        else
            lines[#lines + 1] = { text = text, x = x, y = y }
            chars = chars + #text
        end
        return true
    end

    local gap = 0
    for staticID = 0, MAX_DOCUMENT_SCAN_ID do
        local component = get(spec.interfaceID, staticID)
        if component == nil then
            gap = gap + 1
            if gap > MAX_DOCUMENT_GAP then break end
        else
            gap = 0
            if not add(component, false) then return nil end
            for _, child in ipairs(dynamicChildren(component)) do
                local ok, isTitle = pcall(function()
                    return child.categoryID == TITLE_CATEGORY and child.dynamicID == TITLE_DYNAMIC
                end)
                if not add(child, ok and isTitle) then return nil end
            end
        end
    end
    if chars < MIN_DOCUMENT_CHARS then return nil end
    return title, lines, numbers
end

-- A generic title ("Scroll") would merge every scroll into one, so a document with one (or none) is
-- named after the item it was opened from (subject), if that's known and not generic itself; failing
-- that, a single-page one is named after its first line as well.
local function documentTitle(title, lines, hasNumbers, subject)
    local generic = title == nil or GENERIC_TITLES[title]
    if generic and subject ~= nil and not GENERIC_TITLES[subject] then return subject end
    if title ~= nil and (not generic or hasNumbers) then return title end
    local first = nil
    local sorted = {}
    for _, line in ipairs(lines) do sorted[#sorted + 1] = line end
    table.sort(sorted, function(a, b) return a.y < b.y end)
    for _, line in ipairs(sorted) do
        if line.text ~= "" then first = line.text break end
    end
    if first == nil then return title end
    if #first > SHORT_TITLE_LENGTH then
        first = (first:sub(1, SHORT_TITLE_LENGTH):match("^(.*) ") or first:sub(1, SHORT_TITLE_LENGTH)) .. "..."
    end
    return (title or "Untitled") .. ": " .. first
end

-- Splits lines into one or two pages by x (left and right page of an open book), each sorted by y,
-- and reports every page with text. Skips views already reported.
local function emitDocument(spec, title, lines, numbers, subject, more, source)
    if #lines == 0 then return end
    table.sort(numbers, function(a, b) return a.x < b.x end)
    title = documentTitle(title, lines, #numbers > 0, subject)
    if title == nil then return end

    local minX, maxX = math.huge, -math.huge
    for _, line in ipairs(lines) do
        minX = math.min(minX, line.x)
        maxX = math.max(maxX, line.x)
    end
    local twoPages = maxX - minX > 40
    local middle = (minX + maxX) / 2
    local columns = twoPages and { {}, {} } or { {} }
    for _, line in ipairs(lines) do
        local column = (twoPages and line.x > middle) and columns[2] or columns[1]
        column[#column + 1] = line
    end

    local pages = {}
    local signatureParts = { title }
    for index, column in ipairs(columns) do
        table.sort(column, function(a, b) return a.y < b.y end)
        local texts = {}
        for _, line in ipairs(column) do texts[#texts + 1] = line.text end
        local number = numbers[index] and numbers[index].number or nil
        pages[#pages + 1] = { number = number, paragraphs = paragraphs(texts) }
        signatureParts[#signatureParts + 1] = tostring(number) .. ":" .. table.concat(texts, "\n")
    end

    local signature = table.concat(signatureParts, "\n\n")
    if signature == lastDocumentSignature[spec.interfaceID] then return end
    lastDocumentSignature[spec.interfaceID] = signature

    for _, page in ipairs(pages) do
        -- Unnumbered pages are stored as page 0 and replaced by the next unnumbered view.
        if #page.paragraphs > 0 then
            if Capture.debug then
                log("captured '" .. title .. "' page " .. tostring(page.number or 0) .. " from " .. spec.name)
            end
            if Capture.onBookPage then Capture.onBookPage(title, page.number or 0, page.paragraphs, more, source) end
        end
    end
end

-- interfaceID -> what an open document was opened from, { name, source } (false: not known), kept
-- while it's open so every page it shows goes under the same name.
local documentSubject = {}

local function pollDocuments()
    if documents == nil then buildDocuments() end
    for _, spec in ipairs(documents) do
        local interfaceID = spec.interfaceID
        if isLoaded(interfaceID) then
            if documentSubject[interfaceID] == nil then -- just opened
                local recent = lastSubject ~= nil and serverTicks - lastSubject.at <= SUBJECT_TICKS
                documentSubject[interfaceID] = recent and { name = lastSubject.name, source = lastSubject.source }
                    or false
                if Capture.debug then
                    local subject = documentSubject[interfaceID]
                    log("document " .. spec.name .. " opened from: "
                        .. (subject and (subject.name .. " (" .. tostring(subject.source) .. ")") or "false"))
                end
            end
            local read = spec.firstLine ~= nil and readKnownDocument or readGenericDocument
            local title, lines, numbers, more = read(spec)
            local subject = documentSubject[interfaceID] or nil
            if lines ~= nil then
                emitDocument(spec, title, lines, numbers, subject and subject.name, more, subject and subject.source)
            end
        else
            lastDocumentSignature[interfaceID] = nil
            documentSubject[interfaceID] = nil
        end
    end
end

Capture._paragraphs = paragraphs -- exposed for offline tests
Capture._documentTitle = documentTitle

-- Chatbox dialogue: NPC lines the game prints into the chatbox instead of a dialogue box, from
-- Event.ChatMessage (only sent with the optional chatAccess permission). Read-only: the message is
-- never changed. The game sends these as plain game messages (type 0, no sender) reading
-- "Name: text"; plenty of other game messages are type 0 too ("You find a chicken!", "News: ..."),
-- so a line only counts when Name is an NPC near the player (or already speaking in the
-- conversation). The player's own lines in such a scene come as their public chat (type 2), and
-- are taken only while NPCs are talking in the chatbox; nobody else's chat is ever taken.
-- A line from someone in the conversation in progress joins it; others are grouped into a panel of
-- their own while they keep coming: a chatbox scene, which ends after CHAT_GROUP_TICKS server ticks
-- (~20 s) without an NPC line. Counted in ticks: plugins have no clock to check between messages.
local CHAT_GAME_MESSAGE, CHAT_PUBLIC, CHAT_NPC = 0, 2, 116 -- ChatType values
local CHAT_GROUP_TICKS = 34
local chatGroup = nil -- the scene in progress: { conversation, quiet = server ticks since its last NPC line }

local function isNearbyNPC(name)
    if conversationSpeakers[name] or name == conversationNPC then return true end
    local ok, found = pcall(function() return NPCList.ByName(name) end)
    return ok and type(found) == "table" and #found > 0
end

-- The NPC speaking in a "Name: text" game message, and the text; nil if it isn't one.
local function npcLine(text)
    local name, rest = text:match("^([^:]+):%s+(.+)$")
    if name == nil or #name > MAX_SPEAKER_LENGTH or not isNearbyNPC(name) then return nil end
    return name, rest
end

-- Whether the player's own typed chat has been seen with an icon (then icon-less lines are scripted).
-- Saved per character by main.lua, so it is known from the first line of a session.
Capture.chatIconKnown = nil -- function(): true if this character's typed chat is known to carry an icon
Capture.onChatIconSeen = nil -- function(): this character's typed chat was just seen with an icon
local playerHasIcon = false

local function knownChatIcon()
    return playerHasIcon or (Capture.chatIconKnown ~= nil and Capture.chatIconKnown() == true)
end

-- An icon in front of a filtered sender name: an image tag, or the gap it leaves where the tag is
-- drawn (the console shows typed chat's name as " Hardcore Ironwoman Name").
local function hasIcon(name)
    if type(name) ~= "string" then return false end
    return name:lower():find("<img=", 1, true) ~= nil or name:match("^%s") ~= nil
end

local function chatGroupActive()
    return chatGroup ~= nil
end

local lastChatConversation = nil -- the latest scene's conversation, kept after it ends

-- The saved conversation of the chatbox scene in progress, if any.
function Capture.chatConversation()
    return chatGroup and chatGroup.conversation or nil
end

-- The latest chatbox scene's conversation, in progress or not.
function Capture.lastChatConversation()
    return lastChatConversation
end

-- Every server tick: a scene with no NPC line for a while is over.
local function chatTick()
    if chatGroup == nil then return end
    chatGroup.quiet = chatGroup.quiet + 1
    if chatGroup.quiet >= CHAT_GROUP_TICKS then
        chatGroup = nil
        if Capture.onConversationChanged then Capture.onConversationChanged() end
    end
end

function Capture.onChatMessage(event)
    local okType, chatType = pcall(function() return tonumber(event.chatType) end)
    local okText, raw = pcall(function() return event.chatMessage end)
    if not (okType and okText) then return end
    local sender, unfiltered, filtered = "", "", ""
    pcall(function() sender = TextClean.plain(event.senderNameSimple) end)
    pcall(function() unfiltered = tostring(event.senderNameUnfiltered) end)
    pcall(function() filtered = tostring(event.senderNameFiltered) end)
    if Capture.debug then
        log(("chat message type %s from '%s' (unfiltered '%s', filtered '%s'): %s"):format(
            tostring(chatType), sender, unfiltered, filtered, tostring(raw)))
    end
    if not Capture.enabled.chatbox then return end
    local text = TextClean.plain(raw)
    if text == "" then return end

    local line
    if chatType == CHAT_GAME_MESSAGE or (chatType == CHAT_NPC and sender == "") then
        local name, rest = npcLine(text)
        if name == nil then return end
        line = { role = "npc", speaker = name, text = rest, source = "chat" }
    elseif chatType == CHAT_NPC then
        line = { role = "npc", speaker = sender, text = text, source = "chat" }
    elseif chatType == CHAT_PUBLIC and sender ~= "" and sender == playerName() then
        -- Workaround: real typed chat shows the player's chat icon in front of their filtered name (with their
        -- title: "<icon> Hardcore Ironwoman Name"); the game's scripted lines for them keep the
        -- title but never the icon ("Hardcore Ironwoman Name").
        local icon = hasIcon(filtered)
        if icon then
            if not playerHasIcon and Capture.onChatIconSeen then Capture.onChatIconSeen() end
            playerHasIcon = true
            return
        end
        -- Without an icon it is scripted, if this player's typed chat is known to carry one; if not
        -- (no icon seen yet: maybe the account has none), only within a chatbox scene or a dialogue
        -- that is going on or has just ended (a scripted line after picking an option).
        if not (knownChatIcon() or chatGroupActive() or conversationOpen) then return end
        line = { role = "player", speaker = sender, text = text, source = "chat" }
    else
        return
    end
    -- The game's colouring, without the "Name: " in front.
    local markup = TextClean.markup(raw)
    if markup ~= nil then
        markup = markup:gsub("^" .. line.speaker:gsub("%p", "%%%0") .. ":%s*", "", 1)
        line.markup = markup
    end

    -- Where it goes: a dialogue box on screen has priority (while one is up, almost anything the
    -- player does closes it, so it is what's going on): a line from someone in its conversation, or
    -- the player, joins it. Otherwise the chatbox scene, which nothing the player does interrupts;
    -- with none going, the line starts one (a scripted line of the player's can be its first line).
    local inDialogue = conversationOpen
        and (line.role == "player" or conversationSpeakers[line.speaker] or line.speaker == conversationNPC)
    if inDialogue and Capture.dialogueShowing then
        emit(line, true)
        return
    end
    local group = chatGroupActive() and chatGroup.conversation or nil
    if Capture.onChatLine then
        local conversation = Capture.onChatLine(line, group)
        local started = chatGroup == nil or chatGroup.conversation ~= conversation
        chatGroup = conversation and { conversation = conversation, quiet = 0 } or nil
        if conversation then lastChatConversation = conversation end
        if started and chatGroup and Capture.onConversationChanged then Capture.onConversationChanged() end
    end
end

function Capture.poll()
    serverTicks = serverTicks + 1
    pollDialogue(true)
    chatTick()
    if Capture.enabled.books then pollDocuments() end
end

-- Fast polls: a dialogue box is read on every frame for a moment after something says it is about
-- to change (the game's CHAT_V3_UPDATE_INTERFACE var, the player continuing or starting an
-- interaction), instead of waiting up to a server tick (0.6 s). Long enough for its text to replace
-- the placeholders, then it stops: no reading every frame otherwise.
local FAST_POLL_FRAMES = 30
local fastPolls = 0

function Capture.requestPoll()
    fastPolls = FAST_POLL_FRAMES
end

-- Called every frame; returns true if it read the dialogue this frame.
function Capture.pollFast()
    if fastPolls <= 0 then return false end
    fastPolls = fastPolls - 1
    pollDialogue(false)
    return true
end

return Capture
