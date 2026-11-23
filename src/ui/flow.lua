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

-- Titles and names (speakers, conversation and book titles) are cut short after this many lines.
Flow.TITLE_LINES = 2

-- A flow on a page, from y = top. flow.background: the colour behind its text (0xRRGGBBAA), or nil for
-- the window's own, which is dark.
-- scrollbarMargin: the right margin is just the scrollbar's room, which it takes when it shows. Otherwise the
-- scrollbar's room is kept beside a margin as wide as the left one.
-- top: the margin above the flow's first component; bottom: below its last (PAD if nil).
function Flow.new(page, top, scrollbarMargin, bottom)
    return setmetatable({ page = page, top = top, bottom = bottom or PAD, components = {}, panels = {}, y = 0,
        background = nil,
        scrollbarMargin = scrollbarMargin == true, narrow = 0,
        floating = setmetatable({}, { __mode = "k" }), keptRight = {} }, Flow)
end

-- Components moved down (or up, dy < 0) on the page: a panel kept as it was, in a new place. Floating ones
-- (tooltips, which place themselves) are left alone.
function Flow:Move(components, dy)
    if dy == 0 then return end
    for _, component in ipairs(components) do
        if not self.floating[component] then component:SetPos(component.x, component.y + dy) end
    end
end

-- Whether a colour (0xRRGGBBAA) is light: its brightness over half.
local function isLight(colour)
    return State.brightness(colour) > 127
end

-- Text gets a shadow only when it's light on a light background (where it needs one to stand out).
local function needsShadow(colour, background)
    return background ~= nil and isLight(colour) and isLight(background)
end

-- Destroys every component, newest first (so a tooltip goes before the component it is attached to), but those
-- in keep ({ component -> true }, or nil): kept for the caller to place again.
function Flow:Clear(keep)
    for index = #self.components, 1, -1 do
        local component = self.components[index]
        if not (keep and keep[component]) then component:Destroy() end
    end
    self.components = {}
    self.panels = {} -- (the conversation panels drawn: addPanel)
    self.keptRight = {}
    self.y = 0
end

-- A component of the flow's own on the page at x, y, width x height: clicks let through, the wheel scrolling the
-- page, destroyed with the flow.
local function own(self, kind, x, y, width, height)
    local component = State.PrettyUI.NewComponent(kind, self.page.content)
    component:SetPos(x, y)
    component:SetSize(width, height)
    component.clickthrough = true
    State.bindWheel(component, self.page)
    self.components[#self.components + 1] = component
    return component
end

-- A filled (or outlined) rectangle at x, y on the page; size it once its contents are placed.
function Flow:Rect(x, y, colour, outline)
    local rect = own(self, ui.Rectangle, x, y, 0, 0)
    rect.fill = not outline
    if outline then rect.outlineThickness = 1 end
    rect.rgba = colour
    return rect
end

-- A layer on the page at x, y, width x height (clicks let through), for components of a caller's own.
function Flow:Layer(x, y, width, height)
    return own(self, ui.Layer, x, y, width, height)
end

function Flow:Sprite(spriteID, x, y, size)
    local sprite = own(self, ui.Sprite, x, y, size, size)
    sprite.spriteID = spriteID
    return sprite
end

-- The width text can take on the page (its scrollbar's room and margins left out), less narrow: how far
-- the panel being drawn is kept in from the right.
-- The width doesn't depend on whether the scrollbar shows, so a page is laid out once.
function Flow:Width()
    local width = self.page.root.width
    if width <= 0 then -- (not laid out yet)
        width = 400
    end
    local right = self.scrollbarMargin and SCROLLBAR_WIDTH or SCROLLBAR_RESERVE + PAD
    return math.max(60, width - PAD - right - self.narrow)
end

-- Height of text wrapped to width in font, at most maxLines lines if given. (Every font the settings give has its
-- config: Settings.fontByName.)
function Flow.Measure(text, font, width, maxLines)
    local config = font.config
    local h, lines = config:GetStringHeightAndLineCount(text, width, config.baseline, false, false, false)
    if maxLines and lines > maxLines then
        h = math.ceil(h * maxLines / lines)
    end
    return h + 2
end

-- Width of text on one line in font.
function Flow.TextWidth(text, font)
    return font.config:GetStringWidth(text, false)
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
    local label = own(self, ui.Text, PAD + indent, self.top + self.y, width, height)
    label.font = font.id
    label.rgba = style.colour
    label.isShadowed = needsShadow(style.colour, self.background)
    label.alignHorizontal = style.align or ui.AlignMode.TOPLEFT
    label.alignVertical = ui.AlignMode.TOPLEFT
    label.maxLines = style.maxLines or 0
    -- A game underline without a colour of its own (<u>) is drawn black, made for the game's dark text on paper, so
    -- it's given the text's colour.
    label.content = text:gsub("<[uU]>", ("<u=%06x>"):format(style.colour >> 8))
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

-- A component placed at x, y on the page that keeps to its right edge (Flow:Finish).
function Flow:KeepRight(component, x, y)
    component:SetPos(x, y)
    self.keptRight[component] = x
end

-- The page's content made as tall as what was laid out. A page is laid out again only a moment after its window is
-- resized (State.RENDER_INTERVAL), so what keeps to its right edge (Flow:KeepRight) is anchored to the content's
-- right edge instead, which the scroll area moves at once. That's done here, once the content's width is known: its
-- height decides whether the scrollbar takes some of it.
function Flow:Finish()
    local page = self.page
    page:SetContentHeight(self.top + self.y + self.bottom)
    local contentWidth = page._scroll.contentWidth -- (the scroll area's: what it sizes its content to)
    for component, x in pairs(self.keptRight) do
        component:SetPos(x - contentWidth, component.y, 1.0, 0)
    end
end

-- Whether a page's view is at its top, and at its bottom (within a few units).
function Flow.scrollState(page)
    local scroll = page._scroll
    local maxScroll = math.max(0, scroll.scrollHeight - scroll.height)
    return scroll.scrollY <= 4, scroll.scrollY >= maxScroll - 4
end

-- A page scrolled to y on the next frame, once it has its size (a page just built) and its content's height (a page
-- just laid out): a book opened where it was left, the Settings page back where it was scrolled to. flow: a Flow, or
-- any table with the page (the Settings page's scroll state).
function Flow.scrollNextFrame(flow, y)
    flow.follow = { position = y, frame = State.frame }
end

local function scrollToFollow(page, follow)
    page:SetScrollPosition(follow.position or (follow.toBottom and math.maxinteger or 0))
end

-- Scrolls to the flow's new end, or to follow.position (flow.follow = { toBottom, position, frame }), on the frame
-- after it's laid out (once the scroll area has taken the new content height; frame: the one it was asked for in,
-- which it waits past). Seen in game: that one frame's scroll always got there, for new lines, a window opened and a
-- book opened where it was left alike. (Also called as Flow.ApplyFollow(state) for the Settings page's scroll state.)
function Flow:ApplyFollow()
    local follow = self.follow
    if follow == nil or follow.frame == State.frame then return end
    self.follow = nil
    local page = self.page
    State.refreshScroll(page)
    scrollToFollow(page, follow)
end

-- The same scroll done straight after the page is laid out again (Flow:Finish) as well. Waiting for the next frame
-- alone showed the taller content at the old scroll position for a frame, the scrollbar jumping up and back as
-- each line came in. A page that already has its size takes it at once (PrettyUI sets the content's height as it's
-- given); the next frame's scroll still comes, for a page just made, which has its size only then.
function Flow:FollowNow()
    if self.follow ~= nil then scrollToFollow(self.page, self.follow) end
end

return Flow
