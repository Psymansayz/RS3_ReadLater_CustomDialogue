-- The reader's state shared by its modules (src/ui/reader.lua and the ones it's split into): its windows
-- and tabs, the flows drawn on them, what's waiting to be drawn again, and the Reader table itself (its
-- public functions).

local State = {}

-- The public module: what main.lua and the tests use.
State.Reader = {}

State.RENDER_INTERVAL = 0.15 -- at most one rebuild of a tab per this many seconds (e.g. while dragging a slider)
State.OPEN_RETRY = 1.0       -- seconds between attempts to make a window while it can't be made yet

State.PrettyUI = nil
-- The windows, by the key they're made with ("reader", "separate:dialogue", "separate:books", "active"): a record
-- each, { window, kind, ... }. kind is "reader" (the reader), "panel" (a tab in a NIS panel of its own: reader.lua's
-- createSeparate) or "active" (the current dialogue's window: its record is State.active). A window hidden for a
-- cutscene has cutsceneHidden on its record (reader.lua).
State.windows = {}
State.tabs = nil             -- the reader's tabs
State.tabKeys = {}           -- the reader's tab index -> key
State.closeLocked = nil     -- the window whose X is hidden while the game's dialogue box is under it
State.openTabKey = "dialogue" -- the reader's tab shown (kept when it's made again)
State.wantOpen = false       -- the reader should be open (made again when it can be)
State.readerClosed = false   -- its last tab closed while a tab's own panel stays open: only the reader hidden
State.swapping = false       -- windows made again replacing old ones: the new ones made hidden till drawn (tickSwap)

-- What each page is filtered by ("": not filtered), kept when the windows are made again.
State.search = { dialogue = "", books = "" }

-- Each tab's flow while its page is made, by key: the Dialogue and Books tabs' (src/ui/flow.lua), and the Settings
-- page's scroll state ({ page, follow }: it isn't laid out by a flow). Each tab module makes and forgets its own.
State.flows = {}
State.frame = 0              -- frames counted by Reader.tick (a scroll asked for in one is done on the next)
State.selectedBook = nil     -- key of the book shown on the Books tab (History.bookKey, or BooksTab.BLANK_BOOK)
-- The Settings page's: updates (what SettingsPage.refresh runs), and controls changed from elsewhere
State.settingsControls = nil
State.nativeHeads = nil -- the dialogue box's chat heads (Capture.heads), for Native +
State.replaceLocked = false  -- a dialogue box is up, so the Dialogue box mode can't be changed

-- Tabs (and the current dialogue's window) waiting to be drawn again, and how long since the last time.
State.pending = { dialogue = false, books = false, active = false }
-- The Dialogue and Books pages that changed while not on screen (another tab shown, the reader closed with its X or
-- hidden for a cutscene, or resized meanwhile): drawn once they're shown (key -> true), not while nobody sees them.
State.drawWhenShown = {}
State.sinceRender = State.RENDER_INTERVAL

-- The Dialogue tab's view, where it was being read, kept while the windows are made again (the view for its next
-- page's first render is that page's flow.view: dialogue_tab.lua).
State.savedView = nil

-- "Custom dialogue box" (Dialogue box): that window's state, and its record in State.windows while it's made.
-- { window, kind, top, flow, shown, title, bands, backdrop, ... }
State.active = {}

-- The window made with this key (State.windows), or nil.
function State.windowOf(key)
    local record = State.windows[key]
    return record and record.window
end

-- Clicks let through the windows to the game's dialogue buttons laid under them (src/ui/pass_through.lua).
State.passThrough = nil

local Capture = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local GameIDs = require("src/game/game_ids")
local History = require("src/data/history")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local WindowStyle = require("src/ui/window_style")

local RENDER_INTERVAL = State.RENDER_INTERVAL

-- Whether a conversation can still go on (a few seconds, or until the player does something else): the dialogue
-- or chatbox scene in progress. Such a conversation is not pruned (main.lua), nor deleted by "Clear dialogue".
function State.stillGoing(conversation)
    return (conversation == History.currentConversation() and Capture.conversationGoing())
        or conversation == Chatbox.conversation()
end

-- Layout

local PAD = 12               -- the pages' margins
local SCROLLBAR_RESERVE = 22 -- room kept on the right for a page's scrollbar
local SCROLLBAR_WIDTH = 18   -- PrettyUI's scrollbar and the gap before it (src/core/scroll.lua)
local TOOLTIP_WIDTH = 300
local PANEL_PAD = 8          -- inside a conversation's panel
local ICON_SIZE = 20
local OPTION_HIT_PAD = 6     -- extra width past an option's text that still picks it
-- PrettyUI 1.4.0's window measurements (src/window.lua).
local TITLE_BAR = WindowStyle.TITLE_BAR
local TAB_ROW = 42 -- PrettyUI's tab row (its tabs' baseline), from the top of the tabs
local TABS_TOP = 4 -- the tabs' top, below the title bar


-- Colours and fonts

-- A colour's (0xRRGGBBAA) brightness as the eye sees it, 0 to 255.
function State.brightness(colour)
    local r, g, b = (colour >> 24) & 0xFF, (colour >> 16) & 0xFF, (colour >> 8) & 0xFF
    return (r * 299 + g * 587 + b * 114) / 1000
end

local function dimmed(colour)
    return (colour & 0xFFFFFF00) | 0xA0
end


-- The fonts lines are drawn in: body (the text), bold (the text in bold: an option under the
-- mouse) and name (names and headings, in a font of their own if one is picked).
local function textStyle()
    return { body = Settings.font(false), bold = Settings.font(true), name = Settings.nameFont() }
end

local activeWindowOn = Settings.activeWindowOn

-- Whether a separate tab's panel is up with its page made: enabled, and its tab the one picked if it's in
-- a group (PrettyUI makes the content of the picked one only).
local function separateShown(key)
    local panel = State.windowOf("separate:" .. key)
    return panel ~= nil and panel.content ~= nil and panel.root.hidden ~= true
end

-- The key of the window the dialogue is picked and continued in (liveTarget), as the windows are made
-- with it (WindowStyle.parentLayer): the current dialogue's own window, the separate dialogue window, or
-- the reader.
local function targetKey()
    if activeWindowOn() then return "active" end
    if Settings.values.separateDialogue then return "separate:dialogue" end
    return "reader"
end

-- That window's key while the game's dialogue box is replaced (laid under it), or nil.
local function replaceTarget()
    return Settings.replacing() and targetKey() or nil
end

-- Where the dialogue in progress is picked and continued, and the game's dialogue box laid under:
-- the current dialogue's own window when that's on, else the separate Dialogue panel or the reader.
-- Returns its window, its flow and whether it's on screen.
local function liveTarget()
    if activeWindowOn() then return State.active.window, State.active.flow, State.active.shown == true end
    local panel = State.windowOf("separate:dialogue")
    local flow = State.flows.dialogue
    if panel ~= nil then return panel, flow, State.wantOpen and separateShown("dialogue") end
    -- (the Dialogue tab closed with the reader's X: not shown; the game's box comes back)
    local reader = State.windowOf("reader")
    return reader, flow, State.wantOpen and not State.readerClosed and reader ~= nil and flow ~= nil
end

-- The page's scroll wheel handler bound to one of our components on it (PrettyUI's own forwarding id), so
-- the wheel over it scrolls the page.
local function bindWheel(component, page)
    component:Subscribe(ui.Hook.ONSCROLLWHEEL, "prettyui_scroll_forward", page._onScrollWheel)
end

local function refreshScroll(page)
    page._scroll:Refresh()
end

-- The part of a page on screen: its scroll area (a tab page's own layer also holds its search bar).
local function viewArea(page)
    return page._scroll.root
end

local function noMatches(flow, query, what)
    flow:Add("No " .. what .. " with \"" .. TextClean.escape(query) .. "\".",
        { font = Settings.font(false), colour = dimmed(Settings.values.textColour), indent = PAD })
end

-- A flow's page over a window or a NIS panel (what Flow expects of a tab page): its scroll area, and the owner's
-- methods (SetContentHeight, SetScrollPosition, Add...) called on the owner, each made once when first used. Made
-- again whenever the owner's content is (its scroll area is new each time).
function State.pageOver(owner)
    local page = {
        content = owner.content, root = owner._scroll.root, _scroll = owner._scroll,
        _onScrollWheel = owner._onScrollWheel,
    }
    return setmetatable(page, { __index = function(self, key)
        local value = owner[key]
        if type(value) ~= "function" then return value end
        local bound = function(_, ...) return owner[key](owner, ...) end -- (the owner's method as it is when called)
        rawset(self, key, bound)
        return bound
    end })
end

-- A window made once it can be (the reader, the current dialogue's window): make() returns whether it was, false
-- while the layer it goes in isn't there yet, and it's tried again every OPEN_RETRY seconds meanwhile, not every
-- frame. opening: { wait = seconds till the next try }, set to 0 to try at once. Making a window and building its
-- pages is a boundary: an error is reported and returns failed (true) as well, and nothing is tried again until the
-- caller sets opening.wait back, rather than failing every second. Returns made, failed.
function State.openWhenPossible(opening, dt, what, make)
    if opening.wait > 0 then
        opening.wait = opening.wait - dt
        return false, false
    end
    local ok, made = pcall(make)
    if ok and made then return true, false end
    if ok then
        opening.wait = State.OPEN_RETRY
        return false, false
    end
    print("[read_later] could not open the " .. what .. ": " .. tostring(made))
    opening.wait = math.huge
    return false, true
end

-- The Dialogue tab's place among the reader's tabs, or nil if it isn't one of them.
function State.dialogueTabIndex()
    for index, key in ipairs(State.tabKeys) do
        if key == "dialogue" then return index end
    end
    return nil
end

-- Sprites and drawing again

-- The game's sprites by their id.Sprite names (one the game doesn't know: nil, and reported on dev).
local spriteID = GameIDs.sprite

local SPRITES = {
    collapsed = spriteID("RS3_ICON_DIRECTION_RIGHT_32PX_2"),
    expanded = spriteID("RS3_ICON_DIRECTION_DOWN_32PX_2"),
    delete = spriteID("RS3_BTN_MODAL_WINDOW_1_CLOSE_NML"),
    deleteHover = spriteID("RS3_BTN_MODAL_WINDOW_1_CLOSE_OVR"),
    info = spriteID("RS3_ICON_INFO_21PX_2"),
    infoHover = spriteID("RS3_ICON_INFO_21PX_3"),
}

-- A tab (or "active": the current dialogue's window) drawn again on the next render.
-- (the current dialogue's own window is drawn again only for a new line: Reader.dialogueChanged; searching,
-- expanding or deleting on the Dialogue tab doesn't change it)
local function renderSoon(what)
    State.pending[what] = true
    State.sinceRender = RENDER_INTERVAL
end

-- Views drawn again for a setting that changes how they look: any of "dialogue", "books" and "active". Nothing
-- drawn before is kept (the Dialogue tab's kept panels go by State.renderGeneration).
State.renderGeneration = 0
local function restyle(...)
    State.renderGeneration = State.renderGeneration + 1
    for _, what in ipairs({ ... }) do State.pending[what] = true end
end

local function requestRenderAll()
    restyle("dialogue", "books", "active")
end

State.ICON_SIZE = ICON_SIZE
State.OPTION_HIT_PAD = OPTION_HIT_PAD
State.PAD = PAD
State.PANEL_PAD = PANEL_PAD
State.SCROLLBAR_RESERVE = SCROLLBAR_RESERVE
State.SCROLLBAR_WIDTH = SCROLLBAR_WIDTH
State.SPRITES = SPRITES
State.TABS_TOP = TABS_TOP
State.TAB_ROW = TAB_ROW
State.TITLE_BAR = TITLE_BAR
State.TOOLTIP_WIDTH = TOOLTIP_WIDTH
State.bindWheel = bindWheel
State.dimmed = dimmed
State.liveTarget = liveTarget

-- Whether a combo box's change event is a selection.
function State.isSelected(eventType)
    return eventType == ui.SelectionChangeEvent.SELECTED
end

-- Whether a tab's page is on screen: in its own panel while that shows, or in the reader while it shows that tab. (The
-- windows being made again count as showing: drawn before they're shown, State.swapping.)
function State.tabOnScreen(key)
    if State.windows["separate:" .. key] ~= nil then return State.swapping or separateShown(key) end
    local reader = State.windowOf("reader")
    return reader ~= nil and (State.swapping or reader.root.hidden ~= true) and State.openTabKey == key
end
State.noMatches = noMatches
State.refreshScroll = refreshScroll
State.targetKey = targetKey
State.replaceTarget = replaceTarget
State.renderSoon = renderSoon
State.restyle = restyle
State.requestRenderAll = requestRenderAll

-- Whether the Dialogue box menu is greyed out: while a dialogue box is up (State.replaceLocked), and while the mode
-- can only be the game's own (its full-screen boxes, or the boxes not read).
function State.dialogueMenuDisabled()
    local values = Settings.values
    return State.replaceLocked or Settings.fullScreenDialogue or not values.readDialogueBoxes
end

-- The background of what stands in for the game's dialogue box (the custom dialogue box, and the dialogue picked in
-- the reader): its colour, always fully opaque, and the game's background sprite to draw over it, or nil. With the
-- game's picture chosen the colour is its overall tone (for the text's shadow); if the game doesn't know the
-- sprite, the colour chosen shows instead.
local backgroundSprite = nil -- (looked up on first use: false if the game doesn't know it)
function State.boxBackground()
    local values = Settings.values
    if values.gameBackground then
        if backgroundSprite == nil then backgroundSprite = spriteID("RS3_UI_DIALOGUE_BACKGROUND") or false end
        if backgroundSprite then return Settings.GAME_BACKGROUND_TONE, backgroundSprite end
    end
    return (values.activeBackground & 0xFFFFFF00) | 0xFF, nil
end
State.textStyle = textStyle
State.viewArea = viewArea

return State
