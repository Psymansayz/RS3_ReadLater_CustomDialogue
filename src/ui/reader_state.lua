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
State.sinceOpenAttempt = State.OPEN_RETRY
State.layoutPending = false  -- a tab made separate or put back, or closed: the windows made again on the next frame
State.rebuildAllPending = false -- settings restored: every window (the chat head panels too) made again next frame
State.lastWidth, State.lastHeight = nil, nil -- the reader's size last laid out

-- What each page is filtered by ("": not filtered), kept when the windows are made again.
State.search = { dialogue = "", books = "" }

State.dialogueFlow = nil     -- the Dialogue tab's flow
State.bookFlow = nil         -- the Books tab's flow
State.bookCombo = nil        -- the Books tab's dropdown
State.selectedBook = nil     -- key of the book shown on the Books tab (History.bookKey, or Reader.BLANK_BOOK)
State.suppressBookCombo = false -- the dropdown being filled: its change events ignored
State.settingsControls = nil -- the Settings page's controls changed from elsewhere
State.replaceLocked = false  -- a dialogue box is up, so "replace native dialogue UI" can't be changed

-- Tabs (and the current dialogue's window) waiting to be drawn again, and how long since the last time.
State.pending = { dialogue = false, books = false, active = false }
State.sinceRender = State.RENDER_INTERVAL

-- The Dialogue tab's view: firstDialogueRender, the window just made (start at the end where new things
-- are); savedView, where it was being read, kept while the windows are made again; pendingView, that
-- view for the first rebuild of the new window.
State.firstDialogueRender = true
State.savedView = nil
State.pendingView = nil

-- "Show the current dialogue in its own window": that window's state. { window, flow, shown, size, title,
-- bands, backdrop, ... }
State.active = {}

-- Clicks let through the windows to the game's dialogue buttons laid under them (src/ui/pass_through.lua).
State.passThrough = nil

local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local WindowStyle = require("src/ui/window_style")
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
-- PrettyUI 1.2.0's window measurements (src/window.lua).
local TITLE_BAR = 32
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
    local values = Settings.values
    if not values.npcNameColours or name == nil or name == "" then return values.accentColour end
    return hsvColour(nameHue(name:lower()), NAME_SATURATION, NAME_VALUE)
end
Reader.npcColour = npcColour -- for tests

-- Clicks and the mouse wheel

-- Clicks through the reader to the game ("let clicks through the reader"), but on its panels that open
-- and close and its controls.
local function readerClickThrough()
    return Settings.values.readerClickThrough == true
end

-- The reader's own parts let clicks through, or take them again (its tab pages: tickPageInput).
-- A separate window's scroll area is also its page's, so the pages' last setting is forgotten here and
-- set again on the next frame.
local function applyClickThrough()
    if State.window == nil then return end
    WindowStyle.setClickThrough(State.window, readerClickThrough())
    for _, own in pairs(State.separate) do WindowStyle.setClickThrough(own.window, readerClickThrough()) end
    for _, page in pairs(State.pages) do page.letThrough = nil end
end

-- Every frame while the reader is up: a tab page with a scrollbar always takes the mouse, so the wheel
-- over it scrolls it and never zooms the camera; one that fits lets clicks through with the rest of the
-- reader. A page clicks are being let through to the game's dialogue buttons on (State.passThrough) is
-- left as that has it (and put back as tickPageInput left it when that stops). page.letThrough: what
-- was set last.
-- Limitation: the game has one switch for clicks and the wheel together, and the wheel can't be caught
-- before it acts (the first notch would always zoom), so a page can't let one through and keep the other.
local function tickPageInput()
    if State.window == nil then return end
    local through = readerClickThrough()
    local passing = State.passThrough ~= nil and State.passThrough.flow.page or nil
    for _, page in pairs(State.pages) do
        if page ~= passing then
            local scroll = page._scroll
            local let = through and not scroll.scrollbarVisible
            if page.letThrough ~= let then
                page.letThrough = let
                scroll.root.clickthrough, scroll.viewport.clickthrough, scroll.content.clickthrough = let, let, let
            end
        end
    end
end

local function activeWindowOn()
    return Settings.values.activeDialogueWindow == true
end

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

-- Search

-- Text as it's matched (plain, lower case).
local function searchText(text)
    return TextClean.plain(text or ""):lower()
end

-- Search matches in text ready to show (escaped, or the game's markup) in the search colour, ignoring
-- case. Tags are stepped over (<lt> and <gt> are a character each); the game's colour a match cuts
-- through is left out of the match and put back after it. query: lower case, as searchText makes it.
local function highlight(text, query)
    if query == nil or query == "" then return text end
    local shown, starts, ends = {}, {}, {}
    local i = 1
    while i <= #text do
        local close = text:sub(i, i) == "<" and text:find(">", i, true) or nil
        if close ~= nil then
            local tag = text:sub(i + 1, close - 1):lower()
            if tag == "lt" or tag == "gt" then
                local at = #shown + 1
                shown[at], starts[at], ends[at] = tag == "lt" and "<" or ">", i, close
            end
            i = close + 1
        else
            local at = #shown + 1
            shown[at], starts[at], ends[at] = text:sub(i, i):lower(), i, i
            i = i + 1
        end
    end
    local plain = table.concat(shown)
    local colour = ("<col=%06x>"):format(Settings.values.searchColour >> 8)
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

-- Search: a conversation matches if the searched text is in its title (the panel's header: who it was
-- with, or "Game message", "Narration"...), a speaker's name, or a line (its options too), ignoring case.
-- text may be nil (a line with no speaker).
-- Saved text is already plain, so it is only lower-cased.
local function lineMatches(text, query)
    return text ~= nil and text:lower():find(query, 1, true) ~= nil
end

local function noMatches(flow, query, what)
    flow:Add("No " .. what .. " with \"" .. TextClean.escape(query) .. "\".",
        { font = Settings.font(false), colour = dimmed(Settings.values.textColour), indent = PAD })
end

-- Sprites and drawing again

-- The game's sprite by its id.Sprite name, or nil (the game's sprite table is the boundary here).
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

-- A tab (or "active": the current dialogue's window) drawn again on the next render.
local function renderSoon(what)
    State.pending[what] = true
    if what == "dialogue" then State.pending.active = true end -- its own window shows it too
    State.sinceRender = RENDER_INTERVAL
end

-- Everything drawn again (a setting that changes how it all looks).
local function requestRenderAll()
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
State.applyClickThrough = applyClickThrough
State.bindWheel = bindWheel
State.dimmed = dimmed
State.highlight = highlight
State.lineMatches = lineMatches
State.liveTarget = liveTarget
State.separateShown = separateShown
State.noMatches = noMatches
State.npcColour = npcColour
State.readerClickThrough = readerClickThrough
State.refreshScroll = refreshScroll
State.renderSoon = renderSoon
State.requestRenderAll = requestRenderAll
State.searchText = searchText
State.shifted = shifted
State.textStyle = textStyle
State.tickPageInput = tickPageInput
State.viewArea = viewArea

return State
