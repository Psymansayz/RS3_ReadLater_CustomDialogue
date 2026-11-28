-- The reader's text layout. A flow stacks labels down a page, each sized to fit its wrapped text, and places
-- the other components that go among them, such as panel backgrounds, icons and the continue arrow. Clearing a
-- flow destroys what it made, except what the caller keeps.

local State = require("src/ui/reader_state")
local PAD = State.PAD
local SCROLLBAR_RESERVE = State.SCROLLBAR_RESERVE
local SCROLLBAR_WIDTH = 18 -- The width of PrettyUI's scrollbar and the gap before it.
local TOOLTIP_WIDTH = State.TOOLTIP_WIDTH

local Flow = {}
Flow.__index = Flow

-- The most lines a title or name may take before it is cut short.
Flow.TITLE_LINES = 2

-- Creates a flow that lays out components down a page, starting at the given top margin.
function Flow.new(page, top, besideScrollbar, bottom)
    return setmetatable({ page = page, top = top, bottom = bottom or PAD, components = {}, panels = {}, y = 0,
        besideScrollbar = besideScrollbar == true, narrow = 0,
        tooltips = setmetatable({}, { __mode = "k" }), keptRight = {} }, Flow)
end

-- Shifts components up or down the page, leaving tooltips alone since they place themselves.
function Flow:move(components, dy)
    if dy == 0 then return end
    for _, component in ipairs(components) do
        if not self.tooltips[component] then component:SetPos(component.x, component.y + dy) end
    end
end

-- Destroys every component the flow made except any the caller wants to keep and place again.
function Flow:clear(keep)
    for index = #self.components, 1, -1 do
        local component = self.components[index]
        if not (keep and keep[component]) then component:Destroy() end
    end
    self.components, self.panels, self.keptRight, self.y = {}, {}, {}, 0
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
function Flow:rect(x, y, colour, outline)
    local rect = newOwnedComponent(self, ui.Rectangle, x, y, 0, 0)
    rect.fill = not outline
    if outline then rect.outlineThickness = 1 end
    rect.rgba = colour
    return rect
end

-- Creates a layer on the page to hold a caller's own components.
function Flow:layer(x, y, width, height)
    return newOwnedComponent(self, ui.Layer, x, y, width, height)
end

function Flow:sprite(spriteID, x, y, size)
    local sprite = newOwnedComponent(self, ui.Sprite, x, y, size, size)
    sprite.spriteID = spriteID
    return sprite
end

-- The width text can use on the page, which stays the same whether or not the scrollbar shows.
function Flow:width()
    local width = self.page._scroll.root.width
    -- If the page hasn't been sized yet, assume it is 400 wide.
    if width <= 0 then width = 400 end
    local right = self.besideScrollbar and SCROLLBAR_WIDTH or SCROLLBAR_RESERVE + PAD
    return math.max(60, width - PAD - right - self.narrow)
end

-- The height that text takes when wrapped to a width, optionally limited to a number of lines.
function Flow.measure(text, font, width, maxLines)
    local config = font.config
    local height, lines = config:GetStringHeightAndLineCount(text, width, config.baseline, false, false, false)
    if maxLines and lines > maxLines then height = math.ceil(height * maxLines / lines) end
    return height + 2
end

function Flow.textWidth(text, font)
    return font.config:GetStringWidth(text, false)
end

-- The width of the longest line when text is wrapped to a width, found by measuring each word once.
function Flow.wrappedWidth(text, font, width)
    local wholeWidth = Flow.textWidth(text, font)
    if wholeWidth <= width then return wholeWidth end
    local spaceWidth = Flow.textWidth(" ", font)
    local longest, lineWidth = 0, -spaceWidth -- (a space short, so none goes before the first word)
    for word in text:gmatch("%S+") do
        local wordWidth = Flow.textWidth(word, font)
        if lineWidth + spaceWidth + wordWidth > width then
            longest = math.max(longest, lineWidth)
            lineWidth = wordWidth
        else
            lineWidth = lineWidth + spaceWidth + wordWidth
        end
    end
    return math.min(math.max(longest, lineWidth), width)
end

-- Adds a label of text below the last one, styled by the given font, colour, spacing and alignment.
function Flow:add(text, style)
    local font = style.font
    local indent = style.indent or 0
    local width = self:width() - indent - (style.right or 0)
    local height = Flow.measure(text, font, width, style.maxLines)

    self.y = self.y + (style.gap or 0)
    local label = newOwnedComponent(self, ui.Text, PAD + indent, self.top + self.y, width, height)
    label.font = font.id
    label.rgba = style.colour
    -- Text gets a shadow only when it is light on a light background, where it needs one to stand out.
    label.isShadowed = self.background ~= nil and State.brightness(style.colour) > 127
        and State.brightness(self.background) > 127
    label.alignHorizontal = style.align or ui.AlignMode.TOPLEFT
    label.alignVertical = ui.AlignMode.TOPLEFT
    label.maxLines = style.maxLines or 0
    -- The game draws plain underlines black, so they are given the text's colour.
    label.content = text:gsub("<[uU]>", ("<u=%06x>"):format(style.colour >> 8))
    self.y = self.y + height
    return label, self.top + self.y - height
end

-- Adds a centred button below the last component; its click handler must not destroy the button itself.
function Flow:button(text, onClick)
    local button = State.PrettyUI.SimpleButton.new(self.page.content, text, onClick, { categoryID = "auto" })
    local root = button.root
    root:SetPos(PAD + math.floor((self:width() - root.width) / 2), self.top + self.y)
    State.bindWheel(root, self.page)
    self.y = self.y + root.height
    self.components[#self.components + 1] = button
    return button
end

-- Attaches a tooltip that shows while the mouse is over the target.
function Flow:tooltip(target, text)
    local tooltip = State.PrettyUI.Tooltip.attach(target, self.page.content,
        { text = text, maxWidth = TOOLTIP_WIDTH, placement = "left" })
    self.tooltips[tooltip] = true
    self.components[#self.components + 1] = tooltip
    return tooltip
end

-- Places a component that stays pinned to the page's right edge.
function Flow:keepRight(component, x, y)
    component:SetPos(x, y)
    self.keptRight[component] = x
end

-- Sizes the page's content to what was laid out and anchors pinned components to its right edge.
-- Pages are only laid out again a moment after a resize, so anchoring keeps those components in place meanwhile.
function Flow:finish()
    local page = self.page
    page:SetContentHeight(self.top + self.y + self.bottom)
    local contentWidth = page._scroll.contentWidth
    for component, x in pairs(self.keptRight) do
        component:SetPos(x - contentWidth, component.y, 1.0, 0)
    end
end

-- Asks for a page to be scrolled to a position on the next frame, once its size and content are settled.
function Flow.scrollNextFrame(flow, y)
    flow.pendingScroll = { position = y, frame = State.frame }
end

-- Carries out a requested scroll on the frame after it was asked for, once the scroll area knows the new height.
function Flow:applyPendingScroll()
    local pending = self.pendingScroll
    if pending == nil or pending.frame == State.frame then return end
    State.refreshScroll(self.page)
    Flow.scrollNow(self) -- self may be the Settings page's scroll, which isn't a flow.
    self.pendingScroll = nil
end

-- Also carries out a requested scroll straight after layout, so the scrollbar doesn't jump for a frame. No position
-- means the bottom.
function Flow:scrollNow()
    if self.pendingScroll ~= nil then self.page:SetScrollPosition(self.pendingScroll.position or math.maxinteger) end
end

return Flow
