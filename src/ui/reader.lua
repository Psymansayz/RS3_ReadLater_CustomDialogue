-- The reader: Dialogue, Books and Settings tabs in a PrettyUI window (Dialogue and Books each optionally
-- a window of its own), and the public module main.lua drives. The tabs' contents are drawn by their own
-- modules (src/ui/dialogue_tab.lua, books_tab.lua, settings_page.lua; src/ui/flow.lua lays out their text);
-- the current dialogue's own window is src/ui/active_window.lua.

local NumberField = require("src/ui/number_field")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local WindowStyle = require("src/ui/window_style")
local S = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local PassThrough = require("src/ui/pass_through")
local DialogueTab = require("src/ui/dialogue_tab")
local BooksTab = require("src/ui/books_tab")
local SettingsPage = require("src/ui/settings_page")
local ActiveWindow = require("src/ui/active_window")
local Reader = S.Reader
local OPEN_RETRY = S.OPEN_RETRY
local PAD = S.PAD
local PANEL_PAD = S.PANEL_PAD
local RENDER_INTERVAL = S.RENDER_INTERVAL
local SCROLLBAR_RESERVE = S.SCROLLBAR_RESERVE
local TABS = S.TABS
local TABS_TOP = S.TABS_TOP
local TAB_ROW = S.TAB_ROW
local TITLE_BAR = S.TITLE_BAR
local WINDOW_BORDER = ActiveWindow.WINDOW_BORDER

-- Debug hooks (src/debug/reader_debug.lua), set only in debug builds: log(message), settings(page) adds
-- the debug controls to the Settings page.
Reader.debug = nil

-- The reader's tabs closed with its X (key -> true), left out of it until it's next opened.
Reader.closedTabs = {}

-- Set by main.lua: whether the newest conversation is still going (its X stays hidden until done).
Reader.conversationInProgress = nil
-- Set by main.lua: the saved conversation of the chatbox scene in progress (or the latest one), or nil.
Reader.chatConversation = nil
Reader.lastChatConversation = nil
-- Set by main.lua: the game's dialogue box on screen (its interface id), or nil.
Reader.boxOnScreen = nil
-- Set by main.lua: "hide title bars" changed; the windows are made again (with or without them).
Reader.onTitleBarsChanged = nil

-- Window

-- A page over a window of its own, for a separate tab: what a tab's page has (its scroll area, and the
-- window's Add... controls, called on the window).
local function ownWindowPage(w)
    local page = { content = w.content, root = w._scroll.root, _scroll = w._scroll, _onScrollWheel = w._onScrollWheel }
    return setmetatable(page, { __index = function(_, k)
        local value = w[k]
        if type(value) == "function" then return function(_, ...) return value(w, ...) end end
        return value
    end })
end

-- The search on the Dialogue and Books pages: a magnifying glass, in the reader's tab row (at its right,
-- for the tab shown) or in a window of its own beside its X. Clicking it opens a text box to its left;
-- clicking it again (or Enter) filters the page by what's typed. Emptying the box shows everything
-- again at once and closes the box a moment later (SEARCH_HIDE_DELAY), unless it still has the
-- keyboard (then a moment after it loses it), as does clicking the glass with it empty.
-- Limitation: the box can't be given the keyboard from here: it's clicked into to type.
local SEARCH_FIELD_WIDTH, SEARCH_FIELD_HEIGHT = 150, 24
local SEARCH_BUTTON = 24
local SEARCH_GAP = 4
local SEARCH_HIDE_DELAY = 1.5
-- PrettyUI's window close button: its size, its gap from the window's right edge, its top.
local CLOSE_SIZE, CLOSE_RIGHT, CLOSE_TOP = 20, 8, 7
local SEARCH_BESIDE_CLOSE = CLOSE_RIGHT + CLOSE_SIZE + SEARCH_GAP -- from a window's right edge to the glass
local UNTITLED_SEARCH_ROW = 22 -- a window with no title bar: its contents moved down clear of the X and glass

local searchBars = {} -- key -> { bar, field, open, hideIn, focused, inTabs }

-- Workaround: PrettyUI raises its tab buttons after the bar is made (and as they change), covering the
-- open box; so the bar is raised again as it opens and every frame while it's open (tickSearch).
local function raiseSearch(entry)
    pcall(function() entry.bar:MoveToFront() end)
end

local function setSearchOpen(entry, open)
    entry.open, entry.hideIn = open, nil
    if not open then entry.focused = false end
    pcall(function()
        entry.field.root.hidden = not open
        entry.field.root.clickthrough = not open
    end)
    if open then raiseSearch(entry) end
end

-- The width the glass (and the box, when open) takes, for the title drag area to stop short of.
local function searchWidth(entry)
    return SEARCH_BUTTON + (entry.open and SEARCH_FIELD_WIDTH + SEARCH_GAP or 0)
end

-- In the reader's tab row, only the shown tab's. A box left blank closes when its tab is switched away
-- from (one still searching stays open, to come back to).
local function showTabSearch()
    for key, entry in pairs(searchBars) do
        if entry.inTabs then
            pcall(function() entry.bar.hidden = key ~= S.openTabKey end)
            if entry.open and key ~= S.openTabKey and TextClean.plain(entry.field:GetText()) == "" then
                setSearchOpen(entry, false)
            end
        end
    end
end

-- Every frame: boxes emptied a moment ago closed, open boxes kept in front of the tabs, and windows'
-- title drag areas kept off the glass.
local function tickSearch(dt)
    for key, entry in pairs(searchBars) do
        if entry.open then raiseSearch(entry) end
        if entry.hideIn ~= nil then
            entry.hideIn = entry.hideIn - (dt or 0)
            if entry.hideIn <= 0 then
                entry.hideIn = nil
                -- Still typed in: left open, and closed a moment after it loses the keyboard.
                if not entry.focused and TextClean.plain(entry.field:GetText()) == "" then setSearchOpen(entry, false) end
            end
        end
        local own = S.separate[key]
        if own ~= nil and not entry.inTabs then
            pcall(function()
                local w = own.window
                local drag = w.titleDrag
                if drag == nil or w.dragFeedback ~= nil then return end -- (while dragging it covers the screen)
                local width = math.max(0, w.root.width - SEARCH_BESIDE_CLOSE - searchWidth(entry))
                if drag.width ~= width then drag:SetSize(width, drag.height) end
            end)
        end
    end
end

-- host: the tabs' layer (inTabs) or the page's own window's root.
local function addSearchBar(key, page, host, inTabs)
    local y, rightInset, rowHeight
    if inTabs then
        y, rightInset, rowHeight = 0, SEARCH_GAP, TAB_ROW
        -- No title bar: the reader's X is over the tab row's right end (the tabs end where the window's
        -- border starts, as does the X), so the glass goes beside it.
        if Settings.values.hideTitleBars == true then rightInset = CLOSE_SIZE + SEARCH_GAP end
    else
        y, rightInset, rowHeight = CLOSE_TOP, SEARCH_BESIDE_CLOSE, CLOSE_SIZE
        if Settings.values.hideTitleBars == true then
            -- The scroll area is inset by its x at the sides and bottom (the border), and by its y at the top.
            local area = page._scroll.root
            local ax, ay = area.x, area.y
            area:SetPos(ax, ay + UNTITLED_SEARCH_ROW)
            page._scroll:SetSize(-2 * ax, -ay - ax - UNTITLED_SEARCH_ROW, 1.0, 1.0)
            S.refreshScroll(page)
        end
    end
    local width = SEARCH_FIELD_WIDTH + SEARCH_GAP + SEARCH_BUTTON
    local bar = ui.Layer.new(host)
    bar.clickthrough = true
    bar:SetPos(-(width + rightInset), y, 1.0)
    bar:SetSize(width, rowHeight)
    local entry = { bar = bar, inTabs = inTabs }
    raiseSearch(entry) -- (over the tabs, or the window's title)
    local function apply(text)
        text = TextClean.plain(text)
        if text == S.search[key] then return end
        S.search[key] = text
        if key == "dialogue" then S.savedView = nil end
        S.renderSoon(key)
    end
    entry.field = S.PrettyUI.TextField.new(bar, {
        x = 0, y = math.floor((rowHeight - SEARCH_FIELD_HEIGHT) / 2),
        width = SEARCH_FIELD_WIDTH, height = SEARCH_FIELD_HEIGHT,
        placeholder = "Search", text = S.search[key], maxLength = 100,
        onChange = function(_, reason, content)
            -- Whether it has the keyboard: there's no telling directly, but clicking into it or typing
            -- gives it, and clicking elsewhere (or Esc) is reported when it goes.
            local results = ui.InputFieldActionResult or {}
            entry.focused = reason ~= results.SUBMIT_ON_FOCUS_LOSS and reason ~= results.SUBMIT_ON_ESCAPE
            if TextClean.plain(content) == "" then
                apply("") -- emptied: everything shown again, and the box closed in a moment
                entry.hideIn = SEARCH_HIDE_DELAY
            else
                entry.hideIn = nil
            end
        end,
        onSubmit = function(_, content) apply(content) end,
    })
    pcall(function()
        entry.field.root:Subscribe(ui.Hook.ONCLICK, function()
            entry.focused = true
            return false
        end)
    end)
    entry.button = S.PrettyUI.SpriteButton.new(bar, "SEARCH", function()
        if not entry.open then return setSearchOpen(entry, true) end
        local text = entry.field:GetText()
        apply(text)
        if TextClean.plain(text) == "" then setSearchOpen(entry, false) end
    end, {
        x = SEARCH_FIELD_WIDTH + SEARCH_GAP, y = math.floor((rowHeight - SEARCH_BUTTON) / 2),
        size = SEARCH_BUTTON, tooltip = "Search",
    })
    setSearchOpen(entry, S.search[key] ~= "") -- (still searching when made again: open)
    searchBars[key] = entry
end

-- A tab's contents, built on page (host: the layer it's on).
local function buildTab(key, page, host)
    S.pages[key] = page
    if key ~= "settings" then
        local ok, err = pcall(addSearchBar, key, page, host or S.tabs.root, host == nil)
        if not ok then print("[read_later] search bar not made: " .. tostring(err)) end
    end
    if key == "dialogue" then
        S.dialogueFlow = Flow.new(page, PAD)
        -- Back where the last window was being read, if it was made again; else at the newest end.
        S.pendingView, S.savedView = S.savedView, nil
        S.firstDialogueRender = S.pendingView == nil
    elseif key == "books" then
        S.bookCombo = page:AddComboBox({
            entries = {},
            onChange = function(_, entryID, _, eventType)
                if S.suppressBookCombo or not SettingsPage.isSelected(eventType) then return end
                local key = BooksTab.bookKeys[entryID]
                if key ~= nil and key ~= S.selectedBook then
                    S.selectedBook = key
                    S.pending.books = true
                end
            end,
        })
        -- A new dropdown: a new cover over it, if one's wanted. The player opening it: the cover off.
        BooksTab.titleCover.label, BooksTab.titleCover.saved = nil, nil
        pcall(function()
            S.bookCombo.root:Subscribe(ui.Hook.ONCLICK, function()
                BooksTab.titleCover.wanted = false
                BooksTab.titleCover.hide()
                return false
            end)
        end)
        local top = 48
        pcall(function() top = S.bookCombo.root.y + S.bookCombo.root.height + 12 end)
        S.bookFlow = Flow.new(page, top)
    else
        SettingsPage.buildSettings(page)
    end
end

-- A separate tab's window, where it was (kept on the screen). Its X closes it till the reader is next
-- opened (Reader.show).
local function createSeparate(parent, tab)
    local g = Settings.values[tab.geometry]
    local x, y, width, height = g.x, g.y, g.width, g.height
    pcall(function()
        width = math.min(width, parent.width)
        height = math.min(height, parent.height)
        x = math.max(0, math.min(x, parent.width - width))
        y = math.max(0, math.min(y, parent.height - height))
    end)
    local own = { tab = tab }
    local minHeight = Reader.minHeightFor("separate:" .. tab.key, WindowStyle.MIN_HEIGHT)
    own.window = S.PrettyUI.Window.new(parent, {
        title = Settings.values.hideTitleBars ~= true and tab.label or nil,
        x = x, y = y, width = width, height = math.max(height, minHeight),
        minWidth = WindowStyle.MIN_WIDTH, minHeight = minHeight,
        resizable = true,
        scrollable = true,
        onClose = function() own.closed = true end,
    })
    WindowStyle.attach(own.window)
    if Settings.values.hideTitleBars == true then WindowStyle.addMoveGrip(own.window, tab.label) end -- (moved by its top edge)
    S.separate[tab.key] = own
    return ownWindowPage(own.window)
end

-- The reader's smallest height: its title bar (or with none, its top border), the tab row (TABS_TOP down,
-- TAB_ROW high), its bottom border, and at least WindowStyle.MIN_CONTENT of the tab's contents.
local function readerMinHeight()
    local top = Settings.values.hideTitleBars == true and WINDOW_BORDER or TITLE_BAR
    return top + TABS_TOP + TAB_ROW + WINDOW_BORDER + WindowStyle.MIN_CONTENT
end

local function create()
    local parent = WindowStyle.parentLayer("reader")
    if parent == nil then return false end

    local x, y, width, height = 80, 80, Settings.values.window.width, Settings.values.window.height
    pcall(function()
        x, y, width, height = Settings.readerRect(parent.width, parent.height) -- (the middle until moved)
        width = math.min(width, parent.width)
        height = math.min(height, parent.height)
        x = math.max(0, math.min(x, parent.width - width))
        y = math.max(0, math.min(y, parent.height - height))
    end)

    S.window = S.PrettyUI.Window.new(parent, {
        -- "Hide title bars": none (it can still be resized from its edges, but not moved).
        title = Settings.values.hideTitleBars ~= true and "Read Later" or nil,
        x = x,
        y = y,
        width = width,
        height = math.max(height, Reader.minHeightFor("reader", readerMinHeight())),
        minWidth = WindowStyle.MIN_WIDTH,
        minHeight = Reader.minHeightFor("reader", readerMinHeight()),
        resizable = true,
        scrollable = false,
        -- With more than one tab, only the tab shown is closed (until the reader's next opened: Reader.show):
        -- the reader made again without it, on the next frame. The last one closes the reader.
        onClose = function()
            if #S.tabKeys > 1 then
                Reader.closedTabs[S.openTabKey] = true
                for _, key in ipairs(S.tabKeys) do
                    if not Reader.closedTabs[key] then S.openTabKey = key break end
                end
                S.layoutPending = true
                return
            end
            S.wantOpen = false
            Settings.set("windowOpen", false)
        end,
    })

    -- The tabs in the reader (not those closed with its X); the others in windows of their own.
    S.tabKeys, S.pages, S.separate, searchBars = {}, {}, {}, {}
    local entries, openIndex = {}, 1
    for _, tab in ipairs(TABS) do
        if not (tab.setting and Settings.values[tab.setting] == true) and not Reader.closedTabs[tab.key] then
            -- (no hover cursor: PrettyUI's tabs would show its green "go to" arrow)
            S.tabKeys[#S.tabKeys + 1], entries[#entries + 1] = tab.key, { text = tab.label, hoverCursor = -1 }
            if tab.key == S.openTabKey then openIndex = #S.tabKeys end
        end
    end
    S.openTabKey = S.tabKeys[openIndex]

    S.tabs = S.PrettyUI.Tabs.new(S.window.content, entries, {
        x = 0,
        y = TABS_TOP,
        width = 0,
        widthAnchor = 1.0,
        height = -TABS_TOP,
        heightAnchor = 1.0,
        scrollable = true,
        activeIndex = openIndex, -- (the tab it was on, if it's been made again)
        onChange = function(_, index)
            S.openTabKey = S.tabKeys[index]
            if S.openTabKey == "dialogue" then
                -- (chosen while it flashed for the dialogue waiting: shown at the end where that is)
                local flash = Reader.flash
                if flash ~= nil and flash.kind == "tab" and flash.thing ~= nil then S.pendingView = { stick = true } end
                S.pending.dialogue = true
            end
            showTabSearch()
        end,
    })
    for index, key in ipairs(S.tabKeys) do buildTab(key, S.tabs:GetPage(index)) end
    showTabSearch()
    for _, tab in ipairs(TABS) do
        if tab.setting and Settings.values[tab.setting] == true then
            local page = createSeparate(WindowStyle.parentLayer("separate:" .. tab.key) or parent, tab)
            buildTab(tab.key, page, S.separate[tab.key].window.root)
        end
    end

    S.lastWidth, S.lastHeight = nil, nil
    S.requestRenderAll()
    WindowStyle.attach(S.window)
    if Settings.values.hideTitleBars == true then WindowStyle.addMoveGrip(S.window, "the reader") end -- (moved by its top edge)
    S.applyClickThrough()
    return true
end

function Reader.init(prettyui)
    S.PrettyUI = prettyui
end

-- Opens the window now, or as soon as the game interface exists.
function Reader.show()
    S.wantOpen = true
    Settings.set("windowOpen", true)
    -- (tabs closed with its X back: the reader made again with them)
    if next(Reader.closedTabs) ~= nil then
        Reader.closedTabs = {}
        if S.window ~= nil then S.layoutPending = true end
    end
    if S.window ~= nil then
        S.window:Show()
        WindowStyle.shown(S.window)
        for _, own in pairs(S.separate) do
            own.closed = false
            pcall(function() own.window:Show() end)
            WindowStyle.shown(own.window)
        end
        return
    end
    S.sinceOpenAttempt = OPEN_RETRY
end

-- The smallest a window can be made: default, or, for the window the game's dialogue box is laid under
-- ("replace native dialogue UI": the one the dialogue is picked in, by its key), DIALOGUE_BOX_HEIGHT from
-- its top to its bottom border. Shorter than its own chat area, the game squeezes the box into it, its
-- options' rows closing up (measured: a 40 header, 18 high buttons, 28 apart with room, closer as it
-- shrinks); each option is matched to the button under the middle of its label, which holds while the
-- rows are more than half a button apart. 113 leaves a five-option box's rows about 10 apart.
function Reader.minHeightFor(key, default)
    local DIALOGUE_BOX_HEIGHT = 113
    if OptionButtons.enabled and key == Reader.targetKey() then
        -- (the reader: as much again below its tab row, so the Dialogue tab has the room the box needs)
        local tabs = key == "reader" and TABS_TOP + TAB_ROW or 0
        return math.max(default, DIALOGUE_BOX_HEIGHT + WINDOW_BORDER + tabs)
    end
    return default
end

-- The narrowest a window showing the dialogue in progress can be: a character of its text (its size
-- across) and, with the dialogue continued there, the continue arrow at its widest and its gap beside it
-- (as it is with a scrollbar showing: addPanel), beside the room kept for a scrollbar, inside its borders
-- and the page's and panel's padding.
function Reader.dialogueMinWidth()
    local arrowRoom = 0
    if OptionButtons.enabled and Settings.values.hideContinueArrow ~= true then
        local okLine, line = pcall(Flow.Measure, "A", Settings.font(false), 1000)
        local tall = (okLine and line or 0) * Flow.ARROW.lines
        arrowRoom = math.max(8, math.floor(tall * Flow.ARROW.ratio)) + Flow.ARROW.gap
    end
    return math.max(WindowStyle.MIN_WIDTH, (tonumber(Settings.values.size) or 0) + arrowRoom
        + SCROLLBAR_RESERVE + PAD * 2 + PANEL_PAD * 2 + WINDOW_BORDER * 2)
end

-- A window's smallest size set (width, height; nil: left as it is), and it made at least that big if
-- it's smaller (as when the setting calling for it was just turned on).
function Reader.keepMinimum(w, minWidth, minHeight)
    if w == nil then return end
    pcall(function()
        if minWidth ~= nil and w.minWidth ~= minWidth then
            w.minWidth = minWidth
            if w.resize then w.resize.minWidth = minWidth end
        end
        if minHeight ~= nil and w.minHeight ~= minHeight then
            w.minHeight = minHeight
            if w.resize then w.resize.minHeight = minHeight end
        end
        local width, height = w.root.width, w.root.height
        if (minWidth ~= nil and width < minWidth) or (minHeight ~= nil and height < minHeight) then
            w:SetSize(math.max(width, minWidth or 0), math.max(height, minHeight or 0))
        end
    end)
end

-- Every frame: with "replace native dialogue UI" on and the current dialogue's own window off, the window
-- the dialogue is picked in (the reader, or the separate dialogue window) kept as big as the game's box
-- laid under it and the dialogue need (Reader.minHeightFor, Reader.dialogueMinWidth); the other windows
-- (and with the setting off) back to their own.
function Reader.keepDialogueMinimums()
    local onReader = OptionButtons.enabled and Reader.targetKey() == "reader"
    Reader.keepMinimum(S.window, onReader and Reader.dialogueMinWidth() or WindowStyle.MIN_WIDTH,
        Reader.minHeightFor("reader", readerMinHeight()))
    local own = S.separate.dialogue
    if own ~= nil then
        local onOwn = OptionButtons.enabled and Reader.targetKey() == "separate:dialogue"
        Reader.keepMinimum(own.window, onOwn and Reader.dialogueMinWidth() or WindowStyle.MIN_WIDTH,
            Reader.minHeightFor("separate:dialogue", WindowStyle.MIN_HEIGHT))
    end
end

-- The key of the window the dialogue is picked and continued in (liveTarget), as the windows are made
-- with it (WindowStyle.parentLayer): the current dialogue's own window, the separate dialogue window, or
-- the reader.
function Reader.targetKey()
    if S.activeWindowOn() then return "active" end
    if Settings.values.separateDialogue == true then return "separate:dialogue" end
    return "reader"
end

-- The windows made again, in the layer WindowStyle.parentLayer gives now (the game's dialogue style
-- changed), as they were: the reader if it was open, the current dialogue's window when wanted.
function Reader.rebuild()
    local open = S.wantOpen
    Reader.destroy()
    S.wantOpen = open
    S.sinceOpenAttempt = OPEN_RETRY -- (made again on the next frame)
end

function Reader.isOpen()
    return S.window ~= nil and S.wantOpen
end

-- Opens at login if it was open last time.
function Reader.restore()
    if Settings.values.windowOpen then
        S.wantOpen = true
        S.sinceOpenAttempt = OPEN_RETRY
    end
end

-- Logout or shutdown. Reopening waits for Reader.restore or Reader.show.
function Reader.destroy()
    if S.dialogueFlow ~= nil then S.savedView = DialogueTab.captureView(S.dialogueFlow) end
    S.wantOpen = false
    PassThrough.stopPassThrough()
    OptionButtons.clear()
    OptionButtons.cover(nil)
    ActiveWindow.destroyActive()
    if S.window ~= nil then
        WindowStyle.detach(S.window)
        pcall(function() S.window:Destroy() end)
    end
    for _, own in pairs(S.separate) do
        WindowStyle.detach(own.window)
        pcall(function() own.window:Destroy() end)
    end
    S.window, S.tabs, S.dialogueFlow, S.bookFlow, S.bookCombo, S.settingsControls = nil, nil, nil, nil, nil, nil
    S.pages, S.tabKeys, S.separate, searchBars = {}, {}, {}, {}
end

-- The game's dialogue style changed (Capture.onDialogueStyle): the option locked or unlocked.
function Reader.dialogueStyleChanged()
    SettingsPage.refreshReplaceOption()
    S.requestRenderAll()
end

-- "Let clicks through the reader" changed (here, or the game's "click-through chatbox" it follows).
-- The chat access permission granted or revoked: the Settings page made again (on the next frame), the
-- chatbox dialogue setting greyed out without it, or back as it was.
function Reader.chatAccessChanged()
    SettingsPage.sections.pending = true
end

-- The game's box to continue shown or gone: the "click to continue" line with it.
OptionButtons.onContinueChanged = function()
    S.pending.dialogue, S.pending.active = true, true
end

function Reader.clickThroughChanged()
    S.applyClickThrough()
    S.requestRenderAll() -- (its panels)
end

-- A new or changed line: shown on the next frame (the throttle is for things like slider drags).
function Reader.dialogueChanged()
    S.renderSoon("dialogue")
end

-- A page was captured: show that book.
-- A setting changed from elsewhere (a chat head panel's X turned "always show" off): its checkbox
-- in the Settings tab shown as it is now.
function Reader.settingChanged(key)
    if S.settingsControls == nil or S.settingsControls.headsAlways == nil then return end
    if key == "chatHeadsAlwaysNpc" or key == "chatHeadsAlwaysPlayer" then
        pcall(function() S.settingsControls.headsAlways:SetSelected(key, Settings.values[key] == true, false) end)
    end
end

-- A book page saved: that book shown. key: History.bookKey (a book with no source known: its title).
function Reader.bookChanged(key)
    S.selectedBook = key
    BooksTab.titleCover.wanted = true -- (the dropdown's box shows its title: titleCover)
    S.pending.books = true
end

function Reader.historyReloaded()
    S.selectedBook = nil
    S.requestRenderAll()
end

-- "Replace native dialogue UI" on without the current dialogue's own window: the dialogue is picked in
-- the reader (or the Dialogue tab's own window), with the game's dialogue box laid under it. That
-- window is fully opaque, so the box can't show through; and a dialogue beginning while another tab
-- is shown brings the Dialogue tab up, where it's picked.
local wasInProgress = false

local function tickReplacing()
    local replacing = OptionButtons.enabled and not S.activeWindowOn()
    local target = replacing and S.liveTarget() or nil
    WindowStyle.setOpaque(S.window, target ~= nil and target == S.window)
    for _, own in pairs(S.separate) do WindowStyle.setOpaque(own.window, target ~= nil and target == own.window) end
    local inProgress = Reader.conversationInProgress ~= nil and Reader.conversationInProgress() == true
    if inProgress and not wasInProgress and replacing and S.tabs ~= nil and S.openTabKey ~= "dialogue" then
        for index, key in ipairs(S.tabKeys) do
            if key == "dialogue" then pcall(function() S.tabs:SetActive(index) end) end -- (onChange follows)
        end
    end
    wasInProgress = inProgress
end

-- Every frame: the reader opened when wanted (retried every OPEN_RETRY seconds while it can't be made),
-- and its windows' places and sizes kept.
local function tickReader(dt)
    if S.window == nil then
        if not S.wantOpen then return end
        S.sinceOpenAttempt = S.sinceOpenAttempt + dt
        if S.sinceOpenAttempt < OPEN_RETRY then return end
        S.sinceOpenAttempt = 0
        local ok, created = pcall(create)
        if not ok then
            print("[read_later] could not open the reader: " .. tostring(created))
            Reader.destroy()
            S.wantOpen = false
        end
        if not (ok and created) then return end
    end

    local ok, x, y, width, height = pcall(function()
        local root = S.window.root
        return root.x, root.y, root.width, root.height
    end)
    if ok then
        local g = Settings.values.window
        if x ~= g.x or y ~= g.y or width ~= g.width or height ~= g.height then
            Settings.set("window", { x = x, y = y, width = width, height = height })
        end
        if width ~= S.lastWidth or height ~= S.lastHeight then
            for _, key in ipairs(S.tabKeys) do S.refreshScroll(S.pages[key]) end
            if width ~= S.lastWidth then
                S.requestRenderAll()
                -- Resized (not just opened): the Settings page made again once it stops changing, its labels re-wrapped.
                if S.lastWidth ~= nil then SettingsPage.sections.rewrapIn = 0.25 end
                if S.settingsControls and S.settingsControls.refreshFonts then S.settingsControls.refreshFonts() end
            end
            -- A conversation filling the tab follows its height.
            if height ~= S.lastHeight and DialogueTab.singleConversation() then S.renderSoon("dialogue") end
            S.lastWidth, S.lastHeight = width, height
        end
    end
    -- Separate tabs' windows: where they are kept, and their text fitted as they're resized.
    for key, own in pairs(S.separate) do
        pcall(function()
            local root, setting = own.window.root, own.tab.geometry
            local g = Settings.values[setting]
            if root.x ~= g.x or root.y ~= g.y or root.width ~= g.width or root.height ~= g.height then
                Settings.set(setting, { x = root.x, y = root.y, width = root.width, height = root.height })
            end
            local size = root.width .. "x" .. root.height
            if size ~= own.size then
                own.size = size
                S.refreshScroll(S.pages[key])
                S.requestRenderAll()
            end
        end)
    end
    DialogueTab.applyFollow(S.dialogueFlow)
    S.tickPageInput()
    tickReplacing()
end

-- Called every frame: the reader and the current dialogue's window, the game's dialogue box laid
-- under whichever of them the dialogue is picked in, and the tabs waiting to be rebuilt.
function Reader.tick(dt)
    -- A Settings category opened or closed (not from inside its header's click): the page made again.
    if SettingsPage.sections.rewrapIn ~= nil then
        SettingsPage.sections.rewrapIn = SettingsPage.sections.rewrapIn - (dt or 0)
        if SettingsPage.sections.rewrapIn <= 0 then SettingsPage.sections.rewrapIn, SettingsPage.sections.pending = nil, true end
    end
    if SettingsPage.sections.pending then
        SettingsPage.sections.pending = false
        SettingsPage.rebuildSettings()
    end
    -- A tab made separate or put back (not from inside its checkbox's click): the windows made again.
    if S.layoutPending then
        S.layoutPending = false
        Reader.rebuild()
    end
    if S.titleBarsChanged then
        S.titleBarsChanged = false
        if Reader.onTitleBarsChanged then Reader.onTitleBarsChanged() end
    end
    tickReader(dt)
    if S.window ~= nil then tickSearch(dt) end
    if S.window ~= nil then NumberField.tick(dt) end -- arrows held down
    ActiveWindow.tickActive(dt)
    Reader.keepDialogueMinimums()
    Reader.tickDialogueFlash(dt)
    -- The continue arrows cut to the part of their page in view (as it scrolls).
    if S.dialogueFlow ~= nil then S.dialogueFlow:ClipChevron() end
    if S.active.flow ~= nil then S.active.flow:ClipChevron() end

    -- The game's dialogue box under the window (if the setting is on), then the option buttons in it.
    -- It goes within the window's border at the sides and bottom (it would show through the border's
    -- artwork there), but from near the window's top: an options box keeps a header strip (about 40)
    -- where it puts no buttons, which has to sit under the title bar, not over the first option.
    -- Workaround: a few below the very top (BOX_TOP_INSET): from the very top, its frame showed as a
    -- thin line above the window's top border.
    local target, flow, shown = S.liveTarget()
    local okBounds, bounds = pcall(function()
        if not shown or target.root.hidden then return nil end
        local BOX_TOP_INSET = 4
        local inside, top = target._scroll.root, target.root.xyGlobal.y + BOX_TOP_INSET
        local bottom = inside.xyGlobal.y + inside.height
        return { x = inside.xyGlobal.x, y = top, width = inside.width, height = bottom - top }
    end)
    bounds = okBounds and bounds or nil
    OptionButtons.cover(bounds)
    -- The wheel over a laid-out game button scrolls that window's text.
    OptionButtons.onWheel = flow and flow.page._onScrollWheel or nil
    if not (bounds and PassThrough.placeOptionButtons(target, flow, bounds)) and not (bounds and PassThrough.placeContinueButton(target, flow, bounds)) then
        PassThrough.stopPassThrough()
        OptionButtons.clear()
    end

    S.sinceRender = S.sinceRender + dt
    if (S.pending.dialogue or S.pending.books or S.pending.active) and S.sinceRender >= RENDER_INTERVAL then
        S.sinceRender = 0
        if S.pending.dialogue and S.dialogueFlow ~= nil then
            S.pending.dialogue = false
            DialogueTab.renderDialogue()
        end
        if S.pending.books and S.bookFlow ~= nil then
            S.pending.books = false
            BooksTab.renderBooks()
        end
        if S.pending.active and S.active.flow ~= nil and S.active.shown then
            S.pending.active = false
            ActiveWindow.renderActive()
        end
    end
end

return Reader
