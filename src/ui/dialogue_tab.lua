-- The Dialogue tab, which shows each saved conversation as a panel of lines. Panels can be expanded, collapsed,
-- deleted and searched, and the reading place is kept as new dialogue arrives. While the game's dialogue box is
-- replaced, the conversation in progress also stands in for it here. Drawing attention to dialogue that is waiting
-- out of sight is handled by src/ui/reader_flash.lua.

local Capture = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local GamePlayer = require("src/game/player")
local History = require("src/data/history")
local OptionButtons = require("src/game/option_buttons")
local BoxState = require("src/game/box_state")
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
local StandInOptions = require("src/ui/stand_in_options")
local ContinueArrow = require("src/ui/continue_arrow")
local ReaderFlash = require("src/ui/reader_flash")
local ICON_SIZE = State.ICON_SIZE
local PAD = State.PAD
local PANEL_PAD = State.PANEL_PAD
local SCROLLBAR_RESERVE = State.SCROLLBAR_RESERVE
local SPRITES = State.SPRITES

local DialogueTab = {}

local PANEL_GAP = 8
local ICON_GAP = 6
local ICONS_WIDTH = PANEL_PAD + ICON_SIZE * 2 + ICON_GAP * 2 -- The room kept beside a panel's first line.
local PREVIEW_LINES = 2
local INFO_SIZE = 18
local OPTION_HIT_PAD = 6 -- The extra width past an option's text that still picks it.
local REPEAT_SPEAKER_GAP = 0.24 -- The space between lines from the same speaker, as a fraction of a line.
local PANEL_COLOUR = 0xFFFFFF0D
local BARE_PANEL_COLOUR = 0xFFFFFF00 -- Fully see-through so the window's own background shows.
local PANEL_HOVER_COLOUR = 0xFFFFFF1F
local PANEL_BORDER_COLOUR = 0x9A7E4EB0

-- Conversations the player has expanded (true) or collapsed (false) by hand, which overrides the automatic choice.
local manuallyExpanded = setmetatable({}, { __mode = "k" })

-- A welcome panel for an empty Dialogue tab, which the player can close for good.
local WELCOME = {
    title = "Read Later",
    lines = { { role = "narration",
        text = "Nothing here yet. Talk to someone in game and the conversation will be saved here." } },
}
manuallyExpanded[WELCOME] = true

-- Whether a conversation stands in for the game's dialogue box on the Dialogue tab, in the reader or the separate
-- Dialogue window, which keeps its panel expanded. It stands in only while the box is up or just went
-- (BoxState.recentlyUp), which is also what the windows shown with a box go by.
local function standsInForBox(conversation)
    return Settings.dialogueMode() == "reader" and conversation == History.currentConversation()
        and Capture.inConversation() and BoxState.recentlyUp()
end

-- Whether only one conversation is kept, in which case it fills the tab and is always expanded.
function DialogueTab.singleConversation()
    return Settings.values.conversationsKept == 0
end

-- Whether a conversation's panel is expanded.
local function isExpanded(conversation, latest)
    if DialogueTab.singleConversation() then return true end
    local manual = manuallyExpanded[conversation]
    if manual ~= nil then return manual end
    -- A chatbox scene stays expanded while it is going on, even below a newer dialogue.
    return conversation == latest or conversation == Chatbox.sceneConversation()
end

-- The line shown under a collapsed panel's title, preferring the main NPC's first line, ready to show: with the
-- game's formatting when the setting keeps it, as the expanded panel shows the line.
local function previewLine(conversation)
    local function shown(line)
        if Settings.values.gameColours and line.markup ~= nil then return line.markup end
        return TextClean.escape(line.text)
    end
    for _, line in ipairs(conversation.lines) do
        if line.role == "npc" and line.speaker == conversation.title and line.text ~= "" then return shown(line) end
    end
    for _, line in ipairs(conversation.lines) do
        if line.text ~= "" then return shown(line) end
        local chosenText = line.chosen and line.options[line.chosen]
        if chosenText then return TextClean.escape(chosenText) end
        if line.options and #line.options > 0 then return TextClean.escape(table.concat(line.options, "  /  ")) end
    end
    return ""
end

-- The kind of a line that has no speaker, which is "cutscene" for a subtitle, "narration" or "message". Any other
-- line has no kind.
function DialogueTab.lineKind(line)
    if line.source == "subtitle" then return "cutscene" end
    if line.role == "narration" or line.role == "message" then return line.role end
end

-- The titles shown for conversations without a speaker.
DialogueTab.KIND_TITLES = { cutscene = "Cutscene", narration = "Narration", message = "Game message" }

-- Returns a conversation's title and its kind ("npc", "player", "cutscene", "narration" or "message"), taken from
-- the first NPC, the player, or the kind of its lines. Some callers want only one of the two.
local function conversationTitle(conversation)
    if conversation.title ~= nil then return conversation.title, "npc" end
    local narration, subtitles = false, false
    for _, line in ipairs(conversation.lines) do
        -- History is kept per character, so the player in every saved line is the one playing now.
        if line.role == "player" and GamePlayer.name ~= "" then return GamePlayer.name, "player" end
        local kind = DialogueTab.lineKind(line)
        narration = narration or kind == "narration"
        subtitles = subtitles or kind == "cutscene"
    end
    local kind = subtitles and "cutscene" or narration and "narration" or "message"
    return DialogueTab.KIND_TITLES[kind], kind
end

-- Colours each name in a line spoken by several speakers at once.
function DialogueTab.speakersMarkup(line)
    local values = Settings.values
    if line.speakers == nil or not values.npcNameColours then return nil end
    local parts, from = {}, 1
    for _, named in ipairs(line.speakers) do
        local at = line.speaker:find(named.name, from, true)
        parts[#parts + 1] = TextClean.escape(line.speaker:sub(from, at - 1))
        local colour = named.player and values.playerColour or NameColours.npcColour(named.name)
        parts[#parts + 1] = ("<col=%06x>%s</col>"):format(colour >> 8, TextClean.escape(named.name))
        from = at + #named.name
    end
    parts[#parts + 1] = TextClean.escape(line.speaker:sub(from))
    return table.concat(parts)
end

-- Lines and panels

-- How an options line's options are drawn, which can change without the line changing: "held" when the newest line's
-- buttons stay up with the pick pressed, or "open" when they can be picked here.
local function optionLook(flow, line, onButtons, newest)
    local pickedHere = flow == State.targetFlow()
    if line.chosen ~= nil then
        return onButtons and newest and pickedHere and "held" or false
    end
    return OptionButtons.isOpenAndReplacing(line) and pickedHere and "open" or false
end

-- Lays out a conversation's lines after those the writer has drawn, with names and options.
-- Returns the writer, new if none is given.
-- style is State.textStyle(), the body, bold and name fonts, with three fields added by the caller. Those are query
-- (the search text to highlight), lineHeight (the height of a line of body text) and centred (set by the custom
-- dialogue box to centre its labels).
-- layout is { top, firstRight, noNames, standsIn }. top is the panel's top below flow.top, as flow.y is, and is only
-- read for a new writer. firstRight is the first label's right margin, which leaves room for the panel's icons.
-- noNames leaves out names and prompts, and standsIn says the lines stand in for the game's box.
local function addLines(flow, conversation, style, layout, writer)
    -- The writer carries what goes from line to line, so a panel can later add only its new lines, or be drawn
    -- again when an options line's look changes. Its fields are linesDrawn, labelsAdded, lastSpeaker (whose name
    -- was last shown), top (the panel's top below flow.top), y (where the lines drawn end, below writer.top),
    -- optionLooks (each options line's index and the look it was drawn with) and pickableOptions (set below when
    -- options can be picked). remember() adds revision and firstLine for render's reuse check, which
    -- relies on each added line raising the conversation's revision by exactly one.
    writer = writer
        or { linesDrawn = 0, labelsAdded = 0, lastSpeaker = nil, y = 0, optionLooks = {}, top = layout.top or 0 }
    local firstRight, noNames, standsIn = layout.firstRight or PANEL_PAD, layout.noNames, layout.standsIn
    local values = Settings.values
    local textColour = standsIn and values.boxTextColour or values.textColour
    local onButtons = standsIn and values.optionButtons -- Options drawn on the game's button pictures.
    local gap = values.paragraphGap
    local centreNames = values.centreNamesReader
    -- Adds one label with search matches highlighted and returns it with its top on the page. right is a right
    -- margin wider than the panel's own, if any, and centred overrides the style's centring when given.
    local function addLabel(text, font, colour, lineGap, right, centred)
        if centred == nil then centred = style.centred end
        text = SearchText.highlight(text, style.query)
        writer.labelsAdded = writer.labelsAdded + 1
        local first = writer.labelsAdded == 1
        local rightMargin = math.max(first and firstRight or PANEL_PAD, right or 0)
        return flow:add(text, {
            font = font, colour = colour, gap = first and 0 or lineGap,
            indent = centred and rightMargin or PANEL_PAD, right = rightMargin,
            align = centred and ui.AlignMode.CENTRE or nil,
            -- A label in the name font is a name, which is cut short after a few lines as a title is.
            maxLines = font == style.name and Flow.TITLE_LINES or nil,
        })
    end
    -- A small gap replaces a repeated speaker's name. A new speaker's name needs no blank line above it, as the name
    -- itself sets the lines apart.
    local repeatGap = math.floor(style.lineHeight * REPEAT_SPEAKER_GAP)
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
                local noRight = nil -- A name needs no right margin of its own.
                addLabel(nameText or TextClean.escape(speaker), style.name, nameColour, gap, noRight,
                    centreNames)
                textGap = 0
            end
        end
        writer.lastSpeaker = speaker ~= "" and speaker or nil
        local _, top = addLabel(text, style.body, textColour, textGap, right)
        return top
    end
    local lines = conversation.lines
    local optionLooks = writer.optionLooks
    -- Lines standing in for the game's box are on its background, which decides their shadow; it is put back after.
    local outerBackground = flow.background
    if standsIn then flow.background = (State.boxBackground()) end
    for index = writer.linesDrawn + 1, #lines do
        local line = lines[index]
        -- The player's lines that only repeat the option they just chose are skipped.
        local before = lines[index - 1]
        local chosenTextBefore = before ~= nil and before.role == "options" and before.chosen
            and before.options[before.chosen]
        if chosenTextBefore and line.role == "player" and line.text == chosenTextBefore then
            -- Already shown as the chosen option.
        elseif line.role == "options" then
            local look = optionLook(flow, line, onButtons, index == #lines)
            optionLooks[#optionLooks + 1] = { index = index, look = look }
            -- Buttons stay up with the picked one pressed, as the game's box does.
            local held = look == "held"
            -- The chosen option's text, where line.chosen is its number.
            local chosenText = not held and line.chosen and line.options[line.chosen]
            -- A prompt of the box's own is shown as a line.
            if line.text ~= "" and not noNames then
                addLabel(TextClean.escape(line.text), style.body, State.dimmed(textColour), gap)
                writer.lastSpeaker = nil
            end
            if chosenText then
                -- The chosen option is shown as the player's line, with an icon listing the others.
                local top = addSpeech(line.speaker, line.chosen .. ". " .. TextClean.escape(chosenText),
                    values.playerColour, PANEL_PAD + INFO_SIZE + ICON_GAP)
                local others = {}
                for n, option in ipairs(line.options) do
                    if n ~= line.chosen then others[#others + 1] = n .. ". " .. TextClean.escape(option) end
                end
                -- If the game has no info sprite, the other options get no icon.
                if #others > 0 and SPRITES.info ~= nil then
                    local x = PAD + flow:width() - PANEL_PAD - INFO_SIZE
                    local icon = flow:sprite(SPRITES.info, x, top + 2, INFO_SIZE)
                    flow:tooltip(icon, table.concat(others, "<br>"))
                    -- If the game has no hover sprite, the icon doesn't change on hover.
                    if SPRITES.infoHover then WindowStyle.hoverSprite(icon, SPRITES.info, SPRITES.infoHover) end
                end
            else
                -- Otherwise every option is listed under a heading name. That is the game's default prompt while the
                -- box has no prompt of its own and nothing is chosen, or failing that the line's recorded speaker, or
                -- failing that the player's name.
                local name = line.chosen == nil and line.text == "" and OptionPrompts.DEFAULT
                    or line.speaker ~= nil and line.speaker ~= "" and line.speaker
                    or GamePlayer.name
                local firstGap = gap
                if name ~= "" and not noNames then
                    local noRight = nil -- A name needs no right margin of its own.
                    addLabel(TextClean.escape(name), style.name, values.playerColour, gap, noRight,
                        centreNames)
                    firstGap = 0
                end
                -- Options pickable here are coloured and remembered so the game's buttons can sit under them. This
                -- is also true for the "held" look, where the pick is already made but the options are still drawn
                -- and remembered as when open, with the picked button pressed.
                local pickable = look ~= false
                -- Options on the game's button pictures have their number set apart.
                local drawButtons = pickable and onButtons
                local labels = pickable and {} or nil -- Each pickable option's label.
                local textWidths = pickable and {} or nil -- The width each pickable option is clicked in.
                local buttons = drawButtons and {} or nil -- Each option's button picture, when drawn on buttons.
                local areas = pickable and {} or nil -- What each option is clicked in, its button or else its label.
                local texts = {}
                for n, option in ipairs(line.options) do
                    texts[n] = drawButtons and TextClean.escape(option) or n .. ". " .. TextClean.escape(option)
                end
                -- The buttons all share the width that fits the widest option.
                local buttonWidth, buttonEnds = nil, nil
                if drawButtons then buttonWidth, buttonEnds = StandInOptions.buttonWidth(flow, texts, style.body) end
                -- Each option gets its own row, remembering where it is when it can be picked.
                for n, text in ipairs(texts) do
                    local colour = pickable and values.optionColour or State.dimmed(textColour)
                    if drawButtons then
                        local label, button, area = StandInOptions.add(flow, n .. ".", text, style.body, colour,
                            buttonWidth, buttonEnds, n == 1 and firstGap or nil)
                        -- On buttons the clickable width is the whole area's, not the text's.
                        labels[n], buttons[n], areas[n], textWidths[n] = label, button, area, area.width
                    else
                        local noRight, notCentred = nil, false -- Listed options are never centred.
                        local label = addLabel(text, style.body, colour, n == 1 and firstGap or 0, noRight,
                            notCentred)
                        if pickable then
                            labels[n], areas[n] = label, label
                            -- The clickable width matches the option's longest wrapped line.
                            textWidths[n] = Flow.wrappedWidth(text, style.body, label.width) + OPTION_HIT_PAD
                        end
                    end
                end
                if pickable then
                    writer.pickableOptions = { line = line, labels = labels, textWidths = textWidths,
                        body = style.body, bold = style.bold, buttons = buttons, areas = areas }
                    flow.pickableOptions = writer.pickableOptions
                end
                if held then NativePlus.setButtonState(buttons[line.chosen], "pressed", true) end
                writer.lastSpeaker = nil
            end
        elseif line.role == "narration" or line.role == "message" then
            addLabel(displayText(line), style.body, State.dimmed(textColour), gap)
            writer.lastSpeaker = nil
        else
            local names = DialogueTab.speakersMarkup(line)
            local nameColour = names and textColour
                or (line.role == "player" and values.playerColour or NameColours.npcColour(line.speaker))
            addSpeech(line.speaker, displayText(line), nameColour, nil, names)
        end
    end
    flow.background = outerBackground
    writer.linesDrawn, writer.y = #lines, flow.y - writer.top
    return writer
end

-- Lays out the newest line of the dialogue in progress in the custom dialogue box.
-- The window itself replaces the game's box, so the line gets no frame, name or icons of its own.
function DialogueTab.addBox(flow, line, style, fill)
    local conversation = { lines = { line } }
    -- top is below flow.top, as flow.y is, and y is the same place on the page.
    local top = flow.y
    local x, y, width = PAD, flow.top + top, flow:width()
    local background = flow:rect(x, y, BARE_PANEL_COLOUR, false)
    local inBox = true -- Tells the continue arrow it is in the custom dialogue box.
    local arrow = ContinueArrow.canShow(flow, conversation, inBox) and ContinueArrow.add(flow, x, y) or nil
    addLines(flow, conversation, style, { noNames = true, standsIn = true })
    -- The continue arrow sits at the window's right edge unless a scrollbar is showing there.
    local arrowEdge = x + width + SCROLLBAR_RESERVE + PAD
    if flow.top + flow.y + flow.bottom > flow.page._scroll.root.height then arrowEdge = x + width end
    if fill then flow.y = math.max(flow.y, flow.page._scroll.root.height - flow.top - flow.bottom) end
    local height = flow.y - top
    background:SetSize(width, height)
    background.clickthrough = false
    local centred = true -- The arrow is centred in the box's height.
    if arrow ~= nil then ContinueArrow.place(flow, arrow, y, height, arrowEdge, style.lineHeight, centred) end
    -- The box has no panel, so currentPanel is a stand-in with just the two fields other modules read from it, where
    -- render sets a whole panel.
    flow.currentPanel = { background = background, arrow = arrow }
end

-- Records what a panel's lines were drawn from, which tells whether lines were only added since.
local function remember(writer, conversation)
    writer.revision, writer.firstLine = History.revision(conversation), conversation.lines[1]
    return writer
end

-- Sizes a panel to fit its lines and icons, or to fill the visible part of the page when asked, and places its
-- continue arrow.
local function sizePanel(flow, panel, fill, lineHeight)
    local top = panel.top - flow.top -- The panel's top below flow.top, as flow.y is.
    -- The panel ends one padding below its lines, or below its icons when the lines end above them.
    flow.y = math.max(flow.y, top + PANEL_PAD + ICON_SIZE) + PANEL_PAD
    if fill then flow.y = math.max(flow.y, flow.page._scroll.root.height - flow.top - flow.bottom) end
    local width, height = panel.width, flow.y - top
    if height ~= panel.height then
        panel.height = height
        panel.background:SetSize(width, height)
        if panel.picture then panel.picture:SetSize(width, height) end
        panel.border:SetSize(width, height)
    end
    panel.bottom = panel.top + height
    if panel.arrow ~= nil then
        local centred = false -- The arrow sits at the panel's foot.
        ContinueArrow.place(flow, panel.arrow, panel.top, height, panel.x + width, lineHeight, centred)
    end
end

-- Adds a conversation's panel below the last one, with its lines or a collapsed preview, its icons and its clicks.
-- layout is { top, ongoing, fill, standsIn, expanded }, a different table from the one addLines takes. top is the
-- panel's top below flow.top, as flow.y is, and the rest are as render works them out.
local function addPanel(flow, conversation, style, layout)
    local values = Settings.values
    local ongoing, standsIn, expanded = layout.ongoing, layout.standsIn, layout.expanded
    -- top is below flow.top, and y is the same place on the page, which is what the panel's record keeps.
    local top = layout.top
    local x, y = PAD, flow.top + top
    -- A panel beside a separate window's search button is narrowed to keep clear of it. flow.narrow takes that much
    -- off flow:width() for everything laid out from here until it is reset at the end of this function.
    local searchCorner = flow.searchCorner
    if searchCorner ~= nil and y < searchCorner.bottom then
        flow.narrow = math.max(0, x + flow:width() - (searchCorner.left - ICON_GAP))
    end
    local width = flow:width()

    -- A panel replacing the game's dialogue box uses its background, as the custom dialogue box does.
    local panelColour, panelSprite = PANEL_COLOUR, nil
    if standsIn then panelColour, panelSprite = State.boxBackground() end
    local background = flow:rect(x, y, panelColour, false)
    local picture = nil -- The background picture, stretched under the panel's border and text.
    if panelSprite ~= nil then
        picture = flow:sprite(panelSprite, x, y, 0)
        picture.isTiling = false
    end
    local border = flow:rect(x, y, PANEL_BORDER_COLOUR, true)
    -- A panel's fields are conversation, x, width, height (set by sizePanel), top and bottom (positions on the page,
    -- so flow.top lower than the layout's top), background, picture, border, standsIn and arrow. An expanded ongoing
    -- panel also has its writer, and render adds key and components.
    -- The continue arrow is made before the text so it is drawn behind it. It is kept, hidden, while the game's
    -- continue button is away, so the button coming and going doesn't draw the panel again.
    local panel = { conversation = conversation, top = y, x = x, width = width, background = background,
        picture = picture, border = border, standsIn = standsIn,
        -- (canShow's false says this isn't the custom dialogue box)
        arrow = expanded and ongoing and ContinueArrow.canShow(flow, conversation, false)
            and ContinueArrow.add(flow, x, y) or nil }

    flow.y = top + PANEL_PAD
    local deleteX = x + width - PANEL_PAD - ICON_SIZE
    local iconY = y + PANEL_PAD
    local expandIconID = expanded and SPRITES.expanded or SPRITES.collapsed
    -- If the game has no arrow sprite, the panel gets no expand arrow.
    if expandIconID and not (DialogueTab.singleConversation() or standsIn) then
        flow:sprite(expandIconID, deleteX - ICON_GAP - ICON_SIZE, iconY, ICON_SIZE)
    end
    -- A collapsed panel shows its title. An expanded one shows it only when its lines have no speaker's name above
    -- them (game messages, narration, a cutscene's subtitles); otherwise it starts straight with its lines.
    local title, kind = conversationTitle(conversation)
    local showTitle = not expanded or DialogueTab.KIND_TITLES[kind] ~= nil
    if showTitle then
        -- The title is coloured as the player's or the NPC's name, or as a game message.
        local titleColour = kind == "player" and values.playerColour
            or kind == "npc" and NameColours.npcColour(title) or values.messageColour
        flow:add(SearchText.highlight(TextClean.escape(title), style.query), {
            font = style.name, colour = titleColour, indent = PANEL_PAD, right = ICONS_WIDTH,
            maxLines = Flow.TITLE_LINES,
        })
    end
    if expanded then
        -- The first line leaves room for the icons unless the title above it already does.
        local firstRight = showTitle and PANEL_PAD or ICONS_WIDTH
        local writer = addLines(flow, conversation, style, { firstRight = firstRight, standsIn = standsIn, top = top })
        -- An ongoing conversation keeps its writer so the lines that come next can be added on their own.
        if ongoing then panel.writer = remember(writer, conversation) end
    else
        flow:add(SearchText.highlight(previewLine(conversation), style.query), {
            font = style.body, colour = values.textColour, gap = 2, indent = PANEL_PAD, right = PANEL_PAD,
            maxLines = PREVIEW_LINES,
        })
    end
    sizePanel(flow, panel, layout.fill, style.lineHeight)

    -- If the game has no close sprite, the panel gets no X.
    local hasDelete = SPRITES.delete ~= nil and not ongoing -- An ongoing conversation can't be deleted.
    -- The background takes the panel's clicks while its labels let them through.
    background.clickthrough = false
    -- Only panels that can be collapsed light up when hovered. That is checked when the mouse acts, because it can
    -- change before the next render.
    background:Subscribe(ui.Hook.ONMOUSEOVER, function()
        if not (DialogueTab.singleConversation() or standsInForBox(conversation)) then
            background.rgba = PANEL_HOVER_COLOUR
        end
    end)
    background:Subscribe(ui.Hook.ONMOUSELEAVE, function()
        if background.rgba ~= panelColour then background.rgba = panelColour end
    end)
    -- Clicks only change state; the panels are rebuilt on the next frame rather than in the click handler.
    background:Subscribe(ui.Hook.ONCLICK, function(_, clickX, clickY)
        -- Clicks on the X also reach the background, so they are ignored here.
        local deleteLeft = deleteX - x
        local onDelete = hasDelete and clickX >= deleteLeft - 2 and clickX <= deleteLeft + ICON_SIZE + 2
            and clickY <= PANEL_PAD + ICON_SIZE + 2
        if onDelete or DialogueTab.singleConversation() or standsInForBox(conversation) then return end
        manuallyExpanded[conversation] = not expanded
        State.renderSoon("dialogue")
    end)

    if hasDelete then
        local delete = flow:sprite(SPRITES.delete, deleteX, iconY, ICON_SIZE)
        delete.clickthrough = false
        -- If the game has no hover sprite, the X doesn't change on hover.
        if SPRITES.deleteHover then WindowStyle.hoverSprite(delete, SPRITES.delete, SPRITES.deleteHover) end
        delete:Subscribe(ui.Hook.ONCLICK, function()
            -- The welcome panel is closed for good, and a conversation deleted.
            if conversation == WELCOME then
                Settings.set("welcomeDismissed", true)
            else
                History.removeConversation(conversation)
            end
            manuallyExpanded[conversation] = nil
            State.renderSoon("dialogue")
            return false
        end)
    end
    flow.narrow = 0 -- The next panel is below the search button, or narrows the flow again itself.
    flow.panels[#flow.panels + 1] = panel
end

-- Whether every options line in a panel still looks as its options were drawn.
local function sameLooks(flow, panel)
    local lines, writer = panel.conversation.lines, panel.writer
    local onButtons = panel.standsIn and Settings.values.optionButtons
    for _, mark in ipairs(writer.optionLooks) do
        if optionLook(flow, lines[mark.index], onButtons, mark.index == #lines) ~= mark.look then return false end
    end
    return true
end

-- Rendering the tab

-- Records where the player is reading so a rebuild keeps it. While the player is at the bottom, where new dialogue
-- appears, the reading place is { stick = true } and the page stays at the bottom. Otherwise it keeps the first
-- panel in the visible part of the page where it is, so new conversations don't move it. That place is
-- { conversationID, offset, scrollY }, naming the panel's conversation by its id and how far below the scroll
-- position its top is. With no such panel it is only { scrollY }.
-- Nothing reads stick itself. A place that sticks has no scrollY or conversationID, so render finds no position for
-- it, and Flow:scrollNow scrolls to the bottom when there is no position.
local function readingPlace(flow)
    local scroll = flow.page._scroll
    local scrollY = scroll.scrollY
    -- Within 4 px of the bottom counts as there.
    if scrollY >= math.max(0, scroll.scrollHeight - scroll.height) - 4 then return { stick = true } end
    for _, panel in ipairs(flow.panels) do
        if panel.bottom > scrollY then
            return { conversationID = panel.conversation.id, offset = panel.top - scrollY, scrollY = scrollY }
        end
    end
    -- No panel reaches into the visible part of the page, as when the tab is empty or a search matches nothing.
    return { scrollY = scrollY }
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
-- An expanded panel of an ongoing conversation leaves out its lines, because lines added since it was drawn are added
-- to it. Panels placed specially (beside the search button, the welcome panel) get no key and are always rebuilt, as
-- are panels that fill the visible part of the page and aren't ongoing.
-- top is the panel's top below flow.top. ongoing, fill, standsIn and expanded are as render works them out.
local function keepKey(flow, conversation, top, style, ongoing, fill, standsIn, expanded)
    local searchCorner = flow.searchCorner
    local besideSearch = searchCorner ~= nil and flow.top + top < searchCorner.bottom
    if besideSearch or conversation.id == nil or (fill and not ongoing) then return nil end
    -- Whether only one conversation is kept decides whether the panel has an expand arrow.
    local parts = { tostring(conversation), tostring(expanded), tostring(DialogueTab.singleConversation()), style.query,
        flow:width(), flow.top, style.body.id, style.bold.id, style.name.id, State.renderGeneration }
    if not (ongoing and expanded) then parts[#parts + 1] = History.revision(conversation) end
    if ongoing then
        -- An ongoing panel is also drawn from whether it stands in for the game's box, with its background, whether
        -- its options are picked here, and whether it can show the continue arrow.
        local colour, sprite = State.boxBackground()
        parts[#parts + 1] = table.concat({ "in progress", tostring(standsIn),
            tostring(flow == State.targetFlow()),
            tostring(ContinueArrow.canShow(flow, conversation, false)), colour, tostring(sprite) }, "\0")
    end
    return table.concat(parts, "\0")
end

-- The settings that hide each kind of conversation from the tab.
local SHOWN_SETTING = { message = "showMessages", narration = "showNarration" }

-- Redraws the Dialogue tab, choosing which conversations to show and keeping the player's place.
function DialogueTab.render()
    local values = Settings.values
    local flow = State.flows.dialogue
    local carried = flow.readingPlace ~= nil
    local place = flow.readingPlace or readingPlace(flow)
    local scrollY = flow.page._scroll.scrollY
    flow.readingPlace = nil
    PassThrough.beforeRender(flow)

    local conversations = History.conversations
    local shownConversations = {}
    local query = SearchText.query(State.searchText.dialogue)
    local searching, found = query ~= "", 0
    local style = State.textStyle()
    -- The most recent conversation is the one expanded automatically.
    local current, lastScene = History.currentConversation(), Chatbox.lastSceneConversation()
    local latest = lastScene and (current == nil or lastScene.id > current.id) and lastScene or current
    style.query = query
    if #conversations == 0 and not values.welcomeDismissed and not searching then shownConversations[1] = WELCOME end
    local inProgressConversation = Capture.inConversation() and current or nil
    local inProgressShown = false
    for step = 1, #conversations do
        local conversation = conversations[step]
        local match = searching and SearchText.entryMatches(conversation, query, conversationTexts)
        if match then found = found + 1 end
        -- A conversation replacing the game's box is never filtered out, or the player couldn't continue it.
        local show = standsInForBox(conversation) or match
        if not show and not searching then
            -- Kinds of conversation and chatbox scenes the player has chosen to hide are left out.
            local setting = SHOWN_SETTING[select(2, conversationTitle(conversation))] -- (by its kind alone)
            show = (setting == nil or values[setting] ~= false)
                and (values.showChatbox or conversation.lines[1].source ~= "chat")
        end
        if show and conversation == inProgressConversation then
            inProgressShown = true
        elseif show then
            shownConversations[#shownConversations + 1] = conversation
        end
    end
    -- The dialogue in progress always goes at the bottom, even if other conversations started after it.
    if inProgressShown then shownConversations[#shownConversations + 1] = inProgressConversation end
    local fill = DialogueTab.singleConversation() and #shownConversations == 1

    flow.pickableOptions, flow.currentPanel = nil, nil
    -- Clears the flow but keeps the last render's reusable panels, by key.
    local keptPanels, keptComponents = {}, {}
    for _, panel in ipairs(flow.panels) do
        if panel.key ~= nil then
            keptPanels[panel.key] = panel
            for _, component in ipairs(panel.components) do keptComponents[component] = true end
        end
    end
    flow:clear(keptComponents)
    style.lineHeight = Flow.measure("A", style.body, flow:width())
    if flow.placeSearch then
        local oldTop = flow.top
        flow.top, flow.searchCorner = flow.placeSearch(PAD + flow:width())
        -- When the search row opens or closes, keep the scroll position so the search box stays in view.
        if flow.top ~= oldTop and not carried then place = { scrollY = scrollY } end
    end
    if searching and found == 0 then State.addNoMatches(flow, State.searchText.dialogue, "conversations") end
    for position, conversation in ipairs(shownConversations) do
        -- Whether lines can still be added, which holds for the conversation in progress and for a chatbox scene still
        -- going on. An ongoing panel keeps its writer, can't be deleted and can show the continue arrow.
        local ongoing = conversation == inProgressConversation or conversation == Chatbox.sceneConversation()
        local standsIn = standsInForBox(conversation)
        local expanded = standsIn or isExpanded(conversation, latest)
        -- Where the panel goes, with no gap above the first.
        local top = flow.y + (position == 1 and 0 or PANEL_GAP)
        -- The key is nil for a panel that is always made again.
        local key = keepKey(flow, conversation, top, style, ongoing, fill, standsIn, expanded)
        local panel = key and keptPanels[key]
        -- An ongoing panel whose lines changed other than by new ones at the end, or whose options look different,
        -- is drawn again. Each added line raises the revision by one, so only added lines keep the two counts equal.
        if panel ~= nil and panel.writer ~= nil then
            local writer, lines = panel.writer, conversation.lines
            local onlyAdded = lines[1] == writer.firstLine
                and History.revision(conversation) - writer.revision == #lines - writer.linesDrawn
            if not (onlyAdded and sameLooks(flow, panel)) then panel = nil end
        end
        if panel ~= nil then
            keptPanels[key] = nil
            -- Moves the reused panel to where the next panel goes.
            local height = panel.bottom - panel.top
            flow:move(panel.components, flow.top + top - panel.top)
            for _, component in ipairs(panel.components) do flow.components[#flow.components + 1] = component end
            panel.top, panel.bottom = flow.top + top, flow.top + top + height
            flow.panels[#flow.panels + 1] = panel
            flow.y = top + height
            -- An ongoing panel gets the lines that came since it was drawn, and is sized again.
            local writer = panel.writer
            if writer ~= nil then
                writer.top = panel.top - flow.top -- (the panel's page position, back in flow.y terms)
                flow.pickableOptions = writer.pickableOptions
                flow.y = writer.top + writer.y
                local first = #flow.components + 1
                addLines(flow, conversation, style, { firstRight = ICONS_WIDTH, standsIn = panel.standsIn },
                    writer)
                table.move(flow.components, first, #flow.components, #panel.components + 1, panel.components)
                remember(writer, conversation)
                sizePanel(flow, panel, fill, style.lineHeight)
            end
        else
            local first = #flow.components + 1
            addPanel(flow, conversation, style,
                { top = top, ongoing = ongoing, fill = fill, standsIn = standsIn, expanded = expanded })
            local made = flow.panels[#flow.panels]
            made.key, made.components = key, table.move(flow.components, first, #flow.components, 1, {})
        end
        if conversation == current then flow.currentPanel = flow.panels[#flow.panels] end
    end
    for _, panel in pairs(keptPanels) do -- Panels that weren't reused are destroyed.
        for index = #panel.components, 1, -1 do panel.components[index]:Destroy() end
    end
    flow:finish()
    -- Scrolls the page back to the reading place. A place that sticks to the bottom has no scrollY or conversation,
    -- so the position stays nil, which scrolls to the bottom.
    local position = place.scrollY
    for _, panel in ipairs(flow.panels) do
        if place.conversationID ~= nil and panel.conversation.id == place.conversationID then
            position = panel.top - place.offset
            break
        end
    end
    flow.pendingScroll = { position = position and math.max(0, math.floor(position)) }
    flow:scrollNow()
end

-- The tab's page

-- Builds the Dialogue tab on a page, placing a separate window's search alongside the conversations.
function DialogueTab.build(page, search)
    local flow = Flow.new(page, { top = State.PAD, besideScrollbar = true })
    State.flows.dialogue = flow
    if search ~= nil then
        flow.placeSearch = function(right) return SearchBar.placeDialogue(search, right) end
    end
    -- The first render opens where the last window was being read, or at the newest end.
    flow.readingPlace = State.savedReadingPlace or { stick = true }
    State.savedReadingPlace = nil
end

-- Lets go of the tab's page once it is gone, remembering where the player was reading.
function DialogueTab.forget()
    local flow = State.flows.dialogue
    State.savedReadingPlace = flow.readingPlace or readingPlace(flow)
    State.flows.dialogue = nil
    ReaderFlash.forget()
end

-- Makes the tab's next render scroll to the bottom, where the newest dialogue is.
function DialogueTab.showNewest()
    State.flows.dialogue.readingPlace = { stick = true }
end

-- Draws the tab when it is chosen, jumping to the newest dialogue if the tab was flashing for it.
function DialogueTab.onOpened()
    if ReaderFlash.dialogueTabFlashing() then DialogueTab.showNewest() end
    State.pending.dialogue = true
end

-- Follows the game's continue button coming and going by showing or hiding the arrow, drawing the tab again only
-- if the options drawn in an ongoing conversation now look different (a box that can no longer be picked).
function DialogueTab.continueChanged()
    local flow = State.flows.dialogue
    if flow == nil then return end
    local current = flow.currentPanel
    if current ~= nil and current.arrow ~= nil then ContinueArrow.matchContinueButton(current.arrow) end
    for _, panel in ipairs(flow.panels) do
        if panel.writer ~= nil and not sameLooks(flow, panel) then
            State.pending.dialogue = true
            return
        end
    end
end

return DialogueTab
