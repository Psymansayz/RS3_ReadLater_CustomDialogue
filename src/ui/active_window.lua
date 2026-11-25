-- The current dialogue's own window, used by the "Custom dialogue box" and "Native +" modes. It shows only the
-- dialogue box on screen, titled with the speaker's name, and can stand in for the game's dialogue box. It appears
-- while one of the game's dialogue boxes is up, or all the time if the player chooses.

local BoxState = require("src/game/box_state")
local Capture = require("src/game/capture")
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
local TEXT_MARGIN = 6 -- The space above and below the text, matching the game's box.
local TITLE_BAR = State.TITLE_BAR

local ActiveWindow = {}

local DEFAULT_TITLE = "Dialogue" -- The title used when nobody named is speaking.

local placeContent, keepDragArea
local failed = false -- Whether making the window failed, which stops it being tried until the mode is turned back on.

local function savedRect()
    local saved = Settings.values.activeWindow
    return saved.x, saved.y, saved.width, saved.height
end

local function createActive()
    -- It has no close button because it comes and goes with the dialogue box.
    local window = WindowStyle.newWindow(State.PrettyUI, "active", savedRect, {
        title = DEFAULT_TITLE,
        scrollable = true,
        hideCloseButton = true,
    })
    State.active.window, State.active.kind = window, "active"
    State.active.onTopLayer = WindowStyle.onTopLayer("active")
    State.windows.active = State.active
    State.active.ownTitleColour = window.titleText.rgba -- Remembers PrettyUI's own title colour.
    if State.swapping then window:Hide() end -- A replacement window stays hidden until drawn.
    -- PrettyUI's background can't be lightened by a tint, so it's replaced by a solid rectangle and an optional
    -- picture. They share a layer of their own because moving them behind separately got their order wrong.
    local backgroundLayer = State.PrettyUI.NewComponent(ui.Layer, window.root)
    backgroundLayer.clickthrough = true
    backgroundLayer:MoveToBack()
    local backgroundFill = State.PrettyUI.NewComponent(ui.Rectangle, backgroundLayer)
    backgroundFill.fill = true
    backgroundFill.rgba = (State.boxBackground())
    backgroundFill.clickthrough = true
    local backgroundPicture = State.PrettyUI.NewComponent(ui.Sprite, backgroundLayer)
    backgroundPicture.isTiling = false -- Stretched to the window, as the game stretches it.
    backgroundPicture.clickthrough = true
    backgroundPicture.hidden = true
    for _, part in ipairs({ backgroundFill, backgroundPicture }) do
        part:SetPos(0, 0)
        part:SetSize(0, 0, 1.0, 1.0)
    end
    State.active.backgroundLayer, State.active.backgroundFill = backgroundLayer, backgroundFill
    State.active.backgroundPicture = backgroundPicture
    window.background.hidden = true
    State.active.flow = Flow.new(State.pageOver(window), TEXT_MARGIN, nil, TEXT_MARGIN)
    -- Saves the window's place and redraws its text when it is resized.
    WindowStyle.follow(window, {
        isCurrent = function() return window == State.active.window end,
        save = "activeWindow",
        laidOut = function() keepDragArea(window) end,
        resized = function(widthChanged)
            local moved = State.active.titleHeight ~= nil and placeContent(window, State.active.titleHeight)
            if not moved then State.refreshScroll(State.active.flow.page) end
            -- A new height only changes the text when Native + centres it vertically, or when the title's line
            -- limit depends on the window's height.
            if widthChanged or moved or Settings.nativePlus() or State.replaceTarget() == "active" then
                State.pending.active = true
            end
        end,
    })
    State.active.shown, State.active.title = false, DEFAULT_TITLE
end

local function showActive()
    if State.active.shown then return end
    State.active.shown = true
    State.active.shownLine = false -- Makes the next render start at the top.
    State.pending.active = true
    if not State.swapping then State.active.window:Show() end -- A replacement window is shown once drawn.
end

local function hideActive()
    if not State.active.shown then return end
    State.active.shown = false
    State.active.window:Hide()
end

-- Works out the window's title for a line, usually the speaker's name in their colour, as the game would title it.
-- Returns the title, its colour or nil, and a version with each speaker's name coloured when there are several.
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
    if line.role == "npc" or isPlayer then return DEFAULT_TITLE, nil end
    return DialogueTab.KIND_TITLES.message, values.messageColour
end

local WINDOW_BORDER, WINDOW_CORNER = WindowStyle.BORDER, WindowStyle.CORNER
local TITLE_LEFT, TITLE_INNER = WindowStyle.TITLE_LEFT, WindowStyle.TITLE_INNER
local TITLE_TEXT_X, TITLE_TEXT_Y, TITLE_TEXT_NARROWER = 12, 2, 48
local TITLE_PAD = 4 -- The space above and below a title taller than the bar.
local BACKDROP_UNDER_TITLE = 8 -- How far the background reaches up behind the title bar.

-- Places the text area under the title bar, leaving room for Native +'s heads and continue button.
-- Returns whether its place changed, which means the text needs drawing again.
placeContent = function(window, titleHeight)
    local width = window.root.width - WINDOW_BORDER * 2
    local height = window.root.height - titleHeight - WINDOW_BORDER
    local left, right, bottom = NativePlus.layout(window, WINDOW_BORDER, titleHeight, width, height,
        State.active.continueShown)
    local placed = State.active.contentInsets
    if placed ~= nil and placed.titleHeight == titleHeight and placed.left == left and placed.right == right
        and placed.bottom == bottom then
        return false
    end
    State.active.contentInsets = { titleHeight = titleHeight, left = left, right = right, bottom = bottom }
    window._scroll.root:SetPos(WINDOW_BORDER + left, titleHeight)
    window._scroll:SetSize(-WINDOW_BORDER * 2 - left - right, -titleHeight - WINDOW_BORDER - bottom, 1.0, 1.0)
    State.refreshScroll(State.active.flow.page)
    return true
end

-- Measures a title once, returning a function that gives the title bar's height counting at most maxLines lines.
-- It scales the whole title's height as Flow.Measure does, which would measure the string again on every call.
local function titleHeights(title, font)
    local width = math.max(20, State.active.window.root.width - TITLE_TEXT_NARROWER)
    local config = font.config
    local height, lines = config:GetStringHeightAndLineCount(title, width, config.baseline, false, false, false)
    return function(maxLines)
        local shown = lines > maxLines and math.ceil(height * maxLines / lines) or height
        return math.max(TITLE_BAR, shown + 2 + TITLE_PAD * 2)
    end
end

-- The height of one line of text in each font, by font id.
local lineHeights = {}
local function lineHeight(font, width)
    local height = lineHeights[font.id]
    if height == nil then
        height = Flow.Measure("A", font, width)
        lineHeights[font.id] = height
    end
    return height
end

-- Makes the whole of a taller title bar drag the window, since PrettyUI keeps resetting it to its normal height.
keepDragArea = function(window)
    local height = State.active.titleHeight or TITLE_BAR
    local drag = window.titleDrag
    if window.dragFeedback ~= nil then return end -- The drag area covers the screen during a drag.
    local width = window.root.width
    if drag.height ~= height or drag.width ~= width then drag:SetSize(width, height) end
end

-- PrettyUI's title bar would distort if stretched taller, so it is replaced by a banded copy of its pieces.
local TITLE_RIGHT, TITLE_CLOSED_INNER = WindowStyle.TITLE_RIGHT, WindowStyle.TITLE_CLOSED_INNER
local function makeTitleBands(window)
    -- Copies one of PrettyUI's title bar pieces for the bands at the given place, and hides the original.
    local function piece(name, x, width, xAnchor, widthAnchor)
        local sprite = window[name]
        sprite.hidden = true
        return { spriteID = sprite.spriteID, flipped = sprite.isFlippedHorizontally == true,
            tiling = sprite.isTiling == true, x = x, xAnchor = xAnchor, width = width, widthAnchor = widthAnchor }
    end
    local bands = BandedSprite.new(State.PrettyUI, window.root, {
        piece("titleLeft", 0, TITLE_LEFT),
        piece("titleCentreLeft", TITLE_LEFT, TITLE_INNER),
        piece("titleCentre", TITLE_LEFT + TITLE_INNER, -(TITLE_LEFT + TITLE_INNER * 2 + TITLE_RIGHT), nil, 1.0),
        piece("titleCentreRight", -(TITLE_LEFT + TITLE_CLOSED_INNER), TITLE_CLOSED_INNER, 1.0),
        piece("titleRight", -TITLE_LEFT, TITLE_LEFT, 1.0),
    }, TITLE_BAR)
    window.titleText:MoveToFront()
    return bands
end

-- Resizes the title bar to a new height and moves the window's frame and contents down to match.
-- PrettyUI only lays its title bar out once at a fixed height, so its parts are placed again here.
local function placeHeader(window, height)
    if State.active.titleBands == nil then State.active.titleBands = makeTitleBands(window) end
    BandedSprite.place(State.active.titleBands, height)
    window.titleText:SetSize(-TITLE_TEXT_NARROWER, height - TITLE_TEXT_Y * 2, 1.0)
    window.titleText:SetPos(TITLE_TEXT_X, TITLE_TEXT_Y)
    window.background:SetPos(WINDOW_BORDER, height)
    window.background:SetSize(-WINDOW_BORDER * 2, -height - WINDOW_BORDER, 1.0, 1.0)
    window.leftBorder:SetPos(0, height)
    window.leftBorder:SetSize(WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
    window.rightBorder:SetPos(-WINDOW_BORDER, height, 1.0)
    window.rightBorder:SetSize(WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
    -- The background starts behind the title bar, whose artwork isn't solid all the way down.
    State.active.backgroundLayer:SetPos(WINDOW_BORDER, height - BACKDROP_UNDER_TITLE)
    State.active.backgroundLayer:SetSize(-WINDOW_BORDER * 2, -height + BACKDROP_UNDER_TITLE - WINDOW_BORDER, 1.0, 1.0)
    -- The smallest height fits the title bar, unless the game's dialogue box under the window sets it.
    local minimum
    if State.replaceTarget() == "active" then
        minimum = WindowSizes.minHeightFor("active", 0)
    else
        minimum = math.max(WindowStyle.MIN_HEIGHT, height + WINDOW_BORDER + WindowStyle.MIN_CONTENT)
    end
    WindowSizes.setMinimumSize(window, nil, minimum)
    keepDragArea(window)
end

-- Sets the window's title, its colour and the title bar's height, using the markup version when given.
local function setActiveTitle(title, colour, markup)
    local window = State.active.window
    local font = Settings.nameFont()
    if font.id ~= State.active.titleFont then
        State.active.titleFont = font.id
        window.titleText.font = font.id
    end
    -- A long title is cut to fewer lines when the window can't grow, so the text keeps some room.
    local lines = Flow.TITLE_LINES
    local headerHeight = titleHeights(title, font)
    if State.replaceTarget() == "active" then
        local textRoom = WindowStyle.MIN_CONTENT + (Settings.nativePlus() and NativePlus.CONTINUE_ROOM or 0)
        local room = math.max(TITLE_BAR, window.root.height - WINDOW_BORDER - textRoom)
        while lines > 1 and headerHeight(lines) > room do lines = lines - 1 end
    end
    if window.titleText.maxLines ~= lines then window.titleText.maxLines = lines end
    local height = headerHeight(lines)
    if height ~= State.active.titleHeight then
        State.active.titleHeight = height
        placeHeader(window, height)
    end
    local shown = markup or title
    -- A markup title uses PrettyUI's own colour for the words between the names.
    if markup ~= nil or colour == nil then colour = State.active.ownTitleColour end
    if shown ~= State.active.title then
        State.active.title = shown
        window:SetTitle(shown)
    end
    if colour ~= State.active.titleColour then
        State.active.titleColour = colour
        window.titleText.rgba = colour
    end
    WindowSizes.setMinimumSize(window, WindowSizes.dialogueMinWidth(), nil)
end

-- Draws the newest dialogue line in the window, along with its title and background.
local function renderActive()
    local flow = State.active.flow
    -- The background is updated here because changing its colour asks for a render.
    local colour, sprite = State.boxBackground()
    if State.active.backgroundFill.rgba ~= colour then State.active.backgroundFill.rgba = colour end
    local backgroundPicture = State.active.backgroundPicture
    if sprite ~= nil and backgroundPicture.spriteID ~= sprite then backgroundPicture.spriteID = sprite end
    if backgroundPicture.hidden ~= (sprite == nil) then backgroundPicture.hidden = sprite == nil end
    flow.background = colour
    flow.liveOptions, flow.livePanel = nil, nil
    -- Only a conversation from the game's dialogue boxes is shown, not a chatbox scene.
    local conversation = Capture.inConversation() and History.currentConversation() or nil
    local newest = conversation and conversation.lines[#conversation.lines] or nil
    -- The title goes first because its height decides the room left for the text.
    if newest ~= nil then setActiveTitle(boxTitle(conversation, newest)) else setActiveTitle(DEFAULT_TITLE) end
    -- Whether Native + shows the game's continue button.
    State.active.continueShown = newest ~= nil and Settings.replacing() and OptionButtons.continueShowing()
    placeContent(State.active.window, State.active.titleHeight)
    -- Lets the click pass-through forget the components about to be destroyed.
    PassThrough.beforeRender(flow)
    flow:Clear()
    local style = State.textStyle()
    if newest ~= nil then
        -- Shows just the newest line, as one dialogue box would.
        style.query, style.lineHeight = "", lineHeight(style.body, flow:Width())
        style.centred = Settings.nativePlus() -- Native + centres the text as the game does.
        style.nativeOptions = style.centred -- Native + puts the options on the game's buttons.
        -- Native + doesn't fill the box, so the text can be centred vertically.
        local nativePlus = Settings.nativePlus()
        DialogueTab.addBox(flow, newest, style, not nativePlus)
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
    -- A new box starts at its top, while the same box drawn again keeps its place.
    flow.pendingScroll = newest ~= State.active.shownLine and { position = 0 } or nil
    flow:ScrollNow()
    State.active.shownLine = newest
end

-- Destroys the window when its mode is turned off, so nothing of it keeps running.
local function destroyActive()
    if State.closeHiddenWindow == State.active.window then State.closeHiddenWindow = nil end
    WindowStyle.destroy(State.active.window)
    State.windows.active, State.active = nil, {}
end

-- Whether the window can be kept when the reader's windows are made again.
function ActiveWindow.canStay()
    local window = State.active.window
    if window == nil or State.active.onTopLayer ~= WindowStyle.onTopLayer("active") then return false end
    local saved, root = Settings.values.activeWindow, window.root
    return saved.x == root.x and saved.y == root.y and saved.width == root.width and saved.height == root.height
end

-- Runs every frame in game to make, show or hide the window as dialogue boxes come and go.
local function tickActive()
    local values = Settings.values
    if not Settings.activeWindowOn() then
        if State.active.window ~= nil then destroyActive() end
        failed = false
        return
    end
    local wanted = (values.activeWindowAlways or BoxState.recentlyUp())
        and not Reader.hiddenForCutscene("active")
    if not wanted then
        if State.active.window ~= nil then hideActive() end
        return
    end
    if State.active.window == nil then
        if failed then return end
        if not State.makeWindow("current dialogue window", createActive) then
            failed = true
            if State.active.window ~= nil then destroyActive() end -- Cleans up a window made only in part.
            return
        end
    end
    showActive()
    State.active.flow:ApplyPendingScroll()
    NativePlus.followContinuePress()
end

ActiveWindow.renderActive = renderActive

-- Places Native +'s head rings again when the heads change, redrawing the text only if its room changed.
function ActiveWindow.headsChanged()
    local window, titleHeight = State.active.window, State.active.titleHeight
    if window ~= nil and titleHeight ~= nil and placeContent(window, titleHeight) then State.pending.active = true end
end

ActiveWindow.tickActive = tickActive

return ActiveWindow
