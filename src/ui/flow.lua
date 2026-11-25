-- The reader's text layout. A flow stacks labels down a page, each sized to fit its wrapped text, and places
-- the other components that go among them, such as panel backgrounds, icons and the continue arrow. Clearing a
-- flow destroys everything it made.

local State = require("src/ui/reader_state")
local PAD = State.PAD
local SCROLLBAR_RESERVE = State.SCROLLBAR_RESERVE
local SCROLLBAR_WIDTH = State.SCROLLBAR_WIDTH
local TOOLTIP_WIDTH = State.TOOLTIP_WIDTH

local Flow = {}
Flow.__index = Flow

-- The most lines a title or name may take before it is cut short.
Flow.TITLE_LINES = 2

-- Creates a flow that lays out components down a page, starting at the given top margin.
function Flow.new(page, top, besideScrollbar, bottom)
    return setmetatable({ page = page, top = top, bottom = bottom or PAD, components = {}, panels = {}, y = 0,
        background = nil,
        besideScrollbar = besideScrollbar == true, narrow = 0,
        tooltips = setmetatable({}, { __mode = "k" }), keptRight = {} }, Flow)
end

-- Shifts components up or down the page, leaving tooltips alone since they place themselves.
function Flow:Move(components, dy)
    if dy == 0 then return end
    for _, component in ipairs(components) do
        if not self.tooltips[component] then component:SetPos(component.x, component.y + dy) end
    end
end

local function isLight(colour)
    return State.brightness(colour) > 127
end

-- Text gets a shadow only when it is light on a light background, where it needs one to stand out.
local function needsShadow(colour, background)
    return background ~= nil and isLight(colour) and isLight(background)
end

-- Destroys every component the flow made except any the caller wants to keep and place again.
function Flow:Clear(keep)
    for index = #self.components, 1, -1 do
        local component = self.components[index]
        if not (keep and keep[component]) then component:Destroy() end
    end
    self.components = {}
    self.panels = {}
    self.keptRight = {}
    self.y = 0
end

-- Creates a component owned by the flow that lets clicks through and scrolls the page with the mouse wheel.
local function newOwnedComponent(self, kind, x, y, width, height)
    local component = State.PrettyUI.NewComponent(kind, self.page.content)
    component:SetPos(x, y)
    component:SetSize(width, height)
    component.clickthrough = true
    State.bindWheel(component, self.page)
    self.components[#self.components + 1] = component
    return component
end

-- Creates a filled or outlined rectangle, to be sized once its contents are placed.
function Flow:Rect(x, y, colour, outline)
    local rect = newOwnedComponent(self, ui.Rectangle, x, y, 0, 0)
    rect.fill = not outline
    if outline then rect.outlineThickness = 1 end
    rect.rgba = colour
    return rect
end

-- Creates a layer on the page to hold a caller's own components.
function Flow:Layer(x, y, width, height)
    return newOwnedComponent(self, ui.Layer, x, y, width, height)
end

function Flow:Sprite(spriteID, x, y, size)
    local sprite = newOwnedComponent(self, ui.Sprite, x, y, size, size)
    sprite.spriteID = spriteID
    return sprite
end

-- The width text can use on the page, which stays the same whether or not the scrollbar shows.
function Flow:Width()
    local width = self.page.root.width
    if width <= 0 then -- The page hasn't been sized yet.
        width = 400
    end
    local right = self.besideScrollbar and SCROLLBAR_WIDTH or SCROLLBAR_RESERVE + PAD
    return math.max(60, width - PAD - right - self.narrow)
end

-- The height that text takes when wrapped to a width, optionally limited to a number of lines.
function Flow.Measure(text, font, width, maxLines)
    local config = font.config
    local height, lines = config:GetStringHeightAndLineCount(text, width, config.baseline, false, false, false)
    if maxLines and lines > maxLines then
        height = math.ceil(height * maxLines / lines)
    end
    return height + 2
end

function Flow.TextWidth(text, font)
    return font.config:GetStringWidth(text, false)
end

-- The width of the longest line when text is wrapped to a width, found by measuring each word once.
function Flow.WrappedWidth(text, font, width)
    local wholeWidth = Flow.TextWidth(text, font)
    if wholeWidth <= width then return wholeWidth end
    local spaceWidth = Flow.TextWidth(" ", font)
    local longest, lineWidth = 0, nil
    for word in text:gmatch("%S+") do
        local wordWidth = Flow.TextWidth(word, font)
        if lineWidth ~= nil and lineWidth + spaceWidth + wordWidth > width then
            longest = math.max(longest, lineWidth)
            lineWidth = wordWidth
        else
            lineWidth = lineWidth and (lineWidth + spaceWidth + wordWidth) or wordWidth
        end
    end
    if lineWidth ~= nil then longest = math.max(longest, lineWidth) end
    return math.min(longest, width)
end

-- Adds a label of text below the last one, styled by the given font, colour, spacing and alignment.
function Flow:Add(text, style)
    local font = style.font
    local indent = style.indent or 0
    local width = self:Width() - indent - (style.right or 0)
    local height = Flow.Measure(text, font, width, style.maxLines)

    self.y = self.y + (style.gap or 0)
    local label = newOwnedComponent(self, ui.Text, PAD + indent, self.top + self.y, width, height)
    label.font = font.id
    label.rgba = style.colour
    label.isShadowed = needsShadow(style.colour, self.background)
    label.alignHorizontal = style.align or ui.AlignMode.TOPLEFT
    label.alignVertical = ui.AlignMode.TOPLEFT
    label.maxLines = style.maxLines or 0
    -- The game draws plain underlines black, so they are given the text's colour.
    label.content = text:gsub("<[uU]>", ("<u=%06x>"):format(style.colour >> 8))
    self.y = self.y + height
    return label, self.top + self.y - height
end

-- Adds a centred button below the last component; its click handler must not destroy the button itself.
function Flow:Button(text, onClick)
    local button = State.PrettyUI.SimpleButton.new(self.page.content, text, onClick, { categoryID = "auto" })
    local root = button.root
    root:SetPos(PAD + math.floor((self:Width() - root.width) / 2), self.top + self.y)
    State.bindWheel(root, self.page)
    self.y = self.y + root.height
    self.components[#self.components + 1] = button
    return button
end

-- Attaches a tooltip that shows while the mouse is over the target.
function Flow:Tooltip(target, text)
    local tooltip = State.PrettyUI.Tooltip.attach(target, self.page.content,
        { text = text, maxWidth = TOOLTIP_WIDTH, placement = "left" })
    self.tooltips[tooltip] = true
    self.components[#self.components + 1] = tooltip
    return tooltip
end

-- Places a component that stays pinned to the page's right edge.
function Flow:KeepRight(component, x, y)
    component:SetPos(x, y)
    self.keptRight[component] = x
end

-- Sizes the page's content to what was laid out and anchors pinned components to its right edge.
-- Pages are only laid out again a moment after a resize, so anchoring keeps those components in place meanwhile.
function Flow:Finish()
    local page = self.page
    page:SetContentHeight(self.top + self.y + self.bottom)
    local contentWidth = page._scroll.contentWidth
    for component, x in pairs(self.keptRight) do
        component:SetPos(x - contentWidth, component.y, 1.0, 0)
    end
end

-- Whether a page is scrolled to its top and whether it is scrolled to its bottom.
function Flow.scrollState(page)
    local scroll = page._scroll
    local maxScroll = math.max(0, scroll.scrollHeight - scroll.height)
    return scroll.scrollY <= 4, scroll.scrollY >= maxScroll - 4
end

-- Asks for a page to be scrolled to a position on the next frame, once its size and content are settled.
function Flow.scrollNextFrame(flow, y)
    flow.pendingScroll = { position = y, frame = State.frame }
end

local function scrollToPending(page, pending)
    page:SetScrollPosition(pending.position or (pending.toBottom and math.maxinteger or 0))
end

-- Carries out a requested scroll on the frame after it was asked for, once the scroll area knows the new height.
function Flow:ApplyPendingScroll()
    local pending = self.pendingScroll
    if pending == nil or pending.frame == State.frame then return end
    self.pendingScroll = nil
    local page = self.page
    State.refreshScroll(page)
    scrollToPending(page, pending)
end

-- Also carries out a requested scroll straight after layout, so the scrollbar doesn't jump for a frame.
function Flow:ScrollNow()
    if self.pendingScroll ~= nil then scrollToPending(self.page, self.pendingScroll) end
end

return Flow
