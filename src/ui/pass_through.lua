-- Picking and continuing the dialogue in the reader ("replace native dialogue UI"): the game's option and
-- continue buttons laid under the lines that show them, and clicks let through to those buttons.

local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local S = require("src/ui/reader_state")
local Reader = S.Reader

local PassThrough = {}

-- Kept on the flow of the window where the dialogue is picked (liveTarget), rebuilt with it:
--   flow.liveOptions: the option lines of the options box open in game, while "replace native
--     dialogue UI" is on: { line, labels = { option index -> label } };
--   flow.livePanel: the panel of the conversation in progress, { conversation, background, arrow }; a
--     continue box's button is laid under all of it, and its continue arrow (out past the panel in the
--     current dialogue's window).
local function liveOptionsOf(flow)
    return flow and flow.liveOptions or nil
end
local MIN_OPTION_HEIGHT = 6 -- an option line with less than this in view isn't made clickable

-- The option under the mouse (reported by its game button) goes bold; in a font with no bold (the
-- bold one is the same font), it changes colour instead: the options' colour, shifted.
OptionButtons.onHover = function(index, over)
    local liveOptions = liveOptionsOf(select(2, S.liveTarget()))
    local label = liveOptions and liveOptions.labels[index]
    if label == nil then return end
    pcall(function()
        if liveOptions.bold.id ~= liveOptions.body.id then
            label.font = (over and liveOptions.bold or liveOptions.body).id
        else
            local colour = Settings.toColour(Settings.values.optionColour) or 0xFFFFFFFF
            label.rgba = over and S.shifted(colour) or colour
        end
    end)
end

-- How far a scrolled page's content is drawn above where its components report themselves.
-- Workaround: the scroll layer offsets drawing, and xyGlobal may not include that offset (option lines
-- were reported far below the view once the Dialogue tab had scrolled). Checked, not assumed: if the
-- content layer reports the viewport's position while scrolled, the offset is missing and is
-- subtracted; if it reports a position moved by the scroll, xyGlobal already includes it.
local function scrollShift(page)
    local ok, shift = pcall(function()
        local scroll = page._scroll
        local scrollY = scroll.scrollY or 0
        if scrollY == 0 then return 0 end
        local moved = scroll.viewport.xyGlobal.y - scroll.content.xyGlobal.y
        if math.abs(moved - scrollY) <= 1 then return 0 end -- already in xyGlobal
        return scrollY
    end)
    return ok and shift or 0
end

-- Bumped on every Dialogue tab rebuild: new components there (a panel's background) take clicks
-- again, so the pass-through is rebuilt too.

-- Clicks on the option lines must reach the game's buttons laid under them (OptionButtons).
-- Workaround: a component's clickthrough is all or nothing, so while the options are live the
-- components under the lines (the window, its scroll layers, the panel) let clicks through, and
-- invisible blockers behind the window catch clicks everywhere else in it, so empty reader space never
-- clicks the game world.

local function stopPassThrough()
    if S.passThrough == nil then return end
    for component, previous in pairs(S.passThrough.changed) do
        pcall(function() component.clickthrough = previous end)
    end
    for _, blocker in ipairs(S.passThrough.blockers) do pcall(function() blocker:Destroy() end) end
    S.passThrough = nil
end

local function overlaps(component, block)
    local ok, result = pcall(function()
        local p = component.xyGlobal
        return p.x < block.x + block.width and block.x < p.x + component.width
            and p.y < block.y + block.height and block.y < p.y + component.height
    end)
    return ok and result
end

-- target, flow: the window where the dialogue is picked and its flow (liveTarget).
-- block: the area of all the option rects; rects: { option index -> rect } where clicks go through.
local function startPassThrough(target, flow, block, rects, label)
    local okWindow, area = pcall(function()
        local root = target.root
        return { x = root.xyGlobal.x, y = root.xyGlobal.y, width = root.width, height = root.height }
    end)
    if not okWindow then return end
    local rows = {}
    for _, rect in pairs(rects) do rows[#rows + 1] = rect end
    table.sort(rows, function(a, b) return a.y < b.y end)
    local parts = { S.renderGeneration .. ":" .. ("%d,%d,%d,%d"):format(area.x, area.y, area.width, area.height) }
    for _, r in ipairs(rows) do parts[#parts + 1] = ("%d,%d,%d,%d"):format(r.x, r.y, r.width, r.height) end
    local key = table.concat(parts, "/")
    if S.passThrough ~= nil and S.passThrough.key == key then return end
    stopPassThrough()
    S.passThrough = { key = key, changed = {}, blockers = {} }
    local changed = S.passThrough.changed
    local function letThrough(component)
        pcall(function()
            if changed[component] == nil and component.clickthrough ~= true then
                changed[component] = component.clickthrough
                component.clickthrough = true
            end
        end)
    end

    -- Every container from the line out to the window, and whatever inside them covers the lines.
    local chain, inChain = {}, {}
    pcall(function()
        local component = label.parent
        while component ~= nil do
            chain[#chain + 1] = component
            inChain[component] = true
            if component == target.root then
                S.passThrough.reachedRoot = true
                break
            end
            component = component.parent
        end
    end)
    S.passThrough.generation, S.passThrough.flow, S.passThrough.chainLength = S.renderGeneration, flow, #chain
    -- Components inside the scrolled content report unscrolled positions (see scrollShift), so the
    -- lines are compared with them at the same, unscrolled, place.
    local content = flow and flow.page.content or nil
    local shift = flow and scrollShift(flow.page) or 0
    local unscrolled = { x = block.x, y = block.y + shift, width = block.width, height = block.height }
    for _, container in ipairs(chain) do
        letThrough(container)
        local area = container == content and unscrolled or block
        pcall(function()
            container:IterateDynamicComponents(function(child)
                if not inChain[child] and overlaps(child, area) then letThrough(child) end
                return false
            end)
        end)
    end

    -- Blockers behind the window: all of it except the option rects (stacked rows, top to bottom).
    local parent = target.root.parent
    local function blocker(x, y, width, height)
        if width <= 0 or height <= 0 then return end
        local layer = ui.Layer.new(parent)
        local origin = parent.xyGlobal
        layer:SetPos(x - origin.x, y - origin.y)
        layer:SetSize(width, height)
        layer.clickthrough = false
        if flow ~= nil then S.bindWheel(layer, flow.page) end
        S.passThrough.blockers[#S.passThrough.blockers + 1] = layer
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
    WindowStyle.bringToFront(target)
end

-- Lays the game's option buttons under the option lines that are in view, and lets clicks through
-- there; puts everything back once the lines are gone (tab or panel closed, window hidden, setting off).
-- True if they are in place.
-- bounds: where the game's dialogue box goes (the inside of the window), as for the cover.
local function placeOptionButtons(target, flow, bounds)
    local liveOptions = liveOptionsOf(flow)
    if liveOptions == nil or not OptionButtons.isLive(liveOptions.line) or target == nil then
        return false
    end
    local page = flow.page
    -- The tab page's own box is what's on screen; its content scrolls inside it.
    local okView, viewTop, viewBottom = pcall(function()
        local area = S.viewArea(page)
        return area.xyGlobal.y, area.xyGlobal.y + area.height
    end)
    local shift = scrollShift(page)
    local rects, block, anyLabel = {}, nil, nil
    for index, label in pairs(liveOptions.labels) do
        local ok, x, y, width, height, visible = pcall(function()
            local position = label.xyGlobal
            return position.x, position.y - shift, label.width, label.height, label.visibleGlobal == true
        end)
        -- Only the part of the line in view can be clicked (the rest is scrolled off).
        local top = ok and okView and math.max(y, viewTop) or nil
        local bottom = ok and okView and math.min(y + height, viewBottom) or nil
        if ok and visible and okView and bottom - top >= MIN_OPTION_HEIGHT then
            -- Fitted to the option's text: every line it takes, as wide as the longest of them.
            local textWidth = liveOptions.textWidths and liveOptions.textWidths[index] or width
            local rect = {
                x = math.floor(x), y = math.floor(top),
                width = math.floor(math.min(width, textWidth)), height = math.floor(bottom - top),
            }
            rects[index] = rect
            anyLabel = anyLabel or label
            if block == nil then
                block = { x = rect.x, y = rect.y, width = rect.width, height = rect.height }
            else
                local bx, by = math.min(block.x, rect.x), math.min(block.y, rect.y)
                block.width = math.max(block.x + block.width, rect.x + rect.width) - bx
                block.height = math.max(block.y + block.height, rect.y + rect.height) - by
                block.x, block.y = bx, by
            end
        elseif Reader.debug and not (liveOptions.reported or {})[index] then
            liveOptions.reported = liveOptions.reported or {}
            liveOptions.reported[index] = true
            Reader.debug.log(("option buttons: option %d line not in view: line %s,%s %sx%s visible=%s; view %s..%s; scrolled %s (subtracted %s)"):format(
                index, tostring(x), tostring(y), tostring(width), tostring(height), tostring(visible),
                tostring(viewTop), tostring(viewBottom), tostring(page._scroll and page._scroll.scrollY), tostring(shift)))
        end
    end
    if block ~= nil and OptionButtons.placeAll(rects, bounds) then
        startPassThrough(target, flow, block, rects, anyLabel)
        return true
    end
    return false
end

-- A continue box shown (no options): the game's continue button laid under the whole of the
-- conversation's panel (the part in view) and its continue arrow, so a click anywhere on them carries
-- on; in the current dialogue's own window (nothing else in it), under all of its inside (bounds: the
-- room round the panel too; its title bar still moves it). True if in place.
local function placeContinueButton(target, flow, bounds)
    local livePanel = flow and flow.livePanel or nil
    if livePanel == nil or target == nil then
        OptionButtons.placeContinue(nil)
        return false
    end
    local page = flow.page
    local shift = scrollShift(page)
    local ok, rect = pcall(function()
        local area, panel = S.viewArea(page), livePanel.background
        local position = panel.xyGlobal
        local top = math.max(position.y - shift, area.xyGlobal.y)
        local bottom = math.min(position.y - shift + panel.height, area.xyGlobal.y + area.height)
        if panel.visibleGlobal ~= true or bottom - top < MIN_OPTION_HEIGHT then return nil end
        local right = position.x + panel.width
        local arrow = livePanel.arrow
        if arrow ~= nil then right = math.max(right, arrow.xyGlobal.x + arrow.width) end
        return { x = math.floor(position.x), y = math.floor(top), width = math.floor(right - position.x),
            height = math.floor(bottom - top) }
    end)
    if not (ok and rect) then
        OptionButtons.placeContinue(nil)
        return false
    end
    if target == S.active.window and bounds ~= nil then
        rect = { x = math.floor(bounds.x), y = math.floor(bounds.y), width = math.floor(bounds.width),
            height = math.floor(bounds.height) }
    end
    if OptionButtons.placeContinue(rect, bounds) then
        startPassThrough(target, flow, rect, { rect }, livePanel.background)
        return true
    end
    return false
end

PassThrough.placeContinueButton = placeContinueButton
PassThrough.placeOptionButtons = placeOptionButtons
PassThrough.stopPassThrough = stopPassThrough

return PassThrough
