-- "Custom dialogue box" (Dialogue box): a window holding only the dialogue box on screen,
-- titled with its speaker, which takes the reader's place over the game's dialogue box. Shown while one of the
-- game's dialogue boxes is on screen (and BoxState.HIDE_DELAY after), or always with "always show" on.

local BoxState = require("src/game/box_state")
local History = require("src/data/history")
local OptionPrompts = require("src/data/option_prompts")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")
local NameColours = require("src/ui/name_colours")
local Flow = require("src/ui/flow")
local WindowSizes = require("src/ui/window_sizes")
local DialogueTab = require("src/ui/dialogue_tab")
local PassThrough = require("src/ui/pass_through")
local NativePlus = require("src/ui/native_plus")
local BandedSprite = require("src/ui/banded_sprite")
local OptionButtons = require("src/game/option_buttons")
local Reader = State.Reader
local TEXT_MARGIN = 6 -- above and below the text, as close to the title bar as the game's box has it
local TITLE_BAR = State.TITLE_BAR

local ActiveWindow = {}

local ACTIVE_TITLE = "Dialogue" -- with nobody named speaking

local windowChanged -- (below: it lays out with the title bar)

-- The backdrop is always fully opaque (State.boxBackground), whatever the interface transparency setting or the
-- colour picked. Workaround: the game keeps making its dialogue box again, so the box laid under this window
-- can't be made invisible: this window has to hide it.

local function createActive()
    local parent = WindowStyle.parentLayer("active")
    if parent == nil then return false end
    local saved = Settings.values.activeWindow
    local x, y, width, height = Settings.fitToScreen(saved.x, saved.y, saved.width, saved.height,
        parent.width, parent.height, WindowStyle.TITLED_EDGES)
    -- Moved by its title bar, which names the speaker; no close button (it comes and goes with
    -- the dialogue box, or stays with "always show").
    local ok, window = pcall(State.PrettyUI.Window.new, parent, {
        categoryID = "auto",
        title = ACTIVE_TITLE,
        x = x, y = y, width = width, height = height,
        minWidth = WindowStyle.MIN_WIDTH, minHeight = WindowStyle.MIN_HEIGHT,
        resizable = true,
        scrollable = true,
        hideCloseButton = true,
        useNativeTransparency = true,
    })
    if not ok then
        print("[read_later] could not open the current dialogue window: " .. tostring(window))
        return false
    end
    State.active.window = window
    State.active.ownTitleColour = window.titleText.rgba -- (PrettyUI's, for a title of no colour of its own)
    if State.swapping then window:Hide() end -- (replacing an old one: shown once drawn, tickSwap)
    -- Its background in a colour of its own (the game's dialogue box's).
    -- Workaround: PrettyUI's background is a dark texture a tint can't lighten; so it's hidden and a plain
    -- rectangle drawn behind everything instead, always fully opaque, with the game's background picture over it
    -- when that's chosen (State.boxBackground; both kept by renderActive). The picture is see-through in places
    -- (the game's box under this window showed through it), so the rectangle stays behind it.
    -- Workaround: moving the two behind the window's contents one after the other left the rectangle over the
    -- picture (seen in game); so they're made in a layer of their own, the picture after the rectangle (drawn in
    -- the order made), and only that layer is moved behind (placed with the title bar: placeHeader).
    local backing = State.PrettyUI.NewComponent(ui.Layer, window.root)
    backing.clickthrough = true -- (placed with the title bar: placeHeader)
    backing:MoveToBack()
    local backdrop = State.PrettyUI.NewComponent(ui.Rectangle, backing)
    backdrop.fill = true
    backdrop.rgba = (State.boxBackground())
    backdrop.clickthrough = true
    local picture = State.PrettyUI.NewComponent(ui.Sprite, backing)
    picture.isTiling = false -- (stretched to the window, as the game's box stretches it)
    picture.clickthrough = true
    picture.hidden = true
    for _, part in ipairs({ backdrop, picture }) do
        part:SetPos(0, 0)
        part:SetSize(0, 0, 1.0, 1.0)
    end
    State.active.backing, State.active.backdrop, State.active.picture = backing, backdrop, picture
    window.background.hidden = true
    State.active.flow = Flow.new(State.pageOver(window), TEXT_MARGIN, nil, TEXT_MARGIN)
    WindowStyle.attach(window)
    -- PrettyUI lays a window's overlays out whenever it's shown, moved or resized (Window:_SyncOverlays), and
    -- sets the title drag area back to 32 high at those same moments: so the drag area is registered as one, and
    -- what follows the window's place and size runs then, not every frame.
    window:_RegisterOverlay(window.titleDrag, nil, function() windowChanged(window) end)
    State.active.shown, State.active.title = false, ACTIVE_TITLE -- (showActive shows it and starts its flow)
    return true
end

local function showActive()
    if State.active.shown then return end
    State.active.shown = true
    State.active.shownLine = false -- (opened at the top of what it shows first: renderActive)
    State.pending.active = true
    if not State.swapping then State.active.window:Show() end -- (swapping: shown once drawn, tickSwap)
end

local function hideActive()
    if not State.active.shown then return end
    State.active.shown = false
    State.active.window:Hide()
end

-- The window's title: who is speaking in the box on screen, coloured as their name is in the
-- reader (an NPC's own colour with "give each NPC's name its own colour" on). An options box is titled with its
-- question, as the game's is ("Select an Option" when it asks none), not the player's name, in the game message and
-- narration colour; a box with nobody speaking, narration or a game message. Returns the title, its colour (nil:
-- PrettyUI's own title colour), and for a line naming several speakers, the title with each name in its own colour.
local function boxTitle(conversation, line)
    local values = Settings.values
    if line.role == "choice" then
        return line.text ~= "" and line.text or OptionPrompts.DEFAULT, values.messageColour
    end
    local isPlayer = line.role == "player"
    local name = line.speaker
    if (name == nil or name == "") and isPlayer then name = DialogueTab.playerNameIn(conversation) end
    if name ~= nil and name ~= "" then
        return name, isPlayer and values.playerColour or NameColours.npcColour(name), DialogueTab.speakersMarkup(line)
    end
    local kind = DialogueTab.lineKind(line)
    if kind ~= nil and kind ~= "message" then return DialogueTab.KIND_TITLES[kind], values.messageColour end
    if line.role == "npc" or isPlayer then return ACTIVE_TITLE, nil end
    return DialogueTab.KIND_TITLES.message, values.messageColour
end

local WINDOW_BORDER, WINDOW_CORNER = WindowStyle.BORDER, WindowStyle.CORNER
local TITLE_LEFT, TITLE_INNER = WindowStyle.TITLE_LEFT, WindowStyle.TITLE_INNER
local TITLE_TEXT_X, TITLE_TEXT_Y, TITLE_TEXT_NARROWER = 12, 2, 48
local TITLE_PAD = 4 -- space above and below a title taller than the bar
local BACKDROP_UNDER_TITLE = 8 -- how far the coloured background goes up behind the title bar

-- The text's page under the title bar (header high), less the room Native + takes: its head rings at the sides and
-- its continue button at the foot. Laid out on each render (after the title, which sets the header, and before the
-- text is drawn for it), as the window is resized and as Native +'s heads change. Returns whether its place changed
-- (the text then needs drawing again, unless a render is under way).
local function placeContent(window, header)
    local width = window.root.width - WINDOW_BORDER * 2
    local height = window.root.height - header - WINDOW_BORDER
    local left, right, bottom = NativePlus.layout(window, WINDOW_BORDER, header, width, height,
        State.active.continueShown)
    local placed = State.active.content
    if placed ~= nil and placed.header == header and placed.left == left and placed.right == right
        and placed.bottom == bottom then
        return false
    end
    State.active.content = { header = header, left = left, right = right, bottom = bottom }
    window._scroll.root:SetPos(WINDOW_BORDER + left, header)
    window._scroll:SetSize(-WINDOW_BORDER * 2 - left - right, -header - WINDOW_BORDER - bottom, 1.0, 1.0)
    State.refreshScroll(State.active.flow.page)
    return true
end

-- The title bar's height for a title (only its first maxLines lines, if given).
local function headerHeight(title, font, maxLines)
    local width = math.max(20, State.active.window.root.width - TITLE_TEXT_NARROWER)
    return math.max(TITLE_BAR, Flow.Measure(title, font, width, maxLines) + TITLE_PAD * 2)
end

local function keepDragArea(window)
    local height = State.active.header or TITLE_BAR
    local drag = window.titleDrag
    if window.dragFeedback ~= nil then return end -- (while dragging it covers the screen)
    local width = window.root.width -- (no close button to stop short of)
    if drag.height ~= height or drag.width ~= width then drag:SetSize(width, height) end
end

-- The window shown, moved or resized (its title drag area's overlay layout): the whole of a taller title bar
-- drags it, its place is saved, and a new size rewraps it and refills its panel to the new height.
windowChanged = function(window)
    -- (an old window being replaced can still be laid out by PrettyUI: only the current one counts)
    if window ~= State.active.window then return end
    keepDragArea(window)
    Settings.trackWindow("activeWindow", window.root)
    local width, height = window.root.width, window.root.height
    if width ~= State.active.width or height ~= State.active.height then
        State.active.width, State.active.height = width, height
        -- (the rings scale; a page placed again is refreshed by placeContent itself)
        if State.active.header == nil or not placeContent(window, State.active.header) then
            State.refreshScroll(State.active.flow.page)
        end
        State.pending.active = true
    end
end

-- Workaround: PrettyUI's title bar is one 32-high strip, so stretched taller its edges would stretch too; it is drawn
-- banded instead (src/ui/banded_sprite.lua, its edges kept as thick as PrettyUI's), from copies of the bar's pieces as
-- PrettyUI lays them out for a window without a close button (their sprites, flips and tiling); PrettyUI's own pieces
-- are hidden.
local TITLE_RIGHT, TITLE_CLOSED_INNER = WindowStyle.TITLE_RIGHT, WindowStyle.TITLE_CLOSED_INNER
local function makeTitleBands(window)
    local pieces = {}
    local layout = {
        { sprite = window.titleLeft, x = 0, width = TITLE_LEFT },
        { sprite = window.titleCentreLeft, x = TITLE_LEFT, width = TITLE_INNER },
        { sprite = window.titleCentre, x = TITLE_LEFT + TITLE_INNER,
            width = -(TITLE_LEFT + TITLE_INNER * 2 + TITLE_RIGHT), widthAnchor = 1.0 },
        { sprite = window.titleCentreRight, x = -(TITLE_LEFT + TITLE_CLOSED_INNER), xAnchor = 1.0,
            width = TITLE_CLOSED_INNER },
        { sprite = window.titleRight, x = -TITLE_LEFT, xAnchor = 1.0, width = TITLE_LEFT },
    }
    for index, piece in ipairs(layout) do
        pieces[index] = { spriteID = piece.sprite.spriteID, flipped = piece.sprite.isFlippedHorizontally == true,
            tiling = piece.sprite.isTiling == true, x = piece.x, xAnchor = piece.xAnchor, width = piece.width,
            widthAnchor = piece.widthAnchor }
    end
    local bands = BandedSprite.new(State.PrettyUI, window.root, pieces, TITLE_BAR)
    for _, part in ipairs({ "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight" }) do
        window[part].hidden = true
    end
    window.titleText:MoveToFront()
    return bands
end

-- The title bar grows to fit the title: the names' font at their size, on as many lines as it takes
-- at the window's width, and everything below it moved down to match.
-- Workaround: PrettyUI lays its title bar out 32 high once, so its parts are placed again here. It sets
-- its drag area back to 32 high after some moves and resizes, so that is put right as it lays the window out
-- (windowChanged, keepDragArea).
local function placeHeader(window, height)
    if State.active.bands == nil then State.active.bands = makeTitleBands(window) end -- made with the first title
    BandedSprite.place(State.active.bands, height)
    window.titleText:SetSize(-TITLE_TEXT_NARROWER, height - TITLE_TEXT_Y * 2, 1.0)
    window.titleText:SetPos(TITLE_TEXT_X, TITLE_TEXT_Y)
    window.titleText.maxLines = Flow.TITLE_LINES -- (setActiveTitle cuts a longer one short)
    window.background:SetPos(WINDOW_BORDER, height)
    window.background:SetSize(-WINDOW_BORDER * 2, -height - WINDOW_BORDER, 1.0, 1.0)
    window.leftBorder:SetPos(0, height)
    window.leftBorder:SetSize(WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
    window.rightBorder:SetPos(-WINDOW_BORDER, height, 1.0)
    window.rightBorder:SetSize(WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
    -- (the text's page under it: placed by the render that set this title, placeContent)
    -- Starting a little up behind the title bar, whose artwork isn't solid all the way down.
    State.active.backing:SetPos(WINDOW_BORDER, height - BACKDROP_UNDER_TITLE)
    State.active.backing:SetSize(-WINDOW_BORDER * 2, -height + BACKDROP_UNDER_TITLE - WINDOW_BORDER, 1.0, 1.0)
    -- Never shorter than its title bar and bottom border (whatever the title bar's height now); with the
    -- game's dialogue box laid under it, never shorter than that needs (WindowSizes.minHeightFor), and no
    -- more (a long title is cut short to fit instead: setActiveTitle).
    local minimum = WindowSizes.minHeightFor("active", 0)
    if minimum == 0 then
        minimum = math.max(WindowStyle.MIN_HEIGHT, height + WINDOW_BORDER + WindowStyle.MIN_CONTENT)
    end
    WindowSizes.keep(window, nil, minimum)
    keepDragArea(window)
end

-- markup: the title with names coloured, shown when the title isn't cut short.
local function setActiveTitle(title, colour, markup)
    local whole = title
    local font = Settings.nameFont()
    if font.id ~= State.active.titleFont then
        State.active.titleFont = font.id
        State.active.window.titleText.font = font.id
    end
    -- A title longer than Flow.TITLE_LINES lines, or (with the game's dialogue box laid under it, its height kept
    -- down to what that needs: placeHeader) too tall for the window as it is (leaving its bottom border and some
    -- room for the text), is cut short, ending in "...", to the most of it that fits; in a window so narrow a
    -- line holds only a few characters, to one line (the "..." left off if it doesn't fit).
    -- (worked out again only when the title, the font or the window's size changes, not on every render)
    -- (Native +'s text leaves room for its continue button too, which can show with any box)
    local room = headerHeight(title, font, Flow.TITLE_LINES)
    if WindowSizes.minHeightFor("active", 0) > 0 then
        local textRoom = WindowStyle.MIN_CONTENT + (Settings.nativePlus() and NativePlus.CONTINUE_ROOM or 0)
        room = math.min(room, math.max(TITLE_BAR, State.active.window.root.height - WINDOW_BORDER - textRoom))
    end
    local cutKey = table.concat({ title, font.id, room, State.active.window.root.width }, "\0")
    if cutKey == State.active.cutKey then
        title = State.active.cutTitle
    else
        if headerHeight(title, font) > room then
            -- The game's text is Latin-1, one byte per character.
            local function cut(count, dots)
                return (title:sub(1, count):gsub("%s+$", "")) .. (dots and "..." or "")
            end
            -- The most characters that fit in `height` (found by halves).
            local function most(height, dots)
                local low, high = 0, #title
                while low < high do
                    local mid = (low + high + 1) // 2
                    if headerHeight(cut(mid, dots), font) <= height then low = mid else high = mid - 1 end
                end
                return low
            end
            -- So narrow that a line holds only a few characters (the "..." alone could take a line): kept to
            -- one line, the "..." left off if there's no room for it.
            local oneLine = headerHeight("A", font)
            local fitting = most(oneLine, false)
            if fitting < 6 then
                local withDots = most(oneLine, true)
                title = withDots > 0 and cut(withDots, true) or cut(fitting, false)
            else
                title = cut(most(room, true), true)
            end
        end
        State.active.cutKey, State.active.cutTitle = cutKey, title
    end
    local height = headerHeight(title, font)
    if height ~= State.active.header then
        State.active.header = height
        placeHeader(State.active.window, height)
    end
    colour = colour or State.active.ownTitleColour
    -- (the names' colours only on the whole title: one cut short is shown plain)
    local shown = markup ~= nil and title == whole and markup or title
    if shown == markup then colour = State.active.ownTitleColour end -- (the words between the names)
    if shown ~= State.active.title then
        State.active.title = shown
        State.active.window:SetTitle(shown)
    end
    if colour ~= State.active.titleColour then
        State.active.titleColour = colour
        State.active.window.titleText.rgba = colour
    end
    WindowSizes.keep(State.active.window, WindowSizes.dialogueMinWidth(), nil)
end

local function renderActive()
    local flow = State.active.flow
    -- The backdrop is kept here, as picking a colour (or the game's picture) asks for a render; the text is told
    -- its colour too, for its shadow.
    local colour, sprite = State.boxBackground()
    if State.active.backdrop.rgba ~= colour then State.active.backdrop.rgba = colour end
    local picture = State.active.picture
    if sprite ~= nil and picture.spriteID ~= sprite then picture.spriteID = sprite end
    if picture.hidden ~= (sprite == nil) then picture.hidden = sprite == nil end
    flow.background = colour
    flow.liveOptions, flow.livePanel = nil, nil
    -- (the conversation in progress, if it's from the game's dialogue boxes: a chatbox scene isn't)
    local conversation = Reader.conversationInProgress() and History.currentConversation() or nil
    local newest = conversation and conversation.lines[#conversation.lines] or nil
    -- The title first: its height sets the room left for the text; then Native +'s head rings, the room they take.
    if newest ~= nil then setActiveTitle(boxTitle(conversation, newest)) else setActiveTitle(ACTIVE_TITLE) end
    -- (Native +: the game's continue button while a box to continue is up)
    State.active.continueShown = newest ~= nil and OptionButtons.enabled and OptionButtons.continueShowing()
    placeContent(State.active.window, State.active.header)
    -- (before the components it changed are destroyed; one in another window is left alone)
    PassThrough.beforeRender(flow)
    flow:Clear()
    local style = State.textStyle()
    if newest ~= nil then
        -- One dialogue box's worth: just the newest line (an options box: its prompt and options), not
        -- searched.
        style.query, style.lineHeight = "", Flow.Measure("A", style.body, flow:Width())
        style.centred = Settings.nativePlus() -- (the text centred, as the game's box has it)
        style.nativeOptions = style.centred -- (options on the game's buttons)
        -- (Native +: not filling the box, so the text can be centred down it, as the game's box has it)
        local nativePlus = Settings.nativePlus()
        DialogueTab.addPanel(flow, { lines = { newest } }, true, style, true, not nativePlus, true)
        if nativePlus then
            local spare = State.viewArea(flow.page).height - (flow.top + flow.y + flow.bottom)
            local down = math.floor(spare / 2)
            if down > 0 then
                flow:Move(flow.components, down)
                flow.y = flow.y + down
            end
        end
    else
        flow:Add("No dialogue right now.",
            { font = style.body, colour = State.dimmed(Settings.values.activeTextColour) })
    end
    flow:Finish()
    -- A new box is read from its top, as the game's is (an options box too long for the window used to open at its
    -- last options); the same box drawn again keeps its place.
    flow.follow = newest ~= State.active.shownLine and { position = 0 } or nil
    State.active.shownLine = newest
    if Reader.debug then -- TEMPORARY (ACTIVEGAP): where the text sits under the title bar
        local window, first = State.active.window, nil
        for _, component in ipairs(flow.components) do
            if component.content ~= nil and component.content ~= "" then first = component break end
        end
        local scroll = window._scroll
        Reader.debug.log(("ACTIVEGAP|header=%s|titleText y=%s h=%s|page y=%s scrollY=%s view h=%s content h=%s|flow top=%s"
            .. "|first y=%s h=%s font=%s|%s"):format(tostring(State.active.header), tostring(window.titleText.y),
            tostring(window.titleText.height), tostring(scroll.root.y), tostring(scroll.scrollY),
            tostring(scroll.height), tostring(scroll.scrollHeight), tostring(flow.top),
            first and tostring(first.y) or "-", first and tostring(first.height) or "-",
            first and tostring(first.font) or "-", first and tostring(first.content):sub(1, 40) or "-"))
    end
end

-- Turned off (neither "Custom dialogue box" nor "Native +"): the window destroyed, not just hidden, so nothing of
-- it (its resize handle's polling) stays behind; made again when it's turned back on.
local function destroyActive()
    if State.closeLocked == State.active.window then State.closeLocked = nil end
    WindowStyle.destroy(State.active.window)
    State.active = {}
end

-- Every frame: the window made, shown and hidden as the dialogue boxes come and go (or destroyed while it's turned
-- off), and its text kept following the newest line.
local function tickActive(dt)
    local values = Settings.values
    if not Settings.activeWindowOn() then
        if State.active.window ~= nil then destroyActive() end
        return
    end
    local wanted = (values.activeWindowAlways or BoxState.recentlyUp())
        and not Reader.hiddenForCutscene("active") -- (a cutscene playing, and it isn't needed)
    if not wanted then
        if State.active.window ~= nil then hideActive() end
        return
    end
    -- (one that can't be made is tried again every OPEN_RETRY seconds, as the reader is, not every frame)
    if State.active.window == nil then
        if (State.active.retryIn or 0) > 0 then
            State.active.retryIn = State.active.retryIn - dt
            return
        end
        if not createActive() then
            State.active.retryIn = State.OPEN_RETRY
            return
        end
    end
    showActive()
    State.active.flow:ApplyFollow()
end

ActiveWindow.renderActive = renderActive

-- Native +'s heads changed: the rings placed again, and the text drawn again only if the room they take changed.
function ActiveWindow.headsChanged()
    local window, header = State.active.window, State.active.header
    if window ~= nil and header ~= nil and placeContent(window, header) then State.pending.active = true end
end

ActiveWindow.tickActive = tickActive

return ActiveWindow
