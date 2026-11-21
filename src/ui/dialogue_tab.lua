-- The Dialogue tab: the conversations as panels of lines, kept where they're being read as they change,
-- searched; and what draws the eye to the dialogue waiting to be continued out of sight.

local GamePlayer = require("src/game/player")
local History = require("src/data/history")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local State = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local PassThrough = require("src/ui/pass_through")
local NativePlus = require("src/ui/native_plus")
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
    return conversation == Reader.chatConversation()
end

-- The conversation shown expanded on its own: the latest of the dialogue in progress (or last
-- finished) and the latest chatbox scene, so starting either collapses the other. (Conversations are numbered in
-- the order they were started: History's ids.)
local function latestActive()
    local dialogue = History.currentConversation()
    local chat = Reader.lastChatConversation()
    if dialogue == nil or chat == nil then return dialogue or chat end
    return chat.id > dialogue.id and chat or dialogue
end

-- The game's box replaced, without the current dialogue's own window (the box is under that
-- then): the dialogue in progress from the game's dialogue boxes stands in for the box, as its options
-- are picked and it's continued here. Such a conversation stays expanded and can't be collapsed (a chatbox
-- scene can), or its options would vanish from under the game's buttons. (An options box open in game keeps the
-- conversation in progress.)
local function standsInForBox(conversation)
    return OptionButtons.enabled and not State.activeWindowOn() and conversation == History.currentConversation()
        and Reader.conversationInProgress()
end

-- "Old conversations to keep" at 0: each conversation goes once it ends, so only one is ever shown.
-- It fills the Dialogue tab and is always expanded (no arrow, no collapsing).
local function singleConversation()
    return Settings.values.conversationsKept == 0
end

-- locked: standsInForBox(conversation); latest: latestActive().
local function isExpanded(conversation, locked, latest)
    if singleConversation() or locked then return true end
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
    -- (left of the room kept for the continue arrow, if any)
    local x = PAD + flow:Width() - math.max(PANEL_PAD, flow.rightReserve or 0) - INFO_SIZE
    local icon = flow:Sprite(SPRITES.info, x, labelY + 2, INFO_SIZE)
    flow:Tooltip(icon, table.concat(others, "<br>"))
    if SPRITES.infoHover then
        icon:Subscribe(ui.Hook.ONMOUSEOVER, "read_later_info", function() icon.spriteID = SPRITES.infoHover end)
        icon:Subscribe(ui.Hook.ONMOUSELEAVE, "read_later_info", function() icon.spriteID = SPRITES.info end)
    end
end

-- Option list titles that say nothing about the options.
local GENERIC_PROMPTS = { ["Choose an option:"] = true, ["Select an Option"] = true, ["Select an option"] = true,
    ["Choose an option . . ."] = true, ["What would you like to say?"] = true, ["What would you like to say"] = true }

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

-- The first NPC to speak; with no NPC, the player if they spoke, else "Narration" for
-- speakerless text from a dialogue box or "Game message" for message and item boxes and lone
-- prompts (a teleport's Yes/No).
-- Also returns true if the title is the player's name.
local function conversationTitle(conversation)
    if conversation.title ~= nil then return conversation.title, false end
    local narration, subtitles = false, false
    for _, line in ipairs(conversation.lines) do
        if line.role == "player" then
            local name = playerNameIn(conversation)
            if name ~= "" then return name, true end
        elseif line.role == "narration" and line.source == "dialogue" then
            narration = true
        elseif line.source == "subtitle" then
            subtitles = true
        end
    end
    if subtitles then return "Cutscene", false end -- (a cutscene's subtitles, nobody named)
    return narration and "Narration" or "Game message", false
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
        local colour = named.player and values.playerColour or State.npcColour(named.name)
        parts[#parts + 1] = ("<col=%06x>%s</col>"):format(colour >> 8, TextClean.escape(named.name))
        from = at + #named.name
    end
    parts[#parts + 1] = TextClean.escape(line.speaker:sub(from))
    return table.concat(parts)
end

local SHOWN_TITLES = { ["Game message"] = "showMessages", ["Narration"] = "showNarration" }

-- Whether a conversation with this title is hidden because its kind isn't shown on the Dialogue tab (Settings
-- showMessages, showNarration; still found by searching).
local function hiddenKind(title)
    local setting = SHOWN_TITLES[title]
    return setting ~= nil and Settings.values[setting] == false
end

-- isPlayer: the title is the player's name (a conversation with no NPC in it).
local function titleColour(title, isPlayer)
    if isPlayer then return Settings.values.playerColour end
    if title == "Cutscene" or SHOWN_TITLES[title] ~= nil then return Settings.values.messageColour end
    return State.npcColour(title) -- an NPC's name
end

-- A chatbox scene (its lines read from the chatbox), hidden with "Chatbox dialogue" unticked under
-- "Shown on the Dialogue tab".
local function hiddenChat(conversation)
    return not Settings.values.showChatbox and conversation.lines[1].source == "chat"
end

-- firstRight: space kept free on the right of the first label (for the panel's icons).
-- noNames: no speaker's name above the lines (the current dialogue's window has it as its title).
-- standIn: the lines stand in for the game's dialogue box (the current dialogue's own window, or the dialogue
-- in progress picked in the reader): in the current dialogue's text colour, as the game's box has it.
local function addLines(flow, conversation, style, firstRight, noNames, standIn)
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
        text = State.highlight(text, query)
        added = added + 1
        local keepRight = math.max(added == 1 and firstRight or PANEL_PAD, right or 0, flow.rightReserve or 0)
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
                -- (clear of its "i", which goes left of the room kept for the continue arrow)
                local top = speech(line.speaker, line.chosen .. ". " .. TextClean.escape(chosen), values.playerColour,
                    math.max(PANEL_PAD, flow.rightReserve or 0) + INFO_SIZE + ICON_GAP)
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
                    NativePlus.pressOption(buttons[line.chosen], true)
                end
                lastSpeaker = nil
            end
        elseif line.role == "narration" then
            add(shown(line), style.body, State.dimmed(textColour), gap)
            lastSpeaker = nil
        else
            local names = DialogueTab.speakersMarkup(line)
            local nameColour = names and textColour
                or (line.role == "player" and values.playerColour or State.npcColour(line.speaker))
            speech(line.speaker, shown(line), nameColour, nil, names)
        end
    end
end

-- The height of the part of a flow's page in view.
local function viewHeightOf(flow)
    return State.viewArea(flow.page).height
end

-- inProgress: the conversation is still going, so it can't be deleted yet.
-- Returns the panel's bottom on the page.
-- fill: the panel is at least as tall as the rest of the tab's view (the only one shown).
-- bare: the current dialogue's own window: always expanded, no arrow or X, no border, never
-- collapses, and no names (its title has the speaker).
-- style: the render's fonts (State.textStyle), with what every panel of the render shares: query (the
-- search, "" for none), lineHeight (a line of body text) and latest (latestActive()).
local function addPanel(flow, conversation, first, style, inProgress, fill, bare)
    local values = Settings.values
    local locked = not bare and standsInForBox(conversation)
    local isOpen = bare or isExpanded(conversation, locked, style.latest)
    local top = flow.y + (first and 0 or PANEL_GAP)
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
    -- In the custom dialogue box (bare) the window is the box: the panel has no fill of its own over its background
    -- (only its clicks: the game's continue button is laid under it).
    local panelColour, panelSprite = bare and BARE_PANEL_COLOUR or PANEL_COLOUR, nil
    local outerBackground = flow.background
    local standIn = bare -- (its text in the current dialogue's colour too)
    if locked and flow == State.dialogueFlow then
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
    local border = not bare and flow:Rect(x, y, PANEL_BORDER_COLOUR, true) or nil

    flow.y = top + PANEL_PAD
    local iconsWidth = bare and PANEL_PAD or PANEL_PAD + ICON_SIZE * 2 + ICON_GAP * 2
    -- Continued from here (the game's box replaced: the game's continue button under it): a continue
    -- arrow (">") while the game shows a box to continue, ARROW_LINES lines of text tall, ARROW_RATIO as
    -- wide, ARROW_SPACE from the panel's bottom (its top with "newest at the top"; centred in the current
    -- dialogue's own window); in a panel shorter than that, as tall as the panel leaves with ARROW_SPACE
    -- above and below it. Its point ARROW_GAP in from the box's right edge (the window's, past the room
    -- kept for a scrollbar, for the current dialogue's window, unless a scrollbar shows there; the panel's
    -- in the reader). The lines keep clear of it at its widest. (The panel has no icons while it's
    -- continued here: no X while it's going on, no expand arrow while it can't be collapsed.)
    -- (none in Native +, which shows the game's own continue button: native_plus.lua)
    local continueArrow = isOpen and inProgress and OptionButtons.enabled and not values.hideContinueArrow
        and not (bare and Settings.nativePlus()) and OptionButtons.continueShowing()
        and flow == select(2, State.liveTarget()) and (bare or conversation == History.currentConversation())
    local chevron = nil -- (drawn below, once the panel's height is known)
    local ARROW_RATIO, ARROW_GAP = Flow.ARROW.ratio, Flow.ARROW.gap
    local ARROW_LINES, ARROW_SPACE = Flow.ARROW.lines, Flow.ARROW.space
    local arrowEdge = bare and x + width + SCROLLBAR_RESERVE + PAD or x + width
    local arrowMost = math.floor(style.lineHeight * ARROW_LINES)
    if isOpen then
        -- Expanded, the lines name every speaker, so the panel starts straight with them; the
        -- first line leaves room for the icons.
        -- (the room kept free on the right: as far as the arrow at its widest comes into the panel, and a gap)
        local function reserve()
            return math.max(0, x + width - (arrowEdge - ARROW_GAP - Flow.arrowWidth(arrowMost))) + PANEL_PAD
        end
        local mark, startY = #flow.components, flow.y
        if continueArrow then flow.rightReserve = reserve() end
        addLines(flow, conversation, style, iconsWidth, bare, standIn)
        -- In the current dialogue's window, the arrow goes in the room kept for a scrollbar, unless the lines
        -- are too tall for the window (a scrollbar shows there): then laid out again with it left of that.
        if continueArrow and bare and flow.top + flow.y + PANEL_PAD + PAD > viewHeightOf(flow) then
            arrowEdge = x + width
            for index = #flow.components, mark + 1, -1 do
                flow.components[index]:Destroy()
                flow.components[index] = nil
            end
            flow.y, flow.liveOptions = startY, nil
            flow.rightReserve = reserve()
            addLines(flow, conversation, style, iconsWidth, bare, standIn)
        end
        flow.rightReserve = nil
    else
        local title, isPlayer = conversationTitle(conversation)
        local query = style.query
        flow:Add(State.highlight(TextClean.escape(title), query), {
            font = style.name, colour = titleColour(title, isPlayer), indent = PANEL_PAD, right = iconsWidth,
            maxLines = Flow.TITLE_LINES,
        })
        flow:Add(State.highlight(TextClean.escape(previewLine(conversation)), query), {
            font = style.body, colour = values.textColour, gap = 2, indent = PANEL_PAD, right = PANEL_PAD,
            maxLines = PREVIEW_LINES,
        })
    end
    flow.y = math.max(flow.y, top + PANEL_PAD + ICON_SIZE) + PANEL_PAD -- never shorter than the icons
    if fill then flow.y = math.max(flow.y, viewHeightOf(flow) - flow.top - PAD) end
    local height = flow.y - top
    background:SetSize(width, height)
    if picture then picture:SetSize(width, height) end
    if border then border:SetSize(width, height) end
    -- The continue arrow (see above).
    if continueArrow then
        local roomTop, roomBottom = y + ARROW_SPACE, y + height - ARROW_SPACE
        local arrowTall = math.max(8, math.min(arrowMost, roomBottom - roomTop))
        local arrowWidth = Flow.arrowWidth(arrowTall)
        local arrowY = values.newestOnTop and roomTop or roomBottom - arrowTall
        if bare then arrowY = math.floor(y + (height - arrowTall) / 2) end -- (the current dialogue's window: centred)
        chevron = flow:Chevron(arrowEdge - ARROW_GAP - arrowWidth, arrowY, arrowWidth, arrowTall)
    end
    -- Can't be collapsed: its options are picked here, or it stands in for the dialogue box. (Asked again by
    -- the mouse hooks, as that can change before the next render.)
    local fixed = function() return bare or singleConversation() or standsInForBox(conversation) end
    local fixedNow = fixed()

    local deleteX = x + width - PANEL_PAD - ICON_SIZE
    local iconY = y + PANEL_PAD
    local hasDelete = SPRITES.delete ~= nil and not inProgress and not bare -- (an X: not while it can still go on)
    local arrowID = isOpen and SPRITES.expanded or SPRITES.collapsed
    -- (none on the dialogue in progress picked here: always expanded, standsInForBox)
    if arrowID and not fixedNow then
        flow:Sprite(arrowID, deleteX - ICON_GAP - ICON_SIZE, iconY, ICON_SIZE)
    end

    -- The background takes the panel's clicks; labels and the arrow let them through.
    background.clickthrough = false
    if bare or conversation == History.currentConversation() then
        flow.livePanel = { background = background, arrow = chevron }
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
        if SPRITES.deleteHover then
            delete:Subscribe(ui.Hook.ONMOUSEOVER, function() delete.spriteID = SPRITES.deleteHover end)
            delete:Subscribe(ui.Hook.ONMOUSELEAVE, function() delete.spriteID = SPRITES.delete end)
        end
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

-- Sticks a flow to the end where new things appear if the view was there (atTop/atBottom, read
-- before the rebuild) or `first`. Done on the next frame, once the scroll area has taken the
-- new content height.
local function followNewest(flow, atTop, atBottom, first)
    if first or atNewestEnd(atTop, atBottom) then followEnd(flow) else flow.follow = nil end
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
        tostring(isExpanded(conversation, false, style.latest)), style.query, flow:Width(), flow.top,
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
    local flow = State.dialogueFlow
    local newestOnTop = values.newestOnTop
    -- Where it's being read: from the last window's (when it's just been made again), or the view now.
    local carried = State.pendingView ~= nil
    local view = State.pendingView or captureView(flow)
    local scrollY = flow.page._scroll.scrollY
    State.pendingView = nil
    -- (before the components it changed are destroyed; one in another window is left alone)
    if State.passThrough ~= nil and State.passThrough.flow == flow then PassThrough.stopPassThrough() end

    -- Which conversations are shown.
    local conversations = History.conversations
    local shown = {}
    local query = State.searchText(State.search.dialogue)
    local searching, found = query ~= "", 0
    local style = State.textStyle()
    style.query, style.latest = query, latestActive()
    -- Nothing saved yet: a panel saying so, until its X closes it for good.
    if #conversations == 0 and not values.welcomeDismissed and not searching then shown[1] = WELCOME end
    local going = Reader.conversationInProgress() and History.currentConversation() or nil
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
            local match = State.entryMatches(conversation, query, conversationTexts)
            if match then found = found + 1 end
            show = match or standsInForBox(conversation)
        else
            show = standsInForBox(conversation)
                or (not hiddenKind((conversationTitle(conversation))) and not hiddenChat(conversation))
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
            addPanel(flow, conversation, position == 1, style, inProgress, fill)
            local made = flow.panels[#flow.panels]
            made.key, made.components = key, table.move(flow.components, first, #flow.components, 1, {})
        end
    end
    for _, panel in pairs(kept) do -- (panels no longer shown, or changed: made again above)
        for index = #panel.components, 1, -1 do panel.components[index]:Destroy() end
    end
    flow:Finish()
    restoreView(flow, view)
end


-- The separate Dialogue panel's frame (and its header, shown while unlocked) flashes too (tinted gold, in
-- turn) while the dialogue waiting in it is scrolled out of view (own: that panel then, else nil), until
-- the mouse goes over the panel or it's clicked: noticed, they stop, and don't start again until the
-- dialogue's been in view or the box has gone. A see-through layer of ours over the panel notices that
-- (hooks run on see-through layers; clicks still go through it to what's under it). windowFlash: { window,
-- saved = { part -> rgba }, time, on, noticed, overlay }.
local windowFlash = {}

-- A tab drawn as the one shown, flashing (its three parts).
local CURRENT_TAB_SPRITES = { left = id.Sprite.RS3_PARENT_TAB_CURRENT_LEFT,
    middle = id.Sprite.RS3_PARENT_TAB_CURRENT_TILE, right = id.Sprite.RS3_PARENT_TAB_CURRENT_RIGHT }
local FLASH_EVERY, FLASH_COLOUR = 0.5, 0xFAD794FF
-- (the NIS panel's: its frame's sprites are its surface's, its header's its own)
local FLASH_PARTS = { "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft", "bottomRight",
    "headerLeft", "headerRight", "headerTop", "headerFill" }

-- The flashing window's frame back to its own colours and the overlay gone.
local function stopWindowFlash()
    for part, colour in pairs(windowFlash.saved) do part.rgba = colour end
    windowFlash.overlay:Destroy()
end

local function tickWindowFlash(dt, own)
    local window = own and own.window or nil
    if window == nil then windowFlash.noticed = nil end -- (the dialogue seen, or the box gone: may flash again)
    local wanted = window ~= nil and not windowFlash.noticed
    if windowFlash.window ~= nil and (not wanted or windowFlash.window ~= window) then
        stopWindowFlash()
        windowFlash.window, windowFlash.saved, windowFlash.overlay, windowFlash.on = nil, nil, nil, false
    end
    if not wanted then return end
    if windowFlash.window == nil then
        windowFlash.window, windowFlash.saved, windowFlash.time, windowFlash.on = window, {}, 0, false
        for _, name in ipairs(FLASH_PARTS) do
            local part = window.surface[name] or window[name]
            if part ~= nil then windowFlash.saved[part] = part.rgba end
        end
        local overlay = State.PrettyUI.NewComponent(ui.Layer, window.root)
        overlay:SetPos(0, 0)
        overlay:SetSize(0, 0, 1.0, 1.0)
        overlay.clickthrough = true
        local function noticed()
            windowFlash.noticed = true
            return false
        end
        for _, hook in ipairs({ ui.Hook.ONMOUSEOVER, ui.Hook.ONMOUSEREPEAT, ui.Hook.ONCLICK }) do
            overlay:Subscribe(hook, noticed)
        end
        State.bindWheel(overlay, State.dialogueFlow.page) -- (only the arrow's flash, which needs the flow, gets here)
        windowFlash.overlay = overlay
    end
    windowFlash.overlay:MoveToFront()
    windowFlash.time = windowFlash.time + dt
    local on = math.floor(windowFlash.time / FLASH_EVERY) % 2 == 0
    if on == windowFlash.on then return end
    windowFlash.on = on
    for part, colour in pairs(windowFlash.saved) do part.rgba = on and FLASH_COLOUR or colour end
end

-- Puts a flashing thing (a tab, or a scrollbar arrow) back to its own look.
local function unflash(flash)
    if flash.catcher ~= nil then flash.catcher:Destroy() end
    flash.catcher = nil
    local was, colour = flash.thing, flash.colour
    if flash.kind == "tab" then
        was.label.rgba = colour
        State.tabs:_UpdateTab(was)
    else
        was.rgba = colour
    end
    flash.thing, flash.on = nil, false
end

-- Every frame: while the dialogue in progress is picked in the reader's Dialogue tab (or the separate
-- dialogue window) and waits on the game's box, but can't be seen, what leads to it flashes, twice a
-- second: the Dialogue tab (the chosen tab's look, its name in gold) with another tab chosen; the
-- scrollbar's arrow towards it (tinted gold) with its panel scrolled out of view.
-- flash: { thing, kind ("tab" or "arrow"), time, on, colour, catcher }.
local flash = {}

function Reader.tickDialogueFlash(dt)
    -- (no box up and nothing flashing, nor noticed to be forgotten: nothing to do)
    if Reader.boxOnScreen() == nil and flash.thing == nil and windowFlash.window == nil
        and windowFlash.noticed == nil then
        return
    end
    local thing, kind = nil, nil
    local target, own = Reader.targetKey(), State.separate.dialogue
    local open = State.wantOpen
        and ((target == "reader" and not State.readerClosed)
            or (target == "separate:dialogue" and State.separateShown("dialogue")))
    if open and OptionButtons.enabled and State.dialogueFlow ~= nil and Reader.boxOnScreen() ~= nil then
        if target == "reader" and State.openTabKey ~= "dialogue" then
            local index = State.dialogueTabIndex()
            if index ~= nil then thing, kind = State.tabs:GetTab(index), "tab" end
        else
            local livePanel = State.dialogueFlow.livePanel
            if livePanel ~= nil then -- (else nothing waiting in it)
                local scroll, panel = State.dialogueFlow.page._scroll, livePanel.background
                local top, bottom = scroll.scrollY, scroll.scrollY + scroll.height
                local shown = math.min(bottom, panel.y + panel.height) - math.max(top, panel.y)
                if shown < math.min(panel.height, 20) then
                    thing, kind = panel.y < top and scroll.upArrow or scroll.downArrow, "arrow"
                end
            end
        end
    end
    -- (the separate dialogue window's frame too, while its dialogue is scrolled out of view)
    tickWindowFlash(dt, kind == "arrow" and target == "separate:dialogue" and own or nil)
    -- (stopped, or something else flashing now: the one flashing back to its own look)
    if flash.thing ~= nil and flash.thing ~= thing then unflash(flash) end
    if thing == nil then return end
    if flash.thing == nil then
        flash.thing, flash.kind, flash.time, flash.on = thing, kind, 0, false
        flash.colour = kind == "tab" and thing.label.rgba or thing.rgba
        -- A flashing arrow clicked: scrolled straight to the waiting dialogue's panel (all of it in view, from
        -- the side it was on), not by PrettyUI's step.
        -- Workaround: extra listeners on PrettyUI's arrow don't fire; so a layer of our own over the arrow
        -- takes the click (kept over it as it moves; gone with the flash).
        if kind == "arrow" then
            local up = thing == State.dialogueFlow.page._scroll.upArrow
            local catcher = State.PrettyUI.NewComponent(ui.Layer, thing.parent)
            catcher.clickthrough = false
            State.bindWheel(catcher, State.dialogueFlow.page)
            catcher:Subscribe(ui.Hook.ONCLICK, function()
                -- (a render since the flash started may have left nothing waiting)
                local live = State.dialogueFlow.livePanel
                if live == nil then return false end
                local scroll, panel = State.dialogueFlow.page._scroll, live.background
                local position = up and panel.y or panel.y + panel.height - scroll.height
                State.dialogueFlow.follow = { position = math.max(0, math.floor(position)) }
                return false
            end)
            flash.catcher = catcher
        end
    end
    if flash.catcher ~= nil then
        local catcher = flash.catcher
        if catcher.x ~= thing.x or catcher.y ~= thing.y then catcher:SetPos(thing.x, thing.y) end
        if catcher.width ~= thing.width or catcher.height ~= thing.height then
            catcher:SetSize(thing.width, thing.height)
        end
        catcher:MoveToFront()
    end
    flash.time = flash.time + dt
    local on = math.floor(flash.time / FLASH_EVERY) % 2 == 0
    if on == flash.on then return end
    flash.on = on
    if kind == "arrow" then
        thing.rgba = on and FLASH_COLOUR or flash.colour
    elseif on then
        for part, sprite in pairs(CURRENT_TAB_SPRITES) do thing[part].spriteID = sprite end
        thing.label.rgba, thing.label.alpha = FLASH_COLOUR, 1
    else
        thing.label.rgba = flash.colour
        State.tabs:_UpdateTab(thing)
    end
end

-- Whether the Dialogue tab is flashing (for the dialogue waiting in it).
function DialogueTab.tabFlashing()
    return flash.thing ~= nil and flash.kind == "tab"
end

-- The windows destroyed: the flashes forgotten (their catcher and overlay went with the windows).
-- The separate panel's frame put back to its own colours and its overlay gone: they're on the panel, which
-- outlives its page (the page is let go when the panel is turned off from its ribbon button). The rest was on
-- the page, gone with it.
function DialogueTab.forgetFlashes()
    if windowFlash.window ~= nil and windowFlash.window.root ~= nil then stopWindowFlash() end
    flash, windowFlash = {}, {}
end

DialogueTab.addPanel = addPanel
DialogueTab.captureView = captureView
DialogueTab.followNewest = followNewest
DialogueTab.playerNameIn = playerNameIn
DialogueTab.promptHeading = promptHeading
DialogueTab.renderDialogue = renderDialogue
DialogueTab.singleConversation = singleConversation

return DialogueTab
