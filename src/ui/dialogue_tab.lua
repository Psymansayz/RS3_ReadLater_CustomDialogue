-- The Dialogue tab: the conversations as panels of lines, kept where they're being read as they change, and searched.
-- (What draws the eye to the dialogue waiting to be continued out of sight: src/ui/dialogue_flash.lua.)

local Capture = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local GamePlayer = require("src/game/player")
local History = require("src/data/history")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local OptionPrompts = require("src/data/option_prompts")
local State = require("src/ui/reader_state")
local SearchText = require("src/ui/search_text")
local NameColours = require("src/ui/name_colours")
local WindowStyle = require("src/ui/window_style")
local Flow = require("src/ui/flow")
local SearchBar = require("src/ui/search_bar")
local PassThrough = require("src/ui/pass_through")
local NativePlus = require("src/ui/native_plus")
local ContinueArrow = require("src/ui/continue_arrow")
local DialogueFlash = require("src/ui/dialogue_flash")
local Reader = State.Reader
local ICON_SIZE = State.ICON_SIZE
local OPTION_HIT_PAD = State.OPTION_HIT_PAD
local PAD = State.PAD
local PANEL_PAD = State.PANEL_PAD
local SCROLLBAR_RESERVE = State.SCROLLBAR_RESERVE
local SPRITES = State.SPRITES

local DialogueTab = {}

-- Each conversation is a panel, newest first. Collapsed it shows the first NPC's name and first
-- line; a click anywhere on it expands the whole conversation, and its X deletes it. Clicks only
-- change state: the panels are rebuilt on the next frame, never inside their own click handler.

local PANEL_GAP = 8
local ICON_GAP = 6
local PREVIEW_LINES = 2
local INFO_SIZE = 18
local REPEAT_SPEAKER_GAP = 0.24 -- lines of space between lines from the same speaker
local PANEL_COLOUR = 0xFFFFFF0D
local BARE_PANEL_COLOUR = 0xFFFFFF00 -- (see-through: the custom dialogue box's own background shows)
local PANEL_HOVER_COLOUR = 0xFFFFFF1F
local PANEL_BORDER_COLOUR = 0x9A7E4EB0

-- The conversation in progress is expanded, and every other one collapsed, unless the player has
-- opened or closed it themselves: conversation -> true (opened) / false (closed).
local manuallyOpen = setmetatable({}, { __mode = "k" })

-- A chatbox scene still going (NPCs talking in the chatbox): treated like a dialogue in progress.
local function isLiveChat(conversation)
    return conversation == Chatbox.conversation()
end

-- The conversation shown expanded on its own: the latest of the dialogue in progress (or last
-- finished) and the latest chatbox scene, so starting either collapses the other. (Conversations are numbered in
-- the order they were started: History's ids.)
local function latestActive()
    local dialogue = History.currentConversation()
    local chat = Chatbox.lastConversation()
    if dialogue == nil or chat == nil then return dialogue or chat end
    return chat.id > dialogue.id and chat or dialogue
end

-- The game's box replaced, without the current dialogue's own window (the box is under that
-- then): the dialogue in progress from the game's dialogue boxes stands in for the box, as its options
-- are picked and it's continued here. Such a conversation stays expanded and can't be collapsed (a chatbox
-- scene can), or its options would vanish from under the game's buttons. (An options box open in game keeps the
-- conversation in progress.)
local function standsInForBox(conversation)
    return Settings.replacing() and not Settings.activeWindowOn() and conversation == History.currentConversation()
        and Capture.inConversation()
end

-- "Old conversations to keep" at 0: each conversation goes once it ends, so only one is ever shown.
-- It fills the Dialogue tab and is always expanded (no arrow, no collapsing).
local function singleConversation()
    return Settings.values.conversationsKept == 0
end

-- Whether a conversation's panel is expanded (one standing in for the box always is: addPanel). latest:
-- latestActive().
local function isExpanded(conversation, latest)
    if singleConversation() then return true end
    local manual = manuallyOpen[conversation]
    if manual ~= nil then return manual end
    -- A chatbox scene still going stays open as new lines come, even below a newer dialogue.
    return conversation == latest or isLiveChat(conversation)
end

-- The first NPC's first line, or the first line of any kind.
local function previewLine(conversation)
    for _, line in ipairs(conversation.lines) do
        if line.role == "npc" and line.speaker == conversation.title and line.text ~= "" then return line.text end
    end
    for _, line in ipairs(conversation.lines) do
        if line.text ~= "" then return line.text end
        local chosen = line.chosen and line.options[line.chosen]
        if chosen then return chosen end
        if line.options and #line.options > 0 then return table.concat(line.options, "  /  ") end
    end
    return ""
end

-- The info icon after a chosen option: hovering it lists the options not picked.
local function addOtherOptions(flow, line, labelY)
    local others = {}
    for n, option in ipairs(line.options) do
        if n ~= line.chosen then others[#others + 1] = n .. ". " .. TextClean.escape(option) end
    end
    if #others == 0 or SPRITES.info == nil then return end
    local x = PAD + flow:Width() - PANEL_PAD - INFO_SIZE
    local icon = flow:Sprite(SPRITES.info, x, labelY + 2, INFO_SIZE)
    flow:Tooltip(icon, table.concat(others, "<br>"))
    if SPRITES.infoHover then WindowStyle.hoverSprite(icon, SPRITES.info, SPRITES.infoHover) end
end

local GENERIC_PROMPTS = OptionPrompts.GENERIC

-- An options line's generic prompt ("What would you like to say?"), while its options are listed (none
-- picked yet): shown as their heading, in place of the player's name, not as a line of text. Once one is
-- picked it isn't shown at all. nil for any other line or prompt (a real question stays in the text).
local function promptHeading(line)
    if line.role ~= "choice" or line.chosen ~= nil or not GENERIC_PROMPTS[line.text] then return nil end
    return line.text
end

-- The player's name as recorded in a conversation: the speaker of any of their lines, or of a
-- chosen option; else the current character's.
local function playerNameIn(conversation)
    for _, line in ipairs(conversation.lines) do
        if (line.role == "player" or line.role == "choice") and line.speaker ~= nil and line.speaker ~= "" then
            return line.speaker
        end
    end
    return GamePlayer.name()
end

-- What a line with nobody named is: "cutscene" (a cutscene's subtitles), "narration" (speakerless text from a dialogue
-- box) or "message" (message and item boxes, lone prompts like a teleport's Yes/No); nil for anyone's speech.
local function lineKind(line)
    if line.source == "subtitle" then return "cutscene" end
    if line.role == "narration" then return line.source == "dialogue" and "narration" or "message" end
    return nil
end

-- The titles of the kinds with nobody named.
local KIND_TITLES = { cutscene = "Cutscene", narration = "Narration", message = "Game message" }

-- A conversation's title and kind: the first NPC to speak ("npc"); with no NPC, the player if they spoke ("player"),
-- else what its lines are (lineKind: a cutscene's subtitles first, then narration, else a game message).
local function conversationTitle(conversation)
    if conversation.title ~= nil then return conversation.title, "npc" end
    local narration, subtitles = false, false
    for _, line in ipairs(conversation.lines) do
        if line.role == "player" then
            local name = playerNameIn(conversation)
            if name ~= "" then return name, "player" end
        end
        local kind = lineKind(line)
        narration = narration or kind == "narration"
        subtitles = subtitles or kind == "cutscene"
    end
    local kind = subtitles and "cutscene" or narration and "narration" or "message"
    return KIND_TITLES[kind], kind
end

-- A line naming several speakers at once (line.speakers: a pair box's "Scrambles and Snotgut", maybe with the
-- player): each name in its own colour (the player's, or that NPC's), the words between in the colour of the text
-- around them; nil for any other line, or with NPC names all one colour. (The current dialogue window's title too.)
function DialogueTab.speakersMarkup(line)
    local values = Settings.values
    if line.speakers == nil or not values.npcNameColours then return nil end
    local parts, from = {}, 1
    for _, named in ipairs(line.speakers) do
        local at = line.speaker:find(named.name, from, true)
        if at == nil then return nil end
        parts[#parts + 1] = TextClean.escape(line.speaker:sub(from, at - 1))
        local colour = named.player and values.playerColour or NameColours.npcColour(named.name)
        parts[#parts + 1] = ("<col=%06x>%s</col>"):format(colour >> 8, TextClean.escape(named.name))
        from = at + #named.name
    end
    parts[#parts + 1] = TextClean.escape(line.speaker:sub(from))
    return table.concat(parts)
end

-- The kinds the Dialogue tab can hide (Settings showMessages, showNarration; still found by searching).
local SHOWN_SETTING = { message = "showMessages", narration = "showNarration" }

local function hiddenKind(kind)
    local setting = SHOWN_SETTING[kind]
    return setting ~= nil and Settings.values[setting] == false
end

local function titleColour(title, kind)
    if kind == "player" then return Settings.values.playerColour end
    if kind == "npc" then return NameColours.npcColour(title) end
    return Settings.values.messageColour
end

-- A chatbox scene (its lines read from the chatbox), hidden with "Chatbox dialogue" unticked under
-- "Shown on the Dialogue tab".
local function hiddenChat(conversation)
    return not Settings.values.showChatbox and conversation.lines[1].source == "chat"
end

-- options: firstRight (space kept free on the right of the first label, for the panel's icons), noNames (no
-- speaker's name above the lines: the current dialogue's window has it as its title), standIn (the lines stand in
-- for the game's dialogue box, in the current dialogue's own window or as the dialogue in progress picked in the
-- reader: in the current dialogue's text colour, as the game's box has it).
local function addLines(flow, conversation, style, options)
    local firstRight, noNames, standIn = options.firstRight or PANEL_PAD, options.noNames, options.standIn
    local values = Settings.values
    local textColour = standIn and values.activeTextColour or values.textColour
    local gap = values.paragraphGap
    local added = 0
    -- Names centred ("centre names", set apart for the reader and the current dialogue's window).
    local centreNames = values.centreNamesReader
    -- centred: across the panel, so the space kept free on the right is kept on the left too; nil: as the render has
    -- it (style.centred: Native +, centred as the game's box is), false: never (the options, whose clickable width
    -- is worked out from their left).
    -- Searching: the matches highlighted (in names too), on the Dialogue page.
    local query = style.query
    local function add(text, font, colour, lineGap, right, centred)
        if centred == nil then centred = style.centred == true end
        text = SearchText.highlight(text, query)
        added = added + 1
        local keepRight = math.max(added == 1 and firstRight or PANEL_PAD, right or 0)
        return flow:Add(text, {
            font = font, colour = colour, gap = added == 1 and 0 or lineGap,
            indent = centred and keepRight or PANEL_PAD, right = keepRight,
            align = centred and ui.AlignMode.CENTRE or nil,
            maxLines = font == style.name and Flow.TITLE_LINES or nil, -- (a speaker's name)
        })
    end
    -- Space left in place of a repeated speaker's name: a fraction of a line of body text. Before a new
    -- speaker's name (not the first line): a paragraph break, a blank line of body text, as well.
    local lineHeight = style.lineHeight
    local repeatGap = math.floor(lineHeight * REPEAT_SPEAKER_GAP)
    local speakerGap = gap + lineHeight
    local lastSpeaker = nil -- speaker of the line just shown, while lines keep coming from them
    -- The text as shown: with the game's colouring if it had any and the setting keeps it.
    local function shown(line)
        if values.gameColours and line.markup ~= nil then return line.markup end
        return TextClean.escape(line.text)
    end
    -- Returns the text label's top. text is ready to show (escaped, or the game's markup). nameText: the name as
    -- shown, when it's markup of its own (speakersMarkup).
    local function speech(speaker, text, nameColour, right, nameText)
        local textGap = gap
        if speaker ~= nil and speaker ~= "" and not noNames then
            if speaker == lastSpeaker then
                textGap = gap + repeatGap
            else
                add(nameText or TextClean.escape(speaker), style.name, nameColour, speakerGap, nil, centreNames)
                textGap = 0
            end
        end
        lastSpeaker = speaker ~= "" and speaker or nil
        local _, top = add(text, style.body, textColour, textGap, right)
        return top
    end
    local lines = conversation.lines
    -- The player's lines that only repeat the option just chosen (already shown as that option).
    local skip = {}
    for index, line in ipairs(lines) do
        local chosen = line.role == "choice" and line.chosen and line.options[line.chosen]
        local nextLine = lines[index + 1]
        if chosen and nextLine and nextLine.role == "player" and nextLine.text == chosen then skip[nextLine] = true end
    end
    -- Oldest line first, or newest first with "newest at the top".
    local newestFirst = values.newestOnTop
    for step = 1, #lines do
        local index = newestFirst and (#lines - step + 1) or step
        local line = lines[index]
        if skip[line] then
            -- already shown as the chosen option
        elseif line.role == "choice" then
            -- A question other than "Select an Option" is kept. The option picked is shown with its
            -- number as the player's line; the others are listed by the info icon after it.
            local chosen = line.chosen and line.options[line.chosen]
            -- Native +: picked, with nothing after it yet (it shows only the newest line): the options kept on their
            -- buttons, the picked one pressed, as the game's box shows them until the next box comes or it closes
            -- (the conversation over), never the picked line.
            local liveHere = flow == select(2, State.liveTarget())
            local held = chosen and style.nativeOptions and liveHere
            if held then chosen = nil end
            -- A generic prompt ("Choose an option:") only matters until an option is picked, and while
            -- the options are listed it's their heading instead (promptHeading). In the current dialogue's window
            -- (noNames) the question is its title instead.
            if line.text ~= "" and not GENERIC_PROMPTS[line.text] and not noNames then
                add(TextClean.escape(line.text), style.body, State.dimmed(textColour), gap)
                lastSpeaker = nil
            end
            if chosen then
                -- (clear of its "i")
                local top = speech(line.speaker, line.chosen .. ". " .. TextClean.escape(chosen), values.playerColour,
                    PANEL_PAD + INFO_SIZE + ICON_GAP)
                addOtherOptions(flow, line, top)
            else
                -- Left without choosing (or the pick wasn't seen): every option, one per line, under the
                -- player's name since they are things the player could have said, or under the generic
                -- prompt asking for them ("What would you like to say?").
                local name = promptHeading(line)
                    or line.speaker ~= nil and line.speaker ~= "" and line.speaker or playerNameIn(conversation)
                local firstGap = gap
                if name ~= "" and not noNames then
                    add(TextClean.escape(name), style.name, values.playerColour, speakerGap, nil, centreNames)
                    firstGap = 0
                end
                -- Still open in game with the game's box replaced: in the window where they're
                -- picked (liveTarget), in the options' colour, and the lines remembered so the game's
                -- buttons can be moved over them; elsewhere (the reader, with the current dialogue's own
                -- window on) dimmed like any other options.
                local open = OptionButtons.isOpen(line)
                local picked = held or (open and liveHere)
                local labels, textWidths = picked and {} or nil, picked and {} or nil
                -- Native +: on the game's option buttons (native_plus.lua), each clicked anywhere on it.
                local native = picked and style.nativeOptions
                -- (Native +: the number on its own, at the button's left end)
                local texts = {}
                for n, option in ipairs(line.options) do
                    texts[n] = native and TextClean.escape(option) or n .. ". " .. TextClean.escape(option)
                end
                local buttonWidth, buttonEnds = nil, nil
                if native then buttonWidth, buttonEnds = NativePlus.optionWidth(flow, texts, style.body) end
                local buttons, areas = native and {} or nil, native and {} or nil
                for n, text in ipairs(texts) do
                    local colour = picked and values.optionColour or State.dimmed(textColour)
                    if native then
                        local label, button, area = NativePlus.addOption(flow, n .. ".", text, style.body, colour,
                            buttonWidth, buttonEnds, n == 1 and firstGap or nil)
                        labels[n], buttons[n], areas[n], textWidths[n] = label, button, area, area.width
                    else
                        local label = add(text, style.body, colour, n == 1 and firstGap or 0, nil, false)
                        if labels then
                            labels[n] = label
                            -- As wide as its longest line, wrapped as the label wraps it.
                            textWidths[n] = Flow.WrappedWidth(text, style.body, label.width) + OPTION_HIT_PAD
                        end
                    end
                end
                if labels then
                    flow.liveOptions = { line = line, labels = labels, textWidths = textWidths,
                        body = style.body, bold = style.bold, buttons = buttons, areas = areas }
                end
                if held and buttons ~= nil and buttons[line.chosen] ~= nil then
                    NativePlus.setButton(buttons[line.chosen], "pressed", true)
                end
                lastSpeaker = nil
            end
        elseif line.role == "narration" then
            add(shown(line), style.body, State.dimmed(textColour), gap)
            lastSpeaker = nil
        else
            local names = DialogueTab.speakersMarkup(line)
            local nameColour = names and textColour
                or (line.role == "player" and values.playerColour or NameColours.npcColour(line.speaker))
            speech(line.speaker, shown(line), nameColour, nil, names)
        end
    end
end

-- The height of the part of a flow's page in view.
local function viewHeightOf(flow)
    return State.viewArea(flow.page).height
end

-- The one dialogue box's worth of the current dialogue's own window: line (the newest line of the dialogue in
-- progress) on flow, standing in for the game's box. The window is the box, so it has no frame, names (its title has
-- the speaker), icons or room above and below of its own; its see-through background only takes its clicks (the
-- game's continue button is laid under it). fill: at least as tall as the window's view. style: as addPanel's.
function DialogueTab.addBox(flow, line, style, fill)
    local conversation = { lines = { line } }
    local top = flow.y
    local x, y, width = PAD, flow.top + top, flow:Width()
    local background = flow:Rect(x, y, BARE_PANEL_COLOUR, false)
    -- The continue arrow (as addPanel's) at the window's right edge, past the room kept for a scrollbar, unless the
    -- lines are too tall for the window (a scrollbar shows there): then left of that.
    local arrow = ContinueArrow.wanted(flow, conversation, true) and ContinueArrow.add(flow, x, y) or nil
    addLines(flow, conversation, style, { noNames = true, standIn = true })
    local arrowEdge = x + width + SCROLLBAR_RESERVE + PAD
    if flow.top + flow.y + flow.bottom > viewHeightOf(flow) then arrowEdge = x + width end
    if fill then flow.y = math.max(flow.y, viewHeightOf(flow) - flow.top - flow.bottom) end
    local height = flow.y - top
    background:SetSize(width, height)
    background.clickthrough = false
    if arrow ~= nil then ContinueArrow.place(flow, arrow, y, height, arrowEdge, style.lineHeight, true) end
    flow.livePanel = { background = background, arrow = arrow }
end

-- A conversation's panel on the Dialogue tab, below the last. Returns the panel's bottom on the page.
-- style: the render's fonts (State.textStyle), with what every panel of the render shares: query (the
-- search, "" for none), lineHeight (a line of body text) and latest (latestActive()).
-- options: first (the first panel: no gap above it), inProgress (the conversation is still going, so it can't be
-- deleted yet), fill (the panel is at least as tall as the rest of the tab's view: the only one shown).
local function addPanel(flow, conversation, style, options)
    local values = Settings.values
    local inProgress = options.inProgress
    local locked = standsInForBox(conversation)
    local isOpen = locked or isExpanded(conversation, style.latest)
    local top = flow.y + (options.first and 0 or PANEL_GAP)
    local x, y = PAD, flow.top + top
    -- A separate panel's search glass at the right of its page's first row (flow.corner: its bottom and left
    -- edge on the page): a panel starting beside it is narrowed to end left of it, its text with it.
    local corner = flow.corner
    if corner ~= nil and y < corner.bottom then
        flow.narrow = math.max(0, x + flow:Width() - (corner.left - ICON_GAP))
    end
    local width = flow:Width()

    -- Standing in for the game's dialogue box (the dialogue in progress, picked here: standsInForBox): in
    -- the dialogue box's background (fully opaque, or the game's picture), as the custom dialogue box shows it.
    local panelColour, panelSprite = PANEL_COLOUR, nil
    local outerBackground = flow.background
    local standIn = false -- (its text in the current dialogue's colour too)
    if locked and flow == State.flows.dialogue then
        standIn = true
        panelColour, panelSprite = State.boxBackground()
        flow.background = panelColour -- (behind this panel's text, for its shadow; put back after)
    end
    local background = flow:Rect(x, y, panelColour, false)
    local picture = nil -- (stretched over the panel, under its border and text)
    if panelSprite ~= nil then
        picture = flow:Sprite(panelSprite, x, y, 0)
        picture.isTiling = false
    end
    local border = flow:Rect(x, y, PANEL_BORDER_COLOUR, true)

    flow.y = top + PANEL_PAD
    local iconsWidth = PANEL_PAD + ICON_SIZE * 2 + ICON_GAP * 2
    -- Continued from here (the game's box replaced: the game's continue button under it): the continue arrow, made
    -- before the text so it's drawn behind it, placed once the panel's height is known, by the panel's right edge.
    -- (The panel has no icons while it's continued here: no X while it's going on, no expand arrow while it can't be
    -- collapsed.)
    local arrow = isOpen and inProgress and ContinueArrow.wanted(flow, conversation, false)
        and ContinueArrow.add(flow, x, y) or nil
    if isOpen then
        -- Expanded, the lines name every speaker, so the panel starts straight with them; the
        -- first line leaves room for the icons.
        addLines(flow, conversation, style, { firstRight = iconsWidth, standIn = standIn })
    else
        local title, kind = conversationTitle(conversation)
        local query = style.query
        flow:Add(SearchText.highlight(TextClean.escape(title), query), {
            font = style.name, colour = titleColour(title, kind), indent = PANEL_PAD, right = iconsWidth,
            maxLines = Flow.TITLE_LINES,
        })
        flow:Add(SearchText.highlight(TextClean.escape(previewLine(conversation)), query), {
            font = style.body, colour = values.textColour, gap = 2, indent = PANEL_PAD, right = PANEL_PAD,
            maxLines = PREVIEW_LINES,
        })
    end
    flow.y = math.max(flow.y, top + PANEL_PAD + ICON_SIZE) + PANEL_PAD -- (never shorter than its icons)
    if options.fill then flow.y = math.max(flow.y, viewHeightOf(flow) - flow.top - flow.bottom) end
    local height = flow.y - top
    background:SetSize(width, height)
    if picture then picture:SetSize(width, height) end
    border:SetSize(width, height)
    if arrow ~= nil then ContinueArrow.place(flow, arrow, y, height, x + width, style.lineHeight, false) end
    -- Can't be collapsed: its options are picked here, or it stands in for the dialogue box. (Asked again by
    -- the mouse hooks, as that can change before the next render.)
    local function fixed() return singleConversation() or standsInForBox(conversation) end

    local deleteX = x + width - PANEL_PAD - ICON_SIZE
    local iconY = y + PANEL_PAD
    local hasDelete = SPRITES.delete ~= nil and not inProgress -- (an X: not while it can still go on)
    local arrowID = isOpen and SPRITES.expanded or SPRITES.collapsed
    -- (none on the dialogue in progress picked here: always expanded, standsInForBox)
    if arrowID and not fixed() then
        flow:Sprite(arrowID, deleteX - ICON_GAP - ICON_SIZE, iconY, ICON_SIZE)
    end

    -- The background takes the panel's clicks; labels and the arrow let them through.
    background.clickthrough = false
    if conversation == History.currentConversation() then
        flow.livePanel = { background = background, arrow = arrow }
    end
    -- No hover highlight while it can't be collapsed (while its options are picked here, the option
    -- under the mouse goes bold instead).
    background:Subscribe(ui.Hook.ONMOUSEOVER, function()
        if not fixed() then background.rgba = PANEL_HOVER_COLOUR end
    end)
    background:Subscribe(ui.Hook.ONMOUSELEAVE, function()
        if background.rgba ~= panelColour then background.rgba = panelColour end -- (only if the hover changed it)
    end)
    background:Subscribe(ui.Hook.ONCLICK, function(_, clickX, clickY)
        -- A press on the X can reach the background too; that one is the X's (a panel without an X takes it).
        local deleteLeft = width - PANEL_PAD - ICON_SIZE
        local onDelete = clickX >= deleteLeft - 2 and clickX <= deleteLeft + ICON_SIZE + 2
        if hasDelete and onDelete and clickY <= PANEL_PAD + ICON_SIZE + 2 then
            return
        end
        if fixed() then return end
        manuallyOpen[conversation] = not isOpen
        State.renderSoon("dialogue")
    end)

    if hasDelete then
        local delete = flow:Sprite(SPRITES.delete, deleteX, iconY, ICON_SIZE)
        delete.clickthrough = false
        if SPRITES.deleteHover then WindowStyle.hoverSprite(delete, SPRITES.delete, SPRITES.deleteHover) end
        delete:Subscribe(ui.Hook.ONCLICK, function()
            if conversation.onDelete then conversation.onDelete() else History.removeConversation(conversation) end
            manuallyOpen[conversation] = nil
            State.renderSoon("dialogue")
            return false
        end)
    end
    flow.background = outerBackground
    flow.narrow = 0
    flow.panels[#flow.panels + 1] = { conversation = conversation, top = y, bottom = y + height }
    return flow.top + top + height
end

-- Where new dialogue appears: at the bottom (newest conversations below older ones), or at the top
-- with "newest at the top". The view sticks to that end: if it was there, it stays there as new
-- lines come in; scrolled away to read, it is left alone. It starts there when the window opens.
-- Each flow keeps flow.follow = { toBottom }: a scroll to the new end still to be done (Flow:ApplyFollow).


-- Whether the view is at the end where new things appear (the top with "newest at the top").
local function atNewestEnd(atTop, atBottom)
    if Settings.values.newestOnTop then return atTop end
    return atBottom
end

-- The flow made to follow that end on the next frame.
local function followEnd(flow)
    flow.follow = { toBottom = not Settings.values.newestOnTop }
end

-- The panel shown on an empty Dialogue tab: like a conversation, but its X closes it for good
-- (Settings: welcomeDismissed). Open to start with.
local WELCOME = {
    title = "Read Later",
    lines = { { role = "narration",
        text = "Nothing here yet. Talk to someone in game and the conversation will be saved here." } },
    onDelete = function() Settings.set("welcomeDismissed", true) end,
}
manuallyOpen[WELCOME] = true

-- Where the Dialogue tab is being read, kept as the reader rebuilds: at the end where new things appear
-- (stick: it follows them), or else the conversation panel at the top of the view and how far down from
-- the view's top it starts (offset, negative if it starts above it), so new conversations above it
-- don't push the text being read away. Panels are known by their saved id (the same across a reload of
-- the history, unlike the tables). savedView keeps it while the window is made again
-- (logout, world hop, a change of the game's dialogue style), for the next one.

local function panelKey(conversation)
    return conversation.id or conversation
end

local function captureView(flow)
    if atNewestEnd(Flow.scrollState(flow.page)) then return { stick = true } end
    local scrollY = flow.page._scroll.scrollY
    for _, panel in ipairs(flow.panels) do
        if panel.bottom > scrollY then
            return { key = panelKey(panel.conversation), offset = panel.top - scrollY, scrollY = scrollY }
        end
    end
    return { scrollY = scrollY }
end

-- After a rebuild: the view back where it was being read (captureView), or at the new end.
local function restoreView(flow, view)
    if view.stick then
        followEnd(flow)
        return
    end
    local position = view.scrollY
    if view.key ~= nil then
        for _, panel in ipairs(flow.panels) do
            if panelKey(panel.conversation) == view.key then
                position = panel.top - view.offset
                break
            end
        end
    end
    flow.follow = position ~= nil and { position = math.max(0, math.floor(position)) } or nil
end

-- What a conversation is searched by: its title (the panel's header: who it was with, or "Game message"...),
-- every speaker's name, line and option.
local function conversationTexts(conversation)
    local texts = { (conversationTitle(conversation)) }
    for _, line in ipairs(conversation.lines) do
        texts[#texts + 1] = line.speaker
        texts[#texts + 1] = line.text
        for _, option in ipairs(line.options or {}) do texts[#texts + 1] = option end
    end
    return texts
end

-- Panels kept from one render to the next. Rebuilding every panel for each new line was most of the cost of a
-- render, so a panel whose look can't have changed is moved to its new place instead. Its key holds everything
-- it's drawn from: the conversation and how often it has changed (History.revision), whether it's expanded,
-- the search, the width and fonts, and State.renderGeneration (bumped by any setting that changes how things
-- look). Nil (always made again): the first panel (the search glass's row can narrow it), and anything live
-- (the dialogue going on, its options or continue arrow, a chatbox scene, a panel standing in for the box).
local function keepKey(flow, conversation, position, style, inProgress, fill)
    -- (the first panel starts with no gap above it; one starting beside the search glass is narrowed to clear it)
    local besideGlass = flow.corner ~= nil and flow.top + flow.y + PANEL_GAP < flow.corner.bottom
    if position == 1 or besideGlass or inProgress or fill or conversation.id == nil then return nil end
    return table.concat({ tostring(conversation), History.revision(conversation),
        tostring(isExpanded(conversation, style.latest)), style.query, flow:Width(), flow.top,
        style.body.id, style.bold.id, style.name.id, State.renderGeneration }, "\0")
end

-- The last render's panels that can be kept (key -> panel, its components with it); everything else of it
-- destroyed, and the flow started over (Flow:Clear, sparing the kept panels' components).
local function takeKeptPanels(flow)
    local kept, keep = {}, {}
    for _, panel in ipairs(flow.panels) do
        if panel.key ~= nil then
            kept[panel.key] = panel
            for _, component in ipairs(panel.components) do keep[component] = true end
        end
    end
    flow:Clear(keep)
    return kept
end

-- A kept panel moved to where the next panel goes, as addPanel would have placed it (PANEL_GAP below the last).
local function placeKeptPanel(flow, panel)
    local top = flow.y + PANEL_GAP
    local height = panel.bottom - panel.top
    flow:Move(panel.components, flow.top + top - panel.top)
    for _, component in ipairs(panel.components) do flow.components[#flow.components + 1] = component end
    panel.top, panel.bottom = flow.top + top, flow.top + top + height
    flow.panels[#flow.panels + 1] = panel
    flow.y = top + height
end

-- (only with its flow made: Reader.tick checks)
local function renderDialogue()
    local values = Settings.values
    local flow = State.flows.dialogue
    local newestOnTop = values.newestOnTop
    -- Where it's being read: the view it was given (the last window's, when it's just been made again), or the view
    -- now.
    local carried = flow.view ~= nil
    local view = flow.view or captureView(flow)
    local scrollY = flow.page._scroll.scrollY
    flow.view = nil
    -- (before the components it changed are destroyed; one in another window is left alone)
    PassThrough.beforeRender(flow)

    -- Which conversations are shown.
    local conversations = History.conversations
    local shown = {}
    local query = SearchText.plain(State.search.dialogue)
    local searching, found = query ~= "", 0
    local style = State.textStyle()
    style.query, style.latest = query, latestActive()
    -- Nothing saved yet: a panel saying so, until its X closes it for good.
    if #conversations == 0 and not values.welcomeDismissed and not searching then shown[1] = WELCOME end
    local going = Capture.inConversation() and History.currentConversation() or nil
    local goingShown = false
    for step = 1, #conversations do
        local index = newestOnTop and (#conversations - step + 1) or step
        local conversation = conversations[index]
        -- Searching: only the conversations with a matching line, kinds not normally shown included. The one
        -- standing in for the game's box (the game's box replaced) is never filtered away, searching or not
        -- (a game message or narration under "Shown on the Dialogue tab" too): the game's box is under it, so
        -- hidden, the player couldn't see or continue it. Filtered as usual once its dialogue is over.
        local show
        if searching then
            local match = SearchText.entryMatches(conversation, query, conversationTexts)
            if match then found = found + 1 end
            show = match or standsInForBox(conversation)
        else
            show = standsInForBox(conversation)
                or (not hiddenKind(select(2, conversationTitle(conversation))) and not hiddenChat(conversation))
        end
        if show and conversation == going then
            goingShown = true
        elseif show then
            shown[#shown + 1] = conversation
        end
    end
    -- The dialogue going on always at the newest end (the bottom, or the top with "newest at the top"): a game
    -- message or chatbox scene meanwhile gets a panel of its own, added after it, which would push it up.
    if goingShown then table.insert(shown, newestOnTop and 1 or #shown + 1, going) end
    -- One conversation at a time ("old conversations to keep" at 0): it fills the tab.
    local fill = singleConversation() and #shown == 1

    flow.liveOptions, flow.livePanel = nil, nil
    local kept = takeKeptPanels(flow)
    style.lineHeight = Flow.Measure("A", style.body, flow:Width())
    if flow.placeSearch then
        local oldTop = flow.top
        flow.top, flow.corner = flow.placeSearch(PAD + flow:Width())
        -- The search's row opened or closed: the scroll position kept, not the conversations' place on
        -- screen, which would scroll the row (and the box just opened) out of view.
        if flow.top ~= oldTop and not carried then view = { scrollY = scrollY } end
    end
    if searching and found == 0 then State.noMatches(flow, State.search.dialogue, "conversations") end
    for position, conversation in ipairs(shown) do
        local inProgress = conversation == going or isLiveChat(conversation)
        local key = keepKey(flow, conversation, position, style, inProgress, fill)
        local panel = key and kept[key]
        if panel ~= nil then
            kept[key] = nil
            placeKeptPanel(flow, panel)
        else
            local first = #flow.components + 1
            addPanel(flow, conversation, style, { first = position == 1, inProgress = inProgress, fill = fill })
            local made = flow.panels[#flow.panels]
            made.key, made.components = key, table.move(flow.components, first, #flow.components, 1, {})
        end
    end
    for _, panel in pairs(kept) do -- (panels no longer shown, or changed: made again above)
        for index = #panel.components, 1, -1 do panel.components[index]:Destroy() end
    end
    flow:Finish()
    restoreView(flow, view)
    flow:FollowNow()
end

-- The Dialogue tab built on page (a tab in the reader, or its own panel). search: the panel's search, placed with the
-- conversations (SearchBar.placeDialogue); nil in the reader, whose search is in its tab row.
function DialogueTab.build(page, search)
    local flow = Flow.new(page, State.PAD, true)
    State.flows.dialogue = flow
    if search ~= nil then
        search.place = function()
            if search.right then SearchBar.placeDialogue(search, search.right) end -- (once drawn)
        end
        flow.placeSearch = function(right) return SearchBar.placeDialogue(search, right) end
    end
    -- Its first render back where the last window was being read, if it was made again; else at the newest end.
    -- (flow.view: the view its next render is given, in place of where it's scrolled to then.)
    flow.view, State.savedView = State.savedView or { stick = true }, nil
end

-- The tab's page gone: where it was being read kept for the next (State.savedView; the view it was given, if it was
-- never drawn), and its flashes forgotten.
function DialogueTab.forget()
    local flow = State.flows.dialogue
    if flow ~= nil then State.savedView = flow.view or captureView(flow) end -- (none if its build failed part way)
    State.flows.dialogue = nil
    DialogueFlash.forget()
end

-- Its own panel turned off: the game's buttons laid under its lines, and its components let clicks through, put
-- back. (The windows made again do that first themselves: Reader.rebuild.)
DialogueTab.panelClosed = PassThrough.release

-- The tab chosen: drawn, at the newest end if it was chosen while it flashed for the dialogue waiting there.
function DialogueTab.shown()
    if DialogueFlash.tabFlashing() then State.flows.dialogue.view = { stick = true } end
    State.pending.dialogue = true
end

-- Its next render at the end where the newest things are (a setting moved them: Reader.settingsChanged).
function DialogueTab.showNewest()
    local flow = State.flows.dialogue
    if flow ~= nil then flow.view = { stick = true } end
end

DialogueTab.playerNameIn = playerNameIn
DialogueTab.lineKind = lineKind
DialogueTab.KIND_TITLES = KIND_TITLES
DialogueTab.render = renderDialogue
DialogueTab.singleConversation = singleConversation

return DialogueTab
