-- Lets the player pick and continue dialogue from inside the reader when it replaces the game's dialogue box. The
-- game's own option and continue buttons are laid under the lines that show them, and clicks on those lines are let
-- through to the game.

local Dev = require("src/dev")
local OptionButtons = require("src/game/option_buttons")
local QuestHelper = require("src/game/quest_helper")
local NativePlus = require("src/ui/native_plus")
local Rects = require("src/game/rects")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")
local Reader = State.Reader

local PassThrough = {}

-- The flow of the window where dialogue is picked keeps the live option lines (flow.liveOptions) and the panel of the
-- conversation in progress (flow.livePanel), so the game's buttons can be laid under them.

-- A version of a colour that is easy to tell apart from it, darker for light colours and lighter for dark ones.
local function shifted(colour)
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
    local flow = select(2, State.liveTarget())
    local button = nativeButton(flow, index)
    if button ~= nil then NativePlus.setButton(button, "over", over) end
    local liveOptions = flow and flow.liveOptions
    local label = liveOptions and liveOptions.labels[index]
    if label == nil then return end
    if liveOptions.bold.id ~= liveOptions.body.id then
        label.font = (over and liveOptions.bold or liveOptions.body).id
    else
        local colour = Settings.values.optionColour
        label.rgba = over and shifted(colour) or colour
    end
end

-- Shows Native +'s buttons pressed while the game's buttons under them are pressed.
OptionButtons.onPress = function(index, pressed)
    local button = nativeButton(select(2, State.liveTarget()), index)
    if button ~= nil then NativePlus.setButton(button, "pressed", pressed) end
end

-- How far a scrolled page's content is drawn above where its components report themselves.
-- Positions don't always include the scroll offset, so this checks whether it is missing before subtracting it.
local function scrollShift(page)
    local scroll = page._scroll
    local scrollY = scroll.scrollY
    if scrollY == 0 then return 0 end
    local moved = scroll.viewport.xyGlobal.y - scroll.content.xyGlobal.y
    if math.abs(moved - scrollY) <= 1 then return 0 end
    return scrollY
end

-- A component either takes all clicks or none, so while options are live the components over the lines let clicks
-- through and invisible blockers behind the window catch clicks everywhere else in it.

local spare = nil -- blockers kept from the last pass-through, so the next one on the same window can reuse them

local function dropSpare()
    if spare == nil then return end
    for _, blocker in ipairs(spare.blockers) do blocker:Destroy() end
    spare = nil
end

local function stopPassThrough()
    local current = State.passThrough
    if current == nil then return end
    for component, previous in pairs(current.changed) do component.clickthrough = previous end
    dropSpare()
    spare = { root = current.root, blockers = current.blockers }
    State.passThrough = nil
end

local function overlaps(component, block)
    local position = component.xyGlobal
    return position.x < block.x + block.width and block.x < position.x + component.width
        and position.y < block.y + block.height and block.y < position.y + component.height
end

-- Places blockers behind the window everywhere except the given rows, reusing the ones already made.
-- Returns whether any new ones were made, so the window can be raised above them.
local function placeBlockers(target, flow, area, rects)
    local rows = {}
    for _, rect in pairs(rects) do rows[#rows + 1] = rect end
    table.sort(rows, function(a, b) return a.y < b.y end)
    local blockers = State.passThrough.blockers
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
    for _, r in ipairs(rows) do
        blocker(area.x, above, area.width, r.y - above)               -- above this row (or between rows)
        blocker(area.x, r.y, r.x - area.x, r.height)                   -- left of it
        blocker(r.x + r.width, r.y, right - (r.x + r.width), r.height) -- right of it
        above = math.max(above, r.y + r.height)
    end
    blocker(area.x, above, area.width, bottom - above)                 -- below the last
    for index = #blockers, used + 1, -1 do
        blockers[index]:Destroy()
        blockers[index] = nil
    end
    return made
end

-- Lets clicks through the window to the given areas, working out the components to change only when the lines'
-- container changes, so scrolling just moves the blockers.
local function startPassThrough(target, flow, rects, holder, shift)
    local root = target.root
    local position = root.xyGlobal
    local area = { x = position.x, y = position.y, width = root.width, height = root.height }
    local current = State.passThrough
    if current ~= nil and current.root == root and current.flow == flow and current.holder == holder then
        if Rects.same(area, current.area) and Rects.sameSet(rects, current.rects) then return end
        current.area, current.rects = area, Rects.copy(rects)
        if placeBlockers(target, flow, area, rects) then target:Show() end
        return
    end
    stopPassThrough()
    local blockers = {}
    if spare ~= nil and spare.root == root then blockers = spare.blockers else dropSpare() end
    spare = nil
    State.passThrough = { root = root, flow = flow, holder = holder, area = area, rects = Rects.copy(rects),
        changed = {}, blockers = blockers }
    local changed = State.passThrough.changed
    local function letThrough(component)
        if changed[component] == nil and component.clickthrough ~= true then
            changed[component] = component.clickthrough
            component.clickthrough = true
        end
    end

    -- Let through every container from the line out to the window, and anything inside them covering the lines.
    local chain = {}
    local component = holder
    while component ~= nil do
        chain[#chain + 1] = component
        if component == root then break end
        component = component.parent
    end
    -- The content's own children report unscrolled positions, so they are compared with the unscrolled lines.
    local content = flow.page.content
    local block = Rects.bounds(rects)
    local unscrolled = { x = block.x, y = block.y + shift, width = block.width, height = block.height }
    for _, container in ipairs(chain) do
        letThrough(container)
        local covered = container == content and unscrolled or block
        container:IterateDynamicComponents(function(child)
            if overlaps(child, covered) then letThrough(child) end
            return false
        end)
    end
    -- Raise the window above any new blockers.
    if placeBlockers(target, flow, area, rects) then target:Show() end
end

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
    local rects, anyLabel = {}, nil
    for index, label in pairs(liveOptions.labels) do
        -- Native + puts the game's button under the whole of its own button.
        local hit = liveOptions.areas and liveOptions.areas[index] or label
        local position = hit.xyGlobal
        local x, y, width, height = position.x, position.y - shift, hit.width, hit.height
        -- Only the part of the line in view can be clicked.
        local top, bottom = math.max(y, viewTop), math.min(y + height, viewBottom)
        if label.visibleGlobal == true and bottom - top >= MIN_OPTION_HEIGHT then
            -- Fit the area to the option's text.
            local rect = {
                x = math.floor(x), y = math.floor(top),
                width = math.floor(math.min(width, liveOptions.textWidths[index])), height = math.floor(bottom - top),
            }
            rects[index] = rect
            anyLabel = anyLabel or label
        elseif Dev.log and not (liveOptions.reported and liveOptions.reported[index]) then
            liveOptions.reported = liveOptions.reported or {}
            liveOptions.reported[index] = true
            Dev.log(("option buttons: option %d line not in view: line %s,%s %sx%s visible=%s; "
                .. "view %s..%s; scrolled %s (subtracted %s)"):format(index, tostring(x), tostring(y),
                tostring(width), tostring(height), tostring(label.visibleGlobal), tostring(viewTop),
                tostring(viewBottom), tostring(page._scroll.scrollY), tostring(shift)))
        end
    end
    if anyLabel ~= nil and OptionButtons.placeAll(rects, bounds) then
        startPassThrough(target, flow, rects, anyLabel.parent, shift)
        return true
    end
    return false
end

-- Lays the game's continue button under whatever continues the conversation in this window, returning true if it is
-- in place.
local continueRows = {} -- reused for each call, since startPassThrough keeps its own copy
local function placeContinueButton(target, flow, bounds)
    local livePanel = flow and flow.livePanel or nil
    if livePanel == nil then
        OptionButtons.placeContinue(nil)
        return false
    end
    local page = flow.page
    local shift = scrollShift(page)
    local rect
    if target == State.active.window and Settings.nativePlus() then
        -- Native + continues only from its own continue button, like the game's box, and from nothing until it shows.
        rect = NativePlus.continueRect()
        if rect == nil then
            OptionButtons.placeContinue(nil)
            return false
        end
    end
    local area, panel = State.viewArea(page), livePanel.background
    local position = panel.xyGlobal
    local top = math.max(position.y - shift, area.xyGlobal.y)
    local bottom = math.min(position.y - shift + panel.height, area.xyGlobal.y + area.height)
    if rect ~= nil then -- Native +'s button was found above
    elseif panel.visibleGlobal ~= true or bottom - top < MIN_OPTION_HEIGHT then
        OptionButtons.placeContinue(nil)
        return false
    elseif target == State.active.window then
        -- Cover everything but a visible scrollbar, whose arrows must still scroll.
        local scroll = target._scroll
        local width = bounds.width - (scroll.scrollbarVisible and State.SCROLLBAR_RESERVE or 0)
        rect = { x = math.floor(bounds.x), y = math.floor(bounds.y), width = math.floor(width),
            height = math.floor(bounds.height) }
    else
        local right = position.x + panel.width
        local arrow = livePanel.arrow
        if arrow ~= nil then right = math.max(right, arrow.xyGlobal.x + arrow.width) end
        rect = { x = math.floor(position.x), y = math.floor(top), width = math.floor(right - position.x),
            height = math.floor(bottom - top) }
    end
    if OptionButtons.placeContinue(rect, bounds) then
        continueRows[1] = rect
        startPassThrough(target, flow, continueRows, livePanel.background.parent, shift)
        return true
    end
    return false
end

-- Draws Quest Helper's highlights over the options in the reader, as it draws them on the game's box.
function PassThrough.tickQuestHighlights()
    local flow = select(2, State.liveTarget())
    local live = flow and flow.liveOptions
    if live == nil then return end
    local wanted = Settings.values.showQuestHelper and QuestHelper.highlights(OptionButtons.liveInterface(live.line))
        or nil
    local marks = live.questMarks
    if wanted == nil and marks == nil then return end
    marks = marks or {}
    live.questMarks = marks
    for index, label in pairs(live.labels) do
        local colour = wanted and wanted[index]
        local mark = marks[index]
        if colour ~= nil and mark == nil then
            local over = live.areas and live.areas[index] or label
            local width = live.areas and over.width or live.textWidths[index]
            mark = flow:Rect(over.x, over.y, colour, false)
            mark:SetSize(width, over.height)
            marks[index] = mark
        end
        if mark ~= nil then
            if mark.hidden ~= (colour == nil) then mark.hidden = colour == nil end
            if colour ~= nil and mark.rgba ~= colour then mark.rgba = colour end
        end
    end
end

-- Where the game's dialogue box goes under the window dialogue is picked in, or nil while that window is hidden.
-- The box's frame showed as a thin line above the window's top border, so it starts a little below the top.
local BOX_TOP_INSET = 4

local function boxBounds(target, shown)
    if not shown or target.root.hidden then return nil end
    local inside, top = target._scroll.root, target.root.xyGlobal.y + BOX_TOP_INSET
    -- Native + leaves room for its head rings and continue button, and the box goes under those too.
    local room = target == State.active.window and State.active.content or nil
    local left, right = room and room.left or 0, room and room.right or 0
    local bottom = inside.xyGlobal.y + inside.height + (room and room.bottom or 0)
    return { x = inside.xyGlobal.x - left, y = top, width = inside.width + left + right, height = bottom - top }
end

-- Runs every frame while a box is up to lay the game's dialogue box and its buttons under the right window.
function PassThrough.placeBox(target, flow, shown)
    local bounds = target ~= nil and boxBounds(target, shown) or nil
    OptionButtons.cover(bounds)
    -- The game doesn't re-lay out a box moved away mid-dialogue, so the window's close button is hidden meanwhile.
    local onDialogue = target ~= State.windowOf("reader") or State.openTabKey == "dialogue"
    local closeLocked = OptionButtons.covering() and onDialogue and target or nil
    if closeLocked ~= State.closeLocked then
        if State.closeLocked ~= nil then WindowStyle.setCloseHidden(State.closeLocked, false) end
        if closeLocked ~= nil then WindowStyle.setCloseHidden(closeLocked, true) end
        State.closeLocked = closeLocked
    end
    -- Scrolling over a game button scrolls the window's text.
    OptionButtons.onWheel = flow and flow.page._onScrollWheel or nil
    local placed = bounds ~= nil
        and (placeOptionButtons(target, flow, bounds) or placeContinueButton(target, flow, bounds))
    if not placed then PassThrough.release() end
end

-- Stops the pass-through on a flow before its lines are drawn again.
function PassThrough.beforeRender(flow)
    if State.passThrough ~= nil and State.passThrough.flow == flow then stopPassThrough() end
end
-- Puts everything back, so clicks and the game's buttons go back to normal.
function PassThrough.release()
    stopPassThrough()
    dropSpare()
    OptionButtons.clear()
end

return PassThrough
