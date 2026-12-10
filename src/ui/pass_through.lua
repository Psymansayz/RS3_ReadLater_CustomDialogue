-- Lets the player pick and continue dialogue from inside our window when it replaces the game's dialogue box. The
-- game's own option and continue buttons are laid under the lines that show them, and clicks on those lines are let
-- through to the game.

local DialogueBoxes = require("src/game/dialogue_boxes")
local OptionButtons = require("src/game/option_buttons")
local QuestHelper = require("src/game/quest_helper")
local NativePlus = require("src/ui/native_plus")
local Rects = require("src/game/rects")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")

local PassThrough = {}

-- The flow of the window where dialogue is picked keeps two records for this module, both set by dialogue_tab.lua, so
-- the game's buttons can be laid under what they describe.
-- flow.pickableOptions is the pickable options: line (the options line), labels (each option's text), textWidths (how
-- wide each option's clickable part is), body and bold (the fonts a label swaps between), buttons (the options drawn
-- as buttons, or nil) and areas (the component each option is clicked on). areas[n] is the option's button row, or
-- the label itself when the options aren't drawn as buttons. All but line, body and bold are by option number.
-- flow.currentPanel is the current conversation's panel. In the custom dialogue box it is only { background, arrow };
-- on the Dialogue tab it is the conversation's whole panel, of which only those two fields are read here.

-- The names used here for places on screen: windowRect is our window's rectangle, scrollArea is the page's scroll
-- area (a component), boxBounds is where the game's box goes under the window, an optionArea is the component an
-- option is clicked on, and clickRects are the rectangles clicks are let through, which the game's buttons go under.

local MIN_OPTION_HEIGHT = 6 -- a line with less than this much in view isn't made clickable
-- A colour brighter than this (State.brightness, from 0 to 255) counts as light.
local LIGHT_ABOVE = 140

-- Native +'s button for this option or the continue button, if it has one.
local function nativeButton(flow, index)
    if index == "continue" then return NativePlus.continueButton() end
    local buttons = flow and flow.pickableOptions and flow.pickableOptions.buttons
    return buttons and buttons[index]
end

-- Requiring this module sets OptionButtons.onHover and onPress here; placeBox sets OptionButtons.onWheel.

-- Gives the option or continue button under the mouse its hover look when it is drawn as a button, and highlights
-- an option's text by making it bold, or by recolouring it in a font with no bold.
OptionButtons.onHover = function(index, over)
    local flow = State.targetFlow()
    local button = nativeButton(flow, index)
    if button ~= nil then NativePlus.setButtonState(button, "over", over) end
    local pickableOptions = flow and flow.pickableOptions
    local label = pickableOptions and pickableOptions.labels[index]
    if label == nil then return end
    if pickableOptions.bold.id ~= pickableOptions.body.id then
        label.font = (over and pickableOptions.bold or pickableOptions.body).id
    elseif over then
        -- Shade the colour darker if it is light and lighter if dark, so it is easy to tell apart.
        local colour = Settings.values.optionColour
        local light = State.brightness(colour) > LIGHT_ABOVE
        local function channel(c)
            return math.floor(light and c * 2 / 3 or c + (255 - c) / 2)
        end
        label.rgba = (channel((colour >> 24) & 0xFF) << 24) | (channel((colour >> 16) & 0xFF) << 16)
            | (channel((colour >> 8) & 0xFF) << 8) | (colour & 0xFF)
    else
        label.rgba = Settings.values.optionColour
    end
end

-- Shows Native +'s buttons pressed while the game's buttons under them are pressed.
OptionButtons.onPress = function(index, pressed)
    local button = nativeButton(State.targetFlow(), index)
    if button ~= nil then NativePlus.setButtonState(button, "pressed", pressed) end
end

-- A component either takes all clicks or none, so while options are pickable the components over the lines let clicks
-- through and invisible blockers behind the window catch clicks everywhere else in it.

-- The blockers are kept between pass-throughs on the same window, and destroyed on release or for another window.
local blockers, blockersRoot = {}, nil

-- The pass-through in use, or nil. Its fields: root (the root of the window letting clicks through), flow,
-- linesContainer (the parent of the lines clicked on), previousClickthrough (each component changed, with the
-- clickthrough value to give it back), windowRect and clickRects (what the blockers were last placed for).
local active = nil

-- Destroys the blockers past the first count.
local function trimBlockers(count)
    for index = #blockers, count + 1, -1 do
        blockers[index]:Destroy()
        blockers[index] = nil
    end
end

-- Gives the window's components their own clickthrough values back. Unlike PassThrough.release, it keeps the
-- blockers for the next pass-through and leaves the game's buttons where they are.
local function stopPassThrough()
    if active == nil then return end
    for component, previous in pairs(active.previousClickthrough) do component.clickthrough = previous end
    active = nil
end

-- Places blockers behind the window everywhere except the given rectangles, reusing the ones already made.
-- Returns whether any new ones were made, so the window can be raised above them. The rectangles are keyed by option
-- number (the continue button's is 1), some missing while out of view, and options run down the window in that order.
local function placeBlockers(target, flow, windowRect, clickRects)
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
    local right, bottom = windowRect.x + windowRect.width, windowRect.y + windowRect.height
    local above = windowRect.y
    for index = 1, DialogueBoxes.MAX_OPTIONS do
        local row = clickRects[index]
        if row ~= nil then
            blocker(windowRect.x, above, windowRect.width, row.y - above)              -- above this row (or between)
            blocker(windowRect.x, row.y, row.x - windowRect.x, row.height)             -- left of it
            blocker(row.x + row.width, row.y, right - (row.x + row.width), row.height) -- right of it
            above = math.max(above, row.y + row.height)
        end
    end
    blocker(windowRect.x, above, windowRect.width, bottom - above)                 -- below the last
    trimBlockers(used)
    return made
end

local windowRectNow = {} -- reused every frame, and copied where it is kept

-- Lets clicks through the window to the given rectangles, working out the components to change only when the lines'
-- container changes, so scrolling just moves the blockers.
local function startPassThrough(target, flow, clickRects, linesContainer, scrollY)
    local root = target.root
    local position = root.xyGlobal
    local windowRect = windowRectNow
    windowRect.x, windowRect.y, windowRect.width, windowRect.height = position.x, position.y, root.width, root.height
    if active ~= nil and active.root == root and active.flow == flow and active.linesContainer == linesContainer then
        -- The same lines in the same window need new blockers only when the window or the rectangles moved.
        if Rects.same(windowRect, active.windowRect) and Rects.sameSet(clickRects, active.clickRects) then return end
    else
        stopPassThrough()
        if blockersRoot ~= root then
            trimBlockers(0)
            blockersRoot = root
        end
        active = { root = root, flow = flow, linesContainer = linesContainer, previousClickthrough = {} }
        local previousClickthrough = active.previousClickthrough
        local function letThrough(component)
            if previousClickthrough[component] == nil and component.clickthrough ~= true then
                previousClickthrough[component] = component.clickthrough
                component.clickthrough = true
            end
        end

        -- The content's own children report unscrolled positions, so they are compared with the unscrolled lines.
        local content = flow.page.content
        local linesRect = Rects.bounds(clickRects)
        local unscrolledLinesRect = { x = linesRect.x, y = linesRect.y + scrollY, width = linesRect.width,
            height = linesRect.height }
        -- Let through every container from the line out to the window, and anything inside them covering the lines.
        local component = linesContainer
        while component ~= nil do
            letThrough(component)
            local overLines = component == content and unscrolledLinesRect or linesRect
            component:IterateDynamicComponents(function(child)
                local childPosition = child.xyGlobal
                if childPosition.x < overLines.x + overLines.width and overLines.x < childPosition.x + child.width
                    and childPosition.y < overLines.y + overLines.height
                    and overLines.y < childPosition.y + child.height
                then
                    letThrough(child)
                end
                return false
            end)
            if component == root then break end
            component = component.parent
        end
    end
    active.windowRect, active.clickRects = Rects.copyOne(windowRect), Rects.copySet(clickRects)
    -- Raise the window above any new blockers.
    if placeBlockers(target, flow, windowRect, clickRects) then target:Show() end
end

-- The options' rectangles to click, reused every frame: what keeps them for later keeps its own copy.
local optionClickRects, optionClickRectPool = {}, {}

-- Lays the game's option buttons under the option lines in view and lets clicks through, returning true if they're
-- in place.
local function placeOptionButtons(target, flow, boxBounds)
    local pickableOptions = flow.pickableOptions
    if pickableOptions == nil or not OptionButtons.isPickable(pickableOptions.line) then return false end
    local page = flow.page
    -- The page's scroll area is what's on screen, while its content scrolls inside it.
    local scrollArea = State.scrollArea(page)
    local viewTop, viewBottom = scrollArea.xyGlobal.y, scrollArea.xyGlobal.y + scrollArea.height
    -- The positions the game reports leave out the scroll offset, so the content is drawn this far above them.
    local scrollY = page._scroll.scrollY
    local clickRects, anyLabel = optionClickRects, nil
    for index in pairs(clickRects) do clickRects[index] = nil end
    for index, label in pairs(pickableOptions.labels) do
        -- The game's button goes under the whole of a Native + button, or else under the option's text.
        local optionArea = pickableOptions.areas[index]
        local position = optionArea.xyGlobal
        local x, y, width, height = position.x, position.y - scrollY, optionArea.width, optionArea.height
        -- Only the part of the line in view can be clicked.
        local top, bottom = math.max(y, viewTop), math.min(y + height, viewBottom)
        if label.visibleGlobal == true and bottom - top >= MIN_OPTION_HEIGHT then
            local clickRect = optionClickRectPool[index] or {}
            optionClickRectPool[index] = clickRect
            clickRect.x, clickRect.y = math.floor(x), math.floor(top)
            clickRect.width = math.floor(math.min(width, pickableOptions.textWidths[index]))
            clickRect.height = math.floor(bottom - top)
            clickRects[index] = clickRect
            anyLabel = anyLabel or label
        end
    end
    if anyLabel ~= nil and OptionButtons.placeAll(clickRects, boxBounds) then
        startPassThrough(target, flow, clickRects, anyLabel.parent, scrollY)
        return true
    end
    return false
end

-- Reused for each call, since what keeps them keeps its own copy.
local continueClickRects, continueClickRect = {}, {}

-- Lays the game's continue button under whatever continues the conversation in this window, returning true if it is
-- in place. There are three cases: Native +, the plain custom dialogue box, and the reader or a separate window.
local function placeContinueButton(target, flow, boxBounds)
    local currentPanel = flow.currentPanel
    local scrollY = flow.page._scroll.scrollY
    local clickRect = nil
    if target == State.customBox.window and Settings.nativePlus() then
        -- Native + continues only from its own continue button, like the game's box, and from nothing until it shows.
        clickRect = NativePlus.continueRect()
    elseif currentPanel ~= nil then
        -- In the other two cases the panel of the conversation in progress continues it, once enough of it is in view.
        local scrollArea, background = State.scrollArea(flow.page), currentPanel.background
        local position = background.xyGlobal
        local top = math.max(position.y - scrollY, scrollArea.xyGlobal.y)
        local bottom = math.min(position.y - scrollY + background.height, scrollArea.xyGlobal.y + scrollArea.height)
        local inView = background.visibleGlobal == true and bottom - top >= MIN_OPTION_HEIGHT
        if inView then
            local x, right = position.x, position.x + background.width
            if target == State.customBox.window then
                -- The plain custom dialogue box is clicked anywhere, so the button covers all of where the game's box
                -- goes but a visible scrollbar, whose arrows must still scroll.
                x, top, bottom = boxBounds.x, boxBounds.y, boxBounds.y + boxBounds.height
                right = x + boxBounds.width - (target._scroll.scrollbarVisible and State.SCROLLBAR_RESERVE or 0)
            else
                -- In the reader or a separate window the panel is covered out to its continue arrow, which can reach
                -- past its right edge.
                local arrow = currentPanel.arrow
                if arrow ~= nil then right = math.max(right, arrow.xyGlobal.x + arrow.width) end
            end
            clickRect = continueClickRect
            clickRect.x, clickRect.y = math.floor(x), math.floor(top)
            clickRect.width, clickRect.height = math.floor(right - x), math.floor(bottom - top)
        end
    end
    -- With nothing in view to click, the game's continue button is put back. That includes Native +'s continue
    -- button showing before the box's line is drawn, when there is no panel yet whose container lets clicks through.
    if clickRect == nil or currentPanel == nil then
        OptionButtons.placeContinue(nil)
        return false
    end
    -- If the game's button can't be laid there, nothing is put back here, because placeContinue has already put back
    -- what it had to and otherwise is waiting for the button to show or for an options box to be answered.
    if not OptionButtons.placeContinue(clickRect, boxBounds) then return false end
    continueClickRects[1] = clickRect
    startPassThrough(target, flow, continueClickRects, currentPanel.background.parent, scrollY)
    return true
end

-- How long the game's box is searched for Quest Helper's highlights after new options come.
local QUEST_LOOK_SECONDS = 1.5

-- What was found of Quest Helper's highlights on the pickable options, forgotten when the options change or their flow
-- is drawn again.
-- Its fields: flow and options (what it was found for), searchSeconds, marks (our rectangles, by option number),
-- highlights (Quest Helper's own), colours (their last colours) and shown.
local quest = {}

local function showQuestMarks(shown)
    quest.shown = shown
    for _, mark in pairs(quest.marks) do mark.hidden = not shown end
end

-- Draws Quest Helper's highlights over the options in our window, as it draws them on the game's box. Quest Helper
-- draws its highlight a little after the options show, so the game's box is searched every frame for a while after
-- new options come. What was found stays marked until the options change, its colour following the highlight's as
-- it pulses.
function PassThrough.followQuestHighlights(dt)
    local flow = State.targetFlow()
    local pickableOptions = flow and flow.pickableOptions
    if pickableOptions == nil then return end
    if quest.options ~= pickableOptions then quest = { flow = flow, options = pickableOptions, searchSeconds = 0 } end
    local interfaceID, optionIDs = nil, nil
    if Settings.values.showQuestHelper then
        interfaceID, optionIDs = OptionButtons.pickableInterface(pickableOptions.line)
    end
    if interfaceID == nil then
        if quest.shown then showQuestMarks(false) end
        return
    end
    if quest.marks == nil then
        -- If Quest Helper shows no highlight in time, stop looking until the options change.
        if quest.searchSeconds > QUEST_LOOK_SECONDS then return end
        quest.searchSeconds = quest.searchSeconds + dt
        local colours, highlights = QuestHelper.highlights(interfaceID, optionIDs)
        if colours ~= nil then
            local marks = {}
            for index, colour in pairs(colours) do
                local optionArea = pickableOptions.areas[index]
                -- If Quest Helper highlights an option our window doesn't show, skip it.
                if optionArea ~= nil then
                    local outline = false -- The mark is a filled rectangle.
                    marks[index] = flow:rect(optionArea.x, optionArea.y, colour, outline)
                    marks[index]:SetSize(pickableOptions.textWidths[index], optionArea.height)
                end
            end
            quest.marks, quest.colours, quest.highlights, quest.shown = marks, colours, highlights, true
        end
        return
    end
    if not quest.shown then showQuestMarks(true) end
    local colours, highlights = quest.colours, quest.highlights
    for index, mark in pairs(quest.marks) do
        local colour = QuestHelper.colourOf(highlights[index])
        -- If the highlight's colour can't be read, keep the mark's last colour.
        if colour ~= nil and colour ~= colours[index] then
            colours[index] = colour
            mark.rgba = colour
        end
    end
end

-- Where the game's dialogue box goes under the window dialogue is picked in.
-- The box's frame showed as a thin line above the window's top border, so it starts a little below the top.
local BOX_TOP_INSET = 4

local boxBoundsNow = {} -- reused every frame, and copied where it is kept
local NO_ROOM = { left = 0, right = 0, bottom = 0 } -- other windows have no Native + room

-- Lays the game's dialogue box and its buttons under our window, or puts them back. Its arguments are what
-- State.targetWindow returns: the window, its flow and whether it is on screen. The reader calls it every frame
-- while a box is up and replaced, and goes on calling it after the box goes until everything is put back.
function PassThrough.placeBox(target, flow, shown)
    -- Work out where the box goes, if the window is shown.
    local boxBounds = nil
    if target ~= nil and shown and not target.root.hidden then
        local scrollRoot, top = target._scroll.root, target.root.xyGlobal.y + BOX_TOP_INSET
        -- Native + leaves room for its head rings and continue button, and the box goes under those too.
        local nativeRoom = target == State.customBox.window and State.customBox.contentInsets or NO_ROOM
        local left, right = nativeRoom.left, nativeRoom.right
        local scrollRootPosition = scrollRoot.xyGlobal
        local bottom = scrollRootPosition.y + scrollRoot.height + nativeRoom.bottom
        boxBounds = boxBoundsNow
        boxBounds.x, boxBounds.y = scrollRootPosition.x - left, top
        boxBounds.width, boxBounds.height = scrollRoot.width + left + right, bottom - top
    end
    OptionButtons.cover(boxBounds)
    -- The game doesn't lay a box out again once it is moved away mid-dialogue, so while a box is under the window the
    -- window's close button is hidden; the reader's only while its Dialogue tab is the one open, and never the custom
    -- box's, which has none. When the window to hide it on changes, the window that had it hidden gets its button
    -- back and State.closeHiddenWindow is updated.
    local onDialogue = target ~= State.windowOf("reader") or State.openTabKey == "dialogue"
    local hideCloseOn = OptionButtons.covering() and onDialogue and target ~= State.customBox.window and target or nil
    if hideCloseOn ~= State.closeHiddenWindow then
        if State.closeHiddenWindow ~= nil then WindowStyle.setCloseHidden(State.closeHiddenWindow, false) end
        if hideCloseOn ~= nil then WindowStyle.setCloseHidden(hideCloseOn, true) end
        State.closeHiddenWindow = hideCloseOn
    end
    -- Scrolling over a game button scrolls the window's text.
    OptionButtons.onWheel = flow and flow.page._onScrollWheel or nil
    local placed = boxBounds ~= nil
        and (placeOptionButtons(target, flow, boxBounds) or placeContinueButton(target, flow, boxBounds))
    if not placed then PassThrough.release() end
end

-- Stops the pass-through on a flow before its lines are drawn again, and forgets the Quest Helper marks the drawing
-- destroys, so the options drawn again are searched again.
function PassThrough.beforeRender(flow)
    if active ~= nil and active.flow == flow then stopPassThrough() end
    if quest.flow == flow then quest = {} end
end

-- Puts everything back, so clicks and the game's buttons go back to normal.
function PassThrough.release()
    stopPassThrough()
    trimBlockers(0)
    blockersRoot = nil
    OptionButtons.releaseButtons()
end

return PassThrough
