-- The reader's state shared by its modules (src/ui/reader.lua and the ones it's split into): its windows
-- and tabs, the flows drawn on them, what's waiting to be drawn again, and the Reader table itself (its
-- public functions and the hooks main.lua sets on it).

local State = {}

-- The public module: what main.lua and the tests use, and the hooks they set on it.
State.Reader = {}

State.RENDER_INTERVAL = 0.15 -- at most one rebuild of a tab per this many seconds (e.g. while dragging a slider)
State.OPEN_RETRY = 1.0       -- seconds between attempts to make the reader while it can't be made yet

State.PrettyUI = nil
State.window = nil           -- the reader's window
State.tabs = nil             -- its tabs
State.pages = {}             -- key -> the page a tab's contents are built on (in the reader's tabs, or its own
                             -- panel while PrettyUI has its content made)
State.tabKeys = {}           -- the reader's tab index -> key
State.separate = {}          -- key -> { window (its NIS panel), tab, top, width, height }: a tab in a panel of its own
State.closeLocked = nil     -- the window whose X is hidden while the game's dialogue box is under it
State.openTabKey = "dialogue" -- the reader's tab shown (kept when it's made again)
State.wantOpen = false       -- the reader should be open (made again when it can be)
State.readerClosed = false   -- its last tab closed while a tab's own panel stays open: only the reader hidden
State.boxGoneFor = math.huge -- seconds since a dialogue box was last on screen (Reader.tick; 0 while one is)
State.swapping = false       -- windows made again replacing old ones: the new ones made hidden till drawn (tickSwap)
State.inCutscene = false     -- a cutscene playing: the windows hidden but the one needed (Reader.hiddenForCutscene)
State.madeOnTop = nil        -- the key of the window made to be on top (Reader.targetChanged), nil for none
State.sinceOpenAttempt = State.OPEN_RETRY
State.lastWidth, State.lastHeight = nil, nil -- the reader's size last laid out

-- What each page is filtered by ("": not filtered), kept when the windows are made again.
State.search = { dialogue = "", books = "" }

State.dialogueFlow = nil     -- the Dialogue tab's flow
State.bookFlow = nil         -- the Books tab's flow
State.bookCombo = nil        -- the Books tab's dropdown
State.selectedBook = nil     -- key of the book shown on the Books tab (History.bookKey, or Reader.BLANK_BOOK)
State.suppressBookCombo = false -- the dropdown being filled: its change events ignored
-- The Settings page's: updates (what SettingsPage.refresh runs), and controls changed from elsewhere
State.settingsControls = nil
State.nativeHeads = nil -- the dialogue box's chat heads (Capture.heads), for Native +
State.replaceLocked = false  -- a dialogue box is up, so the Dialogue box mode can't be changed

-- Tabs (and the current dialogue's window) waiting to be drawn again, and how long since the last time.
State.pending = { dialogue = false, books = false, active = false }
-- The reader's tabs not shown as it was resized: drawn for the new size once they're opened (key -> true).
State.resizedHidden = {}
State.sinceRender = State.RENDER_INTERVAL

-- The Dialogue tab's view: savedView, where it was being read, kept while the windows are made again;
-- pendingView, the view for the next render (that view in a new window, or the newest end: { stick = true }).
State.savedView = nil
State.settingsScroll = nil -- the Settings page's scroll, kept while the windows are made again
State.pendingView = nil

-- "Custom dialogue box" (Dialogue box): that window's state. { window, flow, shown, size, title,
-- bands, backdrop, ... }
State.active = {}

-- Clicks let through the windows to the game's dialogue buttons laid under them (src/ui/pass_through.lua).
State.passThrough = nil

local GameIDs = require("src/game/game_ids")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local WindowStyle = require("src/ui/window_style")
local NameColours = require("src/ui/name_colours")
local SearchText = require("src/ui/search_text")
local Reader = State.Reader

local RENDER_INTERVAL = State.RENDER_INTERVAL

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

-- The reader's tabs. Dialogue and Books can each be a NIS panel of its own instead ("separate dialogue
-- window", "separate books window": setting; geometry: its first place, as PrettyUI keeps it from then
-- on); Settings stays in the reader.
local TABS = {
    { key = "dialogue", label = "Dialogue", setting = "separateDialogue", geometry = "dialogueWindow" },
    { key = "books", label = "Books", setting = "separateBooks", geometry = "booksWindow" },
    { key = "settings", label = "Settings" },
}

-- Colours and fonts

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

local activeWindowOn = Settings.activeWindowOn

-- Whether a separate tab's panel is up with its page made: enabled, and its tab the one picked if it's in
-- a group (PrettyUI makes the content of the picked one only).
local function separateShown(key)
    local own = State.separate[key]
    return own ~= nil and own.window.content ~= nil and own.window.root.hidden ~= true
end

-- Where the dialogue in progress is picked and continued, and the game's dialogue box laid under:
-- the current dialogue's own window when that's on, else the separate Dialogue panel or the reader.
-- Returns its window, its flow and whether it's on screen.
local function liveTarget()
    if activeWindowOn() then return State.active.window, State.active.flow, State.active.shown == true end
    local own = State.separate.dialogue
    if own ~= nil then return own.window, State.dialogueFlow, State.wantOpen and separateShown("dialogue") end
    -- (the Dialogue tab closed with the reader's X: not shown; the game's box comes back)
    return State.window, State.dialogueFlow,
        State.wantOpen and not State.readerClosed and State.window ~= nil and State.dialogueFlow ~= nil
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

-- Everything drawn again (a setting that changes how it all looks).
State.renderGeneration = 0 -- (bumped when everything is drawn again: nothing drawn before is kept)
local function requestRenderAll()
    State.renderGeneration = State.renderGeneration + 1
    State.pending.dialogue = true
    State.pending.books = true
    State.pending.active = true
end

State.ICON_SIZE = ICON_SIZE
State.OPTION_HIT_PAD = OPTION_HIT_PAD
State.PAD = PAD
State.PANEL_PAD = PANEL_PAD
State.SCROLLBAR_RESERVE = SCROLLBAR_RESERVE
State.SCROLLBAR_WIDTH = SCROLLBAR_WIDTH
State.SPRITES = SPRITES
State.TABS = TABS
State.TABS_TOP = TABS_TOP
State.TAB_ROW = TAB_ROW
State.TITLE_BAR = TITLE_BAR
State.TOOLTIP_WIDTH = TOOLTIP_WIDTH
State.activeWindowOn = activeWindowOn
State.bindWheel = bindWheel
State.dimmed = dimmed
State.highlight = SearchText.highlight
State.entryMatches = SearchText.entryMatches
State.liveTarget = liveTarget
State.separateShown = separateShown
State.noMatches = noMatches
State.npcColour = NameColours.npcColour
State.refreshScroll = refreshScroll
State.renderSoon = renderSoon
State.requestRenderAll = requestRenderAll
State.searchText = SearchText.plain
State.shifted = shifted

-- Whether the Dialogue box menu is greyed out: while a dialogue box is up (State.replaceLocked), and while the mode
-- can only be the game's own (its full-screen boxes, or the boxes not read).
function State.dialogueMenuDisabled()
    local values = Settings.values
    return State.replaceLocked or values.gameFullScreenDialogue or not values.readDialogueBoxes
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
