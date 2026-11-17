-- "Show the current dialogue in its own window": a window holding only the dialogue box on screen,
-- titled with its speaker, which takes the reader's place over the game's dialogue box.

local History = require("src/data/history")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local DialogueTab = require("src/ui/dialogue_tab")
local Reader = State.Reader
local PAD = State.PAD
local TITLE_BAR = State.TITLE_BAR

local ActiveWindow = {}

-- The current dialogue's own window ("show the current dialogue in its own window")

-- Shown while one of the game's dialogue boxes is on screen (and WindowStyle.HIDE_DELAY after), or
-- always with "always show" on.
local ACTIVE_HIDE_DELAY = WindowStyle.HIDE_DELAY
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
local function windowPage(window)
    return {
        content = window.content,
        root = window._scroll.root,
        _scroll = window._scroll,
        _onScrollWheel = window._onScrollWheel,
        SetContentHeight = function(_, height) window:SetContentHeight(height) end,
        SetScrollPosition = function(_, position) window:SetScrollPosition(position) end,
    }
end

local function createActive()
    local parent = WindowStyle.parentLayer("active")
    if parent == nil then return false end
    local saved = Settings.values.activeWindow
    -- Moved by its title bar, which names the speaker; no close button (it comes and goes with
    -- the dialogue box, or stays with "always show").
    local ok, window = pcall(State.PrettyUI.Window.new, parent, {
        title = ACTIVE_TITLE,
        x = saved.x, y = saved.y, width = saved.width, height = saved.height,
        minWidth = WindowStyle.MIN_WIDTH, minHeight = WindowStyle.MIN_HEIGHT,
        resizable = true,
        scrollable = true,
    })
    if not ok then
        print("[read_later] could not open the current dialogue window: " .. tostring(window))
        return false
    end
    window.closeButton.hidden = true
    window.closeButton.clickthrough = true
    State.active.window = window
    -- Its background in a colour of its own (the game's dialogue box's).
    -- Workaround: PrettyUI's background is a dark texture a tint can't lighten; so it's hidden and a plain
    -- rectangle drawn behind everything instead, always fully opaque (see tickActive).
    local backdrop = ui.Rectangle.new(window.root)
    backdrop.fill = true
    backdrop.clickthrough = true
    backdrop:SetPos(8, 24) -- (placed again with the title bar: placeHeader)
    backdrop:SetSize(-16, -32, 1.0, 1.0)
    backdrop:MoveToBack()
    State.active.backdrop = backdrop
    window.background.hidden = true
    State.active.flow = Flow.new(windowPage(window), PAD)
    State.active.flow.first = true
    WindowStyle.attach(window)
    State.active.shown, State.active.size, State.active.title = true, nil, ACTIVE_TITLE
    return true
end

-- The window's own parts destroyed first (the flow's components and the backdrop), then the window.
local function destroyActive()
    if State.active.window ~= nil then
        if State.active.flow ~= nil then State.active.flow:Clear() end
        if State.active.backdrop ~= nil then State.active.backdrop:Destroy() end
        WindowStyle.detach(State.active.window)
        State.active.window:Destroy()
    end
    State.active = {}
end

local function showActive()
    if State.active.shown then return end
    State.active.shown = true
    State.active.flow.first = true -- starts at the newest line
    State.pending.active = true
    WindowStyle.show(State.active.window)
end

local function hideActive()
    if not State.active.shown then return end
    State.active.shown = false
    print("[read_later] ACTIVEDBG|hide start, dragging " .. tostring(State.active.window.dragFeedback ~= nil))
    WindowStyle.hide(State.active.window)
    print("[read_later] ACTIVEDBG|hide done, root hidden " .. tostring(State.active.window.root.hidden))
end

-- The window's title: who is speaking in the box on screen, coloured as their name is in the
-- reader (an NPC's own colour with "give each NPC's name its own colour" on). An options box is the
-- player's; a box with nobody speaking, narration or a game message. Returns the title and its
-- colour (nil: PrettyUI's own title colour).
local function boxTitle(conversation, line)
    local values = Settings.values
    local isPlayer = line.role == "player" or line.role == "choice"
    local name = line.speaker
    if (name == nil or name == "") and isPlayer then name = DialogueTab.playerNameIn(conversation) end
    if name ~= nil and name ~= "" then
        return name, isPlayer and values.playerColour or State.npcColour(name)
    end
    if line.role == "narration" and line.source == "dialogue" then return "Narration", values.messageColour end
    if line.role == "npc" or isPlayer then return ACTIVE_TITLE, nil end
    return "Game message", values.messageColour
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
    local width = math.max(20, State.active.window.root.width - TITLE_TEXT_NARROWER)
    return math.max(TITLE_BAR, Flow.Measure(title, font, width) + TITLE_PAD * 2)
end

local function keepDragArea(window)
    local height = State.active.header or TITLE_BAR
    local drag = window.titleDrag
    if drag == nil or window.dragFeedback ~= nil then return end -- (while dragging it covers the screen)
    local width = window.root.width -- (no close button to stop short of)
    if drag.height ~= height or drag.width ~= width then drag:SetSize(width, height) end
end

-- Workaround: PrettyUI's title bar is one 32-high strip, so stretched taller its edges would stretch
-- too; it is drawn in three bands instead, each keeping its edges as thick as PrettyUI's: the artwork's
-- top half (its top edge) at the top, its bottom half (its bottom edge) at the bottom, and between them
-- a few of its middle rows stretched to fill. Each band is a layer showing part of full-size copies of
-- the bar's pieces (a layer clips what's inside it); PrettyUI's own pieces are hidden. With no close
-- button there's no frame for one either: PrettyUI's right end (64 wide, drawn with the button's frame)
-- is replaced by the left end mirrored, the middle widened to meet it.
local TITLE_EDGE = TITLE_BAR / 2
local MIDDLE_ROWS = 2 -- how many of the artwork's middle rows the middle band stretches
local BANDS = { "top", "middle", "bottom" }

local function titlePieces(window)
    return {
        { sprite = window.titleLeft, x = 0, width = TITLE_LEFT },
        { sprite = window.titleCentreLeft, x = TITLE_LEFT, width = TITLE_INNER },
        { sprite = window.titleCentre, x = TITLE_LEFT + TITLE_INNER, width = -(TITLE_LEFT * 2 + TITLE_INNER * 2),
            widthAnchor = 1.0, tiled = true },
        { sprite = window.titleCentreRight, x = -(TITLE_LEFT + TITLE_INNER), xAnchor = 1.0, width = TITLE_INNER },
        { sprite = window.titleLeft, x = -TITLE_LEFT, xAnchor = 1.0, width = TITLE_LEFT, flipped = true },
    }
end

local function makeTitleBands(window)
    local bands = {}
    for _, name in ipairs(BANDS) do
        local layer = ui.Layer.new(window.root)
        layer.clickthrough = true
        local band = { layer = layer, sprites = {} }
        for index, piece in ipairs(titlePieces(window)) do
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
        window[part].hidden = true
    end
    window.titleText:MoveToFront()
    return bands
end

local function placeTitleBands(bands, window, height)
    local middle = math.max(0, height - TITLE_EDGE * 2)
    local middleSprite = math.max(TITLE_BAR, math.floor(middle * TITLE_BAR / MIDDLE_ROWS))
    local layout = {
        top = { y = 0, height = TITLE_EDGE, spriteY = 0, spriteHeight = TITLE_BAR },
        middle = { y = TITLE_EDGE, height = middle, spriteY = -math.floor((middleSprite - middle) / 2),
            spriteHeight = middleSprite },
        bottom = { y = height - TITLE_EDGE, height = TITLE_EDGE, spriteY = -TITLE_EDGE, spriteHeight = TITLE_BAR },
    }
    for _, name in ipairs(BANDS) do
        local band, at = bands[name], layout[name]
        band.layer.hidden = at.height <= 0
        band.layer:SetPos(0, at.y)
        band.layer:SetSize(0, math.max(1, at.height), 1.0)
        for index, piece in ipairs(titlePieces(window)) do
            local sprite = band.sprites[index]
            sprite:SetPos(piece.x, at.spriteY, piece.xAnchor or 0)
            sprite:SetSize(piece.width, at.spriteHeight, piece.widthAnchor or 0)
        end
    end
end
Reader.titleBandsFor = function() return State.active.bands end -- for tests

local function placeHeader(window, height)
    if State.active.bands == nil then State.active.bands = makeTitleBands(window) end -- made with the first title
    placeTitleBands(State.active.bands, window, height)
    window.titleText:SetSize(-TITLE_TEXT_NARROWER, height - TITLE_TEXT_Y * 2, 1.0)
    window.titleText:SetPos(TITLE_TEXT_X, TITLE_TEXT_Y)
    window.titleText.maxLines = 0 -- a long name goes onto more lines
    window.background:SetPos(WINDOW_BORDER, height)
    window.background:SetSize(-WINDOW_BORDER * 2, -height - WINDOW_BORDER, 1.0, 1.0)
    window.leftBorder:SetPos(0, height)
    window.leftBorder:SetSize(WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
    window.rightBorder:SetPos(-WINDOW_BORDER, height, 1.0)
    window.rightBorder:SetSize(WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
    window._scroll.root:SetPos(WINDOW_BORDER, height)
    window._scroll:SetSize(-WINDOW_BORDER * 2, -height - WINDOW_BORDER, 1.0, 1.0)
    -- Starting a little up behind the title bar, whose artwork isn't solid all the way down.
    State.active.backdrop:SetPos(WINDOW_BORDER, height - BACKDROP_UNDER_TITLE)
    State.active.backdrop:SetSize(-WINDOW_BORDER * 2, -height + BACKDROP_UNDER_TITLE - WINDOW_BORDER, 1.0, 1.0)
    -- Never shorter than its title bar and bottom border (whatever the title bar's height now); with the
    -- game's dialogue box laid under it, never shorter than that needs (Reader.minHeightFor), and no
    -- more (a long title is cut short to fit instead: setActiveTitle).
    local boxMinimum = Reader.minHeightFor("active", 0)
    local minimum = boxMinimum > 0 and math.max(WindowStyle.MIN_HEIGHT, boxMinimum)
        or math.max(WindowStyle.MIN_HEIGHT, height + WINDOW_BORDER + WindowStyle.MIN_CONTENT)
    window.minHeight = minimum
    if window.resize then window.resize.minHeight = minimum end
    if window.root.height < minimum then window:SetSize(window.root.width, minimum) end
    keepDragArea(window)
end

-- Where each character of `title` ends (so a cut never splits one): by UTF-8 where the game's Lua has the
-- library, else by byte.
local function characterEnds(title)
    local ends = {}
    if utf8 ~= nil then
        for at in utf8.codes(title) do ends[#ends + 1] = (utf8.offset(title, 2, at) or (#title + 1)) - 1 end
    else
        for at = 1, #title do ends[at] = at end
    end
    return ends
end

local function setActiveTitle(title, colour)
    local font = Settings.nameFont()
    if font.id ~= State.active.titleFont then
        State.active.titleFont = font.id
        State.active.window.titleText.font = font.id
    end
    -- With the game's dialogue box laid under it (its height kept down to what that needs, placeHeader),
    -- a title too tall for the window as it is (leaving its bottom border and some room for the text) is
    -- cut short, ending in "...", to the most of it that fits; in a window so narrow a line holds only a
    -- few characters, to one line (the "..." left off if it doesn't fit).
    if Reader.minHeightFor("active", 0) > 0 then
        local room = math.max(TITLE_BAR, State.active.window.root.height - WINDOW_BORDER - WindowStyle.MIN_CONTENT)
        if headerHeight(title, font) > room then
            local ends = characterEnds(title)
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
    if height ~= State.active.header then
        State.active.header = height
        placeHeader(State.active.window, height)
    end
    colour = colour or ACTIVE_TITLE_COLOUR
    if title ~= State.active.title then
        State.active.title = title
        State.active.window:SetTitle(title)
    end
    if colour ~= State.active.titleColour then
        State.active.titleColour = colour
        State.active.window.titleText.rgba = colour
    end
    Reader.keepMinimum(State.active.window, Reader.dialogueMinWidth(), nil)
end

local function renderActive()
    local flow = State.active.flow
    if flow == nil then return end
    flow.background = (Settings.values.activeBackground & 0xFFFFFF00) | 0xFF -- (its backdrop, behind the text)
    flow.liveOptions, flow.livePanel = nil, nil
    State.renderGeneration = State.renderGeneration + 1
    local style = State.textStyle()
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
        flow:Add("No dialogue right now.",
            { font = style.body, colour = State.dimmed(Settings.values.activeTextColour) })
    end
    flow:Finish()
    DialogueTab.followNewest(flow, atTop, atBottom, flow.first)
    flow.first = false
end

-- Every frame: opens, shows and hides the window, keeps its place and size saved, and its text
-- fitted and following the newest line.
local function tickActive(dt)
    local values = Settings.values
    local boxShown = Reader.boxOnScreen ~= nil and Reader.boxOnScreen() ~= nil
    if boxShown then
        State.active.boxGoneFor = 0
    else
        State.active.boxGoneFor = (State.active.boxGoneFor or ACTIVE_HIDE_DELAY) + dt
    end
    local wanted = State.activeWindowOn()
        and (values.activeWindowAlways == true or State.active.boxGoneFor < ACTIVE_HIDE_DELAY)
    do -- TEMPORARY debug: why the window stays up when a drag is going on as the dialogue ends
        local w = State.active.window
        local report = ("box %s, wanted %s, shown %s, root hidden %s, dragging %s"):format(
            tostring(Reader.boxOnScreen and Reader.boxOnScreen()), tostring(wanted), tostring(State.active.shown),
            tostring(w and w.root.hidden), tostring(w and w.dragFeedback ~= nil))
        if report ~= State.active.debugReport then
            State.active.debugReport = report
            print("[read_later] ACTIVEDBG|" .. report)
        end
    end
    if not wanted then
        if State.active.window ~= nil then hideActive() end
        return
    end
    if State.active.window == nil then
        if not createActive() then return end
        State.pending.active = true
    end
    showActive()
    local window = State.active.window
    keepDragArea(window) -- the whole of a taller title bar drags it
    -- The backdrop's colour, always fully opaque (whatever the interface transparency setting or the
    -- colour picked). Workaround: the game keeps making its dialogue box again, so the box laid under this
    -- window can't be made invisible: this window has to hide it.
    local colour = (values.activeBackground & 0xFFFFFF00) | 0xFF
    if State.active.backdrop.rgba ~= colour then State.active.backdrop.rgba = colour end
    Settings.trackWindow("activeWindow", window.root)
    local size = window.root.width .. "x" .. window.root.height
    if size ~= State.active.size then
        State.active.size = size
        State.refreshScroll(State.active.flow.page)
        State.pending.active = true -- rewrapped, and its panel refilled to the new height
    end
    DialogueTab.applyFollow(State.active.flow)
end

ActiveWindow.WINDOW_BORDER = WINDOW_BORDER
ActiveWindow.destroyActive = destroyActive
ActiveWindow.renderActive = renderActive
ActiveWindow.tickActive = tickActive

return ActiveWindow
