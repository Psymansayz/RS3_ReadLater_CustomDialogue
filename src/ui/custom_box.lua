-- The custom dialogue box, used by the "Custom dialogue box" and "Native +" modes. It shows only the newest line of
-- the dialogue box on screen, titled with the speaker's name, and can stand in for the game's dialogue box. It
-- appears while one of the game's dialogue boxes is up, or all the time if the player chooses.

local BoxState = require("src/game/box_state")
local Capture = require("src/game/capture")
local Cutscene = require("src/game/cutscene")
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

local CustomBox = {}

local TEXT_MARGIN = 6 -- The space above and below the text, matching the game's box.
local DEFAULT_TITLE = "Dialogue" -- The title used when nobody named is speaking.
-- The sizes of PrettyUI's window frame and title bar pieces (see window_style.lua).
local TITLE_BAR = WindowStyle.TITLE_BAR
local WINDOW_BORDER, WINDOW_CORNER = WindowStyle.BORDER, WindowStyle.CORNER
local TITLE_LEFT, TITLE_INNER = WindowStyle.TITLE_LEFT, WindowStyle.TITLE_INNER
local TITLE_RIGHT, TITLE_CLOSED_INNER = WindowStyle.TITLE_RIGHT, WindowStyle.TITLE_CLOSED_INNER
-- Where the title's text starts in the title bar, and how much narrower than the window the text is.
local TITLE_TEXT_X, TITLE_TEXT_Y, TITLE_TEXT_NARROWER = 12, 2, 48
local MIN_TITLE_WIDTH = 20 -- The narrowest width a title is measured at, however narrow the window.
local TITLE_PAD = 4 -- The space above and below a title taller than the bar.
local BACKDROP_UNDER_TITLE = 8 -- How far the background reaches up behind the title bar.

-- Places the text area under the title bar, leaving room for Native +'s heads and continue button.
-- Returns whether its place changed, which means the text needs drawing again.
-- It also places or hides Native +'s head rings and continue button (NativePlus.layout).
local function placeContent()
    local window, titleHeight = State.customBox.window, State.customBox.titleHeight
    if titleHeight == nil then return false end -- Set once the window's title is.
    local width = window.root.width - WINDOW_BORDER * 2
    local height = window.root.height - titleHeight - WINDOW_BORDER
    local left, right, bottom = NativePlus.layout(window, WINDOW_BORDER, titleHeight, width, height,
        State.customBox.continueShown)
    local placed = State.customBox.contentInsets
    if placed ~= nil and placed.titleHeight == titleHeight and placed.left == left and placed.right == right
        and placed.bottom == bottom then
        return false
    end
    State.customBox.contentInsets = { titleHeight = titleHeight, left = left, right = right, bottom = bottom }
    window._scroll.root:SetPos(WINDOW_BORDER + left, titleHeight)
    window._scroll:SetSize(-WINDOW_BORDER * 2 - left - right, -titleHeight - WINDOW_BORDER - bottom, 1.0, 1.0)
    State.refreshScroll(State.customBox.flow.page)
    return true
end

-- Makes the whole of a taller title bar drag the window, since PrettyUI keeps resetting it to its normal height.
local function keepDragArea(window)
    local height = State.customBox.titleHeight or TITLE_BAR
    local drag = window.titleDrag
    if window.dragFeedback ~= nil then return end -- The drag area covers the screen during a drag.
    local width = window.root.width
    if drag.height ~= height or drag.width ~= width then drag:SetSize(width, height) end
end

local function savedRect()
    local saved = Settings.values.customBoxWindow
    return saved.x, saved.y, saved.width, saved.height
end

local function createCustomBox()
    -- It has no close button because it comes and goes with the dialogue box.
    local window = WindowStyle.newWindow(State.PrettyUI, "customBox", savedRect, {
        title = DEFAULT_TITLE,
        scrollable = true,
        hideCloseButton = true,
    })
    State.customBox.window, State.customBox.kind = window, "customBox"
    State.customBox.onTopLayer = WindowStyle.onTopLayer("customBox")
    State.windows.customBox = State.customBox
    State.customBox.ownTitleColour = window.titleText.rgba -- Remembers PrettyUI's own title colour.
    if State.swapping then window:Hide() end -- A window made during a rebuild stays hidden until drawn.
    -- PrettyUI's background can't be lightened by a tint, so it's replaced by a solid rectangle and an optional
    -- picture. They share a layer of their own because moving them behind separately got their order wrong.
    local backgroundLayer = State.PrettyUI.NewComponent(ui.Layer, window.root)
    backgroundLayer.clickthrough = true
    backgroundLayer:MoveToBack()
    local backgroundFill = State.PrettyUI.NewComponent(ui.Rectangle, backgroundLayer)
    backgroundFill.fill = true
    backgroundFill.rgba = (State.boxBackground())
    local backgroundPicture = State.PrettyUI.NewComponent(ui.Sprite, backgroundLayer)
    backgroundPicture.isTiling = false -- Stretched to the window, as the game stretches it.
    backgroundPicture.hidden = true
    for _, part in ipairs({ backgroundFill, backgroundPicture }) do
        part.clickthrough = true
        part:SetPos(0, 0)
        part:SetSize(0, 0, 1.0, 1.0)
    end
    State.customBox.backgroundLayer, State.customBox.backgroundFill = backgroundLayer, backgroundFill
    State.customBox.backgroundPicture = backgroundPicture
    window.background.hidden = true
    State.customBox.flow = Flow.new(window, { top = TEXT_MARGIN, bottom = TEXT_MARGIN })
    -- Saves the window's place and redraws its text when it is resized.
    WindowStyle.follow(window, {
        isCurrent = function() return window == State.customBox.window end,
        save = "customBoxWindow",
        laidOut = function() keepDragArea(window) end,
        resized = function()
            if not placeContent() then State.refreshScroll(State.customBox.flow.page) end
            -- The title's line limit depends on the window's height, so any resize draws the text again.
            State.pending.customBox = true
        end,
    })
    State.customBox.wanted, State.customBox.title = false, DEFAULT_TITLE
end

-- Works out the window's title for a line, usually the speaker's name in their colour, as the game would title it.
-- Returns the title, its colour, and a version with each speaker's name coloured when there are several. An options
-- line returns its prompt and the message colour. A line with a speaker returns the name, its colour and that
-- coloured version (nil for one speaker). Any other line returns its kind's title and the message colour, or only
-- the default title when a spoken line's speaker couldn't be read, which setTitle shows in PrettyUI's own colour.
local function boxTitle(conversation, line)
    local values = Settings.values
    if line.role == "options" then
        -- If the options box has no prompt, use the default one.
        local prompt = line.text ~= "" and line.text or OptionPrompts.DEFAULT
        return prompt, values.messageColour
    end
    local isPlayer = line.role == "player"
    local name = line.speaker
    if (name == nil or name == "") and isPlayer then name = DialogueTab.playerNameIn(conversation) end
    if name ~= nil and name ~= "" then
        return name, isPlayer and values.playerColour or NameColours.npcColour(name), DialogueTab.speakersMarkup(line)
    end
    local kind = DialogueTab.lineKind(line)
    -- If a spoken line's speaker couldn't be read, use the default title.
    if kind == nil then return DEFAULT_TITLE end
    return DialogueTab.KIND_TITLES[kind], values.messageColour
end

-- Sets the window's title, its colour and the title bar's height, using the markup version when given.
local function setTitle(title, colour, markup)
    local window = State.customBox.window
    local font = Settings.nameFont()
    if font.id ~= State.customBox.titleFont then
        State.customBox.titleFont = font.id
        window.titleText.font = font.id
    end
    local lines = Flow.TITLE_LINES
    local titleWidth = math.max(MIN_TITLE_WIDTH, window.root.width - TITLE_TEXT_NARROWER)
    local function headerHeight(maxLines)
        return math.max(TITLE_BAR, Flow.measure(title, font, titleWidth, maxLines) + TITLE_PAD * 2)
    end
    -- The game's box is under the window, so a long title is cut to fewer lines to keep room for the text.
    local textRoom = WindowStyle.MIN_CONTENT + (Settings.nativePlus() and NativePlus.CONTINUE_ROOM or 0)
    local room = math.max(TITLE_BAR, window.root.height - WINDOW_BORDER - textRoom)
    while lines > 1 and headerHeight(lines) > room do lines = lines - 1 end
    if window.titleText.maxLines ~= lines then window.titleText.maxLines = lines end
    local height = headerHeight(lines)
    if height ~= State.customBox.titleHeight then
        State.customBox.titleHeight = height
        -- Resize the title bar and move the frame and contents to match, as PrettyUI lays it out only once.
        if State.customBox.titleBands == nil then
            -- PrettyUI's title bar would distort if stretched taller, so it is replaced by a banded copy of its pieces.
            -- The right end uses the layout PrettyUI has with the close button hidden, as WindowStyle.setCloseHidden
            -- lays it out, with a wide inner piece and a mirrored copy of the left end. The centre's width is the
            -- window's width less the four end pieces. Those add up to the same in both layouts, which is why the
            -- sum below can use the other layout's sizes.
            local function piece(name, x, width, xAnchor, widthAnchor)
                local sprite = window[name]
                sprite.hidden = true
                return { spriteID = sprite.spriteID, flipped = sprite.isFlippedHorizontally == true,
                    tiling = sprite.isTiling == true, x = x, xAnchor = xAnchor, width = width,
                    widthAnchor = widthAnchor }
            end
            State.customBox.titleBands = BandedSprite.new(State.PrettyUI, window.root, {
                piece("titleLeft", 0, TITLE_LEFT),
                piece("titleCentreLeft", TITLE_LEFT, TITLE_INNER),
                piece("titleCentre", TITLE_LEFT + TITLE_INNER, -(TITLE_LEFT + TITLE_INNER * 2 + TITLE_RIGHT), nil,
                    1.0),
                piece("titleCentreRight", -(TITLE_LEFT + TITLE_CLOSED_INNER), TITLE_CLOSED_INNER, 1.0),
                piece("titleRight", -TITLE_LEFT, TITLE_LEFT, 1.0),
            }, TITLE_BAR)
            window.titleText:MoveToFront()
        end
        BandedSprite.place(State.customBox.titleBands, height)
        window.titleText:SetSize(-TITLE_TEXT_NARROWER, height - TITLE_TEXT_Y * 2, 1.0)
        window.titleText:SetPos(TITLE_TEXT_X, TITLE_TEXT_Y)
        window.background:SetPos(WINDOW_BORDER, height)
        window.background:SetSize(-WINDOW_BORDER * 2, -height - WINDOW_BORDER, 1.0, 1.0)
        window.leftBorder:SetPos(0, height)
        window.leftBorder:SetSize(WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
        window.rightBorder:SetPos(-WINDOW_BORDER, height, 1.0)
        window.rightBorder:SetSize(WINDOW_BORDER, -height - WINDOW_CORNER, 0, 1.0)
        -- The background starts behind the title bar, whose artwork isn't solid all the way down.
        State.customBox.backgroundLayer:SetPos(WINDOW_BORDER, height - BACKDROP_UNDER_TITLE)
        State.customBox.backgroundLayer:SetSize(-WINDOW_BORDER * 2, -height + BACKDROP_UNDER_TITLE - WINDOW_BORDER,
            1.0, 1.0)
        -- The smallest height fits the title bar, and the game's dialogue box when it sits under the window. It is
        -- set here because it follows the title's height, and every render sets the title.
        WindowSizes.setMinimumSize(window, nil, WindowSizes.minHeightFor("customBox",
            math.max(WindowStyle.MIN_HEIGHT, height + WINDOW_BORDER + WindowStyle.MIN_CONTENT)))
        keepDragArea(window)
    end
    local titleText = markup or title
    -- A title with no colour, or a markup one, uses PrettyUI's own colour.
    if markup ~= nil or colour == nil then colour = State.customBox.ownTitleColour end
    if titleText ~= State.customBox.title then
        State.customBox.title = titleText
        window:SetTitle(titleText)
    end
    if colour ~= State.customBox.titleColour then
        State.customBox.titleColour = colour
        window.titleText.rgba = colour
    end
    -- The smallest width follows the text size, and is kept up to date here because every render sets the title.
    WindowSizes.setMinimumSize(window, WindowSizes.dialogueMinWidth(), nil)
end

-- The body font last measured and the height of one line of its text.
local measuredFont, lineHeight = nil, nil

-- Draws the newest dialogue line in the window, along with its title and background.
function CustomBox.render()
    local flow = State.customBox.flow
    -- The background is updated here because changing its colour asks for a render.
    local colour, sprite = State.boxBackground()
    if State.customBox.backgroundFill.rgba ~= colour then State.customBox.backgroundFill.rgba = colour end
    local backgroundPicture = State.customBox.backgroundPicture
    if sprite ~= nil and backgroundPicture.spriteID ~= sprite then backgroundPicture.spriteID = sprite end
    if backgroundPicture.hidden ~= (sprite == nil) then backgroundPicture.hidden = sprite == nil end
    flow.background = colour
    -- The last render's options and panel are forgotten; DialogueTab.addBox sets them again for the line drawn below.
    flow.pickableOptions, flow.currentPanel = nil, nil
    -- Only a conversation from the game's dialogue boxes is shown, not a chatbox scene.
    local conversation = Capture.inConversation() and History.currentConversation() or nil
    local newest = conversation and conversation.lines[#conversation.lines] or nil
    -- The title goes first because its height decides the room left for the text.
    if newest ~= nil then setTitle(boxTitle(conversation, newest)) else setTitle(DEFAULT_TITLE) end
    -- Whether Native + shows its continue button.
    State.customBox.continueShown = newest ~= nil and Settings.replacing() and BoxState.continueShowing()
    placeContent()
    -- Lets the click pass-through forget the components about to be destroyed.
    PassThrough.beforeRender(flow)
    flow:clear()
    local style = State.textStyle()
    if newest ~= nil then
        -- Measure a line's height again only when the font changes.
        if style.body.id ~= measuredFont then
            measuredFont, lineHeight = style.body.id, Flow.measure("A", style.body, flow:width())
        end
        style.lineHeight = lineHeight
        local nativePlus = Settings.nativePlus()
        style.centred = nativePlus -- Native + centres the text as the game does.
        -- Native + doesn't fill the box, so the text can be centred vertically.
        local fill = not nativePlus
        DialogueTab.addBox(flow, newest, style, fill)
        if nativePlus then
            local spare = State.scrollArea(flow.page).height - (flow.top + flow.y + flow.bottom)
            local down = math.max(0, math.floor(spare / 2))
            flow:move(flow.components, down)
            flow.y = flow.y + down
        end
    else
        flow:add("No dialogue right now.",
            { font = style.body, colour = State.dimmed(Settings.values.boxTextColour) })
    end
    flow:finish()
    -- A new box starts at its top, while the same box drawn again keeps its place.
    if newest ~= State.customBox.shownLine then
        flow.pendingScroll = { position = 0 }
    else
        flow.pendingScroll = nil
    end
    flow:scrollNow()
    State.customBox.shownLine = newest
end

-- Destroys the window when its mode is turned off, so nothing of it keeps running.
local function destroyCustomBox()
    if State.closeHiddenWindow == State.customBox.window then State.closeHiddenWindow = nil end
    WindowStyle.destroy(State.customBox.window)
    State.windows.customBox, State.customBox = nil, {}
end

-- Whether the window can be kept when the reader's windows are made again. It can't when it now belongs in the other
-- layer, or when it isn't at its saved place and size, since a window made again opens at those.
function CustomBox.canStay()
    local window = State.customBox.window
    if window == nil or State.customBox.onTopLayer ~= WindowStyle.onTopLayer("customBox") then return false end
    local saved, root = Settings.values.customBoxWindow, window.root
    return saved.x == root.x and saved.y == root.y and saved.width == root.width and saved.height == root.height
end

local failed = false -- Whether making the window failed, which stops it being tried until the mode is turned back on.

-- Runs every frame in game to make, show or hide the window as dialogue boxes come and go.
function CustomBox.onFrame()
    if not Settings.customBoxOn() then
        if State.customBox.window ~= nil then destroyCustomBox() end
        failed = false
        return
    end
    -- A cutscene hides the window kept up all the time, so it only shows there while a box is up.
    local wanted = BoxState.recentlyUp() or (Settings.values.customBoxAlways and not Cutscene.playing)
    if not wanted then
        if State.customBox.wanted then
            State.customBox.wanted = false
            State.customBox.window:Hide()
        end
        return
    end
    if State.customBox.window == nil then
        if failed then return end
        if not State.makeWindow("custom dialogue box", createCustomBox) then
            -- If the window fails to load, stop trying until the mode is turned back on.
            failed = true
            if State.customBox.window ~= nil then destroyCustomBox() end -- Cleans up a window made only in part.
            return
        end
    end
    if not State.customBox.wanted then
        State.customBox.wanted = true
        State.customBox.shownLine = false -- Makes the next render start at the top.
        State.pending.customBox = true
        -- A window made during a rebuild is shown once drawn.
        if not State.swapping then State.customBox.window:Show() end
    end
    State.customBox.flow:applyPendingScroll()
    NativePlus.followContinuePress()
end

-- Places Native +'s head rings again when the heads change, redrawing the text only if its room changed.
function CustomBox.headsChanged()
    if placeContent() then State.pending.customBox = true end
end

return CustomBox
