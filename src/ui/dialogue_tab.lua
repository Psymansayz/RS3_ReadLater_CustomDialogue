-- The Dialogue tab, which shows each saved conversation as a panel of lines. Panels can be expanded, collapsed,
-- deleted and searched, and the view stays where the player is reading as new dialogue arrives. While the game's
-- dialogue box is replaced, the conversation in progress also stands in for it here. Drawing attention to dialogue
-- that is waiting out of sight is handled by src/ui/dialogue_flash.lua.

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
local ICON_SIZE = State.ICON_SIZE
local OPTION_HIT_PAD = State.OPTION_HIT_PAD
local PAD = State.PAD
local PANEL_PAD = State.PANEL_PAD
local SCROLLBAR_RESERVE = State.SCROLLBAR_RESERVE
local SPRITES = State.SPRITES

local DialogueTab = {}

-- Clicks on a panel only change state, and the panels are rebuilt on the next frame rather than in the click handler.

local PANEL_GAP = 8
local ICON_GAP = 6
local ICONS_WIDTH = PANEL_PAD + ICON_SIZE * 2 + ICON_GAP * 2 -- The room kept beside a panel's first line.
local PREVIEW_LINES = 2
local INFO_SIZE = 18
local REPEAT_SPEAKER_GAP = 0.24 -- The space between lines from the same speaker, as a fraction of a line.
local PANEL_COLOUR = 0xFFFFFF0D
local BARE_PANEL_COLOUR = 0xFFFFFF00 -- Fully see-through so the window's own background shows.
local PANEL_HOVER_COLOUR = 0xFFFFFF1F
local PANEL_BORDER_COLOUR = 0x9A7E4EB0

-- Conversations the player has opened or closed by hand, which overrides the automatic choice.
local manuallyOpen = setmetatable({}, { __mode = "k" })

-- Whether a conversation is a chatbox scene that is still going on.
local function isLiveChat(conversation)
    return conversation == Chatbox.conversation()
end

-- The most recent conversation, which is the one expanded automatically.
local function latestActive()
    local dialogue = History.currentConversation()
    local chat = Chatbox.lastConversation()
    if dialogue == nil or chat == nil then return dialogue or chat end
    return chat.id > dialogue.id and chat or dialogue
end

-- Whether a conversation replaces the game's dialogue box in the reader, which keeps it expanded.
local function standsInForBox(conversation)
    return Settings.replacing() and not Settings.activeWindowOn() and conversation == History.currentConversation()
        and Capture.inConversation()
end

-- Whether only one conversation is kept, in which case it fills the tab and is always expanded.
local function singleConversation()
    return Settings.values.conversationsKept == 0
end

-- Whether a conversation's panel is expanded.
local function isExpanded(conversation, latest)
    if singleConversation() then return true end
    local manual = manuallyOpen[conversation]
    if manual ~= nil then return manual end
    -- A chatbox scene stays open while it is going on, even below a newer dialogue.
    return conversation == latest or isLiveChat(conversation)
end

-- The line shown under a collapsed panel's title, preferring the main NPC's first line.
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

-- Adds an icon after a chosen option whose tooltip lists the options that weren't picked.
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

-- A generic options prompt to use as the heading over unpicked options, or nil.
local function promptHeading(line)
    if line.role ~= "choice" or line.chosen ~= nil or not GENERIC_PROMPTS[line.text] then return nil end
    return line.text
end

-- The player's name as recorded in a conversation, or the current character's name.
local function playerNameIn(conversation)
    for _, line in ipairs(conversation.lines) do
        if (line.role == "player" or line.role == "choice") and line.speaker ~= nil and line.speaker ~= "" then
            return line.speaker
        end
    end
    return GamePlayer.name
end

-- What kind of line has no speaker, such as cutscene subtitles, narration or a game message, or nil for speech.
local function lineKind(line)
    if line.source == "subtitle" then return "cutscene" end
    if line.role == "narration" then return line.source == "dialogue" and "narration" or "message" end
    return nil
end

-- The titles shown for conversations without a speaker.
local KIND_TITLES = { cutscene = "Cutscene", narration = "Narration", message = "Game message" }

-- A conversation's title and kind, taken from the first NPC, the player, or the kind of its lines.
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

-- Colours each name in a line spoken by several speakers at once, or returns nil when that doesn't apply.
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

-- The settings that hide each kind of conversation from the tab.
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

-- Whether a conversation is a chatbox scene the player has chosen to hide.
local function hiddenChat(conversation)
    return not Settings.values.showChatbox and conversation.lines[1].source == "chat"
end

-- How a choice line's options are drawn, which can change without the line changing: "held" when Native + keeps
-- showing them with the pick pressed, "open" when they can be picked here, and false otherwise.
local function optionLook(flow, line, nativeOptions)
    local liveHere = flow == select(2, State.targetWindow())
    if line.chosen ~= nil and line.options[line.chosen] ~= nil then
        return nativeOptions and liveHere and "held" or false
    end
    return OptionButtons.isOpenAndEnabled(line) and liveHere and "open" or false
end

-- The layout carried from one line to the next: the lines drawn, the labels added, the last speaker, the lines' end
-- below the panel's top, and each choice line's look, so a panel can later add only its new lines, or be drawn again
-- when a choice's options look different. `top` (the panel's top in the flow) is set before each use.
local function newWriter()
    return { linesDrawn = 0, labelsAdded = 0, lastSpeaker = nil, y = 0, choiceLooks = {}, top = 0 }
end

-- Lays out a conversation's lines after those the writer has drawn, with speaker names, chosen options and any
-- options still waiting to be picked. When the options are open in game, their labels are remembered so the game's
-- buttons can be placed over them.
local function addLines(flow, conversation, style, layout, writer)
    writer = writer or newWriter()
    local firstRight, noNames, standIn = layout.firstRight or PANEL_PAD, layout.noNames, layout.standIn
    local values = Settings.values
    local textColour = standIn and values.activeTextColour or values.textColour
    local gap = values.paragraphGap
    local centreNames = values.centreNamesReader
    -- Adds one label with search matches highlighted, centring it when asked or when the style is centred.
    local query = style.query
    local function addLabel(text, font, colour, lineGap, right, centred)
        if centred == nil then centred = style.centred == true end
        text = SearchText.highlight(text, query)
        writer.labelsAdded = writer.labelsAdded + 1
        local first = writer.labelsAdded == 1
        local keepRight = math.max(first and firstRight or PANEL_PAD, right or 0)
        return flow:Add(text, {
            font = font, colour = colour, gap = first and 0 or lineGap,
            indent = centred and keepRight or PANEL_PAD, right = keepRight,
            align = centred and ui.AlignMode.CENTRE or nil,
            maxLines = font == style.name and Flow.TITLE_LINES or nil,
        })
    end
    -- A small gap replaces a repeated speaker's name, and a blank line comes before each new speaker.
    local lineHeight = style.lineHeight
    local repeatGap = math.floor(lineHeight * REPEAT_SPEAKER_GAP)
    local speakerGap = gap + lineHeight
    -- A line's text as shown, keeping the game's formatting when the setting asks for it.
    local function displayText(line)
        if values.gameColours and line.markup ~= nil then return line.markup end
        return TextClean.escape(line.text)
    end
    -- Adds a spoken line under its speaker's name and returns the top of the line's label.
    local function addSpeech(speaker, text, nameColour, right, nameText)
        local textGap = gap
        if speaker ~= nil and speaker ~= "" and not noNames then
            if speaker == writer.lastSpeaker then
                textGap = gap + repeatGap
            else
                addLabel(nameText or TextClean.escape(speaker), style.name, nameColour, speakerGap, nil, centreNames)
                textGap = 0
            end
        end
        writer.lastSpeaker = speaker ~= "" and speaker or nil
        local _, top = addLabel(text, style.body, textColour, textGap, right)
        return top
    end
    local lines = conversation.lines
    local choiceLooks = writer.choiceLooks
    for index = writer.linesDrawn + 1, #lines do
        local line = lines[index]
        -- The player's lines that only repeat the option they just chose are skipped.
        local before = lines[index - 1]
        local chosenBefore = before ~= nil and before.role == "choice" and before.chosen
            and before.options[before.chosen]
        if chosenBefore and line.role == "player" and line.text == chosenBefore then
            -- Already shown as the chosen option.
        elseif line.role == "choice" then
            local look = optionLook(flow, line, style.nativeOptions)
            choiceLooks[#choiceLooks + 1] = { index = index, look = look }
            -- Native + keeps showing the options with the picked one pressed, as the game's box does.
            local held = look == "held"
            local chosen = not held and line.chosen and line.options[line.chosen]
            -- A real question is shown as a line, while generic prompts are only used as headings.
            if line.text ~= "" and not GENERIC_PROMPTS[line.text] and not noNames then
                addLabel(TextClean.escape(line.text), style.body, State.dimmed(textColour), gap)
                writer.lastSpeaker = nil
            end
            if chosen then
                -- The chosen option is shown as the player's line, with an icon listing the others.
                local top = addSpeech(line.speaker, line.chosen .. ". " .. TextClean.escape(chosen),
                    values.playerColour, PANEL_PAD + INFO_SIZE + ICON_GAP)
                addOtherOptions(flow, line, top)
            else
                -- With no option chosen, every option is listed under the player's name or the prompt.
                local name = promptHeading(line)
                    or line.speaker ~= nil and line.speaker ~= "" and line.speaker or playerNameIn(conversation)
                local firstGap = gap
                if name ~= "" and not noNames then
                    addLabel(TextClean.escape(name), style.name, values.playerColour, speakerGap, nil, centreNames)
                    firstGap = 0
                end
                -- Options pickable here are coloured and remembered so the game's buttons can sit over them.
                local pickable = look ~= false
                local labels, textWidths = pickable and {} or nil, pickable and {} or nil
                -- Native + draws the options on button pictures like the game's, with the number set apart.
                local nativeButtons = pickable and style.nativeOptions
                local texts = {}
                for n, option in ipairs(line.options) do
                    texts[n] = nativeButtons and TextClean.escape(option) or n .. ". " .. TextClean.escape(option)
                end
                -- Native +'s buttons all share the width that fits the widest option.
                local buttonWidth, buttonEnds = nil, nil
                if nativeButtons then buttonWidth, buttonEnds = NativePlus.optionWidth(flow, texts, style.body) end
                local buttons, areas = nativeButtons and {} or nil, nativeButtons and {} or nil
                -- Each option gets its own row, remembering where it is when it can be picked.
                for n, text in ipairs(texts) do
                    local colour = pickable and values.optionColour or State.dimmed(textColour)
                    if nativeButtons then
                        local label, button, area = NativePlus.addOption(flow, n .. ".", text, style.body, colour,
                            buttonWidth, buttonEnds, n == 1 and firstGap or nil)
                        labels[n], buttons[n], areas[n], textWidths[n] = label, button, area, area.width
                    else
                        local label = addLabel(text, style.body, colour, n == 1 and firstGap or 0, nil, false)
                        if labels then
                            labels[n] = label
                            -- The clickable width matches the option's longest wrapped line.
                            textWidths[n] = Flow.WrappedWidth(text, style.body, label.width) + OPTION_HIT_PAD
                        end
                    end
                end
                if labels then
                    writer.liveOptions = { line = line, labels = labels, textWidths = textWidths,
                        body = style.body, bold = style.bold, buttons = buttons, areas = areas }
                    flow.liveOptions = writer.liveOptions
                end
                -- An option picked while the game's box still shows the options stays pressed, as on the game's box.
                if held and buttons ~= nil and buttons[line.chosen] ~= nil then
                    NativePlus.setButtonState(buttons[line.chosen], "pressed", true)
                end
                writer.lastSpeaker = nil
            end
        elseif line.role == "narration" then
            addLabel(displayText(line), style.body, State.dimmed(textColour), gap)
            writer.lastSpeaker = nil
        else
            local names = DialogueTab.speakersMarkup(line)
            local nameColour = names and textColour
                or (line.role == "player" and values.playerColour or NameColours.npcColour(line.speaker))
            addSpeech(line.speaker, displayText(line), nameColour, nil, names)
        end
    end
    writer.linesDrawn, writer.y = #lines, flow.y - writer.top
    return writer
end

local function viewHeightOf(flow)
    return State.viewArea(flow.page).height
end

-- Lays out the newest line of the dialogue in progress in the custom dialogue box window.
-- The window itself replaces the game's box, so the line gets no frame, name or icons of its own.
function DialogueTab.addBox(flow, line, style, fill)
    local conversation = { lines = { line } }
    local top = flow.y
    local x, y, width = PAD, flow.top + top, flow:Width()
    local background = flow:Rect(x, y, BARE_PANEL_COLOUR, false)
    -- The continue arrow sits at the window's right edge unless a scrollbar is showing there.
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

-- Records what a panel's lines were drawn from, which tells whether lines were only added since.
local function remember(writer, conversation)
    writer.revision, writer.firstLine = History.revision(conversation), conversation.lines[1]
    writer.playerName = playerNameIn(conversation)
    return writer
end

-- Sizes a panel to its contents below its lines, never shorter than its icons or, when asked, filling the view,
-- and places its continue arrow at its bottom right.
local function sizePanel(flow, panel, fill, lineHeight)
    local top = panel.top - flow.top
    flow.y = math.max(flow.y, top + PANEL_PAD + ICON_SIZE) + PANEL_PAD
    if fill then flow.y = math.max(flow.y, viewHeightOf(flow) - flow.top - flow.bottom) end
    local width, height = panel.width, flow.y - top
    if height ~= panel.height then
        panel.height = height
        panel.background:SetSize(width, height)
        if panel.picture then panel.picture:SetSize(width, height) end
        panel.border:SetSize(width, height)
    end
    panel.bottom = panel.top + height
    if panel.arrow ~= nil then
        ContinueArrow.place(flow, panel.arrow, panel.top, height, panel.x + width, lineHeight, false)
    end
end

-- Adds a conversation's panel below the last one, with its lines or a collapsed preview, its icons and its clicks.
local function addPanel(flow, conversation, style, layout)
    local values = Settings.values
    local inProgress = layout.inProgress
    local standsIn = standsInForBox(conversation)
    local isOpen = standsIn or isExpanded(conversation, style.latest)
    local top = flow.y + (layout.first and 0 or PANEL_GAP)
    local x, y = PAD, flow.top + top
    -- A panel beside a separate window's search button is narrowed to keep clear of it.
    local searchCorner = flow.searchCorner
    if searchCorner ~= nil and y < searchCorner.bottom then
        flow.narrow = math.max(0, x + flow:Width() - (searchCorner.left - ICON_GAP))
    end
    local width = flow:Width()

    -- A panel replacing the game's dialogue box uses the dialogue box's background, as the custom box does.
    local panelColour, panelSprite = PANEL_COLOUR, nil
    local outerBackground = flow.background
    local standIn = false
    if standsIn and flow == State.flows.dialogue then
        standIn = true
        panelColour, panelSprite = State.boxBackground()
        flow.background = panelColour -- Lets the text decide on its shadow, and is put back afterwards.
    end
    local background = flow:Rect(x, y, panelColour, false)
    local picture = nil -- The background picture, stretched under the panel's border and text.
    if panelSprite ~= nil then
        picture = flow:Sprite(panelSprite, x, y, 0)
        picture.isTiling = false
    end
    local border = flow:Rect(x, y, PANEL_BORDER_COLOUR, true)
    local panel = { conversation = conversation, top = y, x = x, width = width, background = background,
        picture = picture, border = border, colour = standIn and panelColour or nil, standIn = standIn }

    flow.y = top + PANEL_PAD
    -- The continue arrow is made before the text so it is drawn behind it. It is kept, hidden, while the game's
    -- continue button is away, so the button coming and going doesn't draw the panel again.
    if isOpen and inProgress and ContinueArrow.canShow(flow, conversation, false) then
        panel.arrow = ContinueArrow.add(flow, x, y)
        ContinueArrow.matchContinueButton(panel.arrow)
    end
    -- Whether the panel can't be collapsed, checked at click time because it can change before the next render.
    local function cannotCollapse() return singleConversation() or standsInForBox(conversation) end
    -- The icons come before the lines, so lines added later go at the end of the panel's components.
    local deleteX = x + width - PANEL_PAD - ICON_SIZE
    local iconY = y + PANEL_PAD
    local expandIconID = isOpen and SPRITES.expanded or SPRITES.collapsed
    if expandIconID and not cannotCollapse() then
        flow:Sprite(expandIconID, deleteX - ICON_GAP - ICON_SIZE, iconY, ICON_SIZE)
    end
    if isOpen then
        -- An expanded panel starts straight with its lines, leaving room for the icons.
        local writer = newWriter()
        writer.top = top
        addLines(flow, conversation, style, { firstRight = ICONS_WIDTH, standIn = standIn }, writer)
        -- The conversation in progress keeps its layout so the lines that come next can be added on their own.
        if inProgress then panel.writer = remember(writer, conversation) end
    else
        local title, kind = conversationTitle(conversation)
        local query = style.query
        flow:Add(SearchText.highlight(TextClean.escape(title), query), {
            font = style.name, colour = titleColour(title, kind), indent = PANEL_PAD, right = ICONS_WIDTH,
            maxLines = Flow.TITLE_LINES,
        })
        flow:Add(SearchText.highlight(TextClean.escape(previewLine(conversation)), query), {
            font = style.body, colour = values.textColour, gap = 2, indent = PANEL_PAD, right = PANEL_PAD,
            maxLines = PREVIEW_LINES,
        })
    end
    sizePanel(flow, panel, layout.fill, style.lineHeight)

    local hasDelete = SPRITES.delete ~= nil and not inProgress -- A conversation still going can't be deleted.
    -- The background takes the panel's clicks while its labels let them through.
    background.clickthrough = false
    if conversation == History.currentConversation() then
        panel.livePanel = { background = background, arrow = panel.arrow }
        flow.livePanel = panel.livePanel
    end
    -- Only panels that can be collapsed light up when hovered.
    background:Subscribe(ui.Hook.ONMOUSEOVER, function()
        if not cannotCollapse() then background.rgba = PANEL_HOVER_COLOUR end
    end)
    background:Subscribe(ui.Hook.ONMOUSELEAVE, function()
        if background.rgba ~= panelColour then background.rgba = panelColour end
    end)
    background:Subscribe(ui.Hook.ONCLICK, function(_, clickX, clickY)
        -- Clicks on the X also reach the background, so they are ignored here.
        local deleteLeft = deleteX - x
        local onDelete = clickX >= deleteLeft - 2 and clickX <= deleteLeft + ICON_SIZE + 2
        if hasDelete and onDelete and clickY <= PANEL_PAD + ICON_SIZE + 2 then
            return
        end
        if cannotCollapse() then return end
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
    flow.panels[#flow.panels + 1] = panel
end

-- Whether every choice in a panel still looks as its options were drawn.
local function sameLooks(flow, panel, nativeOptions)
    local lines = panel.conversation.lines
    for _, mark in ipairs(panel.writer.choiceLooks) do
        if optionLook(flow, lines[mark.index], nativeOptions) ~= mark.look then return false end
    end
    return true
end

-- Whether a reused panel of the conversation in progress can be brought up to date by adding lines, which is when
-- lines were only added at its end since it was drawn. A line changed in place (a choice given its pick, a line
-- named late) counts as a change without adding a line, and dropping the oldest line changes the first one.
local function onlyAdded(panel)
    local writer, conversation = panel.writer, panel.conversation
    local lines = conversation.lines
    return lines[1] == writer.firstLine and #lines >= writer.linesDrawn
        and History.revision(conversation) - writer.revision == #lines - writer.linesDrawn
        and playerNameIn(conversation) == writer.playerName
end

-- Brings a reused panel of the conversation in progress up to date: adds the lines that came since it was drawn,
-- and sizes it again.
local function extendPanel(flow, panel, style, fill)
    local writer, conversation, components = panel.writer, panel.conversation, panel.components
    writer.top = panel.top - flow.top
    flow.liveOptions = writer.liveOptions
    flow.y = writer.top + writer.y
    if writer.linesDrawn < #conversation.lines then
        local outerBackground = flow.background
        if panel.colour ~= nil then flow.background = panel.colour end
        local first = #flow.components + 1
        addLines(flow, conversation, style, { firstRight = ICONS_WIDTH, standIn = panel.standIn }, writer)
        table.move(flow.components, first, #flow.components, #components + 1, components)
        flow.background = outerBackground
    end
    remember(writer, conversation)
    sizePanel(flow, panel, fill, style.lineHeight)
end

-- A welcome panel for an empty Dialogue tab, which the player can close for good.
local WELCOME = {
    title = "Read Later",
    lines = { { role = "narration",
        text = "Nothing here yet. Talk to someone in game and the conversation will be saved here." } },
    onDelete = function() Settings.set("welcomeDismissed", true) end,
}
manuallyOpen[WELCOME] = true

-- Panels are identified by their saved id, which stays the same when the history is reloaded.
local function panelKey(conversation)
    return conversation.id or conversation
end

-- Records where the player is reading so a rebuild keeps it. While the player is at the bottom, where new dialogue
-- appears, the view sticks there; otherwise it keeps the panel at the top of the view in place, so new conversations
-- don't move it.
local function captureView(flow)
    if select(2, Flow.scrollState(flow.page)) then return { stick = true } end
    local scrollY = flow.page._scroll.scrollY
    for _, panel in ipairs(flow.panels) do
        if panel.bottom > scrollY then
            return { key = panelKey(panel.conversation), offset = panel.top - scrollY, scrollY = scrollY }
        end
    end
    return { scrollY = scrollY }
end

-- Puts the view back where the player was reading after a rebuild.
local function restoreView(flow, view)
    if view.stick then
        flow.pendingScroll = { toBottom = true }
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
    flow.pendingScroll = { position = math.max(0, math.floor(position)) }
end

-- The texts a conversation is searched by, which are its title and every name, line and option.
local function conversationTexts(conversation)
    local texts = { (conversationTitle(conversation)) }
    for _, line in ipairs(conversation.lines) do
        texts[#texts + 1] = line.speaker
        texts[#texts + 1] = line.text
        for _, option in ipairs(line.options or {}) do texts[#texts + 1] = option end
    end
    return texts
end

-- A key describing everything a panel is drawn from, so an unchanged panel can be reused instead of rebuilt.
-- An expanded panel of a conversation in progress leaves out its lines: lines added since it was drawn are added to
-- it (extendPanel). Panels placed specially (beside the search button, the welcome panel) get no key and are always
-- rebuilt, as are panels filling the view that aren't in progress.
local function keepKey(flow, conversation, first, style, inProgress, fill)
    local searchCorner = flow.searchCorner
    local besideSearch = searchCorner ~= nil and flow.top + flow.y + (first and 0 or PANEL_GAP) < searchCorner.bottom
    if besideSearch or conversation.id == nil or (fill and not inProgress) then return nil end
    local standsIn = standsInForBox(conversation)
    local isOpen = standsIn or isExpanded(conversation, style.latest)
    local parts = { tostring(conversation), tostring(isOpen), style.query, flow:Width(), flow.top,
        style.body.id, style.bold.id, style.name.id, State.renderGeneration }
    if not (inProgress and isOpen) then parts[#parts + 1] = History.revision(conversation) end
    if inProgress then
        -- What else a panel in progress is drawn from: standing in for the game's box with its colours, being
        -- where the options are picked, and whether it can show the continue arrow.
        local values = Settings.values
        parts[#parts + 1] = "in progress"
        parts[#parts + 1] = tostring(standsIn)
        parts[#parts + 1] = tostring(flow == select(2, State.targetWindow()))
        parts[#parts + 1] = tostring(ContinueArrow.canShow(flow, conversation, false) and true)
        parts[#parts + 1] = values.optionColour
        if standsIn then
            local colour, sprite = State.boxBackground()
            parts[#parts + 1] = values.activeTextColour
            parts[#parts + 1] = colour
            parts[#parts + 1] = tostring(sprite)
        end
    end
    return table.concat(parts, "\0")
end

-- Clears the flow but keeps the last render's reusable panels, and returns them by key.
local function takeKeptPanels(flow)
    local keptPanels, keptComponents = {}, {}
    for _, panel in ipairs(flow.panels) do
        if panel.key ~= nil then
            keptPanels[panel.key] = panel
            for _, component in ipairs(panel.components) do keptComponents[component] = true end
        end
    end
    flow:Clear(keptComponents)
    return keptPanels
end

-- Moves a reused panel to where the next panel goes, which for the first panel is with no gap above it.
local function placeKeptPanel(flow, panel, first)
    local top = flow.y + (first and 0 or PANEL_GAP)
    local height = panel.bottom - panel.top
    flow:Move(panel.components, flow.top + top - panel.top)
    for _, component in ipairs(panel.components) do flow.components[#flow.components + 1] = component end
    panel.top, panel.bottom = flow.top + top, flow.top + top + height
    flow.panels[#flow.panels + 1] = panel
    flow.y = top + height
    if panel.livePanel ~= nil and panel.conversation == History.currentConversation() then
        flow.livePanel = panel.livePanel
    end
end

-- Redraws the Dialogue tab, choosing which conversations to show and keeping the player's place.
local function renderDialogue()
    local values = Settings.values
    local flow = State.flows.dialogue
    local carried = flow.view ~= nil
    local view = flow.view or captureView(flow)
    local scrollY = flow.page._scroll.scrollY
    flow.view = nil
    PassThrough.beforeRender(flow)

    local conversations = History.conversations
    local shownConversations = {}
    local query = SearchText.plain(State.searchText.dialogue)
    local searching, found = query ~= "", 0
    local style = State.textStyle()
    style.query, style.latest = query, latestActive()
    if #conversations == 0 and not values.welcomeDismissed and not searching then shownConversations[1] = WELCOME end
    local inProgressConversation = Capture.inConversation() and History.currentConversation() or nil
    local inProgressShown = false
    for step = 1, #conversations do
        local conversation = conversations[step]
        local match = searching and SearchText.entryMatches(conversation, query, conversationTexts)
        if match then found = found + 1 end
        -- A conversation replacing the game's box is never filtered out, or the player couldn't continue it.
        local show = standsInForBox(conversation) or match or not searching
            and not hiddenKind(select(2, conversationTitle(conversation))) and not hiddenChat(conversation)
        if show and conversation == inProgressConversation then
            inProgressShown = true
        elseif show then
            shownConversations[#shownConversations + 1] = conversation
        end
    end
    -- The dialogue in progress always goes at the bottom, even if other conversations started after it.
    if inProgressShown then shownConversations[#shownConversations + 1] = inProgressConversation end
    local fill = singleConversation() and #shownConversations == 1

    flow.liveOptions, flow.livePanel = nil, nil
    local keptPanels = takeKeptPanels(flow)
    style.lineHeight = Flow.Measure("A", style.body, flow:Width())
    if flow.placeSearch then
        local oldTop = flow.top
        flow.top, flow.searchCorner = flow.placeSearch(PAD + flow:Width())
        -- When the search row opens or closes, keep the scroll position so the search box stays in view.
        if flow.top ~= oldTop and not carried then view = { scrollY = scrollY } end
    end
    if searching and found == 0 then State.addNoMatches(flow, State.searchText.dialogue, "conversations") end
    for position, conversation in ipairs(shownConversations) do
        local inProgress = conversation == inProgressConversation or isLiveChat(conversation)
        local key = keepKey(flow, conversation, position == 1, style, inProgress, fill)
        local panel = key and keptPanels[key]
        -- A panel in progress whose lines changed other than by new ones at the end, or whose options look
        -- different, is drawn again.
        if panel ~= nil and panel.writer ~= nil
            and not (onlyAdded(panel) and sameLooks(flow, panel, style.nativeOptions)) then
            panel = nil
        end
        if panel ~= nil then
            keptPanels[key] = nil
            placeKeptPanel(flow, panel, position == 1)
            if panel.writer ~= nil then extendPanel(flow, panel, style, fill) end
        else
            local first = #flow.components + 1
            addPanel(flow, conversation, style, { first = position == 1, inProgress = inProgress, fill = fill })
            local made = flow.panels[#flow.panels]
            made.key, made.components = key, table.move(flow.components, first, #flow.components, 1, {})
        end
    end
    for _, panel in pairs(keptPanels) do -- Panels that weren't reused are destroyed.
        for index = #panel.components, 1, -1 do panel.components[index]:Destroy() end
    end
    flow:Finish()
    restoreView(flow, view)
    flow:ScrollNow()
end

-- Builds the Dialogue tab on a page, placing a separate window's search alongside the conversations.
function DialogueTab.build(page, search)
    local flow = Flow.new(page, State.PAD, true)
    State.flows.dialogue = flow
    if search ~= nil then
        flow.placeSearch = function(right) return SearchBar.placeDialogue(search, right) end
    end
    -- The first render opens where the last window was being read, or at the newest end.
    flow.view, State.savedView = State.savedView or { stick = true }, nil
end

-- Lets go of the tab's page once it is gone, remembering where the player was reading.
function DialogueTab.forget()
    local flow = State.flows.dialogue
    if flow ~= nil then State.savedView = flow.view or captureView(flow) end
    State.flows.dialogue = nil
    DialogueFlash.forget()
end

-- Puts the game's buttons back in place when the separate dialogue window is turned off.
DialogueTab.panelClosed = PassThrough.release

-- Makes the tab's next render scroll to the bottom, where the newest dialogue is.
function DialogueTab.showNewest()
    State.flows.dialogue.view = { stick = true }
end

-- Draws the tab when it is chosen, jumping to the newest dialogue if the tab was flashing for it.
function DialogueTab.onOpened()
    if DialogueFlash.tabFlashing() then DialogueTab.showNewest() end
    State.pending.dialogue = true
end

-- Follows the game's continue button coming and going by showing or hiding the arrow, drawing the tab again only
-- if the options drawn in a conversation in progress now look different (a box that can no longer be picked).
function DialogueTab.continueChanged()
    local flow = State.flows.dialogue
    if flow == nil then return end
    local live = flow.livePanel
    if live ~= nil and live.arrow ~= nil then ContinueArrow.matchContinueButton(live.arrow) end
    for _, panel in ipairs(flow.panels) do
        -- (The Dialogue tab never draws Native +'s option buttons.)
        if panel.writer ~= nil and not sameLooks(flow, panel, false) then
            State.pending.dialogue = true
            return
        end
    end
end

DialogueTab.playerNameIn = playerNameIn
DialogueTab.lineKind = lineKind
DialogueTab.KIND_TITLES = KIND_TITLES
DialogueTab.render = renderDialogue
DialogueTab.singleConversation = singleConversation

return DialogueTab
