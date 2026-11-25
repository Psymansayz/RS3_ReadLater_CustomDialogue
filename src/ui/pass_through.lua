-- Lets the player pick and continue dialogue from inside the reader when it replaces the game's dialogue box. The
-- game's own option and continue buttons are laid under the lines that show them, and clicks on those lines are let
-- through to the game.

local OptionButtons = require("src/game/option_buttons")
local QuestHelper = require("src/game/quest_helper")
local NativePlus = require("src/ui/native_plus")
local Rects = require("src/game/rects")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")

local PassThrough = {}

-- The flow of the window where dialogue is picked keeps the live option lines (flow.liveOptions) and the panel of the
-- conversation in progress (flow.livePanel), so the game's buttons can be laid under them.

-- A version of a colour that is easy to tell apart from it, darker for light colours and lighter for dark ones.
local function hoverShade(colour)
    local r, g, b = (colour >> 24) & 0xFF, (colour >> 16) & 0xFF, (colour >> 8) & 0xFF
    local light = State.brightness(colour) > 140
    local function channel(c)
        return math.floor(light and c * 2 / 3 or c + (255 - c) / 2)
    end
    return (channel(r) << 24) | (channel(g) << 16) | (channel(b) << 8) | (colour & 0xFF)
end

local MIN_OPTION_HEIGHT = 6 -- a line with less than this much in view isn't made clickable

-- Native +'s button for this option or the continue button, if it has one.
local function nativeButton(flow, index)
    if index == "continue" then return NativePlus.continueButton() end
    local buttons = flow and flow.liveOptions and flow.liveOptions.buttons
    return buttons and buttons[index]
end

-- Highlights the option under the mouse by making it bold, or recolouring it in a font with no bold.
OptionButtons.onHover = function(index, over)
    local flow = select(2, State.targetWindow())
    local button = nativeButton(flow, index)
    if button ~= nil then NativePlus.setButtonState(button, "over", over) end
    local liveOptions = flow and flow.liveOptions
    local label = liveOptions and liveOptions.labels[index]
    if label == nil then return end
    if liveOptions.bold.id ~= liveOptions.body.id then
        label.font = (over and liveOptions.bold or liveOptions.body).id
    else
        local colour = Settings.values.optionColour
        label.rgba = over and hoverShade(colour) or colour
    end
end

-- Shows Native +'s buttons pressed while the game's buttons under them are pressed.
OptionButtons.onPress = function(index, pressed)
    local button = nativeButton(select(2, State.targetWindow()), index)
    if button ~= nil then NativePlus.setButtonState(button, "pressed", pressed) end
end

-- How far a scrolled page's content is drawn above where its components report themselves, since the positions
-- the game reports leave out the scroll offset.
local function scrollShift(page)
    return page._scroll.scrollY
end

-- A component either takes all clicks or none, so while options are live the components over the lines let clicks
-- through and invisible blockers behind the window catch clicks everywhere else in it.

-- The blockers are kept between pass-throughs on the same window, and destroyed on release or for another window.
local blockers, blockersRoot = {}, nil

-- The pass-through in use: the window letting clicks through, its flow and the area it covers.
local passThrough = nil

-- Destroys the blockers past the first count.
local function trimBlockers(count)
    for index = #blockers, count + 1, -1 do
        blockers[index]:Destroy()
        blockers[index] = nil
    end
end

local function stopPassThrough()
    local current = passThrough
    if current == nil then return end
    for component, previous in pairs(current.changed) do component.clickthrough = previous end
    passThrough = nil
end

local function overlaps(component, linesBounds)
    local position = component.xyGlobal
    return position.x < linesBounds.x + linesBounds.width and linesBounds.x < position.x + component.width
        and position.y < linesBounds.y + linesBounds.height and linesBounds.y < position.y + component.height
end

-- Places blockers behind the window everywhere except the given rows, reusing the ones already made.
-- Returns whether any new ones were made, so the window can be raised above them.
local function placeBlockers(target, flow, area, rects)
    local rows = {}
    for _, rect in pairs(rects) do rows[#rows + 1] = rect end
    table.sort(rows, function(a, b) return a.y < b.y end)
    local parent = target.root.parent
    local origin = parent.xyGlobal
    local used, made = 0, false
    local function blocker(x, y, width, height)
        if width <= 0 or height <= 0 then return end
        used = used + 1
        local layer = blockers[used]
        if layer == nil then
            layer = State.PrettyUI.NewComponent(ui.Layer, parent)
            layer.clickthrough = false
            State.bindWheel(layer, flow.page)
            blockers[used], made = layer, true
        end
        layer:SetPos(x - origin.x, y - origin.y)
        layer:SetSize(width, height)
    end
    local right, bottom = area.x + area.width, area.y + area.height
    local above = area.y
    for _, row in ipairs(rows) do
        blocker(area.x, above, area.width, row.y - above)                          -- above this row (or between rows)
        blocker(area.x, row.y, row.x - area.x, row.height)                         -- left of it
        blocker(row.x + row.width, row.y, right - (row.x + row.width), row.height) -- right of it
        above = math.max(above, row.y + row.height)
    end
    blocker(area.x, above, area.width, bottom - above)                             -- below the last
    trimBlockers(used)
    return made
end

-- Lets clicks through the window to the given areas, working out the components to change only when the lines'
-- container changes, so scrolling just moves the blockers.
local windowArea = {} -- reused every frame, and copied where it is kept
local function startPassThrough(target, flow, rects, linesContainer, shift)
    local root = target.root
    local position = root.xyGlobal
    local area = windowArea
    area.x, area.y, area.width, area.height = position.x, position.y, root.width, root.height
    local current = passThrough
    if current ~= nil and current.root == root and current.flow == flow
        and current.linesContainer == linesContainer then
        if Rects.same(area, current.area) and Rects.sameSet(rects, current.rects) then return end
        current.area, current.rects = Rects.copyOne(area), Rects.copySet(rects)
        if placeBlockers(target, flow, area, rects) then target:Show() end
        return
    end
    stopPassThrough()
    if blockersRoot ~= root then
        trimBlockers(0)
        blockersRoot = root
    end
    passThrough = { root = root, flow = flow, linesContainer = linesContainer, area = Rects.copyOne(area),
        rects = Rects.copySet(rects), changed = {} }
    local changed = passThrough.changed
    local function letThrough(component)
        if changed[component] == nil and component.clickthrough ~= true then
            changed[component] = component.clickthrough
            component.clickthrough = true
        end
    end

    -- Let through every container from the line out to the window, and anything inside them covering the lines.
    local chain = {}
    local component = linesContainer
    while component ~= nil do
        chain[#chain + 1] = component
        if component == root then break end
        component = component.parent
    end
    -- The content's own children report unscrolled positions, so they are compared with the unscrolled lines.
    local content = flow.page.content
    local linesBounds = Rects.bounds(rects)
    local unscrolled = { x = linesBounds.x, y = linesBounds.y + shift, width = linesBounds.width,
        height = linesBounds.height }
    for _, container in ipairs(chain) do
        letThrough(container)
        local covered = container == content and unscrolled or linesBounds
        container:IterateDynamicComponents(function(child)
            if overlaps(child, covered) then letThrough(child) end
            return false
        end)
    end
    -- Raise the window above any new blockers.
    if placeBlockers(target, flow, area, rects) then target:Show() end
end

-- The option lines' clickable areas, reused every frame: what keeps them for later keeps its own copy.
local optionRects, optionRectPool = {}, {}

-- Lays the game's option buttons under the option lines in view and lets clicks through, returning true if they're
-- in place.
local function placeOptionButtons(target, flow, bounds)
    local liveOptions = flow and flow.liveOptions
    if liveOptions == nil or not OptionButtons.isLive(liveOptions.line) then
        return false
    end
    local page = flow.page
    -- The page's own box is what's on screen, while its content scrolls inside it.
    local area = State.viewArea(page)
    local viewTop, viewBottom = area.xyGlobal.y, area.xyGlobal.y + area.height
    local shift = scrollShift(page)
    local rects, anyLabel = optionRects, nil
    for index in pairs(rects) do rects[index] = nil end
    for index, label in pairs(liveOptions.labels) do
        -- Native + puts the game's button under the whole of its own button.
        local hit = liveOptions.areas and liveOptions.areas[index] or label
        local position = hit.xyGlobal
        local x, y, width, height = position.x, position.y - shift, hit.width, hit.height
        -- Only the part of the line in view can be clicked.
        local top, bottom = math.max(y, viewTop), math.min(y + height, viewBottom)
        if label.visibleGlobal == true and bottom - top >= MIN_OPTION_HEIGHT then
            -- Fit the area to the option's text.
            local rect = optionRectPool[index] or {}
            optionRectPool[index] = rect
            rect.x, rect.y = math.floor(x), math.floor(top)
            rect.width = math.floor(math.min(width, liveOptions.textWidths[index]))
            rect.height = math.floor(bottom - top)
            rects[index] = rect
            anyLabel = anyLabel or label
        end
    end
    if anyLabel ~= nil and OptionButtons.placeAll(rects, bounds) then
        startPassThrough(target, flow, rects, anyLabel.parent, shift)
        return true
    end
    return false
end

-- Reused for each call, since what keeps them keeps its own copy.
local continueRows, continueRect = {}, {}

-- Lays the game's continue button under whatever continues the conversation in this window, returning true if it is
-- in place.
local function placeContinueButton(target, flow, bounds)
    local livePanel = flow and flow.livePanel or nil
    local shift = livePanel and scrollShift(flow.page)
    local rect = nil
    if livePanel ~= nil and target == State.active.window and Settings.nativePlus() then
        -- Native + continues only from its own continue button, like the game's box, and from nothing until it shows.
        rect = NativePlus.continueRect()
    elseif livePanel ~= nil then
        -- Otherwise the panel of the conversation in progress continues it, once enough of it is in view.
        local area, panel = State.viewArea(flow.page), livePanel.background
        local position = panel.xyGlobal
        local top = math.max(position.y - shift, area.xyGlobal.y)
        local bottom = math.min(position.y - shift + panel.height, area.xyGlobal.y + area.height)
        local inView = panel.visibleGlobal == true and bottom - top >= MIN_OPTION_HEIGHT
        if inView and target == State.active.window then
            -- Cover everything but a visible scrollbar, whose arrows must still scroll.
            local scroll = target._scroll
            local width = bounds.width - (scroll.scrollbarVisible and State.SCROLLBAR_RESERVE or 0)
            rect = continueRect
            rect.x, rect.y, rect.width, rect.height = math.floor(bounds.x), math.floor(bounds.y), math.floor(width),
                math.floor(bounds.height)
        elseif inView then
            -- Elsewhere the panel is covered out to its continue arrow, which can reach past its right edge.
            local right = position.x + panel.width
            local arrow = livePanel.arrow
            if arrow ~= nil then right = math.max(right, arrow.xyGlobal.x + arrow.width) end
            rect = continueRect
            rect.x, rect.y, rect.width, rect.height = math.floor(position.x), math.floor(top),
                math.floor(right - position.x), math.floor(bottom - top)
        end
    end
    if rect == nil then
        OptionButtons.placeContinue(nil)
        return false
    end
    if not OptionButtons.placeContinue(rect, bounds) then return false end
    continueRows[1] = rect
    startPassThrough(target, flow, continueRows, livePanel.background.parent, shift)
    return true
end

-- What was found of Quest Helper's highlights on the live options: the flow and options they belong to, the marks
-- drawn over the options, their colours, Quest Helper's highlights, whether the marks are shown, and how long the
-- game's box has been searched. It is forgotten when the options change or their flow is drawn again.
local quest = {}

-- Looks for Quest Helper's highlights on the live options, and marks the options it highlights.
local function findQuestHighlights(flow, liveOptions, interfaceID, optionIDs)
    local colours, highlights = QuestHelper.highlights(interfaceID, optionIDs)
    if colours == nil then return end
    local marks = {}
    for index, colour in pairs(colours) do
        local label = liveOptions.labels[index]
        if label ~= nil then
            local covered = liveOptions.areas and liveOptions.areas[index] or label
            local width = liveOptions.areas and covered.width or liveOptions.textWidths[index]
            marks[index] = flow:Rect(covered.x, covered.y, colour, false)
            marks[index]:SetSize(width, covered.height)
        else
            colours[index], highlights[index] = nil, nil
        end
    end
    quest.marks, quest.colours, quest.highlights, quest.shown = marks, colours, highlights, true
end

local function showQuestMarks(shown)
    quest.shown = shown
    for _, mark in pairs(quest.marks) do mark.hidden = not shown end
end

-- Draws Quest Helper's highlights over the options in the reader, as it draws them on the game's box. Quest Helper
-- draws its highlight a little after the options show, so the game's box is searched every frame for a while after
-- new options come. What was found stays marked until the options change, its colour following the highlight's as
-- it pulses.
local QUEST_LOOK_SECONDS = 1.5
function PassThrough.tickQuestHighlights(dt)
    local flow = select(2, State.targetWindow())
    local liveOptions = flow and flow.liveOptions
    if liveOptions == nil then return end
    if quest.options ~= liveOptions then quest = { flow = flow, options = liveOptions } end
    local interfaceID, optionIDs = nil, nil
    if Settings.values.showQuestHelper then
        interfaceID, optionIDs = OptionButtons.liveInterface(liveOptions.line)
    end
    if interfaceID == nil then
        if quest.shown then showQuestMarks(false) end
        return
    end
    if quest.marks == nil then
        local searchSeconds = quest.searchSeconds or 0
        if searchSeconds > QUEST_LOOK_SECONDS then return end
        quest.searchSeconds = searchSeconds + dt
        findQuestHighlights(flow, liveOptions, interfaceID, optionIDs)
        return
    end
    if not quest.shown then showQuestMarks(true) end
    local colours, marks = quest.colours, quest.marks
    for index, highlight in pairs(quest.highlights) do
        local colour = QuestHelper.colourOf(highlight)
        if colour ~= nil and colour ~= colours[index] then
            colours[index] = colour
            marks[index].rgba = colour
        end
    end
end

-- Where the game's dialogue box goes under the window dialogue is picked in, or nil while that window is hidden.
-- The box's frame showed as a thin line above the window's top border, so it starts a little below the top.
local BOX_TOP_INSET = 4

local boxRect = {} -- reused every frame, and copied where it is kept
local function boxBounds(target, shown)
    if not shown or target.root.hidden then return nil end
    local scrollRoot, top = target._scroll.root, target.root.xyGlobal.y + BOX_TOP_INSET
    -- Native + leaves room for its head rings and continue button, and the box goes under those too.
    local nativeRoom = target == State.active.window and State.active.contentInsets or nil
    local left, right = nativeRoom and nativeRoom.left or 0, nativeRoom and nativeRoom.right or 0
    local scrollRootPosition = scrollRoot.xyGlobal
    local bottom = scrollRootPosition.y + scrollRoot.height + (nativeRoom and nativeRoom.bottom or 0)
    local bounds = boxRect
    bounds.x, bounds.y = scrollRootPosition.x - left, top
    bounds.width, bounds.height = scrollRoot.width + left + right, bottom - top
    return bounds
end

-- Runs every frame while a box is up to lay the game's dialogue box and its buttons under the right window.
function PassThrough.placeBox(target, flow, shown)
    local bounds = target ~= nil and boxBounds(target, shown) or nil
    OptionButtons.cover(bounds)
    -- The game doesn't re-lay out a box moved away mid-dialogue, so the window's close button is hidden meanwhile.
    local onDialogue = target ~= State.windowOf("reader") or State.openTabKey == "dialogue"
    local closeHiddenWindow = OptionButtons.covering() and onDialogue and target or nil
    if closeHiddenWindow ~= State.closeHiddenWindow then
        if State.closeHiddenWindow ~= nil then WindowStyle.setCloseHidden(State.closeHiddenWindow, false) end
        if closeHiddenWindow ~= nil then WindowStyle.setCloseHidden(closeHiddenWindow, true) end
        State.closeHiddenWindow = closeHiddenWindow
    end
    -- Scrolling over a game button scrolls the window's text.
    OptionButtons.onWheel = flow and flow.page._onScrollWheel or nil
    local placed = bounds ~= nil
        and (placeOptionButtons(target, flow, bounds) or placeContinueButton(target, flow, bounds))
    if not placed then PassThrough.release() end
end

-- Stops the pass-through on a flow before its lines are drawn again, and forgets the Quest Helper marks the drawing
-- destroys, so the options drawn again are searched again.
function PassThrough.beforeRender(flow)
    if passThrough ~= nil and passThrough.flow == flow then stopPassThrough() end
    if quest.flow == flow then quest = {} end
end
-- Puts everything back, so clicks and the game's buttons go back to normal.
function PassThrough.release()
    stopPassThrough()
    trimBlockers(0)
    blockersRoot = nil
    OptionButtons.clear()
end

return PassThrough
