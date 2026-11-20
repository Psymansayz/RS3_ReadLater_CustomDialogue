-- Flow: the reader's text layout. Labels stacked top to bottom on a page, each sized to its wrapped
-- text, with the other components drawn among them (panel backgrounds, icons, the continue arrow).
-- Clear destroys them all.

local Settings = require("src/data/settings")
local State = require("src/ui/reader_state")
local PAD = State.PAD
local SCROLLBAR_RESERVE = State.SCROLLBAR_RESERVE
local SCROLLBAR_WIDTH = State.SCROLLBAR_WIDTH
local TOOLTIP_WIDTH = State.TOOLTIP_WIDTH

local Flow = {}
Flow.__index = Flow

-- The continue arrow's shape (addPanel): as wide as ratio of its height, lines lines of text tall at the
-- most, gap in from the box's edge, space clear of the panel's top and bottom.
Flow.ARROW = { ratio = 0.4, gap = 10, lines = 5, space = 8 }

-- The continue arrow's width for a height.
function Flow.arrowWidth(height)
    return math.max(8, math.floor(height * Flow.ARROW.ratio))
end

-- A flow on a page, from y = top. flow.background: the colour behind its text (0xRRGGBBAA), or nil for
-- the window's own, which is dark.
-- fitScrollbar: the right margin matches the left one, with room for the scrollbar only while it shows
-- (Finish says when the page has to be laid out again for it). Otherwise the scrollbar's room is always kept.
function Flow.new(page, top, fitScrollbar)
    return setmetatable({ page = page, top = top, components = {}, panels = {}, y = 0, background = nil,
        fitScrollbar = fitScrollbar == true, scrollbar = false, narrow = 0, renders = 0,
        floating = setmetatable({}, { __mode = "k" }) }, Flow)
end

-- Components moved down (or up, dy < 0) on the page: a panel kept as it was, in a new place. Floating ones
-- (tooltips, which place themselves) are left alone.
function Flow:Move(components, dy)
    if dy == 0 then return end
    for _, component in ipairs(components) do
        if not self.floating[component] then component:SetPos(component.x, component.y + dy) end
    end
end

-- Whether a colour (0xRRGGBBAA) is light: its brightness as the eye sees it, over half.
local function isLight(colour)
    local r, g, b = (colour >> 24) & 0xFF, (colour >> 16) & 0xFF, (colour >> 8) & 0xFF
    return (r * 299 + g * 587 + b * 114) / 1000 > 127
end

-- Text gets a shadow only when it's light on a light background (where it needs one to stand out).
local function needsShadow(colour, background)
    return background ~= nil and isLight(colour) and isLight(background)
end

-- Destroys every component, newest first (so a tooltip goes before the component it is attached to), but those
-- in keep ({ component -> true }, or nil): kept for the caller to place again.
function Flow:Clear(keep)
    self.renders = self.renders + 1 -- (drawn again: what's laid under it may have moved)
    for index = #self.components, 1, -1 do
        local component = self.components[index]
        if not (keep and keep[component]) then component:Destroy() end
    end
    self.components = {}
    self.panels = {} -- (the conversation panels drawn: addPanel)
    self.chevron = nil
    self.y = 0
end

-- A filled (or outlined) rectangle at x, y on the page; size it once its contents are placed.
function Flow:Rect(x, y, colour, outline)
    local rect = State.PrettyUI.NewComponent(ui.Rectangle, self.page.content)
    rect:SetPos(x, y)
    rect.fill = not outline
    if outline then rect.outlineThickness = 1 end
    rect.rgba = colour
    rect.clickthrough = true
    State.bindWheel(rect, self.page)
    self.components[#self.components + 1] = rect
    return rect
end

-- A layer on the page at x, y, width x height (clicks let through), for components of a caller's own.
function Flow:Layer(x, y, width, height)
    local layer = State.PrettyUI.NewComponent(ui.Layer, self.page.content)
    layer:SetPos(x, y)
    layer:SetSize(width, height)
    layer.clickthrough = true
    State.bindWheel(layer, self.page)
    self.components[#self.components + 1] = layer
    return layer
end

function Flow:Sprite(spriteID, x, y, size)
    local sprite = State.PrettyUI.NewComponent(ui.Sprite, self.page.content)
    sprite.spriteID = spriteID
    sprite:SetPos(x, y)
    sprite:SetSize(size, size)
    sprite.clickthrough = true
    State.bindWheel(sprite, self.page)
    self.components[#self.components + 1] = sprite
    return sprite
end

-- The corners each piece's triangles are fanned from: a see-through piece's from one (overlapping
-- see-through triangles show darker), a solid one's from two, so there's no seam inside it.
local FAN_ONCE = { 1 }

-- A ">" drawn on a canvas to fill x, y, width, height, its point at the very right edge: the gold of the
-- game's clickable arrows, shaded across, outlined in black. Clicks go through it (the game's continue
-- button is laid under it: placeContinueButton). How it's built: docs/NOTES.md, "Continue arrow".
-- Workaround: the game draws triangles' slanted edges as hard steps and can't shade them; so each arm is
-- a filled parallelogram cut into upright strips of one colour, and the outline fades out in see-through
-- black rings behind it.
-- Workaround: a canvas isn't cut off where the page scrolls out of view as text is; so every piece is cut
-- to the part of the page in view (Flow:ClipChevron, every frame).
function Flow:Chevron(x, y, width, height)
    local EDGE, LIGHT, LIGHTEST_AT = 0x9D7736FF, 0xFAD794FF, 0.45 -- (LIGHTEST_AT: of the width, from the left)
    -- Its strokes at full size from 100 tall, thinner below (a line of text tall, it'd be all outline).
    local size = math.max(0, math.min(1, height / 100))
    local GOLD = math.max(2, math.floor(6 * size + 0.5)) -- the gold across an arm
    local OUTLINE, OUTLINE_COLOUR = math.max(1, math.floor(2 * size + 0.5)), 0x000000FF
    local FADE = size >= 0.6 and { 0x00000040, 0x00000080 } or { 0x00000060 } -- (the outermost first)
    local thickness = GOLD + (OUTLINE + #FADE) * 2 -- across an arm, the outline and its fade included
    local middle = height / 2
    -- (an arm's width along the x axis, for that thickness across its slant)
    local across = math.min(width * 0.6, thickness * math.sqrt(width * width + middle * middle) / middle)
    local point, inner = math.floor(width), math.floor(width - across)
    local bottom, mid, thick = math.floor(height), math.floor(middle), math.floor(across)
    -- The whole ">" (its outer edge, clockwise from the top left), the faintest of the fade.
    local outer = { { 0, 0 }, { thick, 0 }, { point, mid }, { thick, bottom }, { 0, bottom }, { inner, mid } }
    -- That edge moved in by by (each side along its inward normal, the corners where the moved sides meet).
    local function shrink(by)
        local shrunk = {}
        for index = 1, #outer do
            local function moved(from, to)
                local dx, dy = to[1] - from[1], to[2] - from[2]
                local length = math.sqrt(dx * dx + dy * dy)
                local nx, ny = -dy / length, dx / length -- (inwards, going clockwise on screen)
                return from[1] + nx * by, from[2] + ny * by, dx, dy
            end
            local previous, current = outer[(index - 2) % #outer + 1], outer[index]
            local following = outer[index % #outer + 1]
            local ax, ay, adx, ady = moved(previous, current)
            local bx, by2, bdx, bdy = moved(current, following)
            local cross = adx * bdy - ady * bdx
            local t = ((bx - ax) * bdy - (by2 - ay) * bdx) / cross
            shrunk[index] = { ax + adx * t, ay + ady * t }
        end
        return shrunk
    end
    local function armsOf(shape) -- (each arm's corners, clockwise)
        return { { shape[1], shape[2], shape[3], shape[6] }, { shape[6], shape[3], shape[4], shape[5] } }
    end
    local function rounded(shape)
        local corners = {}
        for index, corner in ipairs(shape) do
            corners[index] = { math.floor(corner[1] + 0.5), math.floor(corner[2] + 0.5) }
        end
        return corners
    end
    -- A convex piece cut to where it's kept along one axis (1: x, 2: y): at least (or at most) limit.
    local function cut(points, axis, limit, atLeast)
        local out = {}
        local function keep(point) if atLeast then return point[axis] >= limit end return point[axis] <= limit end
        for index, current in ipairs(points) do
            local previous = points[(index - 2) % #points + 1]
            local inCurrent, inPrevious = keep(current), keep(previous)
            if inCurrent ~= inPrevious then
                local t = (limit - previous[axis]) / (current[axis] - previous[axis])
                local crossing = {}
                crossing[axis] = limit
                local other = 3 - axis
                crossing[other] = previous[other] + (current[other] - previous[other]) * t
                out[#out + 1] = crossing
            end
            if inCurrent then out[#out + 1] = current end
        end
        return out
    end
    -- The colour at x: EDGE at both ends of the gold, LIGHT at LIGHTEST_AT across it, blended in between.
    local goldShape = shrink(#FADE + OUTLINE)
    local goldLeft, goldRight = math.floor(goldShape[1][1]), math.ceil(goldShape[3][1])
    local peak = goldLeft + (goldRight - goldLeft) * LIGHTEST_AT
    local function colourAt(at)
        local t = at >= peak and (at - peak) / math.max(1, goldRight - peak)
            or (peak - at) / math.max(1, peak - goldLeft)
        t = math.min(1, math.max(0, t))
        local colour = 0
        for shift = 24, 8, -8 do
            local a, b = (LIGHT >> shift) & 0xFF, (EDGE >> shift) & 0xFF
            colour = colour | (math.floor(a + (b - a) * t + 0.5) << shift)
        end
        return colour | 0xFF
    end
    -- Every piece, in drawing order: { corners, colour, solid }.
    local pieces = {}
    for step, colour in ipairs(FADE) do
        for _, arm in ipairs(armsOf(rounded(shrink(step - 1)))) do pieces[#pieces + 1] = { arm, colour, false } end
    end
    for _, arm in ipairs(armsOf(rounded(shrink(#FADE)))) do pieces[#pieces + 1] = { arm, OUTLINE_COLOUR, true } end
    local stripWidth = math.max(2, math.ceil(width / 32))
    for left = goldLeft, goldRight - 1, stripWidth do
        local right = math.min(goldRight, left + stripWidth)
        local colour = colourAt(right <= peak and left or left >= peak and right or peak) -- (its outer side)
        for _, arm in ipairs(armsOf(goldShape)) do
            local strip = cut(cut(arm, 1, left, true), 1, right, false)
            if #strip >= 3 then pieces[#pieces + 1] = { strip, colour, true } end
        end
    end

    local canvas = State.PrettyUI.NewComponent(ui.Canvas, self.page.content)
    canvas:SetPos(x, y)
    canvas:SetSize(width, height)
    canvas.clickthrough = true
    canvas.enabled = false
    -- Drawn (again) with only what's from top to bottom (down it) showing.
    local function draw(top, bottomEdge)
        canvas:Clear()
        if bottomEdge <= top then return end -- (none of it in view)
        for _, piece in ipairs(pieces) do
            local points = piece[1]
            if top > 0 then points = cut(points, 2, top, true) end
            if #points >= 3 and bottomEdge < height then points = cut(points, 2, bottomEdge, false) end
            local n = #points
            if n >= 3 then
                local corners = rounded(points)
                local fans = piece[3] and { 1, n // 2 + 1 } or FAN_ONCE -- (a solid one's second: its middle corner)
                for _, from in ipairs(fans) do
                    for k = 1, n - 2 do
                        local a = corners[from]
                        local b = corners[(from + k - 1) % n + 1]
                        local d = corners[(from + k) % n + 1]
                        canvas:AddTriangle(a[1], a[2], b[1], b[2], d[1], d[2], piece[2])
                    end
                end
            end
        end
    end
    self.chevron = { canvas = canvas, y = y, height = height, draw = draw, shownTop = nil, shownBottom = nil }
    self:ClipChevron()
    State.bindWheel(canvas, self.page)
    self.components[#self.components + 1] = canvas
    return canvas
end

-- The chevron (Flow:Chevron) drawn again if the part of it in view has changed (the page scrolled):
-- only that part showing. Every frame while a flow has one.
function Flow:ClipChevron()
    local chevron = self.chevron
    if chevron == nil then return end
    local scroll = self.page._scroll
    local viewTop = scroll.scrollY
    local top = math.max(0, math.min(chevron.height, viewTop - chevron.y))
    local bottom = math.max(top, math.min(chevron.height, viewTop + scroll.height - chevron.y))
    if chevron.shownTop == top and chevron.shownBottom == bottom then return end
    chevron.shownTop, chevron.shownBottom = top, bottom
    chevron.draw(top, bottom)
end

-- The width text can take on the page (its scrollbar's room and margins left out), less narrow: how far
-- the panel being drawn is kept in from the right.
-- With fitScrollbar, a scrollbar showing takes the place of the right margin (it's wider than the margin, so the
-- panels come in only by the difference and a small gap), so the room on the right widens as little as it can.
local SCROLLBAR_GAP = 4 -- between the panels and a scrollbar beside them (PrettyUI keeps 2 more)
function Flow:Width()
    local width = self.page.root.width
    if width <= 0 then -- (not laid out yet)
        width = 400
    end
    local right = SCROLLBAR_RESERVE + PAD
    if self.fitScrollbar then right = self.scrollbar and SCROLLBAR_WIDTH + SCROLLBAR_GAP or PAD end
    return math.max(60, width - PAD - right - self.narrow)
end

-- Height of text wrapped to width in font, at most maxLines lines if given. The game's font measuring is
-- the boundary here: a font without a config (or a failed measure) gets a guess from its size.
function Flow.Measure(text, font, width, maxLines)
    local config = font.config
    if config ~= nil then
        local ok, h, lines = pcall(config.GetStringHeightAndLineCount, config, text, width, config.baseline,
            false, false, false)
        if ok then
            if maxLines and lines > maxLines then
                h = math.ceil(h * maxLines / lines)
            end
            return h + 2
        end
    end
    return (font.size + 8) * (maxLines or 1)
end

-- Width of text on one line in font.
function Flow.TextWidth(text, font)
    local config = font.config
    if config ~= nil then
        local ok, width = pcall(config.GetStringWidth, config, text, false)
        if ok then return width end
    end
    return #text * math.ceil(font.size * 0.55)
end

-- Width of the longest line of text wrapped (at spaces) to width in font.
-- Each word measured once and the lines added up from them (a space between words), rather than measuring every
-- growing line again.
function Flow.WrappedWidth(text, font, width)
    local whole = Flow.TextWidth(text, font)
    if whole <= width then return whole end
    local space = Flow.TextWidth(" ", font)
    local longest, line = 0, nil
    for word in text:gmatch("%S+") do
        local wordWidth = Flow.TextWidth(word, font)
        if line ~= nil and line + space + wordWidth > width then
            longest = math.max(longest, line)
            line = wordWidth
        else
            line = line and (line + space + wordWidth) or wordWidth
        end
    end
    if line ~= nil then longest = math.max(longest, line) end
    return math.min(longest, width)
end

-- Adds a label below the last. style: { font (from Settings.font), colour (0xRRGGBBAA), gap (space above),
-- indent, right (space kept free on the right), align, maxLines (cut longer text short) }
function Flow:Add(text, style)
    local font = style.font
    local indent = style.indent or 0
    local width = self:Width() - indent - (style.right or 0)
    local height = Flow.Measure(text, font, width, style.maxLines)

    self.y = self.y + (style.gap or 0)
    local label = State.PrettyUI.NewComponent(ui.Text, self.page.content)
    label:SetPos(PAD + indent, self.top + self.y)
    label:SetSize(width, height)
    label.font = font.id
    label.rgba = style.colour
    label.isShadowed = needsShadow(style.colour, self.background)
    label.alignHorizontal = style.align or ui.AlignMode.TOPLEFT
    label.alignVertical = ui.AlignMode.TOPLEFT
    label.maxLines = style.maxLines or 0
    label.content = text
    label.clickthrough = true
    State.bindWheel(label, self.page)
    self.components[#self.components + 1] = label
    self.y = self.y + height
    return label, self.top + self.y - height
end

-- A PrettyUI button centred across the page at the flow's end, the flow carried on below it. onClick runs in
-- the button's own click handler, so it mustn't destroy the button (ask for a render instead).
function Flow:Button(text, onClick)
    local button = State.PrettyUI.SimpleButton.new(self.page.content, text, onClick, { categoryID = "auto" })
    local root = button.root
    root:SetPos(PAD + math.floor((self:Width() - root.width) / 2), self.top + self.y)
    State.bindWheel(root, self.page)
    self.y = self.y + root.height
    self.components[#self.components + 1] = button
    return button
end

-- A PrettyUI tooltip on target: a floating panel shown while the mouse is over it.
function Flow:Tooltip(target, text)
    local tooltip = State.PrettyUI.Tooltip.attach(target, self.page.content,
        { text = text, maxWidth = TOOLTIP_WIDTH, placement = "left" })
    self.floating[tooltip] = true
    self.components[#self.components + 1] = tooltip
    return tooltip
end

-- Returns true when the page has to be laid out again: with fitScrollbar, its scrollbar comes or goes with
-- this content, and the lines were wrapped to the width without it (or with it). It settles on the second
-- pass, as a scrollbar only makes the lines taller.
function Flow:Finish()
    local height = self.top + self.y + PAD
    self.page:SetContentHeight(height)
    if not self.fitScrollbar then return false end
    local scrollbar = height > State.viewArea(self.page).height
    if scrollbar == self.scrollbar then return false end
    self.scrollbar = scrollbar
    return true
end

-- Whether a page's view is at its top, and at its bottom (within a few units).
function Flow.scrollState(page)
    local scroll = page._scroll
    local maxScroll = math.max(0, scroll.scrollHeight - scroll.height)
    return scroll.scrollY <= 4, scroll.scrollY >= maxScroll - 4
end

-- Scrolls to the flow's new end, or to follow.position (flow.follow = { toBottom, position }), on the frame after
-- it's laid out (once the scroll area has taken the new content height). Seen in game: that one frame's scroll
-- always got there, for new lines, a window opened and a book opened where it was left alike.
function Flow:ApplyFollow()
    local follow = self.follow
    if follow == nil then return end
    self.follow = nil
    local page = self.page
    State.refreshScroll(page)
    page:SetScrollPosition(follow.position or (follow.toBottom and math.maxinteger or 0))
end

return Flow
