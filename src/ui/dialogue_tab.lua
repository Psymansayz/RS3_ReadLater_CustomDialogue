-- The Dialogue tab: the conversations as panels of lines, kept where they're being read as they change,
-- searched; and what draws the eye to the dialogue waiting to be continued out of sight.

local GamePlayer = require("src/game/player")
local History = require("src/data/history")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local S = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local Reader = S.Reader
local ICON_SIZE = S.ICON_SIZE
local OPTION_HIT_PAD = S.OPTION_HIT_PAD
local PAD = S.PAD
local PANEL_PAD = S.PANEL_PAD
local SCROLLBAR_RESERVE = S.SCROLLBAR_RESERVE
local SPRITES = S.SPRITES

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
local PANEL_HOVER_COLOUR = 0xFFFFFF1F
local PANEL_BORDER_COLOUR = 0x9A7E4EB0

-- The conversation in progress is expanded, and every other one collapsed, unless the player has
-- opened or closed it themselves: conversation -> true (opened) / false (closed).
local manuallyOpen = setmetatable({}, { __mode = "k" })

-- Whether the conversation's options box is open in game and its options can be picked in the
-- reader ("pick options in the reader" on). Such a panel stays expanded and can't be collapsed,
-- or its options would vanish from under the game's buttons.
local function hasLiveOptions(conversation)
    if not OptionButtons.enabled or S.activeWindowOn() then return false end -- picked in its own window
    for index = #conversation.lines, 1, -1 do
        local line = conversation.lines[index]
        if line.role == "choice" then return OptionButtons.isOpen(line) end
    end
    return false
end

-- A chatbox scene still going (NPCs talking in the chatbox): treated like a dialogue in progress.
local function isLiveChat(conversation)
    return Reader.chatConversation ~= nil and conversation == Reader.chatConversation()
end

-- The conversation shown expanded on its own: the latest of the dialogue in progress (or last
-- finished) and the latest chatbox scene, so starting either collapses the other.
local function latestActive()
    local dialogue = History.currentConversation()
    local chat = Reader.lastChatConversation and Reader.lastChatConversation() or nil
    if dialogue == nil or chat == nil then return dialogue or chat end
    for index = #History.conversations, 1, -1 do
        local conversation = History.conversations[index]
        if conversation == dialogue or conversation == chat then return conversation end
    end
    return dialogue
end

-- "Replace native dialogue UI" on: the dialogue in progress from the game's dialogue boxes stands in
-- for the box, so it stays expanded and can't be collapsed (a chatbox scene can).
local function isLockedOpen(conversation)
    if hasLiveOptions(conversation) then return true end
    if not OptionButtons.enabled or S.activeWindowOn() or conversation ~= History.currentConversation() then
        return false -- (with its own window on, the box is under that)
    end
    if isLiveChat(conversation) or (Reader.lastChatConversation and conversation == Reader.lastChatConversation()) then
        return false
    end
    return Reader.conversationInProgress ~= nil and Reader.conversationInProgress() == true
end

-- "Old conversations to keep" at 0: each conversation goes once it ends, so only one is ever shown.
-- It fills the Dialogue tab and is always expanded (no arrow, no collapsing).
local function singleConversation()
    return (tonumber(Settings.values.conversationsKept) or Settings.KEEP_MAX) == 0
end

local function isExpanded(conversation)
    if singleConversation() or isLockedOpen(conversation) then return true end
    local manual = manuallyOpen[conversation]
    if manual ~= nil then return manual end
    -- A chatbox scene still going stays open as new lines come, even below a newer dialogue.
    return conversation == latestActive() or isLiveChat(conversation)
end

-- The first NPC's first line, or the first line of any kind.
local function previewLine(conversation)
    for _, line in ipairs(conversation.lines) do
        if line.role == "npc" and line.speaker == conversation.title and line.text ~= "" then return line.text end
    end
    for _, line in ipairs(conversation.lines) do
        if line.text ~= nil and line.text ~= "" and not TextClean.BOX_FILLER[line.text] then return line.text end
        local chosen = line.chosen and line.options and line.options[line.chosen]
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
    if flow:Tooltip(icon, table.concat(others, "<br>")) == nil then return end
    if SPRITES.infoHover then
        icon:Subscribe(ui.Hook.ONMOUSEOVER, "read_later_info", function() icon.spriteID = SPRITES.infoHover end)
        icon:Subscribe(ui.Hook.ONMOUSELEAVE, "read_later_info", function() icon.spriteID = SPRITES.info end)
    end
end

-- Option list titles that say nothing about the options.
local GENERIC_PROMPTS = { ["Choose an option:"] = true, ["Select an Option"] = true, ["Select an option"] = true,
    ["Choose an option . . ."] = true }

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
-- prompts (a teleport's Yes/No). Lines saved before sources were recorded count as game messages:
-- until then only message and item boxes produced speakerless text.
-- Also returns true if the title is the player's name.
local function conversationTitle(conversation)
    if conversation.title ~= nil then return conversation.title, false end
    local narration = false
    for _, line in ipairs(conversation.lines) do
        if line.role == "player" then
            local name = playerNameIn(conversation)
            if name ~= "" then return name, true end
        elseif line.role == "narration" and line.source == "dialogue" then
            narration = true
        end
    end
    return narration and "Narration" or "Game message", false
end

local SOURCELESS_TITLES = { ["Game message"] = "captureMessages", ["Narration"] = "captureNarration" }

-- Title colour, and whether the panel is hidden because its kind isn't captured.
-- isPlayer: the title is the player's name (a conversation with no NPC in it).
local function titleStyle(title, isPlayer)
    if isPlayer then return Settings.values.playerColour, false end
    local setting = SOURCELESS_TITLES[title]
    if setting == nil then return S.npcColour(title), false end -- an NPC's name
    return Settings.values.messageColour, Settings.values[setting] == false
end
Reader.titleColour = function(conversation) return (titleStyle(conversationTitle(conversation))) end -- for tests

-- firstRight: space kept free on the right of the first label (for the panel's icons).
-- noNames: no speaker's name above the lines (the current dialogue's window has it as its title).
local function addLines(flow, conversation, style, firstRight, noNames)
    local v = Settings.values
    -- (the current dialogue's own window, noNames: its text in a colour of its own, as the game's box has it)
    local textColour = noNames and v.activeTextColour or v.textColour
    local gap = v.paragraphGap
    local added = 0
    -- Names centred ("centre names", set apart for the reader and the current dialogue's window).
    local centreNames = v.centreNamesReader == true
    -- centred: across the panel, so the space kept free on the right is kept on the left too.
    -- Searching: the matches highlighted (in names too), on the Dialogue page.
    local query = flow == S.dialogueFlow and S.searchText(S.search.dialogue) or ""
    local function add(text, font, colour, lineGap, right, centred)
        text = S.highlight(text, query)
        added = added + 1
        local keepRight = math.max(added == 1 and firstRight or PANEL_PAD, right or 0, flow.rightReserve or 0)
        return flow:Add(text, {
            font = font, colour = colour, gap = added == 1 and 0 or lineGap,
            indent = centred and keepRight or PANEL_PAD, right = keepRight,
            align = centred and ui.AlignMode.CENTRE or nil,
        })
    end
    -- Space left in place of a repeated speaker's name: a fraction of a line of body text. Before a new
    -- speaker's name (not the first line): a paragraph break, a blank line of body text, as well.
    local lineHeight = Flow.Measure("A", style.body, flow:Width())
    local repeatGap = math.floor(lineHeight * REPEAT_SPEAKER_GAP)
    local speakerGap = gap + lineHeight
    local lastSpeaker = nil -- speaker of the line just shown, while lines keep coming from them
    -- The text as shown: with the game's colouring if it had any and the setting keeps it.
    local function shown(line)
        if v.gameColours ~= false and line.markup ~= nil then return line.markup end
        return TextClean.escape(line.text)
    end
    -- Returns the text label's top. text is ready to show (escaped, or the game's markup).
    local function speech(speaker, text, nameColour, right)
        local textGap = gap
        if speaker ~= nil and speaker ~= "" and not noNames then
            if speaker == lastSpeaker then
                textGap = gap + repeatGap
            else
                add(TextClean.escape(speaker), style.name, nameColour, speakerGap, nil, centreNames)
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
        local chosen = line.role == "choice" and line.chosen and line.options and line.options[line.chosen]
        local nextLine = lines[index + 1]
        if chosen and nextLine and nextLine.role == "player" and nextLine.text == chosen then skip[nextLine] = true end
    end
    -- Oldest line first, or newest first with "newest at the top".
    local newestFirst = v.newestOnTop == true
    for step = 1, #lines do
        local index = newestFirst and (#lines - step + 1) or step
        local line = lines[index]
        if skip[line] then
            -- already shown as the chosen option
        elseif line.role == "choice" then
            -- A question other than "Select an Option" is kept. The option picked is shown with its
            -- number as the player's line; the others are listed by the info icon after it.
            local chosen = line.chosen and line.options and line.options[line.chosen]
            -- A generic prompt ("Choose an option:") only matters until an option is picked.
            if line.text ~= nil and line.text ~= "" and not (chosen and GENERIC_PROMPTS[line.text]) then
                add(TextClean.escape(line.text), style.body, S.dimmed(textColour), gap)
                lastSpeaker = nil
            end
            if chosen then
                -- (clear of its "i", which goes left of the room kept for the continue arrow)
                local top = speech(line.speaker, line.chosen .. ". " .. TextClean.escape(chosen), v.playerColour,
                    math.max(PANEL_PAD, flow.rightReserve or 0) + INFO_SIZE + ICON_GAP)
                addOtherOptions(flow, line, top)
            else
                -- Left without choosing (or the pick wasn't seen): every option, one per line, under the
                -- player's name since they are things the player could have said.
                local name = line.speaker ~= nil and line.speaker ~= "" and line.speaker or playerNameIn(conversation)
                local firstGap = gap
                if name ~= "" and not noNames then
                    add(TextClean.escape(name), style.name, v.playerColour, speakerGap, nil, centreNames)
                    firstGap = 0
                end
                -- Still open in game with "replace native dialogue UI" on: in the window where they're
                -- picked (liveTarget), in the options' colour, and the lines remembered so the game's
                -- buttons can be moved over them; elsewhere (the reader, with the current dialogue's own
                -- window on) dimmed like any other options.
                local open = OptionButtons.isOpen(line)
                local picked = open and flow == select(2, S.liveTarget())
                local labels, textWidths = picked and {} or nil, picked and {} or nil
                for n, option in ipairs(line.options or {}) do
                    local text = n .. ". " .. TextClean.escape(option)
                    local label = add(text, style.body, picked and v.optionColour or S.dimmed(textColour), n == 1 and firstGap or 0)
                    if labels then
                        labels[n] = label
                        -- As wide as its longest line, wrapped as the label wraps it.
                        local okWidth, lineWidth = pcall(function() return label.width end)
                        textWidths[n] = Flow.WrappedWidth(text, style.body, okWidth and lineWidth or flow:Width())
                            + OPTION_HIT_PAD
                    end
                end
                if labels then
                    flow.liveOptions = { line = line, labels = labels, textWidths = textWidths,
                        body = style.body, bold = style.bold }
                end
                lastSpeaker = nil
            end
        elseif line.role == "narration" then
            -- Box filler saved before capture skipped it is left out.
            if not TextClean.BOX_FILLER[line.text] then
                add(shown(line), style.body, S.dimmed(textColour), gap)
                lastSpeaker = nil
            end
        else
            speech(line.speaker, shown(line), line.role == "player" and v.playerColour or S.npcColour(line.speaker))
        end
    end
end

-- inProgress: the conversation is still going, so it can't be deleted yet.
-- Returns the panel's bottom on the page.
-- fill: the panel is at least as tall as the rest of the tab's view (the only one shown).
-- bare: the current dialogue's own window: always expanded, no arrow or X, no border, never
-- collapses, and no names (its title has the speaker).
local function addPanel(flow, conversation, first, style, inProgress, fill, bare)
    local v = Settings.values
    local width = flow:Width()
    local isOpen = bare or isExpanded(conversation)
    local top = flow.y + (first and 0 or PANEL_GAP)
    local x, y = PAD, flow.top + top

    -- Standing in for the game's dialogue box (the dialogue in progress, picked here: isLockedOpen): in
    -- the current dialogue window's background, fully opaque, as that window would show it.
    local panelColour = PANEL_COLOUR
    local outerBackground = flow.background
    if not bare and flow == S.dialogueFlow and isLockedOpen(conversation) then
        panelColour = (v.activeBackground & 0xFFFFFF00) | 0xFF
        flow.background = panelColour -- (behind this panel's text, for its shadow; put back after)
    end
    local background = flow:Rect(x, y, panelColour, false)
    local border = not bare and flow:Rect(x, y, PANEL_BORDER_COLOUR, true) or nil

    flow.y = top + PANEL_PAD
    local iconsWidth = bare and PANEL_PAD or PANEL_PAD + ICON_SIZE * 2 + ICON_GAP * 2
    -- Continued from here ("replace native dialogue UI": the game's continue button under it): a continue
    -- arrow (">") while the game shows a box to continue, ARROW_LINES lines of text tall, ARROW_RATIO as
    -- wide, ARROW_SPACE from the panel's bottom (its top with "newest at the top"; centred in the current
    -- dialogue's own window); in a panel shorter than that, as tall as the panel leaves with ARROW_SPACE
    -- above and below it. Its point ARROW_GAP in from the
    -- box's right edge (the window's, past the room kept for a scrollbar, for the current dialogue's window,
    -- unless a scrollbar shows there; the panel's in the reader). The lines keep clear of it at its widest. (The panel has no icons while
    -- it's continued here: no X while it's going on, no expand arrow while it can't be collapsed.)
    local continueArrow = isOpen and inProgress and OptionButtons.enabled and Settings.values.hideContinueArrow ~= true
        and OptionButtons.continueShowing()
        and flow == select(2, S.liveTarget()) and (bare or conversation == History.currentConversation())
    local ARROW_RATIO, ARROW_GAP, ARROW_LINES, ARROW_SPACE = Flow.ARROW.ratio, Flow.ARROW.gap, Flow.ARROW.lines, Flow.ARROW.space
    local arrowEdge = bare and x + width + SCROLLBAR_RESERVE + PAD or x + width
    local arrowMost = math.floor(Flow.Measure("A", style.body, flow:Width()) * ARROW_LINES)
    local function arrowWidthFor(height) return math.max(8, math.floor(height * ARROW_RATIO)) end
    if isOpen then
        -- Expanded, the lines name every speaker, so the panel starts straight with them; the
        -- first line leaves room for the icons.
        -- (the room kept free on the right: as far as the arrow at its widest comes into the panel, and a gap)
        local function reserve() return math.max(0, x + width - (arrowEdge - ARROW_GAP - arrowWidthFor(arrowMost))) + PANEL_PAD end
        local mark, startY = #flow.components, flow.y
        if continueArrow then flow.rightReserve = reserve() end
        addLines(flow, conversation, style, iconsWidth, bare)
        -- In the current dialogue's window, the arrow goes in the room kept for a scrollbar, unless the lines
        -- are too tall for the window (a scrollbar shows there): then laid out again with it left of that.
        if continueArrow and bare then
            local okView, viewHeight = pcall(function() return S.viewArea(flow.page).height end)
            if okView and type(viewHeight) == "number" and flow.top + flow.y + PANEL_PAD + PAD > viewHeight then
                arrowEdge = x + width
                for index = #flow.components, mark + 1, -1 do
                    pcall(function() flow.components[index]:Destroy() end)
                    flow.components[index] = nil
                end
                flow.y, flow.liveOptions = startY, nil
                flow.rightReserve = reserve()
                addLines(flow, conversation, style, iconsWidth, bare)
            end
        end
        flow.rightReserve = nil
    else
        local title, isPlayer = conversationTitle(conversation)
        local query = flow == S.dialogueFlow and S.searchText(S.search.dialogue) or ""
        flow:Add(S.highlight(TextClean.escape(title), query), {
            font = style.name, colour = (titleStyle(title, isPlayer)), indent = PANEL_PAD, right = iconsWidth,
        })
        flow:Add(S.highlight(TextClean.escape(previewLine(conversation)), query), {
            font = style.body, colour = v.textColour, gap = 2, indent = PANEL_PAD, right = PANEL_PAD,
            maxLines = PREVIEW_LINES,
        })
    end
    flow.y = math.max(flow.y, top + PANEL_PAD + ICON_SIZE) + PANEL_PAD -- never shorter than the icons
    if fill then
        local okView, viewHeight = pcall(function() return S.viewArea(flow.page).height end)
        if okView and type(viewHeight) == "number" then
            flow.y = math.max(flow.y, viewHeight - flow.top - PAD)
        end
    end
    local height = flow.y - top
    background:SetSize(width, height)
    if border then border:SetSize(width, height) end
    -- The continue arrow (see above).
    if continueArrow then
        local roomTop, roomBottom = y + ARROW_SPACE, y + height - ARROW_SPACE
        local arrowTall = math.max(8, math.min(arrowMost, roomBottom - roomTop))
        local arrowWidth = arrowWidthFor(arrowTall)
        local arrowY = Settings.values.newestOnTop == true and roomTop or roomBottom - arrowTall
        if bare then arrowY = math.floor(y + (height - arrowTall) / 2) end -- (the current dialogue's window: centred)
        continueArrow = flow:Chevron(arrowEdge - ARROW_GAP - arrowWidth, arrowY, arrowWidth, arrowTall)
    end
    -- Can't be collapsed: its options are picked here, or it stands in for the dialogue box.
    local fixed = function() return bare or singleConversation() or isLockedOpen(conversation) end

    local deleteX = x + width - PANEL_PAD - ICON_SIZE
    local iconY = y + PANEL_PAD
    local arrowID = isOpen and SPRITES.expanded or SPRITES.collapsed
    -- (none on the dialogue in progress picked here: always expanded, isLockedOpen)
    if arrowID and not bare and not singleConversation() and not isLockedOpen(conversation) then
        flow:Sprite(arrowID, deleteX - ICON_GAP - ICON_SIZE, iconY, ICON_SIZE)
    end

    -- The background takes the panel's clicks; labels and the arrow let them through. With clicks let
    -- through the reader, one that can't be opened or closed lets them through too.
    background.clickthrough = flow ~= S.active.flow and S.readerClickThrough() and fixed()
    if bare or conversation == History.currentConversation() then
        flow.livePanel = { conversation = conversation, background = background,
            arrow = continueArrow ~= false and continueArrow or nil }
    end
    -- No hover highlight while it can't be collapsed (while its options are picked here, the option
    -- under the mouse goes bold instead).
    background:Subscribe(ui.Hook.ONMOUSEOVER, function()
        if not fixed() then background.rgba = PANEL_HOVER_COLOUR end
    end)
    background:Subscribe(ui.Hook.ONMOUSELEAVE, function() background.rgba = panelColour end)
    background:Subscribe(ui.Hook.ONCLICK, function(_, clickX, clickY)
        -- A press on the X can reach the background too; that one is the X's.
        if type(clickX) == "number" and clickX >= width - PANEL_PAD - ICON_SIZE - 2
            and type(clickY) == "number" and clickY <= PANEL_PAD + ICON_SIZE + 2 then
            return
        end
        if fixed() then
            if Reader.debug then
                -- (debug builds: the panel's hook sees every click on it, even one let through to the game's
                -- button under it; a "continue" logged just after means it got there)
                local let = 0
                for _ in pairs(S.passThrough and S.passThrough.changed or {}) do let = let + 1 end
                local okThrough, through = pcall(function() return background.clickthrough end)
                Reader.debug.log(("option buttons: click at %s,%s on the panel; "
                    .. "panel in the %s, its clickthrough %s; pass-through %s, for the %s, generation %s (now %s), "
                    .. "chain of %s reaching the window %s, %d let through"):format(
                    tostring(clickX), tostring(clickY), flow == S.active.flow and "current dialogue window" or "reader",
                    okThrough and tostring(through) or "?", S.passThrough and "on" or "off",
                    S.passThrough and (S.passThrough.flow == S.active.flow and "current dialogue window" or "reader") or "-",
                    tostring(S.passThrough and S.passThrough.generation), tostring(S.renderGeneration),
                    tostring(S.passThrough and S.passThrough.chainLength), tostring(S.passThrough and S.passThrough.reachedRoot == true),
                    let))
            end
            return
        end
        manuallyOpen[conversation] = not isOpen
        S.renderSoon("dialogue")
    end)

    if SPRITES.delete and not inProgress and not bare then
        local delete = flow:Sprite(SPRITES.delete, deleteX, iconY, ICON_SIZE)
        delete.clickthrough = false
        if SPRITES.deleteHover then
            delete:Subscribe(ui.Hook.ONMOUSEOVER, function() delete.spriteID = SPRITES.deleteHover end)
            delete:Subscribe(ui.Hook.ONMOUSELEAVE, function() delete.spriteID = SPRITES.delete end)
        end
        delete:Subscribe(ui.Hook.ONCLICK, function()
            if conversation.onDelete then conversation.onDelete() else History.removeConversation(conversation) end
            manuallyOpen[conversation] = nil
            S.renderSoon("dialogue")
            return false
        end)
    end
    flow.background = outerBackground
    flow.panels = flow.panels or {}
    flow.panels[#flow.panels + 1] = { conversation = conversation, top = y, bottom = y + height }
    return flow.top + top + height
end

-- Where new dialogue appears: at the bottom (newest conversations below older ones), or at the top
-- with "newest at the top". The view sticks to that end: if it was there, it stays there as new
-- lines come in; scrolled away to read, it is left alone. It starts there when the window opens.
-- Each flow keeps flow.follow = { toBottom, frames }: a scroll to the new end still to be done.
local FOLLOW_FRAMES = 3

local function scrollState(page)
    local ok, top, bottom = pcall(function()
        local scroll = page._scroll
        local maxScroll = math.max(0, scroll.scrollHeight - scroll.height)
        return scroll.scrollY <= 4, scroll.scrollY >= maxScroll - 4
    end)
    if not ok then return true, true end
    return top, bottom
end

-- Sticks a flow to the end where new things appear if the view was there (atTop/atBottom, read
-- before the rebuild) or `first`. Done from the next frames, once the scroll area has taken the
-- new content height.
local function followNewest(flow, atTop, atBottom, first)
    local newestOnTop = Settings.values.newestOnTop == true
    local stick = first or (newestOnTop and atTop) or (not newestOnTop and atBottom)
    flow.follow = stick and { toBottom = not newestOnTop, frames = FOLLOW_FRAMES } or nil
end

-- The panel shown on an empty Dialogue tab: like a conversation, but its X closes it for good
-- (Settings: welcomeDismissed). Open to start with.
local WELCOME = {
    title = "Read Later",
    lines = { { role = "narration", text = "Nothing here yet. Talk to someone in game and the conversation will be saved here." } },
    onDelete = function() Settings.set("welcomeDismissed", true) end,
}
manuallyOpen[WELCOME] = true

-- Where the Dialogue tab is being read, kept as the reader rebuilds: at the end where new things appear
-- (stick: it follows them), or else the conversation panel at the top of the view and how far down from
-- the view's top it starts (offset, negative if it starts above it), so new conversations above it
-- don't push the text being read away. Panels are known by their saved id and start time (the same
-- across a reload of the history, unlike the tables). savedView keeps it while the window is made again
-- (logout, world hop, a change of the game's dialogue style), for the next one.

local function panelKey(conversation)
    if conversation.id == nil then return conversation end
    return tostring(conversation.id) .. ":" .. tostring(conversation.startedAt)
end

local function captureView(flow)
    local atTop, atBottom = scrollState(flow.page)
    local newestOnTop = Settings.values.newestOnTop == true
    if (newestOnTop and atTop) or (not newestOnTop and atBottom) then return { stick = true } end
    local okY, scrollY = pcall(function() return flow.page._scroll.scrollY end)
    scrollY = okY and type(scrollY) == "number" and scrollY or 0
    for _, panel in ipairs(flow.panels or {}) do
        if panel.bottom > scrollY then
            return { key = panelKey(panel.conversation), offset = panel.top - scrollY, scrollY = scrollY }
        end
    end
    return { scrollY = scrollY }
end

-- After a rebuild: the view back where it was being read (captureView), or at the new end.
local function restoreView(flow, view)
    if view.stick then
        local newestOnTop = Settings.values.newestOnTop == true
        flow.follow = { toBottom = not newestOnTop, frames = FOLLOW_FRAMES }
        return
    end
    local position = view.scrollY
    for _, panel in ipairs(flow.panels or {}) do
        if view.key ~= nil and panelKey(panel.conversation) == view.key then position = panel.top - view.offset end
    end
    flow.follow = position ~= nil and { position = math.max(0, math.floor(position)), frames = FOLLOW_FRAMES } or nil
end

local function conversationMatches(conversation, query)
    if S.lineMatches((conversationTitle(conversation)), query) then return true end
    for _, line in ipairs(conversation.lines) do
        if S.lineMatches(line.text, query) or S.lineMatches(line.speaker, query) then return true end
        for _, option in ipairs(line.options or {}) do
            if S.lineMatches(option, query) then return true end
        end
    end
    return false
end

-- The dialogue in progress, when its options are picked and it's continued here ("replace native dialogue
-- UI" on, without the current dialogue's own window): never filtered away, as it has to be seen.
local function keptBySearch(conversation)
    return OptionButtons.enabled and not S.activeWindowOn() and conversation == History.currentConversation()
        and Reader.conversationInProgress ~= nil and Reader.conversationInProgress() == true
end

local function renderDialogue()
    if S.dialogueFlow == nil then return end
    S.dialogueFlow.liveOptions, S.dialogueFlow.livePanel = nil, nil
    S.renderGeneration = S.renderGeneration + 1
    local v = Settings.values
    local style = S.textStyle()
    local flow = S.dialogueFlow
    local newestOnTop = v.newestOnTop == true
    -- Where it's being read: from the last window's (when it's just been made again), or the view now.
    local view = S.pendingView or (not S.firstDialogueRender and captureView(flow)) or { stick = true }
    S.pendingView = nil
    flow:Clear()

    local conversations = History.conversations
    local shown = {}
    local query = S.searchText(S.search.dialogue)
    local searching, found = query ~= "", 0
    -- Nothing saved yet: a panel saying so, until its X closes it for good.
    if #conversations == 0 and v.welcomeDismissed ~= true and not searching then shown[1] = WELCOME end
    for step = 1, #conversations do
        local index = newestOnTop and (#conversations - step + 1) or step
        local conversation = conversations[index]
        local _, hidden = titleStyle(conversationTitle(conversation))
        -- Searching: only the conversations with a matching line (and the one that has to be seen).
        local match = searching and not hidden and conversationMatches(conversation, query)
        if match then found = found + 1 end
        if not hidden and (not searching or match or keptBySearch(conversation)) then
            shown[#shown + 1] = conversation
        end
    end
    if searching and found == 0 then S.noMatches(flow, S.search.dialogue, "conversations") end
    -- One conversation at a time ("old conversations to keep" at 0): it fills the tab.
    local fill = singleConversation() and #shown == 1
    for position, conversation in ipairs(shown) do
        local inProgress = (conversation == History.currentConversation()
            and Reader.conversationInProgress ~= nil and Reader.conversationInProgress())
            or isLiveChat(conversation)
        addPanel(flow, conversation, position == 1, style, inProgress, fill)
    end
    flow:Finish()
    restoreView(flow, view)
    S.firstDialogueRender = false
end

-- Scrolls a flow to its new end (or follow.position), for a few frames (layout can lag).
local function applyFollow(flow)
    local follow = flow and flow.follow
    if follow == nil then return end
    local page = flow.page
    pcall(function()
        S.refreshScroll(page)
        page:SetScrollPosition(follow.position or (follow.toBottom and math.maxinteger or 0))
    end)
    follow.frames = follow.frames - 1
    if follow.frames <= 0 then flow.follow = nil end
end

-- The separate dialogue window's title bar and borders flash too (tinted gold, in turn) while the dialogue
-- waiting in it is scrolled out of view (own: that window then, else nil), until the mouse goes over the
-- window or it's clicked: noticed, they stop, and don't start again until the dialogue's been in view or
-- the box has gone. A see-through layer of ours over the window notices that (hooks run on see-through
-- layers; clicks still go through it to what's under it). windowFlash: { window, saved = { part ->
-- rgba }, time, on, noticed, overlay }.
function Reader.tickWindowFlash(dt, own)
    local PARTS = { "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight", "titleText",
        "topLeft", "topBorder", "topRight", "leftBorder", "rightBorder", "bottomLeft", "bottomBorder", "bottomRight" }
    local FLASH_EVERY, FLASH_COLOUR = 0.5, 0xFAD794FF
    local wf = Reader.windowFlash or {}
    Reader.windowFlash = wf
    local window = own and own.window or nil
    if window == nil then wf.noticed = nil end -- (the dialogue seen, or the box gone: may flash again)
    local wanted = window ~= nil and not wf.noticed
    if wf.window ~= nil and (not wanted or wf.window ~= window) then
        for part, colour in pairs(wf.saved or {}) do pcall(function() part.rgba = colour end) end
        if wf.overlay ~= nil then pcall(function() wf.overlay:Destroy() end) end
        wf.window, wf.saved, wf.overlay, wf.on = nil, nil, nil, false
    end
    if not wanted then return end
    if wf.window == nil then
        wf.window, wf.saved, wf.time, wf.on = window, {}, 0, false
        for _, name in ipairs(PARTS) do
            local part = window[name]
            if part ~= nil then pcall(function() wf.saved[part] = part.rgba end) end
        end
        pcall(function()
            local overlay = ui.Layer.new(window.root)
            overlay:SetPos(0, 0)
            overlay:SetSize(0, 0, 1.0, 1.0)
            overlay.clickthrough = true
            local function noticed()
                wf.noticed = true
                return false
            end
            for _, hook in ipairs({ ui.Hook.ONMOUSEOVER, ui.Hook.ONMOUSEREPEAT, ui.Hook.ONCLICK }) do
                overlay:Subscribe(hook, noticed)
            end
            if S.dialogueFlow ~= nil then S.bindWheel(overlay, S.dialogueFlow.page) end
            wf.overlay = overlay
        end)
    end
    pcall(function() wf.overlay:MoveToFront() end)
    wf.time = wf.time + (dt or 0)
    local on = math.floor(wf.time / FLASH_EVERY) % 2 == 0
    if on == wf.on then return end
    wf.on = on
    for part, colour in pairs(wf.saved) do pcall(function() part.rgba = on and FLASH_COLOUR or colour end) end
end

-- Every frame: while the dialogue in progress is picked in the reader's Dialogue tab (or the separate
-- dialogue window) and waits on the game's box, but can't be seen, what leads to it flashes, twice a
-- second: the Dialogue tab (the chosen tab's look, its name in gold) with another tab chosen; the
-- scrollbar's arrow towards it (tinted gold) with its panel scrolled out of view. flash: { thing, kind ("tab" or "arrow"), time, on, colour }.
function Reader.tickDialogueFlash(dt)
    local FLASH_EVERY, FLASH_COLOUR = 0.5, 0xFAD794FF
    local flash = Reader.flash or {}
    Reader.flash = flash
    local thing, kind = nil, nil
    local target, own = Reader.targetKey(), S.separate.dialogue
    local open = S.wantOpen and (target == "reader" or (target == "separate:dialogue" and own ~= nil and own.closed ~= true))
    if open and OptionButtons.enabled and S.dialogueFlow ~= nil and Reader.boxOnScreen ~= nil and Reader.boxOnScreen() ~= nil then
        if target == "reader" and S.openTabKey ~= "dialogue" then
            pcall(function()
                for index, key in ipairs(S.tabKeys) do
                    if key == "dialogue" then thing, kind = S.tabs.tabs[index], "tab" end
                end
            end)
        else
            local livePanel = S.dialogueFlow.livePanel
            pcall(function()
                if livePanel == nil then return end -- (nothing waiting in it)
                local scroll, panel = S.dialogueFlow.page._scroll, livePanel.background
                local top, bottom = scroll.scrollY or 0, (scroll.scrollY or 0) + scroll.height
                local shown = math.min(bottom, panel.y + panel.height) - math.max(top, panel.y)
                if shown >= math.min(panel.height, 20) then return end
                thing, kind = panel.y < top and scroll.upArrow or scroll.downArrow, "arrow"
            end)
        end
    end
    -- (the separate dialogue window's frame too, while its dialogue is scrolled out of view)
    Reader.tickWindowFlash(dt, kind == "arrow" and target == "separate:dialogue" and own or nil)
    -- (stopped, or something else flashing now: the one flashing back to its own look)
    if flash.thing ~= nil and flash.thing ~= thing then
        if flash.catcher ~= nil then pcall(function() flash.catcher:Destroy() end) end
        flash.catcher = nil
        local was, wasKind, colour = flash.thing, flash.kind, flash.colour
        pcall(function()
            if wasKind == "tab" then
                was.label.rgba = colour
                S.tabs:_UpdateTab(was)
            else
                was.rgba = colour
            end
        end)
        flash.thing, flash.on = nil, false
    end
    if thing == nil then return end
    if flash.thing == nil then
        flash.thing, flash.kind, flash.time, flash.on = thing, kind, 0, false
        pcall(function() flash.colour = kind == "tab" and thing.label.rgba or thing.rgba end)
        -- A flashing arrow clicked: scrolled straight to the waiting dialogue's panel (all of it in view, from
        -- the side it was on), not by PrettyUI's step.
        -- Workaround: extra listeners on PrettyUI's arrow don't fire, so a layer of our own over the arrow
        -- takes the click (kept over it as it moves; gone with the flash).
        if kind == "arrow" then
            local up = false
            pcall(function() up = thing == S.dialogueFlow.page._scroll.upArrow end)
            pcall(function()
                local catcher = ui.Layer.new(thing.parent)
                catcher.clickthrough = false
                S.bindWheel(catcher, S.dialogueFlow.page)
                catcher:Subscribe(ui.Hook.ONCLICK, function()
                    pcall(function()
                        local scroll, panel = S.dialogueFlow.page._scroll, S.dialogueFlow.livePanel.background
                        local position = up and panel.y or panel.y + panel.height - scroll.height
                        S.dialogueFlow.follow = { position = math.max(0, math.floor(position)), frames = FOLLOW_FRAMES }
                    end)
                    return false
                end)
                flash.catcher = catcher
            end)
        end
    end
    if flash.catcher ~= nil then
        pcall(function()
            local catcher = flash.catcher
            if catcher.x ~= thing.x or catcher.y ~= thing.y then catcher:SetPos(thing.x, thing.y) end
            if catcher.width ~= thing.width or catcher.height ~= thing.height then catcher:SetSize(thing.width, thing.height) end
            catcher:MoveToFront()
        end)
    end
    flash.time = flash.time + (dt or 0)
    local on = math.floor(flash.time / FLASH_EVERY) % 2 == 0
    if on == flash.on then return end
    flash.on = on
    pcall(function()
        if kind == "arrow" then
            thing.rgba = on and FLASH_COLOUR or flash.colour
        elseif on then
            for part, sprite in pairs({ left = id.Sprite.RS3_PARENT_TAB_CURRENT_LEFT,
                middle = id.Sprite.RS3_PARENT_TAB_CURRENT_TILE, right = id.Sprite.RS3_PARENT_TAB_CURRENT_RIGHT }) do
                thing[part].spriteID = sprite
            end
            thing.label.rgba, thing.label.alpha = FLASH_COLOUR, 1
        else
            thing.label.rgba = flash.colour
            S.tabs:_UpdateTab(thing)
        end
    end)
end

DialogueTab.addPanel = addPanel
DialogueTab.applyFollow = applyFollow
DialogueTab.captureView = captureView
DialogueTab.followNewest = followNewest
DialogueTab.isLiveChat = isLiveChat
DialogueTab.playerNameIn = playerNameIn
DialogueTab.renderDialogue = renderDialogue
DialogueTab.scrollState = scrollState
DialogueTab.singleConversation = singleConversation

return DialogueTab
