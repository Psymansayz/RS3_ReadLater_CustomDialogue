-- Reads dialogue and book text from the game's own interfaces, once per server tick.
-- Interfaces and their parts are known by the game's names for them (id.Interface, id.Component: the part
-- names below follow the interface's, "CHAT_V2_LEFT__TITLE_TEXT"), turned into ids once at load (GameIDs).
-- An interface the game doesn't know is left out; a part it doesn't know leaves that box read generically.
-- Known layouts:
--   CHAT_V2_LEFT, CHAT_V2_RIGHT   a line:    TITLE_TEXT = speaker, CHAT_TEXT = text
--   CHOICE_V2 (and its overlay and FREM versions)   options: BORDER = title (in a dynamic child), options and
--                                 "1." numbers elsewhere
--   BOOK_BIG                      book:      MAINMODAL_WINDOW_BORDER = title (in a dynamic child),
--                                 PAGENUM_RIGHT/LEFT = page numbers, LINE2A to LINE1F = lines
--   MESSAGESCROLL                 scroll:    read generically (see Documents below)
--   Other dialogue interfaces (CHAT_V2 overlays, CHAT_V3, message boxes, ...) are read generically.
-- Before text arrives, labels hold placeholders ("Name", "(Text)", "X"); those reads are skipped.
-- The game's components are read directly: seen in game, a part that's missing, or of a box that isn't loaded,
-- reads nil, and a closed box's components can still be read. Anything unexpected is reported by main's guard.

local DocumentArrows = require("src/data/document_arrows")
local GameIDs = require("src/game/game_ids")
local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local OptionButtons = require("src/game/option_buttons")

local Capture = {}

-- Callbacks set by main.lua.
Capture.onLine = nil      -- function(line, startNew): startNew = the first line of a new conversation
Capture.onBookPage = nil  -- function(title, pageNumber, paragraphs, more, source): more = the book goes
                          -- on past this view (its next page arrow showing), nil if that can't be told;
                          -- source = what it was opened from ("obj:<id>", "loc:<id>"), nil if not known
Capture.onLineChanged = nil -- function(line): an already reported line changed (a choice's `chosen` option, or
-- its speakers named from its box's heads)
Capture.onConversationChanged = nil -- function(): Capture.inConversation() changed
Capture.onCutsceneChanged = nil -- function(playing): a cutscene started or ended (Capture.inCutscene)
Capture.onChatLine = nil -- function(line, group): a chatbox dialogue line outside a conversation;
                         -- group is the saved conversation to add it to (or nil: a new one), and
                         -- the conversation it went to is returned

-- messages / narration: game messages and narration that would start a conversation of their own.
-- (boxes: the game's dialogue boxes read, everything in them saved; the Dialogue tab filters what it shows)
Capture.enabled = { boxes = true, books = true, chatbox = true }
-- Debug hooks (src/debug/capture_debug.lua), set only in debug builds: log(message), layout(spec,
-- labels).
Capture.debug = nil

local function log(message)
    if Capture.debug then Capture.debug.log(message) end
end

local NEW_CONVERSATION_TICKS = 8 -- ~5 s with no dialogue open ends a conversation
-- A conversation counts as finished (it can be deleted) sooner: once no dialogue has been open for
-- this many ticks (~1.2 s). Dialogue coming back within NEW_CONVERSATION_TICKS reopens it.
local FINISHED_TICKS = 2

local PLACEHOLDERS = { ["Name"] = true, ["(Text)"] = true, ["X"] = true }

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

-- A part's static id within a box's interface, from its name ("CHAT_V2_LEFT" and "TITLE_TEXT": the game's
-- CHAT_V2_LEFT__TITLE_TEXT), or nil if the game doesn't know it.
local function partID(spec, part)
    return part ~= nil and GameIDs.staticID(spec.name .. "__" .. part) or nil
end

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

-- A generic speaker is the top label when it is short and doesn't read like a sentence.
local MAX_SPEAKER_LENGTH = 40

local MAX_SCAN_ID = 120

-- Component helpers.

local function get(interface, staticID)
    return ui.Interfaces:GetComponent(interface, staticID)
end

local function isVisibleLabel(component)
    return component.type == ui.ComponentType.LABEL and component.visibleGlobal == true
end

-- A visible label's raw content, position and height, read at once; nil if it isn't a visible label.
local function visibleLabel(component)
    if not isVisibleLabel(component) then return nil end
    local position = component.xyGlobal
    return component.content, position.x, position.y, component.height
end

local collected = nil -- the dynamic children collectChild has found, made only once there is one
local function collectChild(child)
    collected = collected or {}
    collected[#collected + 1] = child
    return false
end

local function iterateChildren(component)
    component:IterateDynamicComponents(collectChild)
end

-- A component's dynamic children, or nil if it has none.
-- Some of the game's components have no IterateDynamicComponents at all (seen in game on the dialogue boxes'
-- parts as a box changes), so the call is guarded: such a component has no children.
local function dynamicChildren(component)
    collected = nil
    pcall(iterateChildren, component)
    local children = collected
    collected = nil
    return children
end

-- The visible label at staticID, or the first visible label among its dynamic children.
local function findLabel(interface, staticID)
    local component = get(interface, staticID)
    if component == nil then return nil end
    if isVisibleLabel(component) then return component end
    local children = dynamicChildren(component)
    if children == nil then return nil end
    for _, child in ipairs(children) do
        if isVisibleLabel(child) then return child end
    end
    return nil
end

-- A label's text cleaned (TextClean.plain), each raw text once: a box's labels are read again on every poll, mostly
-- unchanged, so cleaning them again each time was wasted. Started over past PLAIN_MEMO_SIZE texts.
local PLAIN_MEMO_SIZE = 500
local plainMemo, plainMemoCount = {}, 0
local function plainOf(raw)
    local text = plainMemo[raw]
    if text == nil then
        text = TextClean.plain(raw)
        if plainMemoCount >= PLAIN_MEMO_SIZE then plainMemo, plainMemoCount = {}, 0 end
        plainMemo[raw], plainMemoCount = text, plainMemoCount + 1
    end
    return text
end

-- Clean text of a visible label and its raw content, or nil if missing, hidden or a placeholder.
local function labelText(interface, staticID)
    local label = findLabel(interface, staticID)
    if label == nil then return nil end
    local raw = label.content
    local text = plainOf(raw)
    if text == "" or PLACEHOLDERS[text] then return nil end
    return text, raw
end

local function isLoaded(interface)
    return ui.Interfaces:GetInterface(interface) ~= nil
end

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

-- An interface's static ids that exist (of 0..MAX_SCAN_ID), looked up once per opening rather than on every
-- read: interfaceID -> { staticID... }. Forgotten when the interface is closed (by the polls), so a box
-- opened again is looked at afresh.
local existingParts = {}
-- last: the highest static id looked at (MAX_SCAN_ID if nil); maxGap: stop after this many missing in a row
-- (none if nil).
local function partsOf(interface, last, maxGap)
    local parts = existingParts[interface]
    if parts == nil then
        parts = {}
        local gap = 0
        for staticID = 0, last or MAX_SCAN_ID do
            if get(interface, staticID) ~= nil then
                parts[#parts + 1], gap = staticID, 0
            else
                gap = gap + 1
                if maxGap ~= nil and gap > maxGap then break end
            end
        end
        existingParts[interface] = parts
    end
    return parts
end

-- Every visible label in an interface (its existing static ids, partsOf, and their dynamic children),
-- skipping the static ids in `skip`, as { staticID, text, raw, x, y, height } in reading order.
local function visibleLabels(interface, skip)
    local labels = {}
    local function add(component, staticID)
        local raw, x, y, height = visibleLabel(component)
        if raw == nil then return end
        local text = plainOf(raw)
        if text == "" then return end
        labels[#labels + 1] = { staticID = staticID, text = text, raw = raw, x = x, y = y, height = height }
    end
    for _, staticID in ipairs(partsOf(interface)) do
        if not (skip and skip[staticID]) then
            local component = get(interface, staticID)
            if component ~= nil then
                add(component, staticID)
                local children = dynamicChildren(component)
                if children then
                    for _, child in ipairs(children) do add(child, staticID) end
                end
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

-- TEMPORARY (debug builds), every frame: what the per-frame box check sees, for the questions still open.
--   BOXCHECK|<box>: not loaded / attached or detached (with the detached one's parents); each outer part: shown,
--     size, and why it doesn't count (hidden, empty, screen-sized); a subtitle panel: its text shown, a cutscene on.
--     Logged when it changes. (Why a new options box isn't noticed; whether the detached and size checks are needed.)
--   DOCLAYOUT|<box>: every part of each box (hidden ones too, with their names, types and text), once per session
--     as it first shows: which of the full-screen boxes' name parts (CHAT_LEFT/RIGHT_NAME_TEXT) holds the speaker.
local boxStates = {}
-- AUTOLOG|<box>: a speech box's text, whether it shows and whether it's attached, every time any of those changes
-- while it's loaded (read whatever capture makes of the box): whether a box the game moves on by itself keeps
-- showing new lines while it counts as detached (seen once: CHAT_V2_LEFT detached, still full size, mid-minigame).
local lastAutoText = {}
local function watchAutoText(spec)
    local control = get(spec.interfaceID, spec.textID)
    local text = tostring(control ~= nil and control.content or nil)
    local shownText = control ~= nil and control.visibleGlobal == true and "shown" or "hidden"
    local attachedBox = isAttachedBox(spec.interfaceID) and "attached" or "detached"
    local key = text .. shownText .. attachedBox
    if key ~= lastAutoText[spec.interfaceID] then
        lastAutoText[spec.interfaceID] = key
        log(("AUTOLOG|%s '%s' text %s, box %s, tick %d"):format(spec.name, text, shownText, attachedBox, serverTicks))
    end
end
local function describeParent(control)
    local chain = {}
    local parent = control.parent
    while parent ~= nil and #chain < 8 do
        chain[#chain + 1] = parent.interfaceID .. "/" .. parent.staticID
        parent = parent.parent
    end
    return #chain > 0 and table.concat(chain, " < ") or "no parent"
end
function Capture.debugBoxChecks()
    local screen = nil
    pcall(function() screen = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA) end)
    for _, spec in ipairs(ALL_BOXES) do
        local state = "not loaded"
        if isLoaded(spec.interfaceID) then
            Capture.debug.documentLayout(spec) -- (dumps on its second call: the frame after it loads)
            if spec.textID ~= nil and not spec.subtitles then pcall(watchAutoText, spec) end
            local parts = {}
            for staticID = 0, 2 do parts[#parts + 1] = get(spec.interfaceID, staticID) end
            local isAttached = isAttachedBox(spec.interfaceID)
            local lines = { isAttached and "attached" or "detached" }
            if not isAttached and parts[1] ~= nil then
                lines[#lines + 1] = "parents " .. describeParent(parts[1])
            end
            for _, control in ipairs(parts) do
                local okRead, text = pcall(function()
                    local why = control.visibleGlobal ~= true and "hidden"
                        or (control.width <= 0 or control.height <= 0) and "empty"
                        or (screen ~= nil and control.width >= screen.width * 0.9
                            and control.height >= screen.height * 0.9) and "screen-sized" or "counts"
                    return ("%s: %dx%d %s"):format(tostring(control.staticID), control.width, control.height, why)
                end)
                lines[#lines + 1] = okRead and text or "?"
            end
            if spec.subtitles then
                local text = get(spec.interfaceID, spec.textID)
                lines[#lines + 1] = "text shown " .. tostring(text ~= nil and text.visibleGlobal == true)
                    .. ", cutscene " .. tostring(Capture.inCutscene)
            end
            state = table.concat(lines, "; ")
        end
        -- (only what's still in question: a detached box, a part that doesn't count, the subtitle panel)
        local telling = spec.subtitles or state:find("detached", 1, true) or state:find("hidden", 1, true)
            or state:find("empty", 1, true) or state:find("screen-sized", 1, true)
        if state ~= boxStates[spec.interfaceID] then
            boxStates[spec.interfaceID] = state
            if telling then log("BOXCHECK|" .. spec.name .. ": " .. state) end
        end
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
local ENTRY_OBJ, ENTRY_LOC = MiniMenuEntryType.OBJ, MiniMenuEntryType.LOC

-- What the player last acted on (an item read from the inventory or the floor, a bookcase searched...),
-- for a document it opens to be named after it: { name, at = serverTicks then }, nil after an action
-- on nothing named. A document opening more than SUBJECT_TICKS server ticks (about 10 s) after it
-- wasn't opened by it. (Counted in ticks: the game's Lua has no os library, so no clock.)
local lastSubject = nil
local SUBJECT_TICKS = 17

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
    name = TextClean.plain(name)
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
        if pluginLayerIDs[clicked] then return end
        onDialogue = DIALOGUE_INTERFACES[clicked] == true
    end
    if onDialogue then
        inputSinceLine = "continue"
    else
        inputSinceLine = "interaction"
        local name, source = subjectOf(entry, entryType)
        lastSubject = name and { name = name, source = source, at = serverTicks } or nil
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
            if existingParts[spec.interfaceID] ~= nil and not isLoaded(spec.interfaceID) then
                existingParts[spec.interfaceID] = nil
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
    OptionButtons.showing(shownInterface, shownContinue, shownInterface and lastSeen[shownInterface], serverTick)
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

-- Documents: books, scrolls and the like.
-- BOOK_BIG has a known layout. Every other document window is read generically: all visible
-- labels, minus the frame title and buttons, split into pages by x and sorted into lines by y.
-- The frame title of these windows sits in dynamic child 0.14 (seen on BOOK_BIG and MESSAGESCROLL).

local KNOWN_DOCUMENTS = {
    -- (by its parts' names, their static ids found once: titleID, pageNumberIDs, firstLine to lastLine (its
    -- lines are the parts in between), nextPageID. RIGHT_ARROW: its next page arrow, bottom right: shown
    -- while there are more pages, not on the last ones. Seen in its layout at pages 1-2, 3-4 and 5-6 of two
    -- books.)
    { name = "BOOK_BIG", parts = { title = "MAINMODAL_WINDOW_BORDER",
        pageNumbers = { "PAGENUM_RIGHT", "PAGENUM_LEFT" }, firstLine = "LINE2A", lastLine = "LINE1F",
        nextPage = "RIGHT_ARROW" } },
    -- (the same, its title in a label of its own; seen in game with Behemoth Notes)
    { name = "RAND_BOOK", parts = { title = "BOOK_TITLE", pageNumbers = { "PAGENUM_RIGHT", "PAGENUM_LEFT" },
        firstLine = "LINE1A", lastLine = "LINE1V", nextPage = "RIGHT_ARROW" } },
    { name = "MESSAGESCROLL" },
    -- Documents whose names have none of the document words below (found in game, or picked from the game's
    -- interface names with the dev interface log); read generically.
    { name = "BRUT_FOUND_DOC" },
    { name = "KEN_KENT_NOTE" },
    { name = "TZHAAR3_NOTE" },
    { name = "KR_SCRAP_PAPER" },
    { name = "THE_FEUD_SCRAP_PAPER" },
    { name = "QUEST_WENDLE_SECRETS_DEDUCTION_NOTES" },
    { name = "QIP_SOA_VARROCK_HERALD_NEWSPAPER" },
    { name = "MAH3_TUNNELS_STONE_TABLET" },
    { name = "MAH3_TUNNELS_STONE_TABLET2" },
    { name = "MAH3_TUNNELS_STONE_TABLET3" },
    { name = "MAH3_TUNNELS_STONE_TABLET4" },
    { name = "OWEN1_SPELLBOOK2" },
    -- (pages without numbers, flipped with its next and back buttons: numbered as they're first seen, countPages)
    { name = "FT3_DOSSIER", countPages = true },
}

-- A known document's parts' static ids, from their names; all of them known, or it's read generically.
local function resolveDocument(spec)
    local parts = spec.parts
    if parts == nil then return end
    local titleID, nextPageID = partID(spec, parts.title), partID(spec, parts.nextPage)
    local firstLine, lastLine = partID(spec, parts.firstLine), partID(spec, parts.lastLine)
    local pageNumberIDs = {}
    for _, part in ipairs(parts.pageNumbers) do pageNumberIDs[#pageNumberIDs + 1] = partID(spec, part) end
    if titleID == nil or firstLine == nil or lastLine == nil or nextPageID == nil
        or #pageNumberIDs ~= #parts.pageNumbers then return end
    spec.titleID, spec.firstLine, spec.lastLine, spec.nextPageID = titleID, firstLine, lastLine, nextPageID
    spec.pageNumberIDs = pageNumberIDs
end

-- Other interfaces are watched when their name contains one of these words and none of the excluded
-- ones: a scan of the interface names once, on the first poll (a few hundred names; the set changes with
-- game updates, so it isn't saved data). A generic read only counts once it holds MIN_DOCUMENT_CHARS of
-- text, so menus that merely share a word with books are ignored.
local DOCUMENT_WORDS = { "BOOK", "SCROLL", "PARCHMENT", "LETTER", "JOURNAL", "DIARY", "TOME" }
-- (ARCH_JOURNAL, the archaeology journal, and FMC_JOURNAL_..., are game menus rather than books: not read)
local DOCUMENT_EXCLUDE = { "ABILITY_BOOK", "SPELLBOOK", "TOPLEVEL", "DROPDOWN", "TOOLTIP", "BOOKCASE", "SCROLLBAR",
    "ARCH_JOURNAL", "FMC_JOURNAL" }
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
-- A document whose pages have no numbers but are flipped through (spec.countPages): each page numbered in the
-- order it's first seen while the window stays open, a page seen again keeping its number (it opens at its
-- first page, so the numbers follow the book). interfaceID -> { count, [page text] = number }; gone on closing.
local countedPages = {}

local function countedPage(spec, entries)
    local texts = {}
    for _, entry in ipairs(entries) do texts[#texts + 1] = entry.text end
    local key = table.concat(texts, "\n")
    local counted = countedPages[spec.interfaceID]
    if counted == nil then
        counted = { count = 0 }
        countedPages[spec.interfaceID] = counted
    end
    if counted[key] == nil then
        counted.count = counted.count + 1
        counted[key] = counted.count
    end
    return counted[key]
end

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
    for _, spec in ipairs(GameIDs.withInterfaces(KNOWN_DOCUMENTS)) do
        resolveDocument(spec)
        watched[spec.interfaceID] = true
        documents[#documents + 1] = spec
    end
    pcall(function()
        -- (iterating id.Interface yields number -> name, though indexing it by name gives the number)
        for interfaceID, name in pairs(id.Interface) do
            name = tostring(name)
            if not watched[interfaceID] and containsAny(name, DOCUMENT_WORDS)
                and not containsAny(name, DOCUMENT_EXCLUDE) then
                watched[interfaceID] = true
                documents[#documents + 1] = { name = name, interfaceID = interfaceID }
            end
        end
    end)
    table.sort(documents, function(a, b) return a.interfaceID < b.interfaceID end)
    -- Their next page arrows, where known (src/data/document_arrows.lua), as static ids.
    for _, spec in ipairs(documents) do
        local arrows = DocumentArrows[spec.name]
        if arrows ~= nil then
            spec.nextPageIDs = {}
            for _, part in ipairs(arrows) do spec.nextPageIDs[#spec.nextPageIDs + 1] = partID(spec, part) end
        end
    end
end

-- Names of the watched document interfaces, for the debug log.
function Capture.documentNames()
    if documents == nil then buildDocuments() end
    local names = {}
    for _, spec in ipairs(documents) do names[#names + 1] = spec.name .. " (" .. spec.interfaceID .. ")" end
    return names
end

-- Joins wrapped lines into paragraphs. Blank lines end a paragraph; "-- Heading --" lines
-- (possibly wrapped over several lines) become their own heading paragraph. Each line is
-- { text, markup } (labelLines): a "\n" in it, a line break the game made, is kept, and markup (the game's
-- colours) is joined alongside, kept on the paragraph if any of its lines had colour.
local function paragraphs(lines)
    local result = {}
    local current, currentMarkup, coloured = nil, nil, false
    local heading = false

    local function flush()
        if current ~= nil then
            local text = current
            if heading then text = text:gsub("^%-%- *", ""):gsub(" *%-%-$", "") end
            if text ~= "" then
                result[#result + 1] = { text = text, heading = heading or nil,
                    markup = (coloured and not heading) and currentMarkup or nil }
            end
        end
        current, currentMarkup, coloured = nil, nil, false
        heading = false
    end

    for _, entry in ipairs(lines) do
        local line, markup = entry.text, entry.markup
        if markup ~= nil then coloured = true end
        markup = markup or TextClean.escape(line)
        if line == "" then
            flush()
        else
            if line:match("^%-%-") and not heading then
                flush()
                heading = true
            end
            if current == nil then
                current, currentMarkup = line, markup
            elseif current:match("%a%-$") and not current:match("%-%-$") then
                current, currentMarkup = current .. line, currentMarkup .. markup -- word hyphenated across lines
            else
                current, currentMarkup = current .. " " .. line, currentMarkup .. " " .. markup
            end
            if heading and line:match("%-%-$") then flush() end
        end
    end
    flush()
    return result
end

-- A label's text as lines for paragraphs: the game's line breaks (<br>) kept as "\n" within a line, a blank
-- line (<br><br>) ending a paragraph; each line { text, markup } (markup: the game's colours, nil without).
local function labelLines(raw)
    local result = {}
    local texts, markups, coloured = {}, {}, false
    local function flush()
        if #texts > 0 then
            result[#result + 1] = { text = table.concat(texts, "\n"),
                markup = coloured and table.concat(markups, "\n") or nil }
        end
        texts, markups, coloured = {}, {}, false
    end
    for segment in (raw .. "<br>"):gmatch("(.-)<[bB][rR] */?>") do
        local text = TextClean.plain(segment)
        if text == "" then
            flush()
            result[#result + 1] = { text = "" }
        else
            local markup = TextClean.markup(segment)
            if markup ~= nil then coloured = true end
            texts[#texts + 1], markups[#markups + 1] = text, markup or TextClean.escape(text)
        end
    end
    flush()
    return result
end

-- Workaround: a document window shows its labels' own names as their text until it's filled ("Book Title",
-- "line15" in RAND_BOOK, "lj63" in LETTER_LJ, seen in game), and stays loaded with them; such text means
-- it's still loading (or holds no book).
local function isDocumentPlaceholder(text)
    return text == "Book Title" or text:match("^%l+%d+$") ~= nil
end

-- Known layout. Returns title, lines { text, x, y }, numbers { number, x }; nil while loading.
local function readKnownDocument(spec)
    local title = labelText(spec.interfaceID, spec.titleID)
    if title == nil or isDocumentPlaceholder(title) then return nil end
    local lines = {}
    for staticID = spec.firstLine, spec.lastLine do
        local component = get(spec.interfaceID, staticID)
        if component ~= nil then
            local raw, x, y = visibleLabel(component)
            if raw ~= nil then
                local text = plainOf(raw)
                if PLACEHOLDERS[text] or isDocumentPlaceholder(text) then return nil end
                lines[#lines + 1] = { text = text, raw = raw, x = x, y = y }
            end
        end
    end
    local numbers = {}
    for _, staticID in ipairs(spec.pageNumberIDs) do
        local component = findLabel(spec.interfaceID, staticID)
        if component ~= nil then
            local raw, x = visibleLabel(component)
            local value = tonumber(plainOf(raw))
            if value then numbers[#numbers + 1] = { number = math.tointeger(value) or value, x = x } end
        end
    end
    -- More pages after these: its next page arrow showing.
    local arrow = get(spec.interfaceID, spec.nextPageID)
    return title, lines, numbers, arrow ~= nil and arrow.visibleGlobal == true
end

-- More pages after these: one of its next page arrows (spec.nextPageIDs, from src/data/document_arrows.lua)
-- showing, or nil if none is known for it (can't be told).
local function genericMore(spec)
    local arrows = spec.nextPageIDs
    if arrows == nil then return nil end
    for _, staticID in ipairs(arrows) do
        local arrow = get(spec.interfaceID, staticID)
        if arrow ~= nil and arrow.visibleGlobal == true then return true end
    end
    return false
end

-- Unknown layout. Same results as readKnownDocument (`more` from its known arrows: genericMore), or nil while
-- loading or too short to be a document.
local function readGenericDocument(spec)
    local title = nil
    local lines, numbers = {}, {}
    local chars = 0
    local function add(component, isTitle)
        local raw, x, y = visibleLabel(component)
        if raw == nil then return true end
        local text = plainOf(raw)
        -- Workaround: an "X" label in a document window is its close button, not the placeholder a dialogue
        -- box shows; so it is skipped, not taken as "still loading".
        if text == "X" then return true end
        if PLACEHOLDERS[text] or isDocumentPlaceholder(text) then return false end
        if isTitle then
            if title == nil and text ~= "" then title = text end
        elseif BUTTON_TEXT[text] then
            return true
        elseif text:match("^%d+$") then
            numbers[#numbers + 1] = { number = math.tointeger(tonumber(text)), x = x }
        else
            lines[#lines + 1] = { text = text, raw = raw, x = x, y = y }
            chars = chars + #text
        end
        return true
    end

    -- (its parts looked up once per opening, not on every tick it stays open: partsOf)
    for _, staticID in ipairs(partsOf(spec.interfaceID, MAX_DOCUMENT_SCAN_ID, MAX_DOCUMENT_GAP)) do
        local component = get(spec.interfaceID, staticID)
        if component ~= nil then
            if not add(component, false) then return nil end
            local children = dynamicChildren(component)
            if children then
                for _, child in ipairs(children) do
                    local isTitle = child.categoryID == TITLE_CATEGORY and child.dynamicID == TITLE_DYNAMIC
                    if not add(child, isTitle) then return nil end
                end
            end
        end
    end
    if chars < MIN_DOCUMENT_CHARS then return nil end
    return title, lines, numbers, genericMore(spec)
end

-- A generic title ("Scroll") would merge every scroll into one, so a document with one (or none) is
-- named after the item it was opened from (subject), if that's known and not generic itself; failing
-- that, a single-page one is named after its first line as well. One with neither a title nor a subject
-- isn't a document (an interface that only shares a word with books, opened by nothing read): nil.
local function documentTitle(title, lines, hasNumbers, subject)
    if title == nil and subject == nil then return nil end
    local generic = title == nil or GENERIC_TITLES[title]
    if generic and subject ~= nil and not GENERIC_TITLES[subject] then return subject end
    if title ~= nil and (not generic or hasNumbers) then return title end
    local first, firstY = nil, math.huge -- the top line with text
    for _, line in ipairs(lines) do
        if line.text ~= "" and line.y < firstY then first, firstY = line.text, line.y end
    end
    if first == nil then return title end
    if #first > SHORT_TITLE_LENGTH then
        first = (first:sub(1, SHORT_TITLE_LENGTH):match("^(.*) ") or first:sub(1, SHORT_TITLE_LENGTH)) .. "..."
    end
    return (title or "Untitled") .. ": " .. first
end

-- Splits lines into one or two pages by x (left and right page of an open book), each sorted by y,
-- and reports every page with text. Skips views already reported, before the title and paragraphs
-- are worked out (the subject is left out of the comparison: it stays the same while the document is open).
local function emitDocument(spec, title, lines, numbers, subject, more, source)
    if #lines == 0 then return end
    table.sort(numbers, function(a, b) return a.x < b.x end)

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

    -- Compared by the raw text first (colours and breaks too), so a book left open isn't parsed again every tick.
    local signatureParts = { tostring(title) }
    for index, column in ipairs(columns) do
        table.sort(column, function(a, b) return a.y < b.y end)
        local texts = {}
        for _, line in ipairs(column) do texts[#texts + 1] = line.raw end
        local number = numbers[index] and numbers[index].number or nil
        signatureParts[#signatureParts + 1] = tostring(number) .. ":" .. table.concat(texts, "\n")
    end
    -- The next page arrow too: it can show a tick after the text, and the book then isn't complete.
    signatureParts[#signatureParts + 1] = tostring(more)
    local signature = table.concat(signatureParts, "\n\n")
    if signature == lastDocumentSignature[spec.interfaceID] then return end
    lastDocumentSignature[spec.interfaceID] = signature

    local pageTexts = {}
    for index, column in ipairs(columns) do
        local entries = {}
        for _, line in ipairs(column) do
            for _, entry in ipairs(labelLines(line.raw)) do entries[#entries + 1] = entry end
        end
        pageTexts[index] = entries
    end

    title = documentTitle(title, lines, #numbers > 0, subject)
    if title == nil then return end
    -- Two sides with no page numbers (a single sheet written on both halves, with no pages to turn: the clockwork
    -- book, seen in game) are one page: left side, then right. As two unnumbered pages, the right would replace the
    -- left (both page 0).
    if #pageTexts == 2 and #numbers == 0 and not spec.countPages then
        local both = pageTexts[1]
        both[#both + 1] = { text = "" } -- (a paragraph break between the sides)
        for _, entry in ipairs(pageTexts[2]) do both[#both + 1] = entry end
        pageTexts = { both }
    end
    for index, texts in ipairs(pageTexts) do
        -- Unnumbered pages are stored as page 0 and replaced by the next unnumbered view.
        local number = numbers[index] and numbers[index].number
            or (spec.countPages and countedPage(spec, texts)) or 0
        local pageParagraphs = paragraphs(texts)
        if #pageParagraphs > 0 then
            if Capture.debug then
                log("captured '" .. title .. "' page " .. tostring(number) .. " from " .. spec.name)
            end
            if Capture.onBookPage then Capture.onBookPage(title, number, pageParagraphs, more, source) end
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
                    Capture.debug.documentParts(spec) -- (its parts' names, to find its arrow)
                end
            end
            if Capture.debug then Capture.debug.documentLayout(spec) end -- TEMPORARY: its components, once filled
            local read = spec.firstLine ~= nil and readKnownDocument or readGenericDocument
            local title, lines, numbers, more = read(spec)
            local subject = documentSubject[interfaceID] or nil
            if lines ~= nil then
                emitDocument(spec, title, lines, numbers, subject and subject.name, more, subject and subject.source)
            end
        else
            lastDocumentSignature[interfaceID] = nil
            documentSubject[interfaceID] = nil
            existingParts[interfaceID] = nil -- (opened again: its parts looked up afresh)
            countedPages[interfaceID] = nil
            if Capture.debug then Capture.debug.documentClosed(spec) end -- TEMPORARY
        end
    end
end

Capture._paragraphs = paragraphs -- exposed for offline tests

-- Chatbox dialogue: NPC lines the game prints into the chatbox instead of a dialogue box, from
-- Event.ChatMessage (only sent with the optional chatAccess permission). Read-only: the message is
-- never changed. The game sends these as plain game messages (type 0, no sender) reading
-- "Name: text"; plenty of other game messages are type 0 too ("You find a chicken!", "News: ..."),
-- so a line only counts when Name is an NPC near the player (or already speaking in the
-- conversation). The player's own lines in such a scene come as their public chat (type 2), and
-- are taken only while NPCs are talking in the chatbox; nobody else's chat is ever taken.
-- A line from someone in the conversation in progress joins it; others are grouped into a panel of
-- their own while they keep coming: a chatbox scene, which ends after CHAT_GROUP_TICKS server ticks (~30 s) without
-- an NPC line. (Such scenes often play like cutscenes, with long gaps between lines, and carry on around the
-- dialogue boxes they open.) Counted in ticks: plugins have no clock to check between messages.
local CHAT_GAME_MESSAGE, CHAT_PUBLIC, CHAT_NPC = ChatType.GENERAL, ChatType.PUBLIC, ChatType.NPC_CHAT
local CHAT_GROUP_TICKS = 50
local chatGroup = nil -- the scene in progress: { conversation, quiet = server ticks since its last NPC line }

-- The NPC speaking in a "Name: text" game message (one in the conversation, or nearby), and the text; nil if it
-- isn't one.
local function npcLine(text)
    local name, rest = text:match("^([^:]+):%s+(.+)$")
    if name == nil or #name > MAX_SPEAKER_LENGTH then return nil end
    if conversationSpeakers[name] or name == conversationNPC then return name, rest end
    local ok, found = pcall(function() return NPCList.ByName(name) end)
    if ok and type(found) == "table" and #found > 0 then return name, rest end
    return nil
end

-- Whether the player's own typed chat has been seen with an icon (then icon-less lines are scripted).
-- Saved per character by main.lua, so it is known from the first line of a session.
Capture.chatIconKnown = nil -- function(): true if this character's typed chat is known to carry an icon
Capture.onChatIconSeen = nil -- function(): this character's typed chat was just seen with an icon
local playerHasIcon = false

-- A chat icon in a tagged name (a chat line's filtered sender name, or the chat input's): a sprite or image tag before
-- the player's own name (plain, as GamePlayer.name gives it). Seen in game: the player's typed chat carries their
-- icon ("<sprite=..." or "<img=..."), while the game's scripted lines for them never do; icons always come before
-- titles and the name (titles, before or after the name, are on both kinds of line). Nil when the name isn't in it.
local function hasIcon(tagged, name)
    local spaced = tagged:gsub("\194?\160", " ") -- (the name's non-breaking space, as in the plain name)
    local at = name ~= "" and spaced:find(name, 1, true) or nil
    if at == nil then return nil end
    local before = spaced:sub(1, at - 1):lower()
    return before:find("<sprite=", 1, true) ~= nil or before:find("<img=", 1, true) ~= nil
end

-- The chatbox's input line shows the player's name as their typed chat will carry it, so a chat icon shown there is
-- known before they send anything. Read once per character, on the first server tick its label shows their name (it
-- may be blank or a placeholder before that: read again on the next tick). Seen in
-- game: "<img=11>Psyman Plays <col=...>the Totally Quackers</col><img=3>:" (the "<img=3>" after the name is on every
-- account, with no icon too: hasIcon only looks before the name). Some icons don't show there (an account whose typed
-- chat starts with a "<sprite=" showed none): those are learned from the first typed line instead.
local CHAT_INPUT_NAME = GameIDs.component("CHATDEFAULT__PLAYER_NAME")
local chatIconCheckedFor = nil -- the player whose input line was read

-- The chat icon forgotten ("Restore default settings", which clears the saved flag too): the chat input read again on
-- the next server tick, and typed lines watched for one again.
function Capture.forgetChatIcon()
    playerHasIcon, chatIconCheckedFor = false, nil
end
local function checkChatInputIcon()
    local me = playerName()
    if CHAT_INPUT_NAME == nil or me == "" or me == chatIconCheckedFor then return end
    local label = ui.Interfaces:GetComponent(CHAT_INPUT_NAME)
    if label == nil or type(label.content) ~= "string" then return end
    local icon = hasIcon(label.content, me)
    if icon == nil then return end -- (not showing their name yet)
    chatIconCheckedFor = me
    if icon then
        if Capture.onChatIconSeen then Capture.onChatIconSeen() end
        playerHasIcon = true
        if Capture.debug then log("chat icon shown in the chat input: your icon-less lines are scripted") end
    end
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

-- Leaving the game (the lobby, or another character next): what was kept about this character's conversations and
-- chat icon forgotten. Their history is saved and the next one's loaded, but these would still point at this
-- character's conversations, and the lobby stops the server ticks that would have ended them.
endConversations = function()
    conversationOpen, conversationNPC, conversationSpeakers = false, nil, {}
    inputSinceLine, lastChoice = nil, nil
    ticksSinceDialogue = NEW_CONVERSATION_TICKS
    chatGroup = nil
end

function Capture.forgetCharacter()
    conversationOpen, conversationNPC, conversationSpeakers = false, nil, {}
    inputSinceLine, lastChoice, subtitleScene = nil, nil, false
    ticksSinceDialogue = NEW_CONVERSATION_TICKS
    lastSeen, namedFromHeads, fillerShown = {}, {}, {}
    chatGroup, lastChatConversation = nil, nil
    playerHasIcon, chatIconCheckedFor = false, nil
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

-- The event's fields are plain values (strings, and the ChatType number), so they are read directly.
function Capture.onChatMessage(event)
    local chatType, raw = event.chatType, event.chatMessage
    local sender, filtered = TextClean.plain(event.senderNameSimple), event.senderNameFiltered
    if Capture.debug then
        -- (tags shown with { for <: the console hides anything in <...>, the chat icon's sprite and title colours too)
        local function shown(text) return (tostring(text):gsub("<", "{")) end
        log(("chat message type %s from '%s' (unfiltered '%s', filtered '%s'): %s"):format(
            tostring(chatType), sender, shown(event.senderNameUnfiltered), shown(filtered), shown(raw)))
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
        -- Workaround: the event doesn't say whether the player typed it or the game scripted it for them; only the
        -- chat icon tells (hasIcon). With an icon, it's typed: never taken.
        if hasIcon(filtered, sender) then
            if not playerHasIcon and Capture.onChatIconSeen then Capture.onChatIconSeen() end
            playerHasIcon = true
            return
        end
        -- Without an icon: scripted, if this character's typed chat is known to carry one (seen in the chat input or
        -- on a typed line, and saved: icons hardly ever change), so it's taken and can start a chatbox scene. If no
        -- icon has been seen (maybe the account has none, and then typed and scripted lines look the same), it's only
        -- taken inside a chatbox scene an NPC's line started.
        local iconKnown = playerHasIcon or Capture.chatIconKnown() == true
        if not (iconKnown or chatGroup ~= nil) then return end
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

    -- Where it goes: chatbox lines are only ever grouped with other chatbox lines, never with a dialogue box's: the
    -- chatbox scene in progress, which nothing the player does interrupts, or a new one (a scripted line of the
    -- player's can be its first line).
    local group = chatGroup and chatGroup.conversation or nil
    if Capture.onChatLine then
        local conversation = Capture.onChatLine(line, group)
        local started = chatGroup == nil or chatGroup.conversation ~= conversation
        -- (a scene ends CHAT_GROUP_TICKS after its last NPC line: the player's lines don't keep it going)
        local quiet = (not started and line.role ~= "npc") and chatGroup.quiet or 0
        chatGroup = conversation and { conversation = conversation, quiet = quiet } or nil
        if conversation then lastChatConversation = conversation end
        if started and chatGroup and Capture.onConversationChanged then Capture.onConversationChanged() end
    end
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
    checkChatInputIcon()
    chatTick()
    if Capture.enabled.books then pollDocuments() end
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
