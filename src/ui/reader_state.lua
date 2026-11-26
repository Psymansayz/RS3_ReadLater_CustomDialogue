-- The state shared by the reader's modules: its windows and tabs, the flows drawn on them, what is waiting to be
-- drawn again, and the public Reader table. It also holds the layout sizes and small helpers those modules share.

local Capture = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local GameIDs = require("src/game/game_ids")
local History = require("src/data/history")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local WindowStyle = require("src/ui/window_style")

local State = {}

-- The public module that main.lua and the tests use.
State.Reader = {}

State.RENDER_INTERVAL = 0.15 -- The shortest time between redraws of a tab, in seconds.

State.PrettyUI = nil
-- The open windows by key, each with a record saying what kind of window it is.
State.windows = {}
State.tabs = nil             -- The reader's tabs.
State.tabKeys = {}           -- The key of each of the reader's tabs, in order.
-- The window whose close button is hidden while the game's dialogue box is under it.
State.closeHiddenWindow = nil
State.openTabKey = "dialogue" -- The reader's tab on show.
State.wantOpen = false       -- Whether the reader should be open.
State.readerClosed = false   -- Whether only the reader is hidden while a tab's own panel stays open.
State.swapping = false       -- Whether new windows are being made to replace the old ones.

-- The search text each page is filtered by.
State.searchText = { dialogue = "", books = "" }

-- The flow or scroll state of each tab while its page exists.
State.flows = {}
State.frame = 0              -- A frame counter, used to put a scroll off until the next frame.
State.selectedBookKey = nil  -- The key of the book shown on the Books tab.
-- The Settings page's update functions, rerun when what its controls depend on changes.
State.settingsUpdates = nil
State.nativeHeads = nil -- The dialogue box's chat heads, for the Native + style.
State.replaceLocked = false  -- Whether a dialogue box is up, which stops the dialogue box mode being changed.

-- The views waiting to be drawn again.
State.pending = { dialogue = false, books = false, active = false }
-- The pages that changed while hidden, to be drawn once they are shown.
State.drawWhenShown = {}
State.sinceRender = State.RENDER_INTERVAL

-- Where the Dialogue tab was being read, kept while the windows are made again.
State.savedView = nil

-- The state of the current dialogue's own window.
State.active = {}

-- Returns the window made with this key, or nil.
function State.windowOf(key)
    local record = State.windows[key]
    return record and record.window
end

-- The key of a tab's separate panel.
function State.separateKey(key)
    return "separate:" .. key
end

-- Whether a conversation may still continue, which protects it from being pruned or cleared.
function State.stillGoing(conversation)
    return (conversation == History.currentConversation() and Capture.conversationGoing())
        or conversation == Chatbox.conversation()
end

-- Layout

State.PAD = 12               -- The pages' margins.
State.SCROLLBAR_RESERVE = 22 -- The room kept on the right for a page's scrollbar.
State.SCROLLBAR_WIDTH = 18   -- The width of PrettyUI's scrollbar and the gap before it.
State.TOOLTIP_WIDTH = 300
State.PANEL_PAD = 8          -- The padding inside a conversation's panel.
State.ICON_SIZE = 20
State.OPTION_HIT_PAD = 6     -- The extra width past an option's text that still picks it.
-- PrettyUI's window measurements.
State.TITLE_BAR = WindowStyle.TITLE_BAR
State.TAB_ROW = 42 -- The height of PrettyUI's tab row.
State.TABS_TOP = 4 -- The gap between the title bar and the tabs.


-- Colours and fonts

-- How bright a colour looks to the eye, from 0 to 255.
function State.brightness(colour)
    local r, g, b = (colour >> 24) & 0xFF, (colour >> 16) & 0xFF, (colour >> 8) & 0xFF
    return (r * 299 + g * 587 + b * 114) / 1000
end

function State.dimmed(colour)
    return (colour & 0xFFFFFF00) | 0xA0
end


-- The fonts for body text, bold text and names, from the current settings.
function State.textStyle()
    return { body = Settings.font(false), bold = Settings.font(true), name = Settings.nameFont() }
end

local activeWindowOn = Settings.activeWindowOn

-- Whether a tab's separate panel is showing with its page built.
local function separateShown(key)
    local panel = State.windowOf(State.separateKey(key))
    return panel ~= nil and panel.content ~= nil and panel.root.hidden ~= true
end

-- The key of the window the player picks and continues dialogue in.
function State.targetKey()
    if activeWindowOn() then return "active" end
    if Settings.values.separateDialogue then return State.separateKey("dialogue") end
    return "reader"
end

-- The key of that window while the game's dialogue box sits under it, or nil.
function State.replaceTarget()
    return Settings.replacing() and State.targetKey() or nil
end

-- Returns the window the dialogue in progress is picked in, its flow and whether it is on screen.
function State.targetWindow()
    if activeWindowOn() then return State.active.window, State.active.flow, State.active.shown == true end
    local panel = State.windowOf(State.separateKey("dialogue"))
    local flow = State.flows.dialogue
    if panel ~= nil then return panel, flow, State.wantOpen and separateShown("dialogue") end
    -- A Dialogue tab closed with the reader's X isn't shown, so the game's box comes back.
    local reader = State.windowOf("reader")
    return reader, flow, State.wantOpen and not State.readerClosed and reader ~= nil and flow ~= nil
end

-- Makes the mouse wheel scroll the page while it is over one of our components.
function State.bindWheel(component, page)
    component:Subscribe(ui.Hook.ONSCROLLWHEEL, "prettyui_scroll_forward", page._onScrollWheel)
end

function State.refreshScroll(page)
    page._scroll:Refresh()
end

-- The visible part of a page, which is its scroll area.
function State.viewArea(page)
    return page._scroll.root
end

function State.addNoMatches(flow, query, what)
    flow:Add("No " .. what .. " with \"" .. TextClean.escape(query) .. "\".",
        { font = Settings.font(false), colour = State.dimmed(Settings.values.textColour), indent = State.PAD })
end

-- Wraps a window or NIS panel so a flow can draw on it as if it were a tab page.
function State.pageOver(owner)
    local page = {
        content = owner.content, root = owner._scroll.root, _scroll = owner._scroll,
        _onScrollWheel = owner._onScrollWheel,
    }
    return setmetatable(page, { __index = function(self, key)
        local value = owner[key]
        if type(value) ~= "function" then return value end
        local bound = function(_, ...) return owner[key](owner, ...) end -- Looks the method up on every call.
        rawset(self, key, bound)
        return bound
    end })
end

-- Makes a window through PrettyUI, printing the error and returning false if that fails.
function State.makeWindow(what, make)
    local ok, problem = pcall(make)
    if not ok then print("[read_later] could not open the " .. what .. ": " .. tostring(problem)) end
    return ok
end

-- The Dialogue tab's place among the reader's tabs, or nil if it isn't one of them.
function State.dialogueTabIndex()
    for index, key in ipairs(State.tabKeys) do
        if key == "dialogue" then return index end
    end
    return nil
end

-- Sprites and drawing again

local spriteID = GameIDs.sprite

-- The game sprites the reader uses.
State.SPRITES = {
    collapsed = spriteID("RS3_ICON_DIRECTION_RIGHT_32PX_2"),
    expanded = spriteID("RS3_ICON_DIRECTION_DOWN_32PX_2"),
    delete = spriteID("RS3_BTN_MODAL_WINDOW_1_CLOSE_NML"),
    deleteHover = spriteID("RS3_BTN_MODAL_WINDOW_1_CLOSE_OVR"),
    info = spriteID("RS3_ICON_INFO_21PX_2"),
    infoHover = spriteID("RS3_ICON_INFO_21PX_3"),
    scanOn = spriteID("ABILITY_ICON_MAGIC_BOOK_24PX"),
    scanOff = spriteID("ABILITY_ICON_MAGIC_BOOK_24PX_INACTIVE"),
}

-- Marks a view to be drawn again on the next render.
function State.renderSoon(what)
    State.pending[what] = true
    State.sinceRender = State.RENDER_INTERVAL
end

-- Redraws the given views from scratch after a setting that changes how they look.
State.renderGeneration = 0
function State.restyle(...)
    State.renderGeneration = State.renderGeneration + 1
    for _, what in ipairs({ ... }) do State.pending[what] = true end
end

-- Whether a dropdown's change event is a selection.
function State.isSelected(eventType)
    return eventType == ui.SelectionChangeEvent.SELECTED
end

-- Whether a tab's page is on screen, either in its own panel or in the reader.
function State.tabOnScreen(key)
    if State.windows[State.separateKey(key)] ~= nil then return State.swapping or separateShown(key) end
    local reader = State.windowOf("reader")
    return reader ~= nil and (State.swapping or reader.root.hidden ~= true) and State.openTabKey == key
end

-- Returns the background colour for our stand-in dialogue box and the game's background sprite, or nil.
local backgroundSprite = nil -- Looked up on first use.
function State.boxBackground()
    local values = Settings.values
    if values.gameBackground then
        if backgroundSprite == nil then backgroundSprite = spriteID("RS3_UI_DIALOGUE_BACKGROUND") or false end
        if backgroundSprite then return Settings.GAME_BACKGROUND_TONE, backgroundSprite end
    end
    return (values.activeBackground & 0xFFFFFF00) | 0xFF, nil
end

return State
