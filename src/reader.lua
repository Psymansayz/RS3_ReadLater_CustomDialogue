-- The reader window: Dialogue, Books and Settings tabs in a PrettyUI window.
-- Text is drawn by a small flow of our own (Flow below) so it can be rebuilt whenever the font,
-- colours or window width change; PrettyUI's flow layout only appends.

local Settings = require("src/settings")
local History = require("src/history")
local TextClean = require("src/text_clean")
local OptionButtons = require("src/option_buttons")
local NumberField = require("src/number_field")
local WindowStyle = require("src/window_style")

local Reader = {}

-- Set by main.lua when DEBUG is on: adds "Watch" and "Probe" buttons to the Settings tab.
Reader.onProbe = nil
Reader.onWatch = nil -- function(on)
-- Set by main.lua when DEBUG is on, for now: the cameras round the chat heads, to match by eye
-- (ChatHeads.cameras), told when one changes.
Reader.headCameras = nil
Reader.onHeadCamera = nil

-- The reader's tabs closed with its X (key -> true), left out of it until it's next opened.
Reader.closedTabs = {}

-- Set by main.lua: whether the newest conversation is still going (its X stays hidden until done).
Reader.conversationInProgress = nil
-- Set by main.lua: the saved conversation of the chatbox scene in progress (or the latest one), or nil.
Reader.chatConversation = nil
Reader.lastChatConversation = nil
-- Set by main.lua: the game's dialogue box on screen (its interface id), or nil.
Reader.boxOnScreen = nil

local PAD = 12
local SCROLLBAR_RESERVE = 22
local TOOLTIP_WIDTH = 300
local RENDER_INTERVAL = 0.15  -- at most one rebuild per this many seconds (e.g. while dragging a slider)
local OPEN_RETRY = 1.0
-- Set by main.lua: "hide title bars" changed; the windows are made again (with or without them).
Reader.onTitleBarsChanged = nil
local titleBarsChanged = false
-- The reader's tabs. Dialogue and Books can each be a window of its own instead ("separate dialogue
-- window", "separate books window": setting, and where it is: geometry); Settings stays in the reader.
local TABS = {
    { key = "dialogue", label = "Dialogue", setting = "separateDialogue", geometry = "dialogueWindow" },
    { key = "books", label = "Books", setting = "separateBooks", geometry = "booksWindow" },
    { key = "settings", label = "Settings" },
}
local pages = {}      -- key -> the page its contents are built on (a tab's, or its own window's)
local tabKeys = {}    -- the reader's tab index -> key
local separate = {}   -- key -> { window, tab, size }: a tab in a window of its own
local openTabKey = "dialogue" -- the reader's tab shown (kept when it's made again)
local layoutPending = false -- a tab made separate or put back: the windows made again on the next frame
-- Search (the Dialogue and Books pages): what each is filtered by ("": not filtered), kept when the
-- windows are made again.
local search = { dialogue = "", books = "" }

local PrettyUI = nil
local window = nil
local tabs = nil
local dialogueFlow = nil
local bookFlow = nil
local bookCombo = nil
local settingsControls = nil
local selectedBook = nil       -- key of the book shown on the Books tab (History.bookKey)
local suppressBookCombo = false
local wantOpen = false
local sinceOpenAttempt = OPEN_RETRY
local pending = { dialogue = false, books = false, active = false } -- active: the current dialogue's window
local sinceRender = RENDER_INTERVAL
local lastWidth, lastHeight = nil, nil
-- "Show the current dialogue in its own window": a window holding only the dialogue box on screen
-- (the newest line of the conversation in progress from the game's dialogue boxes), titled with
-- its speaker; the whole conversation is still in the reader. { window, flow, shown, size, title }
local active = {}


local function dimmed(colour)
    return (colour & 0xFFFFFF00) | 0xA0
end

-- A colour changed enough to tell apart: a light one darkened by a third, a dark one taken halfway
-- to white (the alpha kept).
local function shifted(colour)
    local r, g, b = (colour >> 24) & 0xFF, (colour >> 16) & 0xFF, (colour >> 8) & 0xFF
    local light = (r * 299 + g * 587 + b * 114) / 1000 > 140
    local function channel(c)
        return math.floor(light and c * 2 / 3 or c + (255 - c) / 2)
    end
    return (channel(r) << 24) | (channel(g) << 16) | (channel(b) << 8) | (colour & 0xFF)
end

-- The fonts lines are drawn in: body (the text), bold (the text in bold: an option under the
-- mouse) and name (names and headings, in a font of their own if one is picked).
local function textStyle()
    return { body = Settings.font(false), bold = Settings.font(true), name = Settings.nameFont() }
end

-- An NPC's own colour ("colour NPC names" on): its hue from a hash of its name (FNV-1a), so the same
-- NPC always has the same colour; saturation and brightness fixed, so every name reads well on the
-- dark panels. Off: the accent colour.
local NAME_SATURATION, NAME_VALUE = 0.55, 0.95

local function nameHue(name)
    local hash = 2166136261
    for index = 1, #name do
        hash = ((hash ~ name:byte(index)) * 16777619) & 0xFFFFFFFF
    end
    return hash % 360
end

local function hsvColour(hue, saturation, value)
    local c = value * saturation
    local x = c * (1 - math.abs((hue / 60) % 2 - 1))
    local m = value - c
    local r, g, b
    if hue < 60 then r, g, b = c, x, 0
    elseif hue < 120 then r, g, b = x, c, 0
    elseif hue < 180 then r, g, b = 0, c, x
    elseif hue < 240 then r, g, b = 0, x, c
    elseif hue < 300 then r, g, b = x, 0, c
    else r, g, b = c, 0, x end
    local function byte(f) return math.floor((f + m) * 255 + 0.5) end
    return (byte(r) << 24) | (byte(g) << 16) | (byte(b) << 8) | 0xFF
end

local function npcColour(name)
    local v = Settings.values
    if not v.npcNameColours or name == nil or name == "" then return v.accentColour end
    return hsvColour(nameHue(name:lower()), NAME_SATURATION, NAME_VALUE)
end
Reader.npcColour = npcColour -- for tests

-- Clicks through the reader to the game ("let clicks through the reader"), but on its panels that open
-- and close and its controls: as chosen in its settings, or until then, as the game's "click-through
-- chatbox" setting.
local function readerClickThrough()
    local v = Settings.values
    if v.readerClickThroughChosen == true then return v.readerClickThrough == true end
    return WindowStyle.chatboxClickThrough() == true
end

-- The reader's own parts let clicks through, or take them again (its tab pages: tickPageInput).
local function applyClickThrough()
    if window == nil then return end
    WindowStyle.setClickThrough(window, readerClickThrough())
    for _, own in pairs(separate) do WindowStyle.setClickThrough(own.window, readerClickThrough()) end
end

-- Clicks let through the window to the game's buttons laid under the dialogue's option lines (or its
-- continue button under its panel): startPassThrough.
local passThrough = nil -- { key, flow, changed = { component -> previous clickthrough }, blockers = { layer... } }

-- Every frame: a tab page with a scrollbar always takes the mouse, so the wheel over it scrolls it and
-- never zooms the camera; one that fits lets clicks through with the rest of the reader. The game has
-- one switch for clicks and the wheel together, and the wheel can't be caught before it acts (the
-- first notch would always zoom), so a page can't let one through and keep the other. A page clicks
-- are being let through to the game's dialogue buttons on is left as that has it (or the clicks
-- would be caught and the dialogue couldn't go on).
local function tickPageInput()
    if window == nil then return end
    local through = readerClickThrough()
    local passing = passThrough ~= nil and passThrough.flow ~= nil and passThrough.flow.page or nil
    for _, page in pairs(pages) do
        if page ~= passing then pcall(function()
            local scroll = page._scroll
            local let = through and scroll.scrollbarVisible ~= true
            if scroll.root.clickthrough ~= let then
                scroll.root.clickthrough, scroll.viewport.clickthrough, scroll.content.clickthrough = let, let, let
            end
        end) end
    end
end

local function activeWindowOn()
    return Settings.values.activeDialogueWindow == true
end

-- Where the dialogue in progress is picked and continued, and the game's dialogue box laid under:
-- the current dialogue's own window when that's on, else the reader. Returns its window, its flow
-- and whether it's on screen.
local function liveTarget()
    if activeWindowOn() then return active.window, active.flow, active.shown == true end
    local own = separate.dialogue
    if own ~= nil then return own.window, dialogueFlow, wantOpen and own.closed ~= true end
    -- (the Dialogue tab closed with the reader's X: not shown; the game's box comes back)
    return window, dialogueFlow, wantOpen and window ~= nil and dialogueFlow ~= nil
end

local function bindWheel(component, page)
    local handler = page._onScrollWheel
    if handler == nil then return end
    pcall(function() component:Subscribe(ui.Hook.ONSCROLLWHEEL, "prettyui_scroll_forward", handler) end)
end

local function refreshScroll(page)
    pcall(function() page._scroll:Refresh() end)
end

-- The part of a page on screen: its scroll area (a tab page's own layer also holds its search bar).
local function viewArea(page)
    return page._scroll and page._scroll.root or page.root
end

-- Flow: labels stacked top to bottom on a tab page, each sized to its wrapped text, plus any
-- other components drawn with them (panel backgrounds, icons). Clear destroys them all.

local Flow = {}
Flow.__index = Flow
-- The continue arrow's shape (addPanel): as wide as ratio of its height, lines lines of text tall at the
-- most, gap in from the box's edge, space clear of the panel's top and bottom.
Flow.ARROW = { ratio = 0.4, gap = 10, lines = 5, space = 8 }

-- background: the colour behind the flow's text (0xRRGGBBAA), or nil for the window's own, which is dark.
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
    bindWheel(rect, self.page)
    self.components[#self.components + 1] = rect
    return rect
end

function Flow:Sprite(spriteID, x, y, size)
    local sprite = ui.Sprite.new(self.page.content)
    sprite.spriteID = spriteID
    sprite:SetPos(x, y)
    sprite:SetSize(size, size)
    sprite.clickthrough = true
    bindWheel(sprite, self.page)
    self.components[#self.components + 1] = sprite
    return sprite
end

-- A ">" drawn to fill x, y, width, height (any size, unlike a sprite stretched), its point at the very right
-- edge, in the gold of the game's buttons and arrows that can be clicked: shaded across, dark gold at both
-- ends and lightest just left of the middle. Each arm is a filled parallelogram (lines drawn on a slant look
-- jagged and leave a notch where they meet); the arms share the point. Triangles can't be shaded, so it's
-- cut into narrow upright strips, each one colour. Outlined in black: the whole ">" drawn black first, the
-- gold over it shrunk in by OUTLINE all round. The outline's edge fades out (the game draws triangles'
-- slanted edges as hard steps): behind it, the ">" FADE larger again in see-through black, a step fainter
-- for each unit out. Each piece (an arm, or a strip's part of one) is drawn as triangles fanned from one
-- corner (see-through ones: overlapping, they'd show darker), or from two (solid ones: no seam inside it).
-- A canvas isn't cut off where the page scrolls out of view as the text is, so every piece is cut to the
-- part of the page in view (Flow:ClipChevron, every frame), and drawn again as that changes.
-- Clicks go through it (the game's continue button is laid under it: placeContinueButton).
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
    bindWheel(canvas, self.page)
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

-- style: { font (from Settings.font), colour, gap (space above), indent, right (space kept free on
-- the right), align, maxLines (cut longer text short) }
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
    bindWheel(label, self.page)
    self.components[#self.components + 1] = label
    self.y = self.y + height
    return label, self.top + self.y - height
end

-- A PrettyUI tooltip on target: a floating panel shown while the mouse is over it.
function Flow:Tooltip(target, text)
    local ok, tooltip = pcall(function()
        return PrettyUI.Tooltip.attach(target, self.page.content, { text = text, maxWidth = TOOLTIP_WIDTH, placement = "left" })
    end)
    if not ok or tooltip == nil then return nil end
    self.components[#self.components + 1] = tooltip
    return tooltip
end

function Flow:Finish()
    pcall(function() self.page:SetContentHeight(self.top + self.y + PAD) end)
end

-- Dialogue tab

-- Each conversation is a panel, newest first. Collapsed it shows the first NPC's name and first
-- line; a click anywhere on it expands the whole conversation, and its X deletes it. Clicks only
-- change state: the panels are rebuilt on the next frame, never inside their own click handler.

local PANEL_GAP = 8
local PANEL_PAD = 8
local ICON_SIZE = 20
local ICON_GAP = 6
local PREVIEW_LINES = 2
local INFO_SIZE = 18
local REPEAT_SPEAKER_GAP = 0.24 -- lines of space between lines from the same speaker
local PANEL_COLOUR = 0xFFFFFF0D
local PANEL_HOVER_COLOUR = 0xFFFFFF1F
local PANEL_BORDER_COLOUR = 0x9A7E4EB0

-- The conversation in progress is expanded, and every other one collapsed, unless the player has
-- opened or closed it themselves: conversation -> true (opened) / false (closed).
local manuallyOpen = setmetatable({}, { __mode = "k" })

-- Whether the conversation's options box is open in game and its options can be picked in the
-- reader ("pick options in the reader" on). Such a panel stays expanded and can't be collapsed,
-- or its options would vanish from under the game's buttons.
local function hasLiveOptions(conversation)
    if not OptionButtons.enabled or activeWindowOn() then return false end -- picked in its own window
    for index = #conversation.lines, 1, -1 do
        local line = conversation.lines[index]
        if line.role == "choice" then return OptionButtons.isOpen(line) end
    end
    return false
end

-- A chatbox scene still going (NPCs talking in the chatbox): treated like a dialogue in progress.
local function isLiveChat(conversation)
    return Reader.chatConversation ~= nil and conversation == Reader.chatConversation()
end

-- The conversation shown expanded on its own: the latest of the dialogue in progress (or last
-- finished) and the latest chatbox scene, so starting either collapses the other.
local function latestActive()
    local dialogue = History.currentConversation()
    local chat = Reader.lastChatConversation and Reader.lastChatConversation() or nil
    if dialogue == nil or chat == nil then return dialogue or chat end
    for index = #History.conversations, 1, -1 do
        local conversation = History.conversations[index]
        if conversation == dialogue or conversation == chat then return conversation end
    end
    return dialogue
end

-- "Replace native dialogue UI" on: the dialogue in progress from the game's dialogue boxes stands in
-- for the box, so it stays expanded and can't be collapsed (a chatbox scene can).
local function isLockedOpen(conversation)
    if hasLiveOptions(conversation) then return true end
    if not OptionButtons.enabled or activeWindowOn() or conversation ~= History.currentConversation() then
        return false -- (with its own window on, the box is under that)
    end
    if isLiveChat(conversation) or (Reader.lastChatConversation and conversation == Reader.lastChatConversation()) then
        return false
    end
    return Reader.conversationInProgress ~= nil and Reader.conversationInProgress() == true
end

-- "Old conversations to keep" at 0: each conversation goes once it ends, so only one is ever shown.
-- It fills the Dialogue tab and is always expanded (no arrow, no collapsing).
local function singleConversation()
    return (tonumber(Settings.values.conversationsKept) or Settings.KEEP_MAX) == 0
end

local function isExpanded(conversation)
    if singleConversation() or isLockedOpen(conversation) then return true end
    local manual = manuallyOpen[conversation]
    if manual ~= nil then return manual end
    -- A chatbox scene still going stays open as new lines come, even below a newer dialogue.
    return conversation == latestActive() or isLiveChat(conversation)
end

-- Search: text as it's matched (plain, lower case).
local function searchText(text)
    return TextClean.plain(text or ""):lower()
end

-- Search matches in text ready to show (escaped, or the game's markup) in the search colour, ignoring
-- case. Tags are stepped over (<lt> and <gt> are a character each); the game's colour a match cuts
-- through is left out of the match and put back after it. query: lower case, as searchText makes it.
local function highlight(text, query)
    if query == nil or query == "" or type(text) ~= "string" then return text end
    local shown, starts, ends = {}, {}, {}
    local i = 1
    while i <= #text do
        local close = text:sub(i, i) == "<" and text:find(">", i, true) or nil
        if close ~= nil then
            local tag = text:sub(i + 1, close - 1):lower()
            if tag == "lt" or tag == "gt" then
                shown[#shown + 1], starts[#shown + 1], ends[#shown + 1] = tag == "lt" and "<" or ">", i, close
            end
            i = close + 1
        else
            shown[#shown + 1], starts[#shown + 1], ends[#shown + 1] = text:sub(i, i):lower(), i, i
            i = i + 1
        end
    end
    local plain = table.concat(shown)
    local colour = ("<col=%06x>"):format((Settings.values.searchColour or 0xFF3333FF) >> 8)
    local out, copied, from = {}, 0, 1
    while true do
        local first, last = plain:find(query, from, true)
        if first == nil then break end
        local a, b = starts[first], ends[last]
        out[#out + 1] = text:sub(copied + 1, a - 1)
        out[#out + 1] = colour .. text:sub(a, b):gsub("</?[cC][oO][lL]=?%x*>", "") .. "</col>"
        -- The colour the text was in where the match ends, back on.
        local current = nil
        for closing, hex in text:sub(1, b):gmatch("<(/?)[cC][oO][lL]=?(%x*)>") do
            current = closing == "" and hex or nil
        end
        if current ~= nil then out[#out + 1] = "<col=" .. current .. ">" end
        copied, from = b, last + 1
    end
    if copied == 0 then return text end
    out[#out + 1] = text:sub(copied + 1)
    return table.concat(out)
end

local function spriteID(name)
    local ok, value = pcall(function() return id.Sprite[name] end)
    return ok and value or nil
end

local SPRITES = {
    collapsed = spriteID("RS3_ICON_DIRECTION_RIGHT_32PX_2"),
    expanded = spriteID("RS3_ICON_DIRECTION_DOWN_32PX_2"),
    delete = spriteID("RS3_BTN_MODAL_WINDOW_1_CLOSE_NML"),
    deleteHover = spriteID("RS3_BTN_MODAL_WINDOW_1_CLOSE_OVR"),
    info = spriteID("RS3_ICON_INFO_21PX_2"),
    infoHover = spriteID("RS3_ICON_INFO_21PX_3"),
}

local function renderSoon(what)
    pending[what] = true
    if what == "dialogue" then pending.active = true end -- its own window shows it too
    sinceRender = RENDER_INTERVAL
end

-- The first NPC's first line, or the first line of any kind.
local function previewLine(conversation)
    for _, line in ipairs(conversation.lines) do
        if line.role == "npc" and line.speaker == conversation.title and line.text ~= "" then return line.text end
    end
    for _, line in ipairs(conversation.lines) do
        if line.text ~= nil and line.text ~= "" and not TextClean.BOX_FILLER[line.text] then return line.text end
        local chosen = line.chosen and line.options and line.options[line.chosen]
        if chosen then return chosen end
        if line.options and #line.options > 0 then return table.concat(line.options, "  /  ") end
    end
    return ""
end

-- The info icon after a chosen option: hovering it lists the options not picked.
local function addOtherOptions(flow, line, labelY)
    local others = {}
    for n, option in ipairs(line.options) do
        if n ~= line.chosen then others[#others + 1] = n .. ". " .. TextClean.escape(option) end
    end
    if #others == 0 or SPRITES.info == nil then return end
    -- (left of the room kept for the continue arrow, if any)
    local x = PAD + flow:Width() - math.max(PANEL_PAD, flow.rightReserve or 0) - INFO_SIZE
    local icon = flow:Sprite(SPRITES.info, x, labelY + 2, INFO_SIZE)
    if flow:Tooltip(icon, table.concat(others, "<br>")) == nil then return end
    if SPRITES.infoHover then
        icon:Subscribe(ui.Hook.ONMOUSEOVER, "read_later_info", function() icon.spriteID = SPRITES.infoHover end)
        icon:Subscribe(ui.Hook.ONMOUSELEAVE, "read_later_info", function() icon.spriteID = SPRITES.info end)
    end
end

-- Option list titles that say nothing about the options.
local GENERIC_PROMPTS = { ["Choose an option:"] = true, ["Select an Option"] = true, ["Select an option"] = true,
    ["Choose an option . . ."] = true }

-- The player's name as recorded in a conversation: the speaker of any of their lines, or of a
-- chosen option; else the current character's.
local function playerNameIn(conversation)
    for _, line in ipairs(conversation.lines) do
        if (line.role == "player" or line.role == "choice") and line.speaker ~= nil and line.speaker ~= "" then
            return line.speaker
        end
    end
    local ok, name = pcall(function() return Player.GetEntity().displayName end)
    return ok and TextClean.plain(name) or ""
end

-- The first NPC to speak; with no NPC, the player if they spoke, else "Narration" for
-- speakerless text from a dialogue box or "Game message" for message and item boxes and lone
-- prompts (a teleport's Yes/No). Lines saved before sources were recorded count as game messages:
-- until then only message and item boxes produced speakerless text.
-- Also returns true if the title is the player's name.
local function conversationTitle(conversation)
    if conversation.title ~= nil then return conversation.title, false end
    local narration = false
    for _, line in ipairs(conversation.lines) do
        if line.role == "player" then
            local name = playerNameIn(conversation)
            if name ~= "" then return name, true end
        elseif line.role == "narration" and line.source == "dialogue" then
            narration = true
        end
    end
    return narration and "Narration" or "Game message", false
end

local SOURCELESS_TITLES = { ["Game message"] = "captureMessages", ["Narration"] = "captureNarration" }

-- Title colour, and whether the panel is hidden because its kind isn't captured.
-- isPlayer: the title is the player's name (a conversation with no NPC in it).
local function titleStyle(title, isPlayer)
    if isPlayer then return Settings.values.playerColour, false end
    local setting = SOURCELESS_TITLES[title]
    if setting == nil then return npcColour(title), false end -- an NPC's name
    return Settings.values.messageColour, Settings.values[setting] == false
end
Reader.titleColour = function(conversation) return (titleStyle(conversationTitle(conversation))) end -- for tests

-- Kept on the flow of the window where the dialogue is picked (liveTarget), rebuilt with it:
--   flow.liveOptions: the option lines of the options box open in game, while "replace native
--     dialogue UI" is on: { line, labels = { option index -> label } };
--   flow.livePanel: the panel of the conversation in progress, { conversation, background, arrow }; a
--     continue box's button is laid under all of it, and its continue arrow (out past the panel in the
--     current dialogue's window).
local function liveOptionsOf(flow)
    return flow and flow.liveOptions or nil
end
local OPTION_HIT_PAD = 6 -- extra width past an option's text that still picks it
local MIN_OPTION_HEIGHT = 6 -- an option line with less than this in view isn't made clickable

-- The option under the mouse (reported by its game button) goes bold; in a font with no bold (the
-- bold one is the same font), it changes colour instead: the options' colour, shifted.
OptionButtons.onHover = function(index, over)
    local liveOptions = liveOptionsOf(select(2, liveTarget()))
    local label = liveOptions and liveOptions.labels[index]
    if label == nil then return end
    pcall(function()
        if liveOptions.bold.id ~= liveOptions.body.id then
            label.font = (over and liveOptions.bold or liveOptions.body).id
        else
            local colour = Settings.toColour(Settings.values.optionColour) or 0xFFFFFFFF
            label.rgba = over and shifted(colour) or colour
        end
    end)
end

-- How far a scrolled page's content is drawn above where its components report themselves. The
-- scroll layer offsets drawing, and (judging by option lines reported far below the view once the
-- Dialogue tab had scrolled) xyGlobal may not include that offset. Checked, not assumed: if the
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
local renderGeneration = 0

-- Clicks on the option lines must reach the game's buttons laid under them (OptionButtons), but the
-- window takes clicks everywhere. While the options are live, the components under the lines (the
-- window, its scroll layers, the panel) let clicks through, and invisible blockers behind the
-- window catch clicks everywhere else in it, so empty reader space never clicks the game world.

local function stopPassThrough()
    if passThrough == nil then return end
    for component, previous in pairs(passThrough.changed) do
        pcall(function() component.clickthrough = previous end)
    end
    for _, blocker in ipairs(passThrough.blockers) do pcall(function() blocker:Destroy() end) end
    passThrough = nil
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
    local parts = { renderGeneration .. ":" .. ("%d,%d,%d,%d"):format(area.x, area.y, area.width, area.height) }
    for _, r in ipairs(rows) do parts[#parts + 1] = ("%d,%d,%d,%d"):format(r.x, r.y, r.width, r.height) end
    local key = table.concat(parts, "/")
    if passThrough ~= nil and passThrough.key == key then return end
    stopPassThrough()
    passThrough = { key = key, changed = {}, blockers = {} }
    local changed = passThrough.changed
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
                passThrough.reachedRoot = true
                break
            end
            component = component.parent
        end
    end)
    passThrough.generation, passThrough.flow, passThrough.chainLength = renderGeneration, flow, #chain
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
        if flow ~= nil then bindWheel(layer, flow.page) end
        passThrough.blockers[#passThrough.blockers + 1] = layer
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
        local area = viewArea(page)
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
        elseif OptionButtons.debug and not (liveOptions.reported or {})[index] then
            liveOptions.reported = liveOptions.reported or {}
            liveOptions.reported[index] = true
            print(("[read_later] option buttons: option %d line not in view: line %s,%s %sx%s visible=%s; view %s..%s; scrolled %s (subtracted %s)"):format(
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
        local area, panel = viewArea(page), livePanel.background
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
    if target == active.window and bounds ~= nil then
        rect = { x = math.floor(bounds.x), y = math.floor(bounds.y), width = math.floor(bounds.width),
            height = math.floor(bounds.height) }
    end
    if OptionButtons.placeContinue(rect, bounds) then
        startPassThrough(target, flow, rect, { rect }, livePanel.background)
        return true
    end
    return false
end

-- firstRight: space kept free on the right of the first label (for the panel's icons).
-- noNames: no speaker's name above the lines (the current dialogue's window has it as its title).
local function addLines(flow, conversation, style, firstRight, noNames)
    local v = Settings.values
    -- (the current dialogue's own window, noNames: its text in a colour of its own, as the game's box has it)
    local textColour = noNames and v.activeTextColour or v.textColour
    local gap = v.paragraphGap
    local added = 0
    -- Names centred ("centre names", set apart for the reader and the current dialogue's window).
    local centreNames = v.centreNamesReader == true
    -- centred: across the panel, so the space kept free on the right is kept on the left too.
    -- Searching: the matches highlighted (in names too), on the Dialogue page.
    local query = flow == dialogueFlow and searchText(search.dialogue) or ""
    local function add(text, font, colour, lineGap, right, centred)
        text = highlight(text, query)
        added = added + 1
        local keepRight = math.max(added == 1 and firstRight or PANEL_PAD, right or 0, flow.rightReserve or 0)
        return flow:Add(text, {
            font = font, colour = colour, gap = added == 1 and 0 or lineGap,
            indent = centred and keepRight or PANEL_PAD, right = keepRight,
            align = centred and ui.AlignMode.CENTRE or nil,
        })
    end
    -- Space left in place of a repeated speaker's name: a fraction of a line of body text. Before a new
    -- speaker's name (not the first line): a paragraph break, a blank line of body text, as well.
    local lineHeight = Flow.Measure("A", style.body, flow:Width())
    local repeatGap = math.floor(lineHeight * REPEAT_SPEAKER_GAP)
    local speakerGap = gap + lineHeight
    local lastSpeaker = nil -- speaker of the line just shown, while lines keep coming from them
    -- The text as shown: with the game's colouring if it had any and the setting keeps it.
    local function shown(line)
        if v.gameColours ~= false and line.markup ~= nil then return line.markup end
        return TextClean.escape(line.text)
    end
    -- Returns the text label's top. text is ready to show (escaped, or the game's markup).
    local function speech(speaker, text, nameColour, right)
        local textGap = gap
        if speaker ~= nil and speaker ~= "" and not noNames then
            if speaker == lastSpeaker then
                textGap = gap + repeatGap
            else
                add(TextClean.escape(speaker), style.name, nameColour, speakerGap, nil, centreNames)
                textGap = 0
            end
        end
        lastSpeaker = speaker ~= "" and speaker or nil
        local _, top = add(text, style.body, textColour, textGap, right)
        return top
    end
    local lines = conversation.lines
    -- The player's lines that only repeat the option just chosen (already shown as that option).
    local skip = {}
    for index, line in ipairs(lines) do
        local chosen = line.role == "choice" and line.chosen and line.options and line.options[line.chosen]
        local nextLine = lines[index + 1]
        if chosen and nextLine and nextLine.role == "player" and nextLine.text == chosen then skip[nextLine] = true end
    end
    -- Oldest line first, or newest first with "newest at the top".
    local newestFirst = v.newestOnTop == true
    for step = 1, #lines do
        local index = newestFirst and (#lines - step + 1) or step
        local line = lines[index]
        if skip[line] then
            -- already shown as the chosen option
        elseif line.role == "choice" then
            -- A question other than "Select an Option" is kept. The option picked is shown with its
            -- number as the player's line; the others are listed by the info icon after it.
            local chosen = line.chosen and line.options and line.options[line.chosen]
            -- A generic prompt ("Choose an option:") only matters until an option is picked.
            if line.text ~= nil and line.text ~= "" and not (chosen and GENERIC_PROMPTS[line.text]) then
                add(TextClean.escape(line.text), style.body, dimmed(textColour), gap)
                lastSpeaker = nil
            end
            if chosen then
                -- (clear of its "i", which goes left of the room kept for the continue arrow)
                local top = speech(line.speaker, line.chosen .. ". " .. TextClean.escape(chosen), v.playerColour,
                    math.max(PANEL_PAD, flow.rightReserve or 0) + INFO_SIZE + ICON_GAP)
                addOtherOptions(flow, line, top)
            else
                -- Left without choosing (or the pick wasn't seen): every option, one per line, under the
                -- player's name since they are things the player could have said.
                local name = line.speaker ~= nil and line.speaker ~= "" and line.speaker or playerNameIn(conversation)
                local firstGap = gap
                if name ~= "" and not noNames then
                    add(TextClean.escape(name), style.name, v.playerColour, speakerGap, nil, centreNames)
                    firstGap = 0
                end
                -- Still open in game with "replace native dialogue UI" on: in the window where they're
                -- picked (liveTarget), in the options' colour, and the lines remembered so the game's
                -- buttons can be moved over them; elsewhere (the reader, with the current dialogue's own
                -- window on) dimmed like any other options.
                local open = OptionButtons.isOpen(line)
                local picked = open and flow == select(2, liveTarget())
                local labels, textWidths = picked and {} or nil, picked and {} or nil
                for n, option in ipairs(line.options or {}) do
                    local text = n .. ". " .. TextClean.escape(option)
                    local label = add(text, style.body, picked and v.optionColour or dimmed(textColour), n == 1 and firstGap or 0)
                    if labels then
                        labels[n] = label
                        -- As wide as its longest line, wrapped as the label wraps it.
                        local okWidth, lineWidth = pcall(function() return label.width end)
                        textWidths[n] = Flow.WrappedWidth(text, style.body, okWidth and lineWidth or flow:Width())
                            + OPTION_HIT_PAD
                    end
                end
                if labels then
                    flow.liveOptions = { line = line, labels = labels, textWidths = textWidths,
                        body = style.body, bold = style.bold }
                end
                lastSpeaker = nil
            end
        elseif line.role == "narration" then
            -- Box filler saved before capture skipped it is left out.
            if not TextClean.BOX_FILLER[line.text] then
                add(shown(line), style.body, dimmed(textColour), gap)
                lastSpeaker = nil
            end
        else
            speech(line.speaker, shown(line), line.role == "player" and v.playerColour or npcColour(line.speaker))
        end
    end
end

-- inProgress: the conversation is still going, so it can't be deleted yet.
-- Returns the panel's bottom on the page.
-- fill: the panel is at least as tall as the rest of the tab's view (the only one shown).
-- bare: the current dialogue's own window: always expanded, no arrow or X, no border, never
-- collapses, and no names (its title has the speaker).
local function addPanel(flow, conversation, first, style, inProgress, fill, bare)
    local v = Settings.values
    local width = flow:Width()
    local isOpen = bare or isExpanded(conversation)
    local top = flow.y + (first and 0 or PANEL_GAP)
    local x, y = PAD, flow.top + top

    -- Standing in for the game's dialogue box (the dialogue in progress, picked here: isLockedOpen): in
    -- the current dialogue window's background, fully opaque, as that window would show it.
    local panelColour = PANEL_COLOUR
    local outerBackground = flow.background
    if not bare and flow == dialogueFlow and isLockedOpen(conversation) then
        panelColour = (v.activeBackground & 0xFFFFFF00) | 0xFF
        flow.background = panelColour -- (behind this panel's text, for its shadow; put back after)
    end
    local background = flow:Rect(x, y, panelColour, false)
    local border = not bare and flow:Rect(x, y, PANEL_BORDER_COLOUR, true) or nil

    flow.y = top + PANEL_PAD
    local iconsWidth = bare and PANEL_PAD or PANEL_PAD + ICON_SIZE * 2 + ICON_GAP * 2
    -- Continued from here ("replace native dialogue UI": the game's continue button under it): a continue
    -- arrow (">") while the game shows a box to continue, ARROW_LINES lines of text tall, ARROW_RATIO as
    -- wide, ARROW_SPACE from the panel's bottom (its top with "newest at the top"; centred in the current
    -- dialogue's own window); in a panel shorter than that, as tall as the panel leaves with ARROW_SPACE
    -- above and below it. Its point ARROW_GAP in from the
    -- box's right edge (the window's, past the room kept for a scrollbar, for the current dialogue's window,
    -- unless a scrollbar shows there; the panel's in the reader). The lines keep clear of it at its widest. (The panel has no icons while
    -- it's continued here: no X while it's going on, no expand arrow while it can't be collapsed.)
    local continueArrow = isOpen and inProgress and OptionButtons.enabled and Settings.values.hideContinueArrow ~= true
        and OptionButtons.continueShowing()
        and flow == select(2, liveTarget()) and (bare or conversation == History.currentConversation())
    local ARROW_RATIO, ARROW_GAP, ARROW_LINES, ARROW_SPACE = Flow.ARROW.ratio, Flow.ARROW.gap, Flow.ARROW.lines, Flow.ARROW.space
    local arrowEdge = bare and x + width + SCROLLBAR_RESERVE + PAD or x + width
    local arrowMost = math.floor(Flow.Measure("A", style.body, flow:Width()) * ARROW_LINES)
    local function arrowWidthFor(height) return math.max(8, math.floor(height * ARROW_RATIO)) end
    if isOpen then
        -- Expanded, the lines name every speaker, so the panel starts straight with them; the
        -- first line leaves room for the icons.
        -- (the room kept free on the right: as far as the arrow at its widest comes into the panel, and a gap)
        local function reserve() return math.max(0, x + width - (arrowEdge - ARROW_GAP - arrowWidthFor(arrowMost))) + PANEL_PAD end
        local mark, startY = #flow.components, flow.y
        if continueArrow then flow.rightReserve = reserve() end
        addLines(flow, conversation, style, iconsWidth, bare)
        -- In the current dialogue's window, the arrow goes in the room kept for a scrollbar, unless the lines
        -- are too tall for the window (a scrollbar shows there): then laid out again with it left of that.
        if continueArrow and bare then
            local okView, viewHeight = pcall(function() return viewArea(flow.page).height end)
            if okView and type(viewHeight) == "number" and flow.top + flow.y + PANEL_PAD + PAD > viewHeight then
                arrowEdge = x + width
                for index = #flow.components, mark + 1, -1 do
                    pcall(function() flow.components[index]:Destroy() end)
                    flow.components[index] = nil
                end
                flow.y, flow.liveOptions = startY, nil
                flow.rightReserve = reserve()
                addLines(flow, conversation, style, iconsWidth, bare)
            end
        end
        flow.rightReserve = nil
    else
        local title, isPlayer = conversationTitle(conversation)
        local query = flow == dialogueFlow and searchText(search.dialogue) or ""
        flow:Add(highlight(TextClean.escape(title), query), {
            font = style.name, colour = (titleStyle(title, isPlayer)), indent = PANEL_PAD, right = iconsWidth,
        })
        flow:Add(highlight(TextClean.escape(previewLine(conversation)), query), {
            font = style.body, colour = v.textColour, gap = 2, indent = PANEL_PAD, right = PANEL_PAD,
            maxLines = PREVIEW_LINES,
        })
    end
    flow.y = math.max(flow.y, top + PANEL_PAD + ICON_SIZE) + PANEL_PAD -- never shorter than the icons
    if fill then
        local okView, viewHeight = pcall(function() return viewArea(flow.page).height end)
        if okView and type(viewHeight) == "number" then
            flow.y = math.max(flow.y, viewHeight - flow.top - PAD)
        end
    end
    local height = flow.y - top
    background:SetSize(width, height)
    if border then border:SetSize(width, height) end
    -- The continue arrow (see above).
    if continueArrow then
        local roomTop, roomBottom = y + ARROW_SPACE, y + height - ARROW_SPACE
        local arrowTall = math.max(8, math.min(arrowMost, roomBottom - roomTop))
        local arrowWidth = arrowWidthFor(arrowTall)
        local arrowY = Settings.values.newestOnTop == true and roomTop or roomBottom - arrowTall
        if bare then arrowY = math.floor(y + (height - arrowTall) / 2) end -- (the current dialogue's window: centred)
        continueArrow = flow:Chevron(arrowEdge - ARROW_GAP - arrowWidth, arrowY, arrowWidth, arrowTall)
    end
    -- Can't be collapsed: its options are picked here, or it stands in for the dialogue box.
    local fixed = function() return bare or singleConversation() or isLockedOpen(conversation) end

    local deleteX = x + width - PANEL_PAD - ICON_SIZE
    local iconY = y + PANEL_PAD
    local arrowID = isOpen and SPRITES.expanded or SPRITES.collapsed
    -- (none on the dialogue in progress picked here: always expanded, isLockedOpen)
    if arrowID and not bare and not singleConversation() and not isLockedOpen(conversation) then
        flow:Sprite(arrowID, deleteX - ICON_GAP - ICON_SIZE, iconY, ICON_SIZE)
    end

    -- The background takes the panel's clicks; labels and the arrow let them through. With clicks let
    -- through the reader, one that can't be opened or closed lets them through too.
    background.clickthrough = flow ~= active.flow and readerClickThrough() and fixed()
    if bare or conversation == History.currentConversation() then
        flow.livePanel = { conversation = conversation, background = background,
            arrow = continueArrow ~= false and continueArrow or nil }
    end
    -- No hover highlight while it can't be collapsed (while its options are picked here, the option
    -- under the mouse goes bold instead).
    background:Subscribe(ui.Hook.ONMOUSEOVER, function()
        if not fixed() then background.rgba = PANEL_HOVER_COLOUR end
    end)
    background:Subscribe(ui.Hook.ONMOUSELEAVE, function() background.rgba = panelColour end)
    background:Subscribe(ui.Hook.ONCLICK, function(_, clickX, clickY)
        -- A press on the X can reach the background too; that one is the X's.
        if type(clickX) == "number" and clickX >= width - PANEL_PAD - ICON_SIZE - 2
            and type(clickY) == "number" and clickY <= PANEL_PAD + ICON_SIZE + 2 then
            return
        end
        if fixed() then
            if OptionButtons.debug then
                -- Debug: the panel's hook sees every click on it, even one let through to the game's
                -- button under it (a "continue" logged just after means it got there).
                local let = 0
                for _ in pairs(passThrough and passThrough.changed or {}) do let = let + 1 end
                local okThrough, through = pcall(function() return background.clickthrough end)
                print(("[read_later] option buttons: click at %s,%s on the panel; "
                    .. "panel in the %s, its clickthrough %s; pass-through %s, for the %s, generation %s (now %s), "
                    .. "chain of %s reaching the window %s, %d let through"):format(
                    tostring(clickX), tostring(clickY), flow == active.flow and "current dialogue window" or "reader",
                    okThrough and tostring(through) or "?", passThrough and "on" or "off",
                    passThrough and (passThrough.flow == active.flow and "current dialogue window" or "reader") or "-",
                    tostring(passThrough and passThrough.generation), tostring(renderGeneration),
                    tostring(passThrough and passThrough.chainLength), tostring(passThrough and passThrough.reachedRoot == true),
                    let))
            end
            return
        end
        manuallyOpen[conversation] = not isOpen
        renderSoon("dialogue")
    end)

    if SPRITES.delete and not inProgress and not bare then
        local delete = flow:Sprite(SPRITES.delete, deleteX, iconY, ICON_SIZE)
        delete.clickthrough = false
        if SPRITES.deleteHover then
            delete:Subscribe(ui.Hook.ONMOUSEOVER, function() delete.spriteID = SPRITES.deleteHover end)
            delete:Subscribe(ui.Hook.ONMOUSELEAVE, function() delete.spriteID = SPRITES.delete end)
        end
        delete:Subscribe(ui.Hook.ONCLICK, function()
            if conversation.onDelete then conversation.onDelete() else History.removeConversation(conversation) end
            manuallyOpen[conversation] = nil
            renderSoon("dialogue")
            return false
        end)
    end
    flow.background = outerBackground
    flow.panels = flow.panels or {}
    flow.panels[#flow.panels + 1] = { conversation = conversation, top = y, bottom = y + height }
    return flow.top + top + height
end

-- Where new dialogue appears: at the bottom (newest conversations below older ones), or at the top
-- with "newest at the top". The view sticks to that end: if it was there, it stays there as new
-- lines come in; scrolled away to read, it is left alone. It starts there when the window opens.
-- Each flow keeps flow.follow = { toBottom, frames }: a scroll to the new end still to be done.
local FOLLOW_FRAMES = 3
local firstDialogueRender = true -- the window just opened: start at the end where new things are

local function scrollState(page)
    local ok, top, bottom = pcall(function()
        local scroll = page._scroll
        local maxScroll = math.max(0, scroll.scrollHeight - scroll.height)
        return scroll.scrollY <= 4, scroll.scrollY >= maxScroll - 4
    end)
    if not ok then return true, true end
    return top, bottom
end

-- Sticks a flow to the end where new things appear if the view was there (atTop/atBottom, read
-- before the rebuild) or `first`. Done from the next frames, once the scroll area has taken the
-- new content height.
local function followNewest(flow, atTop, atBottom, first)
    local newestOnTop = Settings.values.newestOnTop == true
    local stick = first or (newestOnTop and atTop) or (not newestOnTop and atBottom)
    flow.follow = stick and { toBottom = not newestOnTop, frames = FOLLOW_FRAMES } or nil
end

-- The panel shown on an empty Dialogue tab: like a conversation, but its X closes it for good
-- (Settings: welcomeDismissed). Open to start with.
local WELCOME = {
    title = "Read Later",
    lines = { { role = "narration", text = "Nothing here yet. Talk to someone in game and the conversation will be saved here." } },
    onDelete = function() Settings.set("welcomeDismissed", true) end,
}
manuallyOpen[WELCOME] = true

-- Where the Dialogue tab is being read, kept as the reader rebuilds: at the end where new things appear
-- (stick: it follows them), or else the conversation panel at the top of the view and how far down from
-- the view's top it starts (offset, negative if it starts above it), so new conversations above it
-- don't push the text being read away. Panels are known by their saved id and start time (the same
-- across a reload of the history, unlike the tables). savedView keeps it while the window is made again
-- (logout, world hop, a change of the game's dialogue style), for the next one.
local savedView = nil

local function panelKey(conversation)
    if conversation.id == nil then return conversation end
    return tostring(conversation.id) .. ":" .. tostring(conversation.startedAt)
end

local function captureView(flow)
    local atTop, atBottom = scrollState(flow.page)
    local newestOnTop = Settings.values.newestOnTop == true
    if (newestOnTop and atTop) or (not newestOnTop and atBottom) then return { stick = true } end
    local okY, scrollY = pcall(function() return flow.page._scroll.scrollY end)
    scrollY = okY and type(scrollY) == "number" and scrollY or 0
    for _, panel in ipairs(flow.panels or {}) do
        if panel.bottom > scrollY then
            return { key = panelKey(panel.conversation), offset = panel.top - scrollY, scrollY = scrollY }
        end
    end
    return { scrollY = scrollY }
end

-- After a rebuild: the view back where it was being read (captureView), or at the new end.
local function restoreView(flow, view)
    if view.stick then
        local newestOnTop = Settings.values.newestOnTop == true
        flow.follow = { toBottom = not newestOnTop, frames = FOLLOW_FRAMES }
        return
    end
    local position = view.scrollY
    for _, panel in ipairs(flow.panels or {}) do
        if view.key ~= nil and panelKey(panel.conversation) == view.key then position = panel.top - view.offset end
    end
    flow.follow = position ~= nil and { position = math.max(0, math.floor(position)), frames = FOLLOW_FRAMES } or nil
end

local pendingView = nil -- a view saved from the last window, for this one's first rebuild

-- Search: a conversation matches if the searched text is in its title (the panel's header: who it was
-- with, or "Game message", "Narration"...), a speaker's name, or a line (its options too), ignoring case.
local function lineMatches(text, query)
    return type(text) == "string" and searchText(text):find(query, 1, true) ~= nil
end

local function conversationMatches(conversation, query)
    if lineMatches((conversationTitle(conversation)), query) then return true end
    for _, line in ipairs(conversation.lines) do
        if lineMatches(line.text, query) or lineMatches(line.speaker, query) then return true end
        for _, option in ipairs(line.options or {}) do
            if lineMatches(option, query) then return true end
        end
    end
    return false
end

-- The dialogue in progress, when its options are picked and it's continued here ("replace native dialogue
-- UI" on, without the current dialogue's own window): never filtered away, as it has to be seen.
local function keptBySearch(conversation)
    return OptionButtons.enabled and not activeWindowOn() and conversation == History.currentConversation()
        and Reader.conversationInProgress ~= nil and Reader.conversationInProgress() == true
end

local function noMatches(flow, query, what)
    flow:Add("No " .. what .. " with \"" .. TextClean.escape(query) .. "\".",
        { font = Settings.font(false), colour = dimmed(Settings.values.textColour), indent = PAD })
end

local function renderDialogue()
    if dialogueFlow == nil then return end
    dialogueFlow.liveOptions, dialogueFlow.livePanel = nil, nil
    renderGeneration = renderGeneration + 1
    local v = Settings.values
    local style = textStyle()
    local flow = dialogueFlow
    local newestOnTop = v.newestOnTop == true
    -- Where it's being read: from the last window's (when it's just been made again), or the view now.
    local view = pendingView or (not firstDialogueRender and captureView(flow)) or { stick = true }
    pendingView = nil
    flow:Clear()

    local conversations = History.conversations
    local shown = {}
    local query = searchText(search.dialogue)
    local searching, found = query ~= "", 0
    -- Nothing saved yet: a panel saying so, until its X closes it for good.
    if #conversations == 0 and v.welcomeDismissed ~= true and not searching then shown[1] = WELCOME end
    for step = 1, #conversations do
        local index = newestOnTop and (#conversations - step + 1) or step
        local conversation = conversations[index]
        local _, hidden = titleStyle(conversationTitle(conversation))
        -- Searching: only the conversations with a matching line (and the one that has to be seen).
        local match = searching and not hidden and conversationMatches(conversation, query)
        if match then found = found + 1 end
        if not hidden and (not searching or match or keptBySearch(conversation)) then
            shown[#shown + 1] = conversation
        end
    end
    if searching and found == 0 then noMatches(flow, search.dialogue, "conversations") end
    -- One conversation at a time ("old conversations to keep" at 0): it fills the tab.
    local fill = singleConversation() and #shown == 1
    for position, conversation in ipairs(shown) do
        local inProgress = (conversation == History.currentConversation()
            and Reader.conversationInProgress ~= nil and Reader.conversationInProgress())
            or isLiveChat(conversation)
        addPanel(flow, conversation, position == 1, style, inProgress, fill)
    end
    flow:Finish()
    restoreView(flow, view)
    firstDialogueRender = false
end

-- Scrolls a flow to its new end (or follow.position), for a few frames (layout can lag).
local function applyFollow(flow)
    local follow = flow and flow.follow
    if follow == nil then return end
    local page = flow.page
    pcall(function()
        refreshScroll(page)
        page:SetScrollPosition(follow.position or (follow.toBottom and math.maxinteger or 0))
    end)
    follow.frames = follow.frames - 1
    if follow.frames <= 0 then flow.follow = nil end
end

-- The current dialogue's own window ("show the current dialogue in its own window")

-- Shown while one of the game's dialogue boxes is on screen (and a moment after, so it doesn't
-- blink between one box and the next), or always with "always show" on.
local ACTIVE_HIDE_DELAY = 0.15
local ACTIVE_TITLE = "Dialogue" -- with nobody named speaking

-- The conversation it shows: the one in progress, if it's from the game's dialogue boxes (a
-- chatbox scene isn't).
local function activeConversation()
    local conversation = History.currentConversation()
    if conversation == nil or isLiveChat(conversation) then return nil end
    if Reader.lastChatConversation and conversation == Reader.lastChatConversation() then return nil end
    if Reader.conversationInProgress == nil or not Reader.conversationInProgress() then return nil end
    return conversation
end

-- A flow's page over a window's scroll area (what Flow expects of a tab page).
local function windowPage(w)
    return {
        content = w.content,
        root = w._scroll.root,
        _scroll = w._scroll,
        _onScrollWheel = w._onScrollWheel,
        SetContentHeight = function(_, height) w:SetContentHeight(height) end,
        SetScrollPosition = function(_, position) w:SetScrollPosition(position) end,
    }
end

local function createActive()
    local parent = WindowStyle.parentLayer("active")
    if parent == nil then return false end
    local g = Settings.values.activeWindow
    local ok, err = pcall(function()
        -- Moved by its title bar, which names the speaker; no close button (it comes and goes with
        -- the dialogue box, or stays with "always show").
        local w = PrettyUI.Window.new(parent, {
            title = ACTIVE_TITLE,
            x = g.x, y = g.y, width = g.width, height = g.height,
            minWidth = WindowStyle.MIN_WIDTH, minHeight = WindowStyle.MIN_HEIGHT,
            resizable = true,
            scrollable = true,
        })
        pcall(function()
            w.closeButton.hidden = true
            w.closeButton.clickthrough = true
        end)
        active.window = w
        -- Its background in a colour of its own (the game's dialogue box's): PrettyUI's background
        -- is a dark texture a tint can't lighten, so it's hidden and a plain rectangle drawn behind
        -- everything instead, always fully opaque (see tickActive).
        local backdrop = ui.Rectangle.new(w.root)
        backdrop.fill = true
        backdrop.clickthrough = true
        backdrop:SetPos(8, 24) -- (placed again with the title bar: placeHeader)
        backdrop:SetSize(-16, -32, 1.0, 1.0)
        backdrop:MoveToBack()
        active.backdrop = backdrop
        pcall(function() w.background.hidden = true end)
        active.flow = Flow.new(windowPage(w), PAD)
        active.flow.first = true
        WindowStyle.attach(w)
    end)
    if not ok then
        print("[read_later] could not open the current dialogue window: " .. tostring(err))
        return false
    end
    active.shown, active.size, active.title = true, nil, ACTIVE_TITLE
    return true
end

local function destroyActive()
    if active.window ~= nil then
        WindowStyle.detach(active.window)
        pcall(function() active.window:Destroy() end)
    end
    active = {}
end

local function showActive()
    if active.shown then return end
    active.shown = true
    active.flow.first = true -- starts at the newest line
    pending.active = true
    pcall(function() active.window:Show() end)
    WindowStyle.shown(active.window)
end

-- Ends any move or resize first, as the chat head panels do, or its outlines would stay on screen.
local function hideActive()
    if not active.shown then return end
    active.shown = false
    local w = active.window
    pcall(function() if w._stopDrag then w._stopDrag() end end)
    pcall(function() if w.resize then w.resize:Cancel() end end)
    pcall(function()
        w.root.hidden = true
        if w.titleDrag then w.titleDrag.hidden = true end
        w:_SyncOverlays(true)
    end)
    WindowStyle.refresh(w)
end

-- The window's title: who is speaking in the box on screen, coloured as their name is in the
-- reader (an NPC's own colour with "give each NPC's name its own colour" on). An options box is the
-- player's; a box with nobody speaking, narration or a game message. Returns the title and its
-- colour (nil: PrettyUI's own title colour).
local function boxTitle(conversation, line)
    local v = Settings.values
    local isPlayer = line.role == "player" or line.role == "choice"
    local name = line.speaker
    if (name == nil or name == "") and isPlayer then name = playerNameIn(conversation) end
    if name ~= nil and name ~= "" then
        return name, isPlayer and v.playerColour or npcColour(name)
    end
    if line.role == "narration" and line.source == "dialogue" then return "Narration", v.messageColour end
    if line.role == "npc" or isPlayer then return ACTIVE_TITLE, nil end
    return "Game message", v.messageColour
end

local ACTIVE_TITLE_COLOUR = 0xF4E4B8FF -- PrettyUI's window title colour

-- The title bar grows to fit the title: the names' font at their size, on as many lines as it takes
-- at the window's width. PrettyUI lays its title bar out 32 high once, so its parts are placed again
-- here, and everything below it moved down to match. It sets its drag area back to 32 high after
-- some moves and resizes, so that is put right every frame (keepDragArea).
-- PrettyUI 1.2.0's window measurements (src/window.lua):
local TITLE_BAR = 32
local WINDOW_BORDER, WINDOW_CORNER = 8, 16
local TITLE_LEFT, TITLE_INNER = 28, 64
local TITLE_TEXT_X, TITLE_TEXT_Y, TITLE_TEXT_NARROWER = 12, 2, 48
local TITLE_PAD = 4 -- space above and below a title taller than the bar
local BACKDROP_UNDER_TITLE = 8 -- how far the coloured background goes up behind the title bar

local function headerHeight(title, font)
    local width = math.max(20, active.window.root.width - TITLE_TEXT_NARROWER)
    return math.max(TITLE_BAR, Flow.Measure(title, font, width) + TITLE_PAD * 2)
end

local function keepDragArea(w)
    local height = active.header or TITLE_BAR
    pcall(function()
        local drag = w.titleDrag
        if drag == nil or w.dragFeedback ~= nil then return end -- (while dragging it covers the screen)
        local width = w.root.width -- (no close button to stop short of)
        if drag.height ~= height or drag.width ~= width then drag:SetSize(width, height) end
    end)
end

-- The title bar is drawn in three bands, so a taller one keeps its edges as thick as PrettyUI's: the
-- artwork's top half (its top edge) at the top, its bottom half (its bottom edge) at the bottom, and
-- between them a few of its middle rows stretched to fill. Each band is a layer showing part of
-- full-size copies of the bar's pieces (a layer clips what's inside it); PrettyUI's own pieces are
-- hidden. With no close button there's no frame for one either: PrettyUI's right end (64 wide, drawn
-- with the button's frame) is replaced by the left end mirrored, the middle widened to meet it.
local TITLE_EDGE = TITLE_BAR / 2
local MIDDLE_ROWS = 2 -- how many of the artwork's middle rows the middle band stretches
local BANDS = { "top", "middle", "bottom" }

local function titlePieces(w)
    return {
        { sprite = w.titleLeft, x = 0, width = TITLE_LEFT },
        { sprite = w.titleCentreLeft, x = TITLE_LEFT, width = TITLE_INNER },
        { sprite = w.titleCentre, x = TITLE_LEFT + TITLE_INNER, width = -(TITLE_LEFT * 2 + TITLE_INNER * 2),
            widthAnchor = 1.0, tiled = true },
        { sprite = w.titleCentreRight, x = -(TITLE_LEFT + TITLE_INNER), xAnchor = 1.0, width = TITLE_INNER },
        { sprite = w.titleLeft, x = -TITLE_LEFT, xAnchor = 1.0, width = TITLE_LEFT, flipped = true },
    }
end

local function makeTitleBands(w)
    local bands = {}
    for _, name in ipairs(BANDS) do
        local layer = ui.Layer.new(w.root)
        layer.clickthrough = true
        local band = { layer = layer, sprites = {} }
        for index, piece in ipairs(titlePieces(w)) do
            local sprite = ui.Sprite.new(layer)
            sprite.spriteID = piece.sprite.spriteID
            sprite.isFlippedHorizontally = piece.flipped == true
            -- The middle band's copy of the tiled piece is stretched (tiling would repeat its rows).
            sprite.isTiling = piece.tiled == true and name ~= "middle"
            sprite.clickthrough = true
            band.sprites[index] = sprite
        end
        bands[name] = band
    end
    for _, part in ipairs({ "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight" }) do
        pcall(function() w[part].hidden = true end)
    end
    pcall(function() w.titleText:MoveToFront() end)
    return bands
end

local function placeTitleBands(bands, w, height)
    local middle = math.max(0, height - TITLE_EDGE * 2)
    local middleSprite = math.max(TITLE_BAR, math.floor(middle * TITLE_BAR / MIDDLE_ROWS))
    local layout = {
        top = { y = 0, height = TITLE_EDGE, spriteY = 0, spriteHeight = TITLE_BAR },
        middle = { y = TITLE_EDGE, height = middle, spriteY = -math.floor((middleSprite - middle) / 2), spriteHeight = middleSprite },
        bottom = { y = height - TITLE_EDGE, height = TITLE_EDGE, spriteY = -TITLE_EDGE, spriteHeight = TITLE_BAR },
    }
    for _, name in ipairs(BANDS) do
        local band, at = bands[name], layout[name]
        pcall(function()
            band.layer.hidden = at.height <= 0
            band.layer:SetPos(0, at.y)
            band.layer:SetSize(0, math.max(1, at.height), 1.0)
            for index, piece in ipairs(titlePieces(w)) do
                local sprite = band.sprites[index]
                sprite:SetPos(piece.x, at.spriteY, piece.xAnchor or 0)
                sprite:SetSize(piece.width, at.spriteHeight, piece.widthAnchor or 0)
            end
        end)
    end
end
Reader.titleBandsFor = function() return active.bands end -- for tests

local function placeHeader(w, height)
    local function size(component, ...)
        if component ~= nil then pcall(component.SetSize, component, ...) end
    end
    if active.bands == nil then -- made with the first title, over everything else in the window
        local okBands, bands = pcall(makeTitleBands, w)
        if okBands then active.bands = bands else print("[read_later] title bar bands: " .. tostring(bands)) end
    end
    if active.bands ~= nil then placeTitleBands(active.bands, w, height) end
    size(w.titleText, -TITLE_TEXT_NARROWER, height - TITLE_TEXT_Y * 2, 1.0)
    pcall(function()
        w.titleText:SetPos(TITLE_TEXT_X, TITLE_TEXT_Y)
        w.titleText.maxLines = 0 -- a long name goes onto more lines
        w.background:SetPos(WINDOW_BORDER, height)
        w.leftBorder:SetPos(0, height)
        w.rightBorder:SetPos(-WINDOW_BORDER, height, 1.0)
        w._scroll.root:SetPos(WINDOW_BORDER, height)
    end)
    size(w.background, -WINDOW_BORDER * 2, -height - WINDOW_BORDER, 1.0, 1.0)
    if active.backdrop ~= nil then
        -- Starting a little up behind the title bar, whose artwork isn't solid all the way down.
        pcall(function() active.backdrop:SetPos(WINDOW_BORDER, height - BACKDROP_UNDER_TITLE) end)
        size(active.backdrop, -WINDOW_BORDER * 2, -height + BACKDROP_UNDER_TITLE - WINDOW_BORDER, 1.0, 1.0)
    end
    size(w.leftBorder, WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
    size(w.rightBorder, WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
    pcall(function() w._scroll:SetSize(-WINDOW_BORDER * 2, -height - WINDOW_BORDER, 1.0, 1.0) end)
    -- Never shorter than its title bar and bottom border (whatever the title bar's height now); with the
    -- game's dialogue box laid under it, never shorter than that needs (Reader.minHeightFor), and no
    -- more (a long title is cut short to fit instead: setActiveTitle).
    local boxMinimum = Reader.minHeightFor("active", 0)
    local minimum = boxMinimum > 0 and math.max(WindowStyle.MIN_HEIGHT, boxMinimum)
        or math.max(WindowStyle.MIN_HEIGHT, height + WINDOW_BORDER + WindowStyle.MIN_CONTENT)
    pcall(function()
        w.minHeight = minimum
        if w.resize then w.resize.minHeight = minimum end
        if w.root.height < minimum then w:SetSize(w.root.width, minimum) end
    end)
    keepDragArea(w)
end

local function setActiveTitle(title, colour)
    local font = Settings.nameFont()
    if font.id ~= active.titleFont then
        active.titleFont = font.id
        pcall(function() active.window.titleText.font = font.id end)
    end
    -- With the game's dialogue box laid under it (its height kept down to what that needs, placeHeader),
    -- a title too tall for the window as it is (leaving its bottom border and some room for the text) is
    -- cut short, ending in "...", to the most of it that fits; in a window so narrow a line holds only a
    -- few characters, to one line (the "..." left off if it doesn't fit).
    if Reader.minHeightFor("active", 0) > 0 then
        local okRoom, room = pcall(function()
            return math.max(TITLE_BAR, active.window.root.height - WINDOW_BORDER - WindowStyle.MIN_CONTENT)
        end)
        if okRoom and headerHeight(title, font) > room then
            local ends = {} -- (where each character ends, so a cut never splits one)
            local okChars = pcall(function()
                for at in utf8.codes(title) do ends[#ends + 1] = (utf8.offset(title, 2, at) or (#title + 1)) - 1 end
            end)
            if not okChars then
                ends = {}
                for at = 1, #title do ends[at] = at end
            end
            local function cut(count, dots)
                return (title:sub(1, count > 0 and ends[count] or 0):gsub("%s+$", "")) .. (dots and "..." or "")
            end
            -- The most characters that fit in `height` (found by halves).
            local function most(height, dots)
                local low, high = 0, #ends
                while low < high do
                    local mid = (low + high + 1) // 2
                    if headerHeight(cut(mid, dots), font) <= height then low = mid else high = mid - 1 end
                end
                return low
            end
            -- So narrow that a line holds only a few characters (the "..." alone could take a line): kept to
            -- one line, the "..." left off if there's no room for it.
            local oneLine = headerHeight("A", font)
            if most(oneLine, false) < 6 then
                local withDots = most(oneLine, true)
                title = withDots > 0 and cut(withDots, true) or cut(most(oneLine, false), false)
            else
                title = cut(most(room, true), true)
            end
        end
    end
    local height = headerHeight(title, font)
    if height ~= active.header then
        active.header = height
        placeHeader(active.window, height)
    end
    colour = colour or ACTIVE_TITLE_COLOUR
    if title ~= active.title then
        active.title = title
        pcall(function() active.window:SetTitle(title) end)
    end
    if colour ~= active.titleColour then
        active.titleColour = colour
        pcall(function() active.window.titleText.rgba = colour end)
    end
    Reader.keepMinimum(active.window, Reader.dialogueMinWidth(), nil)
end

local function renderActive()
    local flow = active.flow
    if flow == nil then return end
    flow.background = (Settings.values.activeBackground & 0xFFFFFF00) | 0xFF -- (its backdrop, behind the text)
    flow.liveOptions, flow.livePanel = nil, nil
    renderGeneration = renderGeneration + 1
    local style = textStyle()
    local conversation = activeConversation()
    local newest = conversation and conversation.lines[#conversation.lines] or nil
    -- The title first: its height sets the room left for the text.
    if newest ~= nil then setActiveTitle(boxTitle(conversation, newest)) else setActiveTitle(ACTIVE_TITLE) end
    local atTop, atBottom = scrollState(flow.page)
    flow:Clear()
    if newest ~= nil then
        -- One dialogue box's worth: just the newest line (an options box: its prompt and options).
        local box = { title = conversation.title, lines = { newest } }
        addPanel(flow, box, true, style, true, true, true)
    else
        flow:Add("No dialogue right now.", { font = style.body, colour = dimmed(Settings.values.activeTextColour) })
    end
    flow:Finish()
    followNewest(flow, atTop, atBottom, flow.first)
    flow.first = false
end

-- Every frame: opens, shows and hides the window, keeps its place and size saved, and its text
-- fitted and following the newest line.
local function tickActive(dt)
    local v = Settings.values
    local boxShown = Reader.boxOnScreen ~= nil and Reader.boxOnScreen() ~= nil
    if boxShown then active.boxGoneFor = 0 else active.boxGoneFor = (active.boxGoneFor or ACTIVE_HIDE_DELAY) + dt end
    local wanted = activeWindowOn() and (v.activeWindowAlways == true or active.boxGoneFor < ACTIVE_HIDE_DELAY)
    if not wanted then
        if active.window ~= nil then hideActive() end
        return
    end
    if active.window == nil then
        if not createActive() then return end
        pending.active = true
    end
    showActive()
    keepDragArea(active.window) -- the whole of a taller title bar drags it
    -- The backdrop's colour, always fully opaque (whatever the interface transparency setting or the
    -- colour picked): the game's dialogue box laid under this window can't be made invisible (the game
    -- keeps making it again), so this window has to hide it.
    pcall(function()
        local colour = (v.activeBackground & 0xFFFFFF00) | 0xFF
        if active.backdrop.rgba ~= colour then active.backdrop.rgba = colour end
    end)
    local ok, x, y, width, height = pcall(function()
        local root = active.window.root
        return root.x, root.y, root.width, root.height
    end)
    if ok then
        local g = v.activeWindow
        if x ~= g.x or y ~= g.y or width ~= g.width or height ~= g.height then
            Settings.set("activeWindow", { x = x, y = y, width = width, height = height })
        end
        local size = width .. "x" .. height
        if size ~= active.size then
            active.size = size
            refreshScroll(active.flow.page)
            pending.active = true -- rewrapped, and its panel refilled to the new height
        end
    end
    applyFollow(active.flow)
end

-- Books tab

local function findBook(key)
    for _, book in ipairs(History.books) do
        if History.bookKey(book) == key then return book end
    end
    return nil
end

-- Dropdown ids that stay with a book. The list is ordered by when each book was last read, so
-- position-based ids would shift whenever a book moves to the top, and the dropdown would keep
-- showing the old title under the reused id.
local bookIDs, bookKeys, nextBookID = {}, {}, 1

local function bookEntryID(key)
    local entryID = bookIDs[key]
    if entryID == nil then
        entryID = nextBookID
        nextBookID = nextBookID + 1
        bookIDs[key], bookKeys[entryID] = entryID, key
    end
    return entryID
end

-- The books dropdown's closed box, made to show the title of the book opened in game, without changing
-- what's selected in it (that never took reliably): while it's on, the box's own text is made invisible
-- and a label of ours is laid over it, with the open book's title. The player clicking the dropdown
-- open puts it back as it was, so its list is as usual. (Not on its change events: it can send those
-- on its own after its list is given.)
local titleCover = { wanted = false, label = nil, saved = nil }

function titleCover.hide()
    local saved = titleCover.saved
    titleCover.saved = nil
    pcall(function()
        if titleCover.label ~= nil then titleCover.label.hidden = true end
        if saved ~= nil and bookCombo ~= nil then
            local root = bookCombo.root
            root.entryText.rgba, root.selectedForegroundRGBA, root.mouseoverForegroundRGBA = saved[1], saved[2], saved[3]
            root.entryText.alpha, root.entryText.isShadowed = saved.alpha, saved.isShadowed
        end
    end)
end

function titleCover.show(title)
    if bookCombo == nil or title == nil then return titleCover.hide() end
    local ok, err = pcall(function()
        local root = bookCombo.root
        if titleCover.saved == nil then
            -- Invisible: its colours, and its own alpha and shadow too (seen: with only the colours
            -- cleared, the old title still showed, in black).
            titleCover.saved = { root.entryText.rgba, root.selectedForegroundRGBA, root.mouseoverForegroundRGBA,
                alpha = root.entryText.alpha, isShadowed = root.entryText.isShadowed }
            root.entryText.rgba, root.selectedForegroundRGBA, root.mouseoverForegroundRGBA = 0, 0, 0
            root.entryText.alpha, root.entryText.isShadowed = 0, false
        end
        local label = titleCover.label
        if label == nil then
            label = ui.Text.new(root.parent)
            label.clickthrough = true
            label.maxLines = 1
            label.alignHorizontal = ui.AlignMode.TOPLEFT
            label.alignVertical = ui.AlignMode.CENTRE
            titleCover.label = label
        end
        -- Where the box's own text goes: its 8 inset at the left, clear of its arrow button (as wide
        -- as the box is high) at the right; in its font and colour.
        label:SetPos(root.x + 8, root.y)
        label:SetSize(math.max(1, root.width - 8 - root.height), root.height)
        label.font = root.entryText.font
        label.rgba = titleCover.saved[1]
        label.isShadowed = titleCover.saved.isShadowed
        label.content = TextClean.escape(title)
        label.hidden = false
        label:MoveToFront()
    end)
    if not ok then
        print("[read_later] books dropdown title not shown: " .. tostring(err))
        titleCover.hide()
    end
end

-- A book with pages not read yet: a gap between pages seen (books always open at page 1, so the first
-- is never missing), or more after the last one seen (its next page arrow was showing when it was
-- read: page.more). Unnumbered pages (single-page documents) never count.
local function bookIncomplete(book)
    local previous, last = nil, nil
    for _, page in ipairs(book.pages) do -- (in page order)
        local number = page.number
        if number ~= nil and number > 0 then
            if previous ~= nil and number > previous + 1 then return true end
            previous, last = number, page
        end
    end
    return last ~= nil and last.more == true
end

-- A book's first few words (of its first page's first paragraph), for telling books of the same title
-- apart.
local FIRST_WORDS = 4
local function firstWords(book)
    local page = book.pages[1]
    local paragraph = page and page.paragraphs[1]
    local text = paragraph and TextClean.plain(paragraph.text) or ""
    local words = {}
    for word in text:gmatch("%S+") do
        if #words == FIRST_WORDS then return table.concat(words, " ") .. "..." end
        words[#words + 1] = word
    end
    return table.concat(words, " ")
end

-- How many books of each title there are.
local function titleCounts()
    local counts = {}
    for _, book in ipairs(History.books) do counts[book.title] = (counts[book.title] or 0) + 1 end
    return counts
end

-- How a book is listed in the dropdown: its title (with its first few words when another book has the
-- same title), marked if not every page has been read.
local function bookLabel(book, counts)
    local label = book.title
    if (counts or titleCounts())[book.title] > 1 then
        local words = firstWords(book)
        if words ~= "" then label = label .. " (" .. words .. ")" end
    end
    return label .. (bookIncomplete(book) and " (incomplete)" or "")
end

-- The dropdown's first entry, always there: no book, the page left blank. Its key is no book's.
Reader.BLANK_BOOK, Reader.BLANK_LABEL = "blank:", "(Blank page)" -- (book keys are titles, or obj:/loc: ids)

local INCOMPLETE_TIP = "Not every page of this book has been read yet. Open it in game and flip through all of its "
    .. "pages to save the rest here."

local function renderBooks()
    if bookFlow == nil then return end
    local v = Settings.values
    local body = Settings.font(false)
    local headingFont = Settings.nameFont()
    local gap = v.paragraphGap

    -- Searching: only the books with the text in a paragraph (or the title), the one shown among them.
    local query = searchText(search.books)
    local listed = {}
    for _, book in ipairs(History.books) do
        local match = query == "" or lineMatches(book.title, query)
        for _, page in ipairs(book.pages) do
            for _, paragraph in ipairs(page.paragraphs) do
                match = match or lineMatches(paragraph.text, query)
            end
        end
        if match then listed[#listed + 1] = book end
    end
    local blank = selectedBook == Reader.BLANK_BOOK
    local isListed = false
    for _, book in ipairs(listed) do isListed = isListed or History.bookKey(book) == selectedBook end
    if not isListed and not blank and listed[1] ~= nil then
        selectedBook, isListed = History.bookKey(listed[1]), true
    end
    local counts = titleCounts()
    local blankID = bookEntryID(Reader.BLANK_BOOK)
    local entries, selectedID = { { label = Reader.BLANK_LABEL, id = blankID } }, blank and blankID or nil
    for _, book in ipairs(listed) do
        local key = History.bookKey(book)
        local entryID = bookEntryID(key)
        entries[#entries + 1] = { label = bookLabel(book, counts), id = entryID }
        if key == selectedBook then selectedID = entryID end
    end
    if bookCombo ~= nil then
        suppressBookCombo = true
        pcall(function()
            bookCombo:SetEntries(entries, selectedID)
            if selectedID ~= nil and bookCombo:GetSelectedID() ~= selectedID then bookCombo:Select(selectedID, false) end
        end)
        suppressBookCombo = false
        local shown = isListed and findBook(selectedBook) or nil
        if titleCover.wanted and blank then
            titleCover.show(Reader.BLANK_LABEL)
        elseif titleCover.wanted and shown ~= nil then
            titleCover.show(bookLabel(shown, counts))
        else
            titleCover.hide()
        end
    end

    local flow = bookFlow
    flow:Clear()
    local book = isListed and findBook(selectedBook) or nil
    if blank then
        -- (the blank page: nothing)
    elseif book == nil and #History.books > 0 then
        noMatches(flow, search.books, "books")
    elseif book == nil then
        flow:Add("No books yet. Open a book in game and turn its pages; every page you see is saved here.",
            { font = body, colour = dimmed(v.textColour) })
    else
        flow:Add(highlight(TextClean.escape(book.title), query), { font = headingFont, colour = v.accentColour, align = ui.AlignMode.CENTRE })
        local previous = nil
        for _, page in ipairs(book.pages) do
            if page.number ~= nil and page.number > 0 then
                local label = "Page " .. page.number
                if previous ~= nil and previous > 0 and page.number > previous + 1 then
                    label = "Pages " .. (previous + 1) .. "-" .. (page.number - 1) .. " not read yet  |  " .. label
                end
                flow:Add(label, { font = body, colour = dimmed(v.textColour), gap = gap * 2 + 10, align = ui.AlignMode.CENTRE })
            end
            previous = page.number
            for _, paragraph in ipairs(page.paragraphs) do
                local heading = paragraph.heading == true
                flow:Add(highlight(TextClean.escape(paragraph.text), query), {
                    font = heading and headingFont or body,
                    colour = heading and v.accentColour or v.textColour,
                    gap = heading and gap + 6 or gap,
                })
            end
        end
        -- Not every page read: an arrow at the end, its hover saying how to get the rest.
        if bookIncomplete(book) and SPRITES.expanded ~= nil then
            flow.y = flow.y + gap * 2 + 10
            local x = PAD + math.floor((flow:Width() - ICON_SIZE) / 2)
            local arrow = flow:Sprite(SPRITES.expanded, x, flow.top + flow.y, ICON_SIZE)
            flow:Tooltip(arrow, INCOMPLETE_TIP)
            flow.y = flow.y + ICON_SIZE
        end
    end
    flow:Finish()
end

-- Settings tab

local function requestRenderAll()
    pending.dialogue = true
    pending.books = true
    pending.active = true
end

-- "Text size: 16", and the size it's really shown at if the font doesn't come in that one.
local function sizeNote(names)
    local label = names and "Names and headings size: " or "Text size: "
    local size = names and Settings.values.nameSize or Settings.values.size
    local font = names and Settings.nameFont() or Settings.font(false)
    local family = names and Settings.nameFamily() or Settings.family()
    local note = label .. size
    local low, high = Settings.sizeRange(family)
    if low == high then
        note = note .. "   (" .. family.label .. " comes in one size)"
    elseif font.size ~= size then
        note = note .. "   (" .. family.label .. " is shown at " .. font.size .. ")"
    end
    return note
end

-- A font's sizes, as listed in the font menus: "9-50", or "15" for one size.
local function rangeText(family)
    local low, high = Settings.sizeRange(family)
    return low == high and tostring(low) or (low .. "-" .. high)
end

-- A font menu entry: the font's name, then its sizes over at the right. The game's menu draws each
-- entry as one line of plain text in one font, so the sizes can't be smaller: they are pushed right
-- with spaces, measured in the menu's font. (No colour tag: the closed menu shows tags as text.)
local MENU_FONT = "MUSEO_SANS_15PT_REGULAR" -- PrettyUI's combo box font
local MENU_INSIDE = 16 + 28 + 24 -- the menu's text margins, its arrow, and its open list's scrollbar (with a gap)

local function menuEntry(label, family, width)
    local range = rangeText(family)
    local measure = nil
    pcall(function()
        local font = config.Font.FromID(id.Font[MENU_FONT])
        measure = function(text) return font:GetStringWidth(text, false) end
    end)
    local spaces = 2
    if measure ~= nil and type(width) == "number" then
        local ok, gap, space = pcall(function()
            return width - MENU_INSIDE - measure(label) - measure(range), measure(" ")
        end)
        if ok and type(gap) == "number" and type(space) == "number" and space > 0 then
            spaces = math.max(2, math.floor(gap / space))
        end
    end
    return label .. string.rep(" ", spaces) .. range
end
Reader.menuEntry = menuEntry -- for tests

-- A slider's range set after it's made (PrettyUI's sliders take theirs only when made). A font with
-- one size gets a slider that can't be moved.
local function setSliderRange(slider, low, high, value)
    pcall(function()
        slider.min, slider.max = low, math.max(high, low + 1) -- (a slider needs some range)
        slider._valueLaidOut = false
        slider:SetValue(value, false)
        slider:SetDisabled(high <= low)
    end)
end

-- confirmLabel: the confirming button's ("Clear" if nil).
local function confirm(title, body, onConfirm, confirmLabel)
    local ok = pcall(function()
        PrettyUI.Confirm.new(window.parent, { title = title, body = body, confirmLabel = confirmLabel or "Clear",
            onConfirm = onConfirm })
    end)
    if not ok then onConfirm() end
end

local function isSelected(eventType)
    local ok, selected = pcall(function() return eventType == ui.SelectionChangeEvent.SELECTED end)
    return not ok or selected or eventType == nil
end

-- Shown under "Replace native dialogue UI" while the game uses full-screen dialogue boxes.
local FULL_SCREEN_NOTE = "Not available while the game's \"Use full screen dialogue boxes\" setting is on (in the "
    .. "game's settings). Turn that off to use it; this unlocks once a dialogue box shows in the game's other style."

-- The Settings tab's categories (see buildSettings).
local sections = { open = {}, pending = false } -- open: key -> true (open); pending: to be made again

-- The "replace native dialogue UI" checkbox as the game's dialogue style allows: locked (and unticked)
-- with full-screen boxes, its note there only then (the page made again when that changes: an emptied
-- note would still take its lines' space).
local function refreshReplaceOption()
    if settingsControls == nil or settingsControls.replace == nil then return end
    local locked = Settings.values.gameFullScreenDialogue == true
    pcall(function()
        settingsControls.replace:SetDisabled(locked)
        if locked then settingsControls.replace:SetSelected("pickOptionsInReader", false, false) end
    end)
    if (settingsControls.replaceNote ~= nil) ~= locked then sections.pending = true end
end

-- The Settings tab's categories, each opened and closed by its header like the Dialogue tab's
-- conversations (all closed to start; kept while the plugin runs). Clicking a header makes the page
-- again on the next frame (not inside its click), with the open ones' settings (rebuildSettings).

-- The categories' headers as tall as the font menus (PrettyUI's combo box, 30): PrettyUI makes them 20,
-- so their three pieces of artwork and their label are made taller, and the height the page lays out
-- for them with it.
local function sizeSectionHeader(header)
    local h = 30
    pcall(function()
        header.left:SetSize(h, h)
        header.middle:SetPos(h, 0)
        header.middle:SetSize(-h * 2, h, 1.0)
        -- Stretched, not tiled (PrettyUI tiles it, to repeat across): tiled, its picture repeated
        -- downwards too, so its bottom edge stayed 20 down with a cut-off copy below it.
        header.middle.isTiling = false
        header.right:SetPos(-h, 0, 1.0)
        header.right:SetSize(h, h)
        header.label:SetSize(-12 - h, h, 1.0)
        header._ExpandedHeight = function() return h end -- (it never holds anything itself)
        header:_Resize()
    end)
end

local function buildSettings(page)
    local v = Settings.values
    settingsControls = {}
    -- An "i" after the last thing added (on its row): its explanation shown while the mouse is over it.
    local function info(text)
        local ok, err = pcall(function()
            page:AddSpriteButton("INFO", nil, { inline = true, size = 20, offsetY = 1,
                tooltip = { text = text, maxWidth = TOOLTIP_WIDTH } })
        end)
        if not ok then print("[read_later] settings info icon: " .. tostring(err)) end
    end
    -- PrettyUI's checkbox rows are one line (22 high), cut off when the page is narrow: each row is made
    -- as tall as its label wrapped to the room there is, measured in the checkbox's font.
    local ROW, LABEL_X, INFO_ROOM = 22, 22, 28 -- (PrettyUI's row and label inset; the "i" and its gap)
    local checkFont = nil
    pcall(function() checkFont = { config = config.Font.FromID(id.Font.MUSEO_SANS_15PT_REGULAR), size = 15 } end)
    local function room()
        local layout = page._flowLayout
        local width = page.contentWidth or page.root.width
        return width - ((layout and layout.paddingLeft) or 14) - ((layout and layout.paddingRight) or 14)
    end
    local function rowHeights(items, width)
        local heights, total = {}, 0
        for index, item in ipairs(items) do
            local height = ROW
            if checkFont ~= nil and checkFont.config ~= nil then
                local ok, measured = pcall(Flow.Measure, item.text, checkFont, math.max(1, width - LABEL_X))
                if ok and type(measured) == "number" then height = math.max(ROW, measured) end
            end
            heights[index], total = height, total + height
        end
        return heights, total
    end
    -- A checkbox (or group of them), its labels wrapped to fit; with an explanation, only as wide as its
    -- labels (and the room left for the "i"), an "i" just after it.
    local function checkbox(items, options, explanation)
        local okRoom, available = pcall(room)
        available = okRoom and type(available) == "number" and available > 0 and available or nil
        if explanation ~= nil and options.width == nil then
            pcall(function() options.width = PrettyUI.CheckboxButton.getSize(items) end)
            if available ~= nil and options.width ~= nil then options.width = math.min(options.width, available - INFO_ROOM) end
        end
        local heights, total = nil, nil
        if available ~= nil then
            heights, total = rowHeights(items, options.width or available)
            options.height = total -- (the room the page leaves for it)
        end
        local control = page:AddCheckboxButton(items, options)
        if heights ~= nil then
            pcall(function()
                local y = 0
                for index, item in ipairs(control.items) do
                    item.row:SetPos(0, y)
                    item.row:SetHeight(heights[index])
                    item.label:SetHeight(heights[index])
                    item.label.maxLines = 0
                    y = y + heights[index]
                end
                control.root:SetHeight(total)
            end)
        end
        if explanation ~= nil then info(explanation) end
        return control
    end
    -- A category's header; true if it's open (as it was when the page was made: a click changes it for
    -- the next time).
    -- After an open category's last setting, a line's space before the next header.
    local previousOpen = false
    local function section(key, title)
        local open = sections.open[key] == true
        local header = page:AddCollapseButton(title, {
            expanded = open,
            marginTop = previousOpen and 20 or nil,
            onToggle = function(_, expanded)
                sections.open[key] = expanded == true
                sections.pending = true
            end,
        })
        sizeSectionHeader(header)
        previousOpen = open
        return open
    end

    if section("text", "Text") then
        -- Two fonts, each with its own size: the text's, and the names and headings' (by default the game's
        -- dialogue box's: Noto Sans, and Cinzel). Each size slider goes from the smallest to the biggest size its
        -- font comes in, and each menu lists every font's sizes.
        local pickers = {}
        local function entries(picker)
            local width = nil
            pcall(function() width = picker.combo.root.width end)
            local list = {}
            for _, family in ipairs(Settings.FAMILIES) do
                list[#list + 1] = { label = menuEntry(family.label, family, width), id = family.id }
            end
            return list
        end
        -- After a font change: the sizes kept inside the new fonts' ranges, the sliders and notes set
        -- to match, and the menus relabelled.
        local function refreshSizes()
            for _, picker in ipairs(pickers) do
                local family = picker.names and Settings.nameFamily() or Settings.family()
                local low, high = Settings.sizeRange(family)
                local current = Settings.values[picker.sizeKey]
                local size = Settings.snapSize(family, current, current, true)
                if size ~= Settings.values[picker.sizeKey] then Settings.set(picker.sizeKey, size) end
                setSliderRange(picker.slider, low, high, size)
                picker.note.content = sizeNote(picker.names)
                pcall(function() picker.combo:SetEntries(entries(picker), Settings.values[picker.key]) end)
            end
        end
        settingsControls.refreshFonts = refreshSizes
        local function fontPicker(label, key, sizeKey, names)
            local picker = { key = key, sizeKey = sizeKey, names = names }
            pickers[#pickers + 1] = picker
            page:AddText(label)
            picker.combo = page:AddComboBox({
                entries = {},
                onChange = function(_, entryID, _, eventType)
                    if not isSelected(eventType) or entryID == Settings.values[key] then return end
                    Settings.set(key, entryID)
                    refreshSizes()
                    requestRenderAll()
                end,
            })
            picker.note = page:AddText(sizeNote(names))
            local family = names and Settings.nameFamily() or Settings.family()
            local low, high = Settings.sizeRange(family)
            picker.slider = page:AddSlider({
                min = low,
                max = math.max(high, low + 1),
                step = 1,
                value = v[sizeKey],
                -- Only sizes the font has: + and - go to the next one, a click or drag to the nearest.
                onChange = function(slider, value)
                    local family = names and Settings.nameFamily() or Settings.family()
                    local dragging = slider ~= nil and slider.dragStart ~= nil
                    local size = Settings.snapSize(family, math.floor(value + 0.5), Settings.values[sizeKey], dragging)
                    if size ~= value then pcall(function() slider:SetValue(size, false) end) end
                    if size == Settings.values[sizeKey] then return end
                    Settings.set(sizeKey, size)
                    picker.note.content = sizeNote(names)
                    requestRenderAll()
                end,
            })
        end
        fontPicker("Text font", "family", "size", false)
        fontPicker("Names and headings font", "nameFamily", "nameSize", true)
        refreshSizes()
        settingsControls.gap = page:AddText("Paragraph spacing: " .. v.paragraphGap)
        page:AddSlider({
            min = 0,
            max = 24,
            step = 1,
            value = v.paragraphGap,
            onChange = function(_, value)
                Settings.set("paragraphGap", math.floor(value + 0.5))
                settingsControls.gap.content = "Paragraph spacing: " .. Settings.values.paragraphGap
                requestRenderAll()
            end,
        })
        checkbox({
            { text = "Centre names in the reader", value = "centreNamesReader", selected = v.centreNamesReader == true },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected == true)
                requestRenderAll()
            end,
        })
        checkbox({ { text = "Keep the game's colours on specially coloured words", value = "gameColours", selected = v.gameColours ~= false } }, {
            onChange = function(_, _, _, selected)
                Settings.set("gameColours", selected == true)
                requestRenderAll()
            end,
        }, "Text the game displays in a unique colour retains that colour (usually warnings or important phrases).")
        page:AddTitle("Colours")
        local colours = {
            { key = "textColour", label = "Text" },
            -- (With each NPC's name in a colour of its own, this colour is only for the headings and titles.)
            { key = "accentColour", label = v.npcNameColours == true and "Headings and book titles" or "NPC names, headings, and book titles" },
            { key = "playerColour", label = "Your name" },
            { key = "messageColour", label = "Game message and narration titles" },
            -- (Only with "replace native dialogue UI": greyed out without it, its "i" saying so.)
            { key = "optionColour", label = "Options you can pick now", needsReplace = true,
                info = "The options in the dialogue you can click to pick, in the window where you pick them." },
            { key = "searchColour", label = "Search matches" },
            { key = "activeTextColour", label = "Current dialogue window text" },
            { key = "activeBackground", label = "Current dialogue window background" },
        }
        local replacing = v.pickOptionsInReader == true and v.gameFullScreenDialogue ~= true
        for _, entry in ipairs(colours) do
            local off = entry.needsReplace and not replacing
            page:AddColourPicker({
                value = v[entry.key],
                windowTitle = entry.label,
                disabled = off,
                onChange = function(_, colour)
                    Settings.set(entry.key, colour)
                    requestRenderAll()
                end,
            })
            page:AddText({ text = entry.label, inline = true, colour = off and 0x8B8882FF or nil }) -- (greyed out)
            if entry.info ~= nil then
                info(entry.info .. (off and "<br>Only available with Replace native dialogue UI enabled "
                    .. "(Plugin behaviour)." or ""))
            end
        end

        checkbox({ { text = "Give each NPC's name a unique colour", value = "npcNameColours", selected = v.npcNameColours == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("npcNameColours", selected == true)
                requestRenderAll()
                sections.pending = true -- the page made again, the colour above relabelled (on the next frame)
            end,
        }, "Derived from the NPC's name, so the same NPC always has the same colour.")
    end
    local headsOpen = section("heads", "Chat heads")
    if headsOpen then
        checkbox({ { text = "Show chat heads during dialogue", value = "chatHeadPanels", selected = v.chatHeadPanels ~= false } }, {
            onChange = function(_, _, _, selected)
                Settings.set("chatHeadPanels", selected == true)
                sections.pending = true -- the page made again: the rest shown only with this on (next frame)
            end,
        })
    end
    -- The rest of the chat head settings only matter with the heads shown.
    if headsOpen and v.chatHeadPanels ~= false then
        settingsControls.headsAlways = checkbox({
            { text = "Always show the NPC chat head panel", value = "chatHeadsAlwaysNpc", selected = v.chatHeadsAlwaysNpc == true },
            { text = "Always show your chat head panel", value = "chatHeadsAlwaysPlayer", selected = v.chatHeadsAlwaysPlayer == true },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected == true)
            end,
        }, "Shown even with nobody talking, so you can move and resize the panels where you want them. "
            .. "Closing a panel with its X disables this setting.")
        checkbox({ { text = "Transparent chat head panels", value = "chatHeadsOnly", selected = v.chatHeadsOnly == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("chatHeadsOnly", selected == true)
            end,
        }, "Makes the chat head panels invisible and click-through so only the chat heads show.")
        checkbox({ { text = "Chat heads always look towards the centre of the screen", value = "chatHeadsFollow", selected = v.chatHeadsFollow == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("chatHeadsFollow", selected == true)
            end,
        })
    end
    if section("interfaces", "Interfaces") then
        checkbox({ { text = "Hide title bars", value = "hideTitleBars", selected = v.hideTitleBars == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("hideTitleBars", selected == true)
                titleBarsChanged = true -- the windows made again, with or without them, on the next frame
                -- (not from inside this checkbox's own click)
            end,
        })
        checkbox({ { text = "Hide continue arrow", value = "hideContinueArrow", selected = v.hideContinueArrow == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("hideContinueArrow", selected == true)
                OptionButtons.onContinueChanged() -- (the dialogue in progress drawn again, with or without it)
            end,
        }, "With Replace native dialogue UI on, the arrow beside the dialogue in progress when you can click it to continue.")
        page:AddTitle("Windows")
        checkbox({
            { text = "Separate dialogue window", value = "separateDialogue", selected = v.separateDialogue == true },
            { text = "Separate books window", value = "separateBooks", selected = v.separateBooks == true },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected == true)
                layoutPending = true -- the windows made again on the next frame (not inside this click)
            end,
        }, "Each a window of its own instead of a tab here. Closing one closes it until the reader is opened again "
            .. "(\"Open reader\" in the Plugins window).")
        checkbox({ { text = "Let clicks through the reader", value = "readerClickThrough", selected = readerClickThrough() } }, {
            onChange = function(_, _, _, selected)
                Settings.set("readerClickThrough", selected == true)
                Settings.set("readerClickThroughChosen", true)
                Reader.clickThroughChanged()
            end,
        }, "Clicks on the reader reach the game. Will not work on screens with scroll bars due to implementation limitations.")
    end
    if section("captured", "Transcribed text") then
        -- Each kind of text, with what it captures in its "i".
        local captured = {
            { text = "Dialogue", value = "captureDialogue",
                info = "What NPCs and your character say in the game's dialogue boxes, and the options you're offered "
                    .. "(and which one you picked), saved as conversations on the Dialogue tab." },
            -- Outside a conversation only; saved ones are hidden while off. (Dialogue, game messages and
            -- narration together: all three are shown in the game's dialogue box.)
            { text = "Game messages", value = "captureMessages",
                info = "Messages the game shows in its dialogue boxes outside a conversation." },
            { text = "Narration", value = "captureNarration",
                info = "Text in the dialogue box with nobody named speaking, outside a conversation (a scene being "
                    .. "described)." },
            { text = "Books", value = "captureBooks",
                info = "Books, scrolls, letters and notes you open in game: every page you turn to is saved on the Books tab." },
            { text = "Chatbox dialogue", value = "captureChatbox",
                info = "NPCs talking in the chatbox instead of a dialogue box, and your character's scripted lines there." },
        }
        -- Dialogue, game messages and narration can't be turned off while "replace native dialogue UI" is on:
        -- what the game's dialogue box shows is picked and continued from them (greyed out and ticked, the
        -- "i" saying why). Chatbox dialogue
        -- can't be read without the chat access permission: greyed out and unticked until it's granted (the
        -- setting itself kept), its "i" saying how.
        local replacing = v.pickOptionsInReader == true and v.gameFullScreenDialogue ~= true
        local okPermission, granted = pcall(function() return Plugin.HasPermission(PluginPermissions.chatAccess) end)
        local noChatAccess = not (okPermission and granted)
        for _, kind in ipairs(captured) do
            local selected = v[kind.value]
            if kind.value == "captureChatbox" then selected = selected ~= false end
            local explanation = kind.info
            local locked = false
            local needed = { captureDialogue = "Dialogue", captureMessages = "Game message", captureNarration = "Narration" }
            if needed[kind.value] ~= nil and replacing then
                locked, selected = true, true
                explanation = needed[kind.value] .. " capture cannot be disabled when Replace native dialogue UI is enabled."
            elseif kind.value == "captureChatbox" and noChatAccess then
                locked, selected = true, false
                explanation = kind.info .. "<br>Requires the optional chat access permission: to enable it, open the "
                    .. "client's plugin list, select Read Later and grant it chat access."
            end
            checkbox({ { text = kind.text, value = kind.value, selected = selected } }, {
                disabled = locked,
                onChange = function(_, _, changedValue, on)
                    if locked then return end
                    Settings.set(changedValue, on == true)
                    requestRenderAll()
                end,
            }, explanation)
        end
        page:AddTitle("History")
        checkbox({ { text = "Newest at the top", value = "newestOnTop", selected = v.newestOnTop == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("newestOnTop", selected == true)
                firstDialogueRender = true -- jump to where the new things now are
                requestRenderAll()
            end,
        }, "Reverses the order of the saved dialogue transcripts: the newest conversations (and lines) at the top instead of the bottom.")
        -- How many finished conversations are kept: 0 to 200 (as many as the history holds).
        page:AddText("Old conversations to keep")
        -- The bingo plugin's number box, over a text field the page places.
        local KEEP_WIDTH, KEEP_HEIGHT = 64, 26
        local keepField = page:AddTextField({ width = KEEP_WIDTH, height = KEEP_HEIGHT })
        local okKeep, keepErr = pcall(function() settingsControls.keep = NumberField.wrap(keepField, {
            width = KEEP_WIDTH, height = KEEP_HEIGHT,
            value = math.floor(tonumber(Settings.values.conversationsKept) or Settings.KEEP_MAX),
            min = 0, max = Settings.KEEP_MAX, maxLength = 3,
            onChange = function(number)
                if number ~= Settings.values.conversationsKept then
                    local wasSingle = singleConversation()
                    Settings.set("conversationsKept", number)
                    if singleConversation() ~= wasSingle then renderSoon("dialogue") end -- filling the tab or not
                end
            end,
        }) end)
        if not okKeep then print("[read_later] number box: " .. tostring(keepErr)) end
        info("0 deletes each conversation when it ends; at most " .. Settings.KEEP_MAX .. ", after which the oldest "
            .. "goes. Saved separately for each character.")
        page:AddSimpleButton("Clear dialogue", function()
            confirm("Clear dialogue", "Delete all saved dialogue for this character?", function()
                History.clearDialogue()
                requestRenderAll()
            end)
        end)
        page:AddSimpleButton("Clear books", function()
            confirm("Clear books", "Delete all saved books for this character?", function()
                History.clearBooks()
                selectedBook = nil
                requestRenderAll()
            end)
        end, { inline = true, columnGap = 8 })
    end
    if section("behaviour", "Plugin behaviour") then
        page:AddTitle("Dialogue box")
        -- Not with the game's full-screen dialogue boxes (they can't be laid under the reader): turned off
        -- and locked while the game shows those (refreshReplaceOption).
        settingsControls.replace = checkbox({
            { text = "Replace native dialogue UI", value = "pickOptionsInReader",
                selected = v.pickOptionsInReader == true and v.gameFullScreenDialogue ~= true },
        }, {
            disabled = v.gameFullScreenDialogue == true,
            onChange = function(_, _, changedValue, selected)
                if Settings.values.gameFullScreenDialogue == true then return end
                Settings.set(changedValue, selected == true)
                OptionButtons.enabled = selected == true
                -- Turned on: dialogue, game messages and narration captured too (they can't be off meanwhile;
                -- their checkboxes greyed out).
                if selected == true then
                    for _, key in ipairs({ "captureDialogue", "captureMessages", "captureNarration" }) do
                        if Settings.values[key] ~= true then Settings.set(key, true) end
                    end
                end
                sections.pending = true -- the page made again (on the next frame), Dialogue locked or not
                requestRenderAll()
            end,
        }, "Hides the game's dialogue box: pick options and continue conversations by clicking them in the reader "
            .. "instead. Number keys and the space bar still work.")
        if v.gameFullScreenDialogue == true then settingsControls.replaceNote = page:AddText(FULL_SCREEN_NOTE) end
        refreshReplaceOption()
        checkbox({
            { text = "Show the current dialogue in its own window", value = "activeDialogueWindow", selected = v.activeDialogueWindow == true },
            { text = "Always show that window", value = "activeWindowAlways", selected = v.activeWindowAlways == true },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected == true)
                requestRenderAll()
            end,
        }, "Shows the dialogue box's current line in a window of its own, titled with who is speaking, while a "
            .. "dialogue is going on. With Replace native dialogue UI on, pick options and continue in that window "
            .. "instead. \"Always show that window\" keeps it up with no dialogue, so you can move and resize it.")
        if Reader.onProbe ~= nil then
            page:AddTitle("Debug")
            page:AddText("Watch prints new text from any game interface, and every variable that changes, to the console (ALT + `).")
            page:AddSimpleButton("Watch", function(_, active) Reader.onWatch(active) end, { toggleable = true })
            page:AddSimpleButton("Probe", function() Reader.onProbe() end, { inline = true, columnGap = 8 })
        end
        if Reader.headCameras ~= nil then
            page:AddTitle("Chat head cameras (debug)")
            page:AddText("Match the panels to the dialogue box's heads, then note the numbers (also printed to the console).")
            local CONTROLS = {
                { key = "yaw", label = "camera turn", min = 0, max = 60, step = 1, unit = " degrees" },
                { key = "size", label = "size", min = 25, max = 400, step = 5, unit = "%", percent = true },
                { key = "pitch", label = "camera height (tilt)", min = -45, max = 45, step = 1, unit = " degrees" },
                { key = "shift", label = "left/right", min = -500, max = 500, step = 5, unit = "" },
                { key = "height", label = "up/down", min = -500, max = 500, step = 5, unit = "" },
            }
            for _, side in ipairs({ { "npc", "NPC heads " }, { "player", "Your head " } }) do
                local camera = Reader.headCameras[side[1]]
                for _, control in ipairs(CONTROLS) do
                    local name = side[2] .. control.label
                    local function shown()
                        local value = camera[control.key]
                        return control.percent and math.floor(value * 100 + 0.5) or value
                    end
                    local text = page:AddText(name .. ": " .. shown() .. control.unit)
                    page:AddSlider({
                        min = control.min,
                        max = control.max,
                        step = control.step,
                        value = shown(),
                        onChange = function(_, value)
                            local stepped = math.floor(value / control.step + 0.5) * control.step
                            camera[control.key] = control.percent and stepped / 100 or stepped
                            text.content = name .. ": " .. shown() .. control.unit
                            Reader.onHeadCamera()
                        end,
                    })
                end
            end
        end
    end
    -- Every setting back to how it starts, after asking (as clearing the history does); saved dialogue and
    -- books kept. The windows are made again from them (as for "hide title bars"), on the next frame.
    page:AddSimpleButton("Restore default settings", function()
        confirm("Restore default settings", "Put every setting back to its default? Saved dialogue and books are kept.",
            function()
                Settings.restoreDefaults()
                titleBarsChanged = true
            end, "Restore")
    end)
end

-- The Settings page made again (a category opened or closed), at the same scroll position: what's on
-- it destroyed, as PrettyUI does for a page (its layout's managed components, the flow started over),
-- and the number box's arrows, which aren't in the layout.
local function rebuildSettings()
    local page = pages.settings
    if page == nil then return end
    local scrollY = page._scroll and page._scroll.scrollY or 0
    pcall(function()
        if settingsControls and settingsControls.keep then
            settingsControls.keep.up.destroy()
            settingsControls.keep.down.destroy()
        end
    end)
    local ok, err = pcall(function()
        local entries = page._managedFlowEntries or {}
        page._destroyingManagedFlow = true
        for index = #entries, 1, -1 do pcall(function() entries[index].component:Destroy() end) end
        page._destroyingManagedFlow = nil
        page._managedFlowEntries = {}
        local layout = page._flowLayout
        if layout ~= nil then
            layout.nextY, layout.row, layout.hasItems = layout.startY, nil, false
            page:SetContentHeight(layout.minimumContentHeight or 0)
        end
    end)
    if not ok then print("[read_later] settings not cleared: " .. tostring(err)) end
    buildSettings(page)
    refreshScroll(page)
    pcall(function() page:SetScrollPosition(scrollY) end)
end

-- Window

-- A page over a window of its own, for a separate tab: what a tab's page has (its scroll area, and the
-- window's Add... controls, called on the window).
local function ownWindowPage(w)
    local page = { content = w.content, root = w._scroll.root, _scroll = w._scroll, _onScrollWheel = w._onScrollWheel }
    return setmetatable(page, { __index = function(_, k)
        local value = w[k]
        if type(value) == "function" then return function(_, ...) return value(w, ...) end end
        return value
    end })
end

-- The search on the Dialogue and Books pages: a magnifying glass, in the reader's tab row (at its right,
-- for the tab shown) or in a window of its own beside its X. Clicking it opens a text box to its left;
-- clicking it again (or Enter) filters the page by what's typed. Emptying the box shows everything
-- again at once and closes the box a moment later (SEARCH_HIDE_DELAY), unless it still has the
-- keyboard (then a moment after it loses it), as does clicking the glass with it empty. (The box can't
-- be given the keyboard from here: it's clicked into to type.)
local SEARCH_FIELD_WIDTH, SEARCH_FIELD_HEIGHT = 150, 24
local SEARCH_BUTTON = 24
local SEARCH_GAP = 4
local SEARCH_HIDE_DELAY = 1.5
local TAB_ROW = 42 -- PrettyUI's tab row (its tabs' baseline), from the top of the tabs
-- PrettyUI's window close button: its size, its gap from the window's right edge, its top.
local CLOSE_SIZE, CLOSE_RIGHT, CLOSE_TOP = 20, 8, 7
local SEARCH_BESIDE_CLOSE = CLOSE_RIGHT + CLOSE_SIZE + SEARCH_GAP -- from a window's right edge to the glass
local UNTITLED_SEARCH_ROW = 22 -- a window with no title bar: its contents moved down clear of the X and glass

local searchBars = {} -- key -> { bar, field, open, hideIn, focused, inTabs }

local function setSearchOpen(entry, open)
    entry.open, entry.hideIn = open, nil
    if not open then entry.focused = false end
    pcall(function()
        entry.field.root.hidden = not open
        entry.field.root.clickthrough = not open
    end)
end

-- The width the glass (and the box, when open) takes, for the title drag area to stop short of.
local function searchWidth(entry)
    return SEARCH_BUTTON + (entry.open and SEARCH_FIELD_WIDTH + SEARCH_GAP or 0)
end

-- In the reader's tab row, only the shown tab's.
local function showTabSearch()
    for key, entry in pairs(searchBars) do
        if entry.inTabs then pcall(function() entry.bar.hidden = key ~= openTabKey end) end
    end
end

-- Every frame: boxes emptied a moment ago closed, and windows' title drag areas kept off the glass.
local function tickSearch(dt)
    for key, entry in pairs(searchBars) do
        if entry.hideIn ~= nil then
            entry.hideIn = entry.hideIn - (dt or 0)
            if entry.hideIn <= 0 then
                entry.hideIn = nil
                -- Still typed in: left open, and closed a moment after it loses the keyboard.
                if not entry.focused and TextClean.plain(entry.field:GetText()) == "" then setSearchOpen(entry, false) end
            end
        end
        local own = separate[key]
        if own ~= nil and not entry.inTabs then
            pcall(function()
                local w = own.window
                local drag = w.titleDrag
                if drag == nil or w.dragFeedback ~= nil then return end -- (while dragging it covers the screen)
                local width = math.max(0, w.root.width - SEARCH_BESIDE_CLOSE - searchWidth(entry))
                if drag.width ~= width then drag:SetSize(width, drag.height) end
            end)
        end
    end
end

-- host: the tabs' layer (inTabs) or the page's own window's root.
local function addSearchBar(key, page, host, inTabs)
    local y, rightInset, rowHeight
    if inTabs then
        y, rightInset, rowHeight = 0, SEARCH_GAP, TAB_ROW
        -- No title bar: the reader's X is over the tab row's right end (the tabs end where the window's
        -- border starts, as does the X), so the glass goes beside it.
        if Settings.values.hideTitleBars == true then rightInset = CLOSE_SIZE + SEARCH_GAP end
    else
        y, rightInset, rowHeight = CLOSE_TOP, SEARCH_BESIDE_CLOSE, CLOSE_SIZE
        if Settings.values.hideTitleBars == true then
            -- The scroll area is inset by its x at the sides and bottom (the border), and by its y at the top.
            local area = page._scroll.root
            local ax, ay = area.x, area.y
            area:SetPos(ax, ay + UNTITLED_SEARCH_ROW)
            page._scroll:SetSize(-2 * ax, -ay - ax - UNTITLED_SEARCH_ROW, 1.0, 1.0)
            refreshScroll(page)
        end
    end
    local width = SEARCH_FIELD_WIDTH + SEARCH_GAP + SEARCH_BUTTON
    local bar = ui.Layer.new(host)
    bar.clickthrough = true
    bar:SetPos(-(width + rightInset), y, 1.0)
    bar:SetSize(width, rowHeight)
    pcall(function() bar:MoveToFront() end) -- (over the tabs, or the window's title)
    local entry = { bar = bar, inTabs = inTabs }
    local function apply(text)
        text = TextClean.plain(text)
        if text == search[key] then return end
        search[key] = text
        if key == "dialogue" then savedView = nil end
        renderSoon(key)
    end
    entry.field = PrettyUI.TextField.new(bar, {
        x = 0, y = math.floor((rowHeight - SEARCH_FIELD_HEIGHT) / 2),
        width = SEARCH_FIELD_WIDTH, height = SEARCH_FIELD_HEIGHT,
        placeholder = "Search", text = search[key], maxLength = 100,
        onChange = function(_, reason, content)
            -- Whether it has the keyboard: there's no telling directly, but clicking into it or typing
            -- gives it, and clicking elsewhere (or Esc) is reported when it goes.
            local results = ui.InputFieldActionResult or {}
            entry.focused = reason ~= results.SUBMIT_ON_FOCUS_LOSS and reason ~= results.SUBMIT_ON_ESCAPE
            if TextClean.plain(content) == "" then
                apply("") -- emptied: everything shown again, and the box closed in a moment
                entry.hideIn = SEARCH_HIDE_DELAY
            else
                entry.hideIn = nil
            end
        end,
        onSubmit = function(_, content) apply(content) end,
    })
    pcall(function()
        entry.field.root:Subscribe(ui.Hook.ONCLICK, function()
            entry.focused = true
            return false
        end)
    end)
    entry.button = PrettyUI.SpriteButton.new(bar, "SEARCH", function()
        if not entry.open then return setSearchOpen(entry, true) end
        local text = entry.field:GetText()
        apply(text)
        if TextClean.plain(text) == "" then setSearchOpen(entry, false) end
    end, {
        x = SEARCH_FIELD_WIDTH + SEARCH_GAP, y = math.floor((rowHeight - SEARCH_BUTTON) / 2),
        size = SEARCH_BUTTON, tooltip = "Search",
    })
    setSearchOpen(entry, search[key] ~= "") -- (still searching when made again: open)
    searchBars[key] = entry
end

-- A tab's contents, built on page (host: the layer it's on).
local function buildTab(key, page, host)
    pages[key] = page
    if key ~= "settings" then
        local ok, err = pcall(addSearchBar, key, page, host or tabs.root, host == nil)
        if not ok then print("[read_later] search bar not made: " .. tostring(err)) end
    end
    if key == "dialogue" then
        dialogueFlow = Flow.new(page, PAD)
        -- Back where the last window was being read, if it was made again; else at the newest end.
        pendingView, savedView = savedView, nil
        firstDialogueRender = pendingView == nil
    elseif key == "books" then
        bookCombo = page:AddComboBox({
            entries = {},
            onChange = function(_, entryID, _, eventType)
                if suppressBookCombo or not isSelected(eventType) then return end
                local key = bookKeys[entryID]
                if key ~= nil and key ~= selectedBook then
                    selectedBook = key
                    pending.books = true
                end
            end,
        })
        -- A new dropdown: a new cover over it, if one's wanted. The player opening it: the cover off.
        titleCover.label, titleCover.saved = nil, nil
        pcall(function()
            bookCombo.root:Subscribe(ui.Hook.ONCLICK, function()
                titleCover.wanted = false
                titleCover.hide()
                return false
            end)
        end)
        local top = 48
        pcall(function() top = bookCombo.root.y + bookCombo.root.height + 12 end)
        bookFlow = Flow.new(page, top)
    else
        buildSettings(page)
    end
end

-- A separate tab's window, where it was (kept on the screen). Its X closes it till the reader is next
-- opened (Reader.show).
local function createSeparate(parent, tab)
    local g = Settings.values[tab.geometry]
    local x, y, width, height = g.x, g.y, g.width, g.height
    pcall(function()
        width = math.min(width, parent.width)
        height = math.min(height, parent.height)
        x = math.max(0, math.min(x, parent.width - width))
        y = math.max(0, math.min(y, parent.height - height))
    end)
    local own = { tab = tab }
    local minHeight = Reader.minHeightFor("separate:" .. tab.key, WindowStyle.MIN_HEIGHT)
    own.window = PrettyUI.Window.new(parent, {
        title = Settings.values.hideTitleBars ~= true and tab.label or nil,
        x = x, y = y, width = width, height = math.max(height, minHeight),
        minWidth = WindowStyle.MIN_WIDTH, minHeight = minHeight,
        resizable = true,
        scrollable = true,
        onClose = function() own.closed = true end,
    })
    WindowStyle.attach(own.window)
    if Settings.values.hideTitleBars == true then WindowStyle.addMoveGrip(own.window) end -- (moved by its top edge)
    separate[tab.key] = own
    return ownWindowPage(own.window)
end

-- The reader's smallest height: its title bar (or with none, its top border), the tab row (4 down,
-- TAB_ROW high), its bottom border, and at least 1 of the tab's contents (WindowStyle.MIN_CONTENT).
local TABS_TOP = 4
local function readerMinHeight()
    local top = Settings.values.hideTitleBars == true and WINDOW_BORDER or TITLE_BAR
    return top + TABS_TOP + TAB_ROW + WINDOW_BORDER + WindowStyle.MIN_CONTENT
end

local function create()
    local parent = WindowStyle.parentLayer("reader")
    if parent == nil then return false end

    local x, y, width, height = 80, 80, Settings.values.window.width, Settings.values.window.height
    pcall(function()
        x, y, width, height = Settings.readerRect(parent.width, parent.height) -- (the middle until moved)
        width = math.min(width, parent.width)
        height = math.min(height, parent.height)
        x = math.max(0, math.min(x, parent.width - width))
        y = math.max(0, math.min(y, parent.height - height))
    end)

    window = PrettyUI.Window.new(parent, {
        -- "Hide title bars": none (it can still be resized from its edges, but not moved).
        title = Settings.values.hideTitleBars ~= true and "Read Later" or nil,
        x = x,
        y = y,
        width = width,
        height = math.max(height, Reader.minHeightFor("reader", readerMinHeight())),
        minWidth = WindowStyle.MIN_WIDTH,
        minHeight = Reader.minHeightFor("reader", readerMinHeight()),
        resizable = true,
        scrollable = false,
        -- With more than one tab, only the tab shown is closed (until the reader's next opened: Reader.show):
        -- the reader made again without it, on the next frame. The last one closes the reader.
        onClose = function()
            if #tabKeys > 1 then
                Reader.closedTabs[openTabKey] = true
                for _, key in ipairs(tabKeys) do
                    if not Reader.closedTabs[key] then openTabKey = key break end
                end
                layoutPending = true
                return
            end
            wantOpen = false
            Settings.set("windowOpen", false)
        end,
    })

    -- The tabs in the reader (not those closed with its X); the others in windows of their own.
    tabKeys, pages, separate, searchBars = {}, {}, {}, {}
    local entries, openIndex = {}, 1
    for _, tab in ipairs(TABS) do
        if not (tab.setting and Settings.values[tab.setting] == true) and not Reader.closedTabs[tab.key] then
            -- (no hover cursor: PrettyUI's tabs would show its green "go to" arrow)
            tabKeys[#tabKeys + 1], entries[#entries + 1] = tab.key, { text = tab.label, hoverCursor = -1 }
            if tab.key == openTabKey then openIndex = #tabKeys end
        end
    end
    openTabKey = tabKeys[openIndex]

    tabs = PrettyUI.Tabs.new(window.content, entries, {
        x = 0,
        y = TABS_TOP,
        width = 0,
        widthAnchor = 1.0,
        height = -TABS_TOP,
        heightAnchor = 1.0,
        scrollable = true,
        activeIndex = openIndex, -- (the tab it was on, if it's been made again)
        onChange = function(_, index)
            openTabKey = tabKeys[index]
            if openTabKey == "dialogue" then
                -- (chosen while it flashed for the dialogue waiting: shown at the end where that is)
                local flash = Reader.flash
                if flash ~= nil and flash.kind == "tab" and flash.thing ~= nil then pendingView = { stick = true } end
                pending.dialogue = true
            end
            showTabSearch()
        end,
    })
    for index, key in ipairs(tabKeys) do buildTab(key, tabs:GetPage(index)) end
    showTabSearch()
    for _, tab in ipairs(TABS) do
        if tab.setting and Settings.values[tab.setting] == true then
            local page = createSeparate(WindowStyle.parentLayer("separate:" .. tab.key) or parent, tab)
            buildTab(tab.key, page, separate[tab.key].window.root)
        end
    end

    lastWidth, lastHeight = nil, nil
    requestRenderAll()
    WindowStyle.attach(window)
    if Settings.values.hideTitleBars == true then WindowStyle.addMoveGrip(window) end -- (moved by its top edge)
    applyClickThrough()
    return true
end

function Reader.init(prettyui)
    PrettyUI = prettyui
end

-- Opens the window now, or as soon as the game interface exists.
function Reader.show()
    wantOpen = true
    Settings.set("windowOpen", true)
    -- (tabs closed with its X back: the reader made again with them)
    if next(Reader.closedTabs) ~= nil then
        Reader.closedTabs = {}
        if window ~= nil then layoutPending = true end
    end
    if window ~= nil then
        window:Show()
        WindowStyle.shown(window)
        for _, own in pairs(separate) do
            own.closed = false
            pcall(function() own.window:Show() end)
            WindowStyle.shown(own.window)
        end
        return
    end
    sinceOpenAttempt = OPEN_RETRY
end

-- The smallest a window can be made: default, or, for the window the game's dialogue box is laid under
-- ("replace native dialogue UI": the one the dialogue is picked in, by its key), DIALOGUE_BOX_HEIGHT from
-- its top to its bottom border. Shorter than its own chat area, the game squeezes the box into it, its
-- options' rows closing up (measured: a 40 header, 18 high buttons, 28 apart with room, closer as it
-- shrinks); each option is matched to the button under the middle of its label, which holds while the
-- rows are more than half a button apart. 113 leaves a five-option box's rows about 10 apart.
function Reader.minHeightFor(key, default)
    local DIALOGUE_BOX_HEIGHT = 113
    if OptionButtons.enabled and key == Reader.targetKey() then
        -- (the reader: as much again below its tab row, so the Dialogue tab has the room the box needs)
        local tabs = key == "reader" and TABS_TOP + TAB_ROW or 0
        return math.max(default, DIALOGUE_BOX_HEIGHT + WINDOW_BORDER + tabs)
    end
    return default
end

-- The narrowest a window showing the dialogue in progress can be: a character of its text (its size
-- across) and, with the dialogue continued there, the continue arrow at its widest and its gap beside it
-- (as it is with a scrollbar showing: addPanel), beside the room kept for a scrollbar, inside its borders
-- and the page's and panel's padding.
function Reader.dialogueMinWidth()
    local arrowRoom = 0
    if OptionButtons.enabled and Settings.values.hideContinueArrow ~= true then
        local okLine, line = pcall(Flow.Measure, "A", Settings.font(false), 1000)
        local tall = (okLine and line or 0) * Flow.ARROW.lines
        arrowRoom = math.max(8, math.floor(tall * Flow.ARROW.ratio)) + Flow.ARROW.gap
    end
    return math.max(WindowStyle.MIN_WIDTH, (tonumber(Settings.values.size) or 0) + arrowRoom
        + SCROLLBAR_RESERVE + PAD * 2 + PANEL_PAD * 2 + WINDOW_BORDER * 2)
end

-- A window's smallest size set (width, height; nil: left as it is), and it made at least that big if
-- it's smaller (as when the setting calling for it was just turned on).
function Reader.keepMinimum(w, minWidth, minHeight)
    if w == nil then return end
    pcall(function()
        if minWidth ~= nil and w.minWidth ~= minWidth then
            w.minWidth = minWidth
            if w.resize then w.resize.minWidth = minWidth end
        end
        if minHeight ~= nil and w.minHeight ~= minHeight then
            w.minHeight = minHeight
            if w.resize then w.resize.minHeight = minHeight end
        end
        local width, height = w.root.width, w.root.height
        if (minWidth ~= nil and width < minWidth) or (minHeight ~= nil and height < minHeight) then
            w:SetSize(math.max(width, minWidth or 0), math.max(height, minHeight or 0))
        end
    end)
end

-- The separate dialogue window's title bar and borders flash too (tinted gold, in turn) while the dialogue
-- waiting in it is scrolled out of view (own: that window then, else nil), until the mouse goes over the
-- window or it's clicked: noticed, they stop, and don't start again until the dialogue's been in view or
-- the box has gone. A see-through layer of ours over the window notices that (hooks run on see-through
-- layers; clicks still go through it to what's under it). windowFlash: { window, saved = { part ->
-- rgba }, time, on, noticed, overlay }.
function Reader.tickWindowFlash(dt, own)
    local PARTS = { "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight", "titleText",
        "topLeft", "topBorder", "topRight", "leftBorder", "rightBorder", "bottomLeft", "bottomBorder", "bottomRight" }
    local FLASH_EVERY, FLASH_COLOUR = 0.5, 0xFAD794FF
    local wf = Reader.windowFlash or {}
    Reader.windowFlash = wf
    local window = own and own.window or nil
    if window == nil then wf.noticed = nil end -- (the dialogue seen, or the box gone: may flash again)
    local wanted = window ~= nil and not wf.noticed
    if wf.window ~= nil and (not wanted or wf.window ~= window) then
        for part, colour in pairs(wf.saved or {}) do pcall(function() part.rgba = colour end) end
        if wf.overlay ~= nil then pcall(function() wf.overlay:Destroy() end) end
        wf.window, wf.saved, wf.overlay, wf.on = nil, nil, nil, false
    end
    if not wanted then return end
    if wf.window == nil then
        wf.window, wf.saved, wf.time, wf.on = window, {}, 0, false
        for _, name in ipairs(PARTS) do
            local part = window[name]
            if part ~= nil then pcall(function() wf.saved[part] = part.rgba end) end
        end
        pcall(function()
            local overlay = ui.Layer.new(window.root)
            overlay:SetPos(0, 0)
            overlay:SetSize(0, 0, 1.0, 1.0)
            overlay.clickthrough = true
            local function noticed()
                wf.noticed = true
                return false
            end
            for _, hook in ipairs({ ui.Hook.ONMOUSEOVER, ui.Hook.ONMOUSEREPEAT, ui.Hook.ONCLICK }) do
                overlay:Subscribe(hook, noticed)
            end
            if dialogueFlow ~= nil then bindWheel(overlay, dialogueFlow.page) end
            wf.overlay = overlay
        end)
    end
    pcall(function() wf.overlay:MoveToFront() end)
    wf.time = wf.time + (dt or 0)
    local on = math.floor(wf.time / FLASH_EVERY) % 2 == 0
    if on == wf.on then return end
    wf.on = on
    for part, colour in pairs(wf.saved) do pcall(function() part.rgba = on and FLASH_COLOUR or colour end) end
end

-- Every frame: while the dialogue in progress is picked in the reader's Dialogue tab (or the separate
-- dialogue window) and waits on the game's box, but can't be seen, what leads to it flashes, twice a
-- second: the Dialogue tab (the chosen tab's look, its name in gold) with another tab chosen; the
-- scrollbar's arrow towards it (tinted gold) with its panel scrolled out of view. flash: { thing, kind ("tab" or "arrow"), time, on, colour }.
function Reader.tickDialogueFlash(dt)
    local FLASH_EVERY, FLASH_COLOUR = 0.5, 0xFAD794FF
    local flash = Reader.flash or {}
    Reader.flash = flash
    local thing, kind = nil, nil
    local target, own = Reader.targetKey(), separate.dialogue
    local open = wantOpen and (target == "reader" or (target == "separate:dialogue" and own ~= nil and own.closed ~= true))
    if open and OptionButtons.enabled and dialogueFlow ~= nil and Reader.boxOnScreen ~= nil and Reader.boxOnScreen() ~= nil then
        if target == "reader" and openTabKey ~= "dialogue" then
            pcall(function()
                for index, key in ipairs(tabKeys) do
                    if key == "dialogue" then thing, kind = tabs.tabs[index], "tab" end
                end
            end)
        else
            local livePanel = dialogueFlow.livePanel
            pcall(function()
                if livePanel == nil then return end -- (nothing waiting in it)
                local scroll, panel = dialogueFlow.page._scroll, livePanel.background
                local top, bottom = scroll.scrollY or 0, (scroll.scrollY or 0) + scroll.height
                local shown = math.min(bottom, panel.y + panel.height) - math.max(top, panel.y)
                if shown >= math.min(panel.height, 20) then return end
                thing, kind = panel.y < top and scroll.upArrow or scroll.downArrow, "arrow"
            end)
        end
    end
    -- (the separate dialogue window's frame too, while its dialogue is scrolled out of view)
    Reader.tickWindowFlash(dt, kind == "arrow" and target == "separate:dialogue" and own or nil)
    -- (stopped, or something else flashing now: the one flashing back to its own look)
    if flash.thing ~= nil and flash.thing ~= thing then
        if flash.catcher ~= nil then pcall(function() flash.catcher:Destroy() end) end
        flash.catcher = nil
        local was, wasKind, colour = flash.thing, flash.kind, flash.colour
        pcall(function()
            if wasKind == "tab" then
                was.label.rgba = colour
                tabs:_UpdateTab(was)
            else
                was.rgba = colour
            end
        end)
        flash.thing, flash.on = nil, false
    end
    if thing == nil then return end
    if flash.thing == nil then
        flash.thing, flash.kind, flash.time, flash.on = thing, kind, 0, false
        pcall(function() flash.colour = kind == "tab" and thing.label.rgba or thing.rgba end)
        -- A flashing arrow clicked: scrolled straight to the waiting dialogue's panel (all of it in view, from
        -- the side it was on), not by PrettyUI's step. A layer of our own over the arrow takes the click
        -- (kept over it as it moves; gone with the flash).
        if kind == "arrow" then
            local up = false
            pcall(function() up = thing == dialogueFlow.page._scroll.upArrow end)
            pcall(function()
                local catcher = ui.Layer.new(thing.parent)
                catcher.clickthrough = false
                bindWheel(catcher, dialogueFlow.page)
                catcher:Subscribe(ui.Hook.ONCLICK, function()
                    pcall(function()
                        local scroll, panel = dialogueFlow.page._scroll, dialogueFlow.livePanel.background
                        local position = up and panel.y or panel.y + panel.height - scroll.height
                        dialogueFlow.follow = { position = math.max(0, math.floor(position)), frames = FOLLOW_FRAMES }
                    end)
                    return false
                end)
                flash.catcher = catcher
            end)
        end
    end
    if flash.catcher ~= nil then
        pcall(function()
            local catcher = flash.catcher
            if catcher.x ~= thing.x or catcher.y ~= thing.y then catcher:SetPos(thing.x, thing.y) end
            if catcher.width ~= thing.width or catcher.height ~= thing.height then catcher:SetSize(thing.width, thing.height) end
            catcher:MoveToFront()
        end)
    end
    flash.time = flash.time + (dt or 0)
    local on = math.floor(flash.time / FLASH_EVERY) % 2 == 0
    if on == flash.on then return end
    flash.on = on
    pcall(function()
        if kind == "arrow" then
            thing.rgba = on and FLASH_COLOUR or flash.colour
        elseif on then
            for part, sprite in pairs({ left = id.Sprite.RS3_PARENT_TAB_CURRENT_LEFT,
                middle = id.Sprite.RS3_PARENT_TAB_CURRENT_TILE, right = id.Sprite.RS3_PARENT_TAB_CURRENT_RIGHT }) do
                thing[part].spriteID = sprite
            end
            thing.label.rgba, thing.label.alpha = FLASH_COLOUR, 1
        else
            thing.label.rgba = flash.colour
            tabs:_UpdateTab(thing)
        end
    end)
end

-- Every frame: with "replace native dialogue UI" on and the current dialogue's own window off, the window
-- the dialogue is picked in (the reader, or the separate dialogue window) kept as big as the game's box
-- laid under it and the dialogue need (Reader.minHeightFor, Reader.dialogueMinWidth); the other windows
-- (and with the setting off) back to their own.
function Reader.keepDialogueMinimums()
    local onReader = OptionButtons.enabled and Reader.targetKey() == "reader"
    Reader.keepMinimum(window, onReader and Reader.dialogueMinWidth() or WindowStyle.MIN_WIDTH,
        Reader.minHeightFor("reader", readerMinHeight()))
    local own = separate.dialogue
    if own ~= nil then
        local onOwn = OptionButtons.enabled and Reader.targetKey() == "separate:dialogue"
        Reader.keepMinimum(own.window, onOwn and Reader.dialogueMinWidth() or WindowStyle.MIN_WIDTH,
            Reader.minHeightFor("separate:dialogue", WindowStyle.MIN_HEIGHT))
    end
end

-- The key of the window the dialogue is picked and continued in (liveTarget), as the windows are made
-- with it (WindowStyle.parentLayer): the current dialogue's own window, the separate dialogue window, or
-- the reader.
function Reader.targetKey()
    if activeWindowOn() then return "active" end
    if Settings.values.separateDialogue == true then return "separate:dialogue" end
    return "reader"
end

-- The windows made again, in the layer WindowStyle.parentLayer gives now (the game's dialogue style
-- changed), as they were: the reader if it was open, the current dialogue's window when wanted.
function Reader.rebuild()
    local open = wantOpen
    Reader.destroy()
    wantOpen = open
    sinceOpenAttempt = OPEN_RETRY -- (made again on the next frame)
end

function Reader.isOpen()
    return window ~= nil and wantOpen
end

-- Opens at login if it was open last time.
function Reader.restore()
    if Settings.values.windowOpen then
        wantOpen = true
        sinceOpenAttempt = OPEN_RETRY
    end
end

-- Logout or shutdown. Reopening waits for Reader.restore or Reader.show.
function Reader.destroy()
    if dialogueFlow ~= nil then savedView = captureView(dialogueFlow) end
    wantOpen = false
    stopPassThrough()
    OptionButtons.clear()
    OptionButtons.cover(nil)
    destroyActive()
    if window ~= nil then
        WindowStyle.detach(window)
        pcall(function() window:Destroy() end)
    end
    for _, own in pairs(separate) do
        WindowStyle.detach(own.window)
        pcall(function() own.window:Destroy() end)
    end
    window, tabs, dialogueFlow, bookFlow, bookCombo, settingsControls = nil, nil, nil, nil, nil, nil
    pages, tabKeys, separate, searchBars = {}, {}, {}, {}
end

-- The game's dialogue style changed (Capture.onDialogueStyle): the option locked or unlocked.
function Reader.dialogueStyleChanged()
    refreshReplaceOption()
    requestRenderAll()
end

-- "Let clicks through the reader" changed (here, or the game's "click-through chatbox" it follows).
-- The chat access permission granted or revoked: the Settings page made again (on the next frame), the
-- chatbox dialogue setting greyed out without it, or back as it was.
function Reader.chatAccessChanged()
    sections.pending = true
end

-- The game's box to continue shown or gone: the "click to continue" line with it.
OptionButtons.onContinueChanged = function()
    pending.dialogue, pending.active = true, true
end

function Reader.clickThroughChanged()
    applyClickThrough()
    requestRenderAll() -- (its panels)
end

-- A new or changed line: shown on the next frame (the throttle is for things like slider drags).
function Reader.dialogueChanged()
    renderSoon("dialogue")
end

-- A page was captured: show that book.
-- A setting changed from elsewhere (a chat head panel's X turned "always show" off): its checkbox
-- in the Settings tab shown as it is now.
function Reader.settingChanged(key)
    if settingsControls == nil or settingsControls.headsAlways == nil then return end
    if key == "chatHeadsAlwaysNpc" or key == "chatHeadsAlwaysPlayer" then
        pcall(function() settingsControls.headsAlways:SetSelected(key, Settings.values[key] == true, false) end)
    end
end

-- A book page saved: that book shown. key: History.bookKey (a book with no source known: its title).
function Reader.bookChanged(key)
    selectedBook = key
    titleCover.wanted = true -- (the dropdown's box shows its title: titleCover)
    pending.books = true
end

function Reader.historyReloaded()
    selectedBook = nil
    requestRenderAll()
end

-- Called every frame: opens the window when wanted, tracks geometry, rebuilds pending tabs.
-- The reader: opened when wanted, its geometry tracked.
-- "Replace native dialogue UI" on without the current dialogue's own window: the dialogue is picked in
-- the reader (or the Dialogue tab's own window), with the game's dialogue box laid under it. That
-- window is fully opaque, so the box can't show through; and a dialogue beginning while another tab
-- is shown brings the Dialogue tab up, where it's picked.
local wasInProgress = false

local function tickReplacing()
    local replacing = OptionButtons.enabled and not activeWindowOn()
    local target = replacing and liveTarget() or nil
    WindowStyle.setOpaque(window, target ~= nil and target == window)
    for _, own in pairs(separate) do WindowStyle.setOpaque(own.window, target ~= nil and target == own.window) end
    local inProgress = Reader.conversationInProgress ~= nil and Reader.conversationInProgress() == true
    if inProgress and not wasInProgress and replacing and tabs ~= nil and openTabKey ~= "dialogue" then
        for index, key in ipairs(tabKeys) do
            if key == "dialogue" then pcall(function() tabs:SetActive(index) end) end -- (onChange follows)
        end
    end
    wasInProgress = inProgress
end

local function tickReader(dt)
    if window == nil then
        if not wantOpen then return end
        sinceOpenAttempt = sinceOpenAttempt + dt
        if sinceOpenAttempt < OPEN_RETRY then return end
        sinceOpenAttempt = 0
        local ok, created = pcall(create)
        if not ok then
            print("[read_later] could not open the reader: " .. tostring(created))
            Reader.destroy()
            wantOpen = false
        end
        if not (ok and created) then return end
    end

    local ok, x, y, width, height = pcall(function()
        local root = window.root
        return root.x, root.y, root.width, root.height
    end)
    if ok then
        local g = Settings.values.window
        if x ~= g.x or y ~= g.y or width ~= g.width or height ~= g.height then
            Settings.set("window", { x = x, y = y, width = width, height = height })
        end
        if width ~= lastWidth or height ~= lastHeight then
            for _, key in ipairs(tabKeys) do refreshScroll(pages[key]) end
            if width ~= lastWidth then
                requestRenderAll()
                -- Resized (not just opened): the Settings page made again once it stops changing, its labels re-wrapped.
                if lastWidth ~= nil then sections.rewrapIn = 0.25 end
                if settingsControls and settingsControls.refreshFonts then settingsControls.refreshFonts() end
            end
            -- A conversation filling the tab follows its height.
            if height ~= lastHeight and singleConversation() then renderSoon("dialogue") end
            lastWidth, lastHeight = width, height
        end
    end
    -- Separate tabs' windows: where they are kept, and their text fitted as they're resized.
    for key, own in pairs(separate) do
        pcall(function()
            local root, setting = own.window.root, own.tab.geometry
            local g = Settings.values[setting]
            if root.x ~= g.x or root.y ~= g.y or root.width ~= g.width or root.height ~= g.height then
                Settings.set(setting, { x = root.x, y = root.y, width = root.width, height = root.height })
            end
            local size = root.width .. "x" .. root.height
            if size ~= own.size then
                own.size = size
                refreshScroll(pages[key])
                requestRenderAll()
            end
        end)
    end
    applyFollow(dialogueFlow)
    tickPageInput()
    tickReplacing()
end

-- Called every frame: the reader and the current dialogue's window, the game's dialogue box laid
-- under whichever of them the dialogue is picked in, and the tabs waiting to be rebuilt.
function Reader.tick(dt)
    -- A Settings category opened or closed (not from inside its header's click): the page made again.
    if sections.rewrapIn ~= nil then
        sections.rewrapIn = sections.rewrapIn - (dt or 0)
        if sections.rewrapIn <= 0 then sections.rewrapIn, sections.pending = nil, true end
    end
    if sections.pending then
        sections.pending = false
        rebuildSettings()
    end
    -- A tab made separate or put back (not from inside its checkbox's click): the windows made again.
    if layoutPending then
        layoutPending = false
        Reader.rebuild()
    end
    if titleBarsChanged then
        titleBarsChanged = false
        if Reader.onTitleBarsChanged then Reader.onTitleBarsChanged() end
    end
    tickReader(dt)
    if window ~= nil then tickSearch(dt) end
    if window ~= nil then NumberField.tick(dt) end -- arrows held down
    tickActive(dt)
    Reader.keepDialogueMinimums()
    Reader.tickDialogueFlash(dt)
    -- The continue arrows cut to the part of their page in view (as it scrolls).
    if dialogueFlow ~= nil then dialogueFlow:ClipChevron() end
    if active.flow ~= nil then active.flow:ClipChevron() end

    -- The game's dialogue box under the window (if the setting is on), then the option buttons in it.
    -- It goes within the window's border at the sides and bottom (it would show through the border's
    -- artwork there), but from near the window's top: an options box keeps a header strip (about 40)
    -- where it puts no buttons, which has to sit under the title bar, not over the first option. A few
    -- below the very top (BOX_TOP_INSET): from the very top, its frame showed as a thin line above the
    -- window's top border.
    local target, flow, shown = liveTarget()
    local okBounds, bounds = pcall(function()
        if not shown or target.root.hidden then return nil end
        local BOX_TOP_INSET = 4
        local inside, top = target._scroll.root, target.root.xyGlobal.y + BOX_TOP_INSET
        local bottom = inside.xyGlobal.y + inside.height
        return { x = inside.xyGlobal.x, y = top, width = inside.width, height = bottom - top }
    end)
    bounds = okBounds and bounds or nil
    OptionButtons.cover(bounds)
    -- The wheel over a laid-out game button scrolls that window's text.
    OptionButtons.onWheel = flow and flow.page._onScrollWheel or nil
    if not (bounds and placeOptionButtons(target, flow, bounds)) and not (bounds and placeContinueButton(target, flow, bounds)) then
        stopPassThrough()
        OptionButtons.clear()
    end

    sinceRender = sinceRender + dt
    if (pending.dialogue or pending.books or pending.active) and sinceRender >= RENDER_INTERVAL then
        sinceRender = 0
        if pending.dialogue and dialogueFlow ~= nil then
            pending.dialogue = false
            renderDialogue()
        end
        if pending.books and bookFlow ~= nil then
            pending.books = false
            renderBooks()
        end
        if pending.active and active.flow ~= nil and active.shown then
            pending.active = false
            renderActive()
        end
    end
end

return Reader
