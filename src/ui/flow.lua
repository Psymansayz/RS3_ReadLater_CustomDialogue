-- Flow: the reader's text layout. Labels stacked top to bottom on a page, each sized to its wrapped
-- text, with the other components drawn among them (panel backgrounds, icons, the continue arrow).
-- Clear destroys them all.

local Settings = require("src/data/settings")
local S = require("src/ui/reader_state")
local PAD = S.PAD
local SCROLLBAR_RESERVE = S.SCROLLBAR_RESERVE
local TOOLTIP_WIDTH = S.TOOLTIP_WIDTH

local Flow = {}
Flow.__index = Flow

-- The continue arrow's shape (addPanel): as wide as ratio of its height, lines lines of text tall at the
-- most, gap in from the box's edge, space clear of the panel's top and bottom.
Flow.ARROW = { ratio = 0.4, gap = 10, lines = 5, space = 8 }

-- A flow on a page, from y = top. flow.background: the colour behind its text (0xRRGGBBAA), or nil for
-- the window's own, which is dark.
function Flow.new(page, top)
    return setmetatable({ page = page, top = top, components = {}, y = 0, background = nil }, Flow)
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

function Flow:Clear()
    -- Newest first, so a tooltip goes before the component it is attached to.
    for index = #self.components, 1, -1 do
        local component = self.components[index]
        pcall(function() component:Destroy() end)
    end
    self.components = {}
    self.panels = {} -- (the conversation panels drawn: addPanel)
    self.chevron = nil
    self.y = 0
end

-- A filled (or outlined) rectangle at x, y on the page; size it once its contents are placed.
function Flow:Rect(x, y, colour, outline)
    local rect = ui.Rectangle.new(self.page.content)
    rect:SetPos(x, y)
    rect.fill = not outline
    if outline then rect.outlineThickness = 1 end
    rect.rgba = colour
    rect.clickthrough = true
    S.bindWheel(rect, self.page)
    self.components[#self.components + 1] = rect
    return rect
end

function Flow:Sprite(spriteID, x, y, size)
    local sprite = ui.Sprite.new(self.page.content)
    sprite.spriteID = spriteID
    sprite:SetPos(x, y)
    sprite:SetSize(size, size)
    sprite.clickthrough = true
    S.bindWheel(sprite, self.page)
    self.components[#self.components + 1] = sprite
    return sprite
end

-- A ">" drawn on a canvas to fill x, y, width, height, its point at the very right edge: the gold of the
-- game's clickable arrows, shaded across, outlined in black. Clicks go through it (the game's continue
-- button is laid under it: placeContinueButton). How it's built: docs/NOTES.md, "Continue arrow".
-- Workaround: the game draws triangles' slanted edges as hard steps and can't shade them, so each arm is
-- a filled parallelogram cut into upright strips of one colour, and the outline fades out in see-through
-- black rings behind it.
-- Workaround: a canvas isn't cut off where the page scrolls out of view as text is, so every piece is cut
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
            local previous, current, following = outer[(index - 2) % #outer + 1], outer[index], outer[index % #outer + 1]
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
        for index, corner in ipairs(shape) do corners[index] = { math.floor(corner[1] + 0.5), math.floor(corner[2] + 0.5) } end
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

    local ok, canvas = pcall(function()
        local c = ui.Canvas.new(self.page.content)
        c:SetPos(x, y)
        c:SetSize(width, height)
        c.clickthrough = true
        pcall(function() c.enabled = false end)
        return c
    end)
    if not ok then return nil end
    -- Drawn (again) with only what's from top to bottom (down it) showing.
    local function draw(top, bottom)
        pcall(function() canvas:Clear() end)
        if bottom <= top then return end -- (none of it in view)
        for _, piece in ipairs(pieces) do
            local points = piece[1]
            if top > 0 then points = cut(points, 2, top, true) end
            if #points >= 3 and bottom < height then points = cut(points, 2, bottom, false) end
            local n = #points
            if n >= 3 then
                local corners = {}
                for index, point in ipairs(points) do
                    corners[index] = { math.floor(point[1] + 0.5), math.floor(point[2] + 0.5) }
                end
                for _, from in ipairs(piece[3] and { 1, n // 2 + 1 } or { 1 }) do
                    for k = 1, n - 2 do
                        local a = corners[from]
                        local b = corners[(from + k - 1) % n + 1]
                        local d = corners[(from + k) % n + 1]
                        pcall(function() canvas:AddTriangle(a[1], a[2], b[1], b[2], d[1], d[2], piece[2]) end)
                    end
                end
            end
        end
    end
    self.chevron = { canvas = canvas, y = y, height = height, draw = draw, shown = nil }
    self:ClipChevron()
    S.bindWheel(canvas, self.page)
    self.components[#self.components + 1] = canvas
    return canvas
end

-- The chevron (Flow:Chevron) drawn again if the part of it in view has changed (the page scrolled):
-- only that part showing. Every frame.
function Flow:ClipChevron()
    local chevron = self.chevron
    if chevron == nil then return end
    local top, bottom = 0, chevron.height
    pcall(function()
        local scroll = self.page._scroll
        local viewTop = scroll.scrollY or 0
        local viewHeight = scroll.height
        if type(viewHeight) == "number" and viewHeight > 0 then
            top = math.max(0, math.min(chevron.height, viewTop - chevron.y))
            bottom = math.max(top, math.min(chevron.height, viewTop + viewHeight - chevron.y))
        end
    end)
    local key = top .. ":" .. bottom
    if chevron.shown == key then return end
    chevron.shown = key
    chevron.draw(top, bottom)
end

function Flow:Width()
    local ok, width = pcall(function() return self.page.root.width end)
    if not ok or type(width) ~= "number" or width <= 0 then width = 400 end
    return math.max(60, width - SCROLLBAR_RESERVE - PAD * 2)
end

-- Height of text wrapped to width in font, at most maxLines lines if given.
function Flow.Measure(text, font, width, maxLines)
    if font.config ~= nil then
        local ok, h, lines = pcall(function()
            return font.config:GetStringHeightAndLineCount(text, width, font.config.baseline, false, false, false)
        end)
        if ok and type(h) == "number" then
            if maxLines and type(lines) == "number" and lines > maxLines then
                h = math.ceil(h * maxLines / lines)
            end
            return h + 2
        end
    end
    return (font.size + 8) * (maxLines or 1)
end

-- Width of text on one line in font.
function Flow.TextWidth(text, font)
    if font.config ~= nil then
        local ok, width = pcall(function() return font.config:GetStringWidth(text, false) end)
        if ok and type(width) == "number" then return width end
    end
    return #text * math.ceil(font.size * 0.55)
end

-- Width of the longest line of text wrapped (at spaces) to width in font.
function Flow.WrappedWidth(text, font, width)
    if Flow.TextWidth(text, font) <= width then return Flow.TextWidth(text, font) end
    local longest, line = 0, nil
    for word in text:gmatch("%S+") do
        local candidate = line and (line .. " " .. word) or word
        if line ~= nil and Flow.TextWidth(candidate, font) > width then
            longest = math.max(longest, Flow.TextWidth(line, font))
            line = word
        else
            line = candidate
        end
    end
    if line ~= nil then longest = math.max(longest, Flow.TextWidth(line, font)) end
    return math.min(longest, width)
end

-- Adds a label below the last. style: { font (from Settings.font), colour, gap (space above), indent,
-- right (space kept free on the right), align, maxLines (cut longer text short) }
function Flow:Add(text, style)
    local font = style.font
    local indent = style.indent or 0
    local width = self:Width() - indent - (style.right or 0)
    local height = Flow.Measure(text, font, width, style.maxLines)

    self.y = self.y + (style.gap or 0)
    local label = ui.Text.new(self.page.content)
    label:SetPos(PAD + indent, self.top + self.y)
    label:SetSize(width, height)
    label.font = font.id
    label.rgba = Settings.toColour(style.colour) or 0xFFFFFFFF
    label.isShadowed = needsShadow(label.rgba, self.background)
    label.alignHorizontal = style.align or ui.AlignMode.TOPLEFT
    label.alignVertical = ui.AlignMode.TOPLEFT
    label.maxLines = style.maxLines or 0
    label.content = text
    label.clickthrough = true
    S.bindWheel(label, self.page)
    self.components[#self.components + 1] = label
    self.y = self.y + height
    return label, self.top + self.y - height
end

-- A PrettyUI tooltip on target: a floating panel shown while the mouse is over it.
function Flow:Tooltip(target, text)
    local ok, tooltip = pcall(function()
        return S.PrettyUI.Tooltip.attach(target, self.page.content, { text = text, maxWidth = TOOLTIP_WIDTH, placement = "left" })
    end)
    if not ok or tooltip == nil then return nil end
    self.components[#self.components + 1] = tooltip
    return tooltip
end

function Flow:Finish()
    pcall(function() self.page:SetContentHeight(self.top + self.y + PAD) end)
end

return Flow
