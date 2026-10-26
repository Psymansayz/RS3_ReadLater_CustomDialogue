-- "Show the current dialogue in its own window": a window holding only the dialogue box on screen,
-- titled with its speaker, which takes the reader's place over the game's dialogue box.

local History = require("src/data/history")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local S = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local DialogueTab = require("src/ui/dialogue_tab")
local Reader = S.Reader
local PAD = S.PAD
local TITLE_BAR = S.TITLE_BAR

local ActiveWindow = {}

-- The current dialogue's own window ("show the current dialogue in its own window")

-- Shown while one of the game's dialogue boxes is on screen (and a moment after, so it doesn't
-- blink between one box and the next), or always with "always show" on.
local ACTIVE_HIDE_DELAY = 0.15
local ACTIVE_TITLE = "Dialogue" -- with nobody named speaking

-- The conversation it shows: the one in progress, if it's from the game's dialogue boxes (a
-- chatbox scene isn't).
local function activeConversation()
    local conversation = History.currentConversation()
    if conversation == nil or DialogueTab.isLiveChat(conversation) then return nil end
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
        local w = S.PrettyUI.Window.new(parent, {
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
        S.active.window = w
        -- Its background in a colour of its own (the game's dialogue box's).
        -- Workaround: PrettyUI's background is a dark texture a tint can't lighten, so it's hidden and a plain rectangle drawn behind
        -- everything instead, always fully opaque (see tickActive).
        local backdrop = ui.Rectangle.new(w.root)
        backdrop.fill = true
        backdrop.clickthrough = true
        backdrop:SetPos(8, 24) -- (placed again with the title bar: placeHeader)
        backdrop:SetSize(-16, -32, 1.0, 1.0)
        backdrop:MoveToBack()
        S.active.backdrop = backdrop
        pcall(function() w.background.hidden = true end)
        S.active.flow = Flow.new(windowPage(w), PAD)
        S.active.flow.first = true
        WindowStyle.attach(w)
    end)
    if not ok then
        print("[read_later] could not open the current dialogue window: " .. tostring(err))
        return false
    end
    S.active.shown, S.active.size, S.active.title = true, nil, ACTIVE_TITLE
    return true
end

local function destroyActive()
    if S.active.window ~= nil then
        WindowStyle.detach(S.active.window)
        pcall(function() S.active.window:Destroy() end)
    end
    S.active = {}
end

local function showActive()
    if S.active.shown then return end
    S.active.shown = true
    S.active.flow.first = true -- starts at the newest line
    S.pending.active = true
    pcall(function() S.active.window:Show() end)
    WindowStyle.shown(S.active.window)
end

-- Workaround: ends any move or resize first, as the chat head panels do, or its outlines would stay on
-- screen.
local function hideActive()
    if not S.active.shown then return end
    S.active.shown = false
    local w = S.active.window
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
    if (name == nil or name == "") and isPlayer then name = DialogueTab.playerNameIn(conversation) end
    if name ~= nil and name ~= "" then
        return name, isPlayer and v.playerColour or S.npcColour(name)
    end
    if line.role == "narration" and line.source == "dialogue" then return "Narration", v.messageColour end
    if line.role == "npc" or isPlayer then return ACTIVE_TITLE, nil end
    return "Game message", v.messageColour
end

local ACTIVE_TITLE_COLOUR = 0xF4E4B8FF -- PrettyUI's window title colour
local WINDOW_BORDER, WINDOW_CORNER = 8, 16
local TITLE_LEFT, TITLE_INNER = 28, 64
local TITLE_TEXT_X, TITLE_TEXT_Y, TITLE_TEXT_NARROWER = 12, 2, 48
local TITLE_PAD = 4 -- space above and below a title taller than the bar
local BACKDROP_UNDER_TITLE = 8 -- how far the coloured background goes up behind the title bar

-- The title bar grows to fit the title: the names' font at their size, on as many lines as it takes
-- at the window's width, and everything below it moved down to match.
-- Workaround: PrettyUI lays its title bar out 32 high once, so its parts are placed again here. It sets
-- its drag area back to 32 high after some moves and resizes, so that is put right every frame
-- (keepDragArea).
local function headerHeight(title, font)
    local width = math.max(20, S.active.window.root.width - TITLE_TEXT_NARROWER)
    return math.max(TITLE_BAR, Flow.Measure(title, font, width) + TITLE_PAD * 2)
end

local function keepDragArea(w)
    local height = S.active.header or TITLE_BAR
    pcall(function()
        local drag = w.titleDrag
        if drag == nil or w.dragFeedback ~= nil then return end -- (while dragging it covers the screen)
        local width = w.root.width -- (no close button to stop short of)
        if drag.height ~= height or drag.width ~= width then drag:SetSize(width, height) end
    end)
end

-- Workaround: the title bar is drawn in three bands, so a taller one keeps its edges as thick as PrettyUI's: the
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
Reader.titleBandsFor = function() return S.active.bands end -- for tests

local function placeHeader(w, height)
    local function size(component, ...)
        if component ~= nil then pcall(component.SetSize, component, ...) end
    end
    if S.active.bands == nil then -- made with the first title, over everything else in the window
        local okBands, bands = pcall(makeTitleBands, w)
        if okBands then S.active.bands = bands else print("[read_later] title bar bands: " .. tostring(bands)) end
    end
    if S.active.bands ~= nil then placeTitleBands(S.active.bands, w, height) end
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
    if S.active.backdrop ~= nil then
        -- Starting a little up behind the title bar, whose artwork isn't solid all the way down.
        pcall(function() S.active.backdrop:SetPos(WINDOW_BORDER, height - BACKDROP_UNDER_TITLE) end)
        size(S.active.backdrop, -WINDOW_BORDER * 2, -height + BACKDROP_UNDER_TITLE - WINDOW_BORDER, 1.0, 1.0)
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
    if font.id ~= S.active.titleFont then
        S.active.titleFont = font.id
        pcall(function() S.active.window.titleText.font = font.id end)
    end
    -- With the game's dialogue box laid under it (its height kept down to what that needs, placeHeader),
    -- a title too tall for the window as it is (leaving its bottom border and some room for the text) is
    -- cut short, ending in "...", to the most of it that fits; in a window so narrow a line holds only a
    -- few characters, to one line (the "..." left off if it doesn't fit).
    if Reader.minHeightFor("active", 0) > 0 then
        local okRoom, room = pcall(function()
            return math.max(TITLE_BAR, S.active.window.root.height - WINDOW_BORDER - WindowStyle.MIN_CONTENT)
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
    if height ~= S.active.header then
        S.active.header = height
        placeHeader(S.active.window, height)
    end
    colour = colour or ACTIVE_TITLE_COLOUR
    if title ~= S.active.title then
        S.active.title = title
        pcall(function() S.active.window:SetTitle(title) end)
    end
    if colour ~= S.active.titleColour then
        S.active.titleColour = colour
        pcall(function() S.active.window.titleText.rgba = colour end)
    end
    Reader.keepMinimum(S.active.window, Reader.dialogueMinWidth(), nil)
end

local function renderActive()
    local flow = S.active.flow
    if flow == nil then return end
    flow.background = (Settings.values.activeBackground & 0xFFFFFF00) | 0xFF -- (its backdrop, behind the text)
    flow.liveOptions, flow.livePanel = nil, nil
    S.renderGeneration = S.renderGeneration + 1
    local style = S.textStyle()
    local conversation = activeConversation()
    local newest = conversation and conversation.lines[#conversation.lines] or nil
    -- The title first: its height sets the room left for the text.
    if newest ~= nil then setActiveTitle(boxTitle(conversation, newest)) else setActiveTitle(ACTIVE_TITLE) end
    local atTop, atBottom = DialogueTab.scrollState(flow.page)
    flow:Clear()
    if newest ~= nil then
        -- One dialogue box's worth: just the newest line (an options box: its prompt and options).
        local box = { title = conversation.title, lines = { newest } }
        DialogueTab.addPanel(flow, box, true, style, true, true, true)
    else
        flow:Add("No dialogue right now.", { font = style.body, colour = S.dimmed(Settings.values.activeTextColour) })
    end
    flow:Finish()
    DialogueTab.followNewest(flow, atTop, atBottom, flow.first)
    flow.first = false
end

-- Every frame: opens, shows and hides the window, keeps its place and size saved, and its text
-- fitted and following the newest line.
local function tickActive(dt)
    local v = Settings.values
    local boxShown = Reader.boxOnScreen ~= nil and Reader.boxOnScreen() ~= nil
    if boxShown then S.active.boxGoneFor = 0 else S.active.boxGoneFor = (S.active.boxGoneFor or ACTIVE_HIDE_DELAY) + dt end
    local wanted = S.activeWindowOn() and (v.activeWindowAlways == true or S.active.boxGoneFor < ACTIVE_HIDE_DELAY)
    if not wanted then
        if S.active.window ~= nil then hideActive() end
        return
    end
    if S.active.window == nil then
        if not createActive() then return end
        S.pending.active = true
    end
    showActive()
    keepDragArea(S.active.window) -- the whole of a taller title bar drags it
    -- The backdrop's colour, always fully opaque (whatever the interface transparency setting or the
    -- colour picked). Workaround: the game's dialogue box laid under this window can't be made invisible (the game
    -- keeps making it again), so this window has to hide it.
    pcall(function()
        local colour = (v.activeBackground & 0xFFFFFF00) | 0xFF
        if S.active.backdrop.rgba ~= colour then S.active.backdrop.rgba = colour end
    end)
    local ok, x, y, width, height = pcall(function()
        local root = S.active.window.root
        return root.x, root.y, root.width, root.height
    end)
    if ok then
        local g = v.activeWindow
        if x ~= g.x or y ~= g.y or width ~= g.width or height ~= g.height then
            Settings.set("activeWindow", { x = x, y = y, width = width, height = height })
        end
        local size = width .. "x" .. height
        if size ~= S.active.size then
            S.active.size = size
            S.refreshScroll(S.active.flow.page)
            S.pending.active = true -- rewrapped, and its panel refilled to the new height
        end
    end
    DialogueTab.applyFollow(S.active.flow)
end

ActiveWindow.WINDOW_BORDER = WINDOW_BORDER
ActiveWindow.destroyActive = destroyActive
ActiveWindow.renderActive = renderActive
ActiveWindow.tickActive = tickActive

return ActiveWindow
