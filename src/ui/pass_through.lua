-- Picking and continuing the dialogue in the reader (the game's box replaced): the game's option and
-- continue buttons laid under the lines that show them, and clicks let through to those buttons.

local OptionButtons = require("src/game/option_buttons")
local QuestHelper = require("src/game/quest_helper")
local NativePlus = require("src/ui/native_plus")
local Rects = require("src/game/rects")
local Settings = require("src/data/settings")
local State = require("src/ui/reader_state")
local Reader = State.Reader

local PassThrough = {}

-- Kept on the flow of the window where the dialogue is picked (liveTarget), rebuilt with it:
--   flow.liveOptions: the option lines of the options box open in game, while the game's dialogue box is
--     replaced: { line, labels = { option index -> label } }; Native +'s also have buttons (option
--     index -> its button's pieces, lit on hover) and areas (option index -> what the game's button goes under);
--   flow.livePanel: the panel of the conversation in progress, { background, arrow }; a
--     continue box's button is laid under all of it, and its continue arrow (out past the panel in the
--     current dialogue's window).
local MIN_OPTION_HEIGHT = 6 -- an option line with less than this in view isn't made clickable

-- The option under the mouse (reported by its game button) goes bold; in a font with no bold (the
-- bold one is the same font), it changes colour instead: the options' colour, shifted.
OptionButtons.onHover = function(index, over)
    local flow = select(2, State.liveTarget())
    local liveOptions = flow and flow.liveOptions
    local label = liveOptions and liveOptions.labels[index]
    if label == nil then return end
    if liveOptions.buttons ~= nil then NativePlus.hoverOption(liveOptions.buttons[index], over) end
    if liveOptions.bold.id ~= liveOptions.body.id then
        label.font = (over and liveOptions.bold or liveOptions.body).id
    else
        local colour = Settings.values.optionColour
        label.rgba = over and State.shifted(colour) or colour
    end
end

-- Native +'s option buttons show pressed with the game's laid under them.
OptionButtons.onPress = function(index, pressed)
    local flow = select(2, State.liveTarget())
    local buttons = flow and flow.liveOptions and flow.liveOptions.buttons
    if buttons ~= nil and buttons[index] ~= nil then NativePlus.pressOption(buttons[index], pressed) end
end

-- Native +'s continue button lights up and shows pressed with the game's laid under it.
OptionButtons.onContinueHover = function(over) NativePlus.hoverContinue(over) end
OptionButtons.onContinuePress = function(pressed) NativePlus.pressContinue(pressed) end

-- How far a scrolled page's content is drawn above where its components report themselves.
-- Workaround: the scroll layer offsets drawing, and xyGlobal may not include that offset (option lines
-- were reported far below the view once the Dialogue tab had scrolled). Checked, not assumed: if the
-- content layer reports the viewport's position while scrolled, the offset is missing and is
-- subtracted; if it reports a position moved by the scroll, xyGlobal already includes it (seen in game too).
local function scrollShift(page)
    local scroll = page._scroll
    local scrollY = scroll.scrollY
    if scrollY == 0 then return 0 end
    local moved = scroll.viewport.xyGlobal.y - scroll.content.xyGlobal.y
    if math.abs(moved - scrollY) <= 1 then return 0 end
    return scrollY
end

-- Clicks on the option lines must reach the game's buttons laid under them (OptionButtons).
-- Workaround: a component's clickthrough is all or nothing, so while the options are live the
-- components under the lines (the window, its scroll layers, the panel) let clicks through, and
-- invisible blockers behind the window catch clicks everywhere else in it, so empty reader space never
-- clicks the game world. A rebuild of the lines destroys the components changed here, so it stops the
-- pass-through first (stopPassThrough), and it's made again on the next frame.

local function stopPassThrough()
    if State.passThrough == nil then return end
    for component, previous in pairs(State.passThrough.changed) do component.clickthrough = previous end
    for _, blocker in ipairs(State.passThrough.blockers) do blocker:Destroy() end
    State.passThrough = nil
end

local function overlaps(component, block)
    local position = component.xyGlobal
    return position.x < block.x + block.width and block.x < position.x + component.width
        and position.y < block.y + block.height and block.y < position.y + component.height
end

-- Blockers behind the window: all of it except the rects (stacked rows, top to bottom). The layers already made are
-- moved, more made only when needed and the extras destroyed, so scrolling the lines doesn't remake them all.
-- Returns whether any was made (the window is then raised above them).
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

-- target, flow: the window where the dialogue is picked and its flow (liveTarget).
-- rects: { option index -> rect } where clicks go through (the caller may reuse its tables: copies are kept).
-- The components let through are worked out once per window, line and flow: when the lines only scroll (or the
-- window moves), the same ones still cover them, and just the blockers are moved.
-- shift: the page's scrollShift, worked out by the caller already. holder: the container holding the lines; the
-- components let through are worked out once per holder, not per line, so scrolling one line out of view doesn't
-- start it all over.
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
    State.passThrough = { root = root, flow = flow, holder = holder, area = area, rects = Rects.copy(rects),
        changed = {}, blockers = {} }
    local changed = State.passThrough.changed
    local function letThrough(component)
        if changed[component] == nil and component.clickthrough ~= true then
            changed[component] = component.clickthrough
            component.clickthrough = true
        end
    end

    -- Every container from the line out to the window, and whatever inside them covers the lines.
    local chain = {}
    local component = holder
    while component ~= nil do
        chain[#chain + 1] = component
        if component == root then break end
        component = component.parent
    end
    -- The content's own children report unscrolled positions (see scrollShift), so the lines are compared
    -- with them at the same, unscrolled, place. Children of containers inside the content are compared
    -- with the lines where they show (tested in game; the nested ones report scrolled positions).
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
    placeBlockers(target, flow, area, rects)
    target:Show() -- (raised above the blockers, with its title drag area and resize handles)
end

-- Lays the game's option buttons under the option lines that are in view, and lets clicks through
-- there; puts everything back once the lines are gone (tab or panel closed, window hidden, setting off).
-- True if they are in place.
-- bounds: where the game's dialogue box goes (the inside of the window), as for the cover.
local function placeOptionButtons(target, flow, bounds)
    local liveOptions = flow and flow.liveOptions
    if liveOptions == nil or not OptionButtons.isLive(liveOptions.line) then
        return false
    end
    local page = flow.page
    -- The tab page's own box is what's on screen; its content scrolls inside it.
    local area = State.viewArea(page)
    local viewTop, viewBottom = area.xyGlobal.y, area.xyGlobal.y + area.height
    local shift = scrollShift(page)
    local rects, anyLabel = {}, nil
    for index, label in pairs(liveOptions.labels) do
        -- (Native +: under the whole of the option's button)
        local hit = liveOptions.areas and liveOptions.areas[index] or label
        local position = hit.xyGlobal
        local x, y, width, height = position.x, position.y - shift, hit.width, hit.height
        -- Only the part of the line in view can be clicked (the rest is scrolled off).
        local top, bottom = math.max(y, viewTop), math.min(y + height, viewBottom)
        if label.visibleGlobal == true and bottom - top >= MIN_OPTION_HEIGHT then
            -- Fitted to the option's text: every line it takes, as wide as the longest of them.
            local rect = {
                x = math.floor(x), y = math.floor(top),
                width = math.floor(math.min(width, liveOptions.textWidths[index])), height = math.floor(bottom - top),
            }
            rects[index] = rect
            anyLabel = anyLabel or label
        elseif Reader.debug and not (liveOptions.reported and liveOptions.reported[index]) then
            liveOptions.reported = liveOptions.reported or {}
            liveOptions.reported[index] = true
            Reader.debug.log(("option buttons: option %d line not in view: line %s,%s %sx%s visible=%s; "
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

-- A continue box shown (no options): the game's continue button laid under the whole of the
-- conversation's panel (the part in view) and its continue arrow, so a click anywhere on them carries
-- on; in the current dialogue's own window (nothing else in it), under all of its inside (bounds: the
-- room round the panel too; its title bar still moves it). True if in place.
local continueRows = {} -- { rect } for startPassThrough, reused (it keeps copies)
local function placeContinueButton(target, flow, bounds)
    local livePanel = flow and flow.livePanel or nil
    if livePanel == nil then
        OptionButtons.placeContinue(nil)
        return false
    end
    local page = flow.page
    local shift = scrollShift(page)
    local area, panel = State.viewArea(page), livePanel.background
    local position = panel.xyGlobal
    local top = math.max(position.y - shift, area.xyGlobal.y)
    local bottom = math.min(position.y - shift + panel.height, area.xyGlobal.y + area.height)
    if panel.visibleGlobal ~= true or bottom - top < MIN_OPTION_HEIGHT then
        OptionButtons.placeContinue(nil)
        return false
    end
    local rect
    local nativeContinue = target == State.active.window and NativePlus.continueRect() or nil
    if nativeContinue ~= nil then
        rect = nativeContinue -- (Native +: under the game's continue button it shows, at its own size)
    elseif target == State.active.window then
        rect = { x = math.floor(bounds.x), y = math.floor(bounds.y), width = math.floor(bounds.width),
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

-- Quest Helper's highlights (src/game/quest_helper.lua) on the options picked here, as it draws them on the game's
-- box: a rectangle over each highlighted option's line (Native +: its button), in its colour as it pulses. Every frame
-- while the options are up and live (a few of the game's components read); made once per option, then only shown,
-- hidden and recoloured (the flow's next render takes them with the rest).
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

PassThrough.placeContinueButton = placeContinueButton
PassThrough.placeOptionButtons = placeOptionButtons
PassThrough.stopPassThrough = stopPassThrough
-- Everything put back: the components let clicks through, and the game's buttons laid under the lines.
function PassThrough.release()
    stopPassThrough()
    OptionButtons.clear()
end

return PassThrough
