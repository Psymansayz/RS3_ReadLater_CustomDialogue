-- The state shared by the reader's modules: its windows and tabs, the flows drawn on them, what is waiting to be
-- drawn again, and the public Reader table. It also holds the layout sizes and small helpers those modules share.

local Capture = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local GameIDs = require("src/game/game_ids")
local History = require("src/data/history")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")

local State = {}

-- The public module that main.lua and the tests use.
State.Reader = {}

State.RENDER_INTERVAL = 0.15 -- The shortest time between redraws of a tab, in seconds.

State.PrettyUI = nil
-- The open windows by key, each with a record saying what kind of window it is.
-- A record has window, kind ("reader", "separate" or "customBox"), onTopLayer (the layer it was made in) and
-- cutsceneHidden (hidden for a cutscene, to be shown again after it).
State.windows = {}
State.tabs = nil             -- The reader's tabs.
State.tabKeys = {}           -- The key of each of the reader's tabs, in order.
-- The window whose close button is hidden while the game's dialogue box is under it.
State.closeHiddenWindow = nil
State.openTabKey = "dialogue" -- The reader's tab on show.
-- Whether a book page was saved while the Books tab wasn't on screen, so the tab flashes until it is opened or the
-- book is closed in game.
State.bookWaiting = false
State.wantOpen = false       -- Whether the reader should be open.
State.readerDismissed = false   -- Whether only the reader is hidden while a tab's separate window stays open.
-- Whether new windows are being made to replace the old ones, which stay on screen until the new ones are drawn.
-- reader.lua sets it in step with its own swap record.
State.swapping = false

-- The search text each page is filtered by.
State.searchText = { dialogue = "", books = "" }

-- The flow or scroll state of each tab while its page exists.
-- Dialogue and Books have a Flow; Settings has only { page, pendingScroll }.
State.flows = {}
State.frame = 0              -- A frame counter, used to put a scroll off until the next frame.
State.selectedBookKey = nil  -- The key of the book shown on the Books tab.
-- The Settings page's update functions, rerun when what its controls depend on changes.
State.settingsUpdates = nil
State.nativeHeads = {} -- The dialogue box's chat heads, for the Native + style.
-- Whether a dialogue box is up or just went, which stops the dialogue box mode being changed.
State.replaceLocked = false

-- The views waiting to be drawn again.
State.pending = { dialogue = false, books = false, customBox = false }
-- The pages that changed while hidden, to be drawn once they are shown.
State.renderWhenShown = {}
-- The time since the last render, in seconds. Setting it to the interval lets the next frame render at once.
State.sinceRender = State.RENDER_INTERVAL
-- A count raised by State.restyle. It is part of the key the Dialogue tab keeps a panel by (keepKey in
-- dialogue_tab.lua), so raising it makes every kept panel stale and the next render draws them all from scratch.
State.renderGeneration = 0

-- Where the Dialogue tab was being read, kept while the windows are made again.
State.savedReadingPlace = nil

-- The state of the custom dialogue box.
-- It is also the box's record in State.windows (window, kind, onTopLayer). custom_box.lua adds: flow; shown (wanted
-- up); shownLine (the line last rendered, or false to start the next render at the top); title, titleFont,
-- titleColour, titleHeight, titleBands and ownTitleColour; backgroundLayer, backgroundFill and backgroundPicture;
-- contentInsets (the room Native + took, and the title height it was placed for) and continueShown. Native + keeps
-- its head rings and continue button in native.
State.customBox = {}

-- Returns the window made with this key.
function State.windowOf(key)
    local record = State.windows[key]
    return record and record.window
end

-- The key of a tab's separate window.
function State.separateKey(key)
    return "separate:" .. key
end

-- Conversations

-- Whether a conversation hasn't ended: its box is up, new dialogue would still join it, or its chatbox scene goes on.
-- One that hasn't ended is neither saved nor pruned or cleared.
function State.notEnded(conversation)
    local current = conversation == History.currentConversation()
    return (current and (Capture.conversationJoinable() or Capture.inConversation()))
        or conversation == Chatbox.sceneConversation()
end

-- Windows, and the window dialogue is picked in

-- Whether a tab's separate window is showing with its page built.
local function separateShown(key)
    local separate = State.windowOf(State.separateKey(key))
    return separate ~= nil and separate.content ~= nil and separate.root.hidden ~= true
end

-- The key of the window the player picks and continues dialogue in.
function State.targetKey()
    if Settings.customBoxOn() then return "customBox" end
    if Settings.values.separateDialogue then return State.separateKey("dialogue") end
    return "reader"
end

-- The key of that window while the game's dialogue box sits under it.
function State.replaceTargetKey()
    return Settings.replacing() and State.targetKey() or nil
end

-- The flow of the window the dialogue in progress is picked in.
function State.targetFlow()
    if Settings.customBoxOn() then return State.customBox.flow end
    return State.flows.dialogue
end

-- Returns the window the dialogue in progress is picked in, its flow and whether it is on screen.
function State.targetWindow()
    local flow = State.targetFlow()
    if Settings.customBoxOn() then return State.customBox.window, flow, State.customBox.wanted == true end
    local separate = State.windowOf(State.separateKey("dialogue"))
    if separate ~= nil then return separate, flow, State.wantOpen and separateShown("dialogue") end
    local reader = State.windowOf("reader")
    -- A Dialogue tab closed with the reader's X has no flow and isn't shown, so the game's box comes back.
    return reader, flow, State.wantOpen and not State.readerDismissed and reader ~= nil and flow ~= nil
end

-- Whether a tab's page is on screen, either in its separate window or in the reader. While windows are being
-- swapped, a hidden replacement window counts as on screen, so it is rendered before it takes the old one's place.
function State.tabOnScreen(key)
    if State.windows[State.separateKey(key)] ~= nil then return State.swapping or separateShown(key) end
    local reader = State.windowOf("reader")
    return reader ~= nil and (State.swapping or reader.root.hidden ~= true) and State.openTabKey == key
end

-- Makes a window through PrettyUI.
function State.makeWindow(what, make)
    local ok, problem = pcall(make)
    -- If PrettyUI fails, print why.
    if not ok then print("[read_later] could not open the " .. what .. ": " .. tostring(problem)) end
    return ok
end

-- A tab's place among the reader's tabs, or nil when it is in a window of its own or closed.
function State.tabIndex(key)
    for index, tabKey in ipairs(State.tabKeys) do
        if tabKey == key then return index end
    end
end

-- Layout

State.PAD = 12               -- The pages' margins.
State.SCROLLBAR_RESERVE = 22 -- The room kept on the right for a page's scrollbar, with a margin (see flow.lua).
State.TOOLTIP_WIDTH = 300
State.PANEL_PAD = 8          -- The padding inside a conversation's panel.
State.ICON_SIZE = 20
State.TAB_ROW = 42 -- The height of PrettyUI's tab row.
State.TABS_TOP = 4 -- The gap between the title bar and the tabs.

-- Colours and fonts. A colour is a number in the form 0xRRGGBBAA.

-- How bright a colour looks to the eye, from 0 to 255.
function State.brightness(colour)
    local r, g, b = (colour >> 24) & 0xFF, (colour >> 16) & 0xFF, (colour >> 8) & 0xFF
    return (r * 299 + g * 587 + b * 114) / 1000
end

-- The same colour partly see-through (alpha 0xA0), for notes, narration and other dimmed text.
function State.dimmed(colour)
    return (colour & 0xFFFFFF00) | 0xA0
end

-- The fonts for body text, bold text and names, from the current settings.
function State.textStyle()
    return { body = Settings.textFont(false), bold = Settings.textFont(true), name = Settings.nameFont() }
end

-- Pages. A page, window or panel of PrettyUI's keeps its own scroll controller in _scroll, which the modules read
-- directly (scrollY, scrollHeight, height, contentWidth and its root, the scroll area).

-- Makes the mouse wheel scroll the page while it is over one of our components.
function State.bindWheel(component, page)
    component:Subscribe(ui.Hook.ONSCROLLWHEEL, "prettyui_scroll_forward", page._onScrollWheel)
end

function State.refreshScroll(page)
    page._scroll:Refresh()
end

-- The visible part of a page, which is its scroll area.
function State.scrollArea(page)
    return page._scroll.root
end

function State.addNoMatches(flow, query, what)
    flow:add("No " .. what .. " with \"" .. TextClean.escape(query) .. "\".",
        { font = Settings.textFont(false), colour = State.dimmed(Settings.values.textColour), indent = State.PAD })
end

-- Sprites and rendering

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
    dialogueBackground = spriteID("RS3_UI_DIALOGUE_BACKGROUND"),
}

-- Marks a view to be drawn again on the next render.
function State.renderSoon(what)
    State.pending[what] = true
    State.sinceRender = State.RENDER_INTERVAL -- Lets the next frame render at once.
end

-- Redraws the given views from scratch after a setting that changes how they look. Raising the generation makes
-- the Dialogue tab's kept panels stale.
function State.restyle(...)
    State.renderGeneration = State.renderGeneration + 1
    for _, what in ipairs({ ... }) do State.pending[what] = true end
end

-- Returns the background colour for dialogue standing in for the game's box, and the game's background sprite.
function State.boxBackground()
    local values, sprite = Settings.values, State.SPRITES.dialogueBackground
    -- If the game has no dialogue background sprite, use the picked colour.
    if values.gameBackground and sprite then return Settings.GAME_BACKGROUND_TONE, sprite end
    return (values.boxBackgroundColour & 0xFFFFFF00) | 0xFF, nil
end

return State
