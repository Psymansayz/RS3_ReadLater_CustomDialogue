-- The reader: Dialogue, Books and Settings tabs in a PrettyUI window (Dialogue and Books each optionally
-- a window of its own), and the public module main.lua drives. The tabs' contents are drawn by their own
-- modules (src/ui/dialogue_tab.lua, books_tab.lua, settings_page.lua; src/ui/flow.lua lays out their text);
-- the current dialogue's own window is src/ui/active_window.lua.

local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local PassThrough = require("src/ui/pass_through")
local DialogueTab = require("src/ui/dialogue_tab")
local BooksTab = require("src/ui/books_tab")
local SettingsPage = require("src/ui/settings_page")
local ActiveWindow = require("src/ui/active_window")
local Reader = State.Reader
local OPEN_RETRY = State.OPEN_RETRY
local PAD = State.PAD
local PANEL_PAD = State.PANEL_PAD
local RENDER_INTERVAL = State.RENDER_INTERVAL
local SCROLLBAR_RESERVE = State.SCROLLBAR_RESERVE
local TABS = State.TABS
local TABS_TOP = State.TABS_TOP
local TAB_ROW = State.TAB_ROW
local TITLE_BAR = State.TITLE_BAR
local WINDOW_BORDER = WindowStyle.BORDER

-- Debug hooks (src/debug/reader_debug.lua), set only in debug builds: log(message), settings(page) adds
-- the debug controls to the Settings page.
Reader.debug = nil

-- The reader's tabs closed with its X (key -> true), left out of it until it's next opened.
Reader.closedTabs = {}

-- Hooks set by main.lua. The stubs here stand in until then (and in tests that don't set them).
-- Whether the newest conversation is still going (its X stays hidden until done).
Reader.conversationInProgress = function() return false end
-- The saved conversation of the chatbox scene in progress (or the latest one), or nil.
Reader.chatConversation = function() return nil end
-- Whether a conversation can still go on (the dialogue or chatbox scene in progress): kept by "Clear dialogue".
Reader.stillGoing = function() return false end
Reader.lastChatConversation = function() return nil end
-- The game's dialogue box on screen (its interface id), or nil.
Reader.boxOnScreen = function() return nil end
-- Whether the optional chat access permission is granted (the Settings page greys out chatbox dialogue
-- without it).
Reader.hasChatAccess = function() return false end
-- Makes every window again, the chat head panels too (the settings restored).
Reader.onRebuildAll = function() end
-- What else "Restore default settings" resets, beyond the settings: the remembered chat icon.
Reader.onDefaultsRestored = function() end

-- Window

-- The search on the Dialogue and Books pages: a magnifying glass, in the reader's tab row (at its right,
-- for the tab shown) or at the right of a separate panel's first row (its header is only a thin strip,
-- shown while the interface is unlocked): beside the Books dropdown, or the first conversation (narrowed
-- to keep clear of it). On the separate Dialogue panel, the open box takes a row of its own above the
-- conversations (placeDialogueSearch). Clicking it opens a text box to its left;
-- clicking it again (or Enter) filters the page by what's typed. Emptying the box shows everything
-- again at once and closes the box a moment later (SEARCH_HIDE_DELAY), unless it still has the
-- keyboard (then a moment after it loses it), as does clicking the glass with it empty.
-- Limitation: the box can't be given the keyboard from here: it's clicked into to type.
local SEARCH_FIELD_WIDTH, SEARCH_FIELD_HEIGHT = 150, 24
local SEARCH_BUTTON = 24
local SEARCH_GAP = 4
local SEARCH_HIDE_DELAY = 1.5
local PRETTYUI_PADDING = 14 -- PrettyUI's page padding at the sides (its layout's default)

local searchBars = {} -- key -> { bar, field, button, open, hideIn, focused, inTabs }

-- Workaround: PrettyUI raises its tab buttons after the bar is made (and whenever a tab is chosen), covering
-- the open box; so the bar is raised again as it opens and after a tab is chosen (showTabSearch).
local function raiseSearch(entry)
    entry.bar:MoveToFront()
end

local function setSearchOpen(entry, open)
    local changed = entry.open ~= nil and entry.open ~= open
    entry.open, entry.hideIn = open, nil
    if not open then entry.focused = false end
    entry.field.root.hidden = not open
    entry.field.root.clickthrough = not open
    if open then raiseSearch(entry) end
    -- (moved to its own row at once; the conversations follow on the next render)
    if changed and entry.place then
        entry.place()
        State.renderSoon(entry.key)
    end
end

local function searchIsBlank(entry)
    return TextClean.plain(entry.field:GetText()) == ""
end

-- In the reader's tab row, only the shown tab's (raised over the tabs, which PrettyUI has just raised). A box
-- left blank closes when its tab is switched away from (one still searching stays open, to come back to).
local function showTabSearch()
    for key, entry in pairs(searchBars) do
        if entry.inTabs then
            local shown = key == State.openTabKey
            entry.bar.hidden = not shown
            if shown then raiseSearch(entry) end
            if entry.open and not shown and searchIsBlank(entry) then setSearchOpen(entry, false) end
        end
    end
end

-- Every frame while the reader is up: boxes emptied a moment ago closed.
local function tickSearch(dt)
    for _, entry in pairs(searchBars) do
        if entry.hideIn ~= nil then
            entry.hideIn = entry.hideIn - dt
            if entry.hideIn <= 0 then
                entry.hideIn = nil
                -- Still typed in: left open, and closed a moment after it loses the keyboard.
                if not entry.focused and searchIsBlank(entry) then setSearchOpen(entry, false) end
            end
        end
    end
end

-- host: the tabs' layer (inTabs) or a separate panel's page content (its row placed as the page is built).
-- Returns the search's entry.
local SEARCH_WIDTH = SEARCH_FIELD_WIDTH + SEARCH_GAP + SEARCH_BUTTON
local function addSearchBar(key, host, inTabs)
    local rowHeight = inTabs and TAB_ROW or SEARCH_BUTTON
    local bar = State.PrettyUI.NewComponent(ui.Layer, host)
    bar.clickthrough = true
    bar:SetPos(-(SEARCH_WIDTH + SEARCH_GAP), 0, 1.0)
    bar:SetSize(SEARCH_WIDTH, rowHeight)
    local entry = { key = key, bar = bar, inTabs = inTabs }
    raiseSearch(entry) -- (over the tabs)
    local function apply(text)
        text = TextClean.plain(text)
        if text == State.search[key] then return end
        State.search[key] = text
        State.renderSoon(key)
    end
    -- (the box fills the bar left of the glass, so a wider bar widens it)
    entry.field = State.PrettyUI.TextField.new(bar, {
        x = 0, y = math.floor((rowHeight - SEARCH_FIELD_HEIGHT) / 2),
        width = -(SEARCH_GAP + SEARCH_BUTTON), widthAnchor = 1.0, height = SEARCH_FIELD_HEIGHT,
        categoryID = "auto",
        placeholder = "Search", text = State.search[key], maxLength = 100,
        onChange = function(_, reason, content)
            -- Whether it has the keyboard: there's no telling directly, but clicking into it or typing
            -- gives it, and clicking elsewhere (or Esc) is reported when it goes.
            local results = ui.InputFieldActionResult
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
    entry.field.root:Subscribe(ui.Hook.ONCLICK, function()
        entry.focused = true
        return false
    end)
    entry.button = State.PrettyUI.SpriteButton.new(bar, "SEARCH", function()
        if not entry.open then return setSearchOpen(entry, true) end
        local text = entry.field:GetText()
        apply(text)
        if TextClean.plain(text) == "" then setSearchOpen(entry, false) end
    end, {
        x = -SEARCH_BUTTON, xAnchor = 1.0, y = math.floor((rowHeight - SEARCH_BUTTON) / 2),
        -- Workaround: a tooltip's box is made in its parent, by default the button's (the bar), which has
        -- an ID of its own (PrettyUI 1.3.0's automatic IDs), and PrettyUI refuses to make it there ("cannot
        -- host a content container"); so it's made in the host (the tab row, or the page's content).
        categoryID = "auto", size = SEARCH_BUTTON, tooltip = { text = "Search", parent = host },
    })
    setSearchOpen(entry, State.search[key] ~= "") -- (still searching when made again: open)
    searchBars[key] = entry
    return entry
end

-- The separate Dialogue panel's search, placed as its page is drawn (right: the conversations' right edge).
-- Closed, its glass is level with the first conversation's icons and that panel ends left of it; open, the
-- box and glass take a row of their own above the conversations, as wide as they are. Returns the
-- conversations' top and the corner they keep clear of (DialogueTab: flow.corner), if any.
local function placeDialogueSearch(entry, right)
    entry.right = right
    local bar = entry.bar
    if entry.open then
        bar:SetPos(PAD, PAD)
        bar:SetSize(right - PAD, SEARCH_BUTTON)
        return PAD + SEARCH_BUTTON + PAD, nil
    end
    local glassY = PAD + PANEL_PAD + math.floor((State.ICON_SIZE - SEARCH_BUTTON) / 2)
    bar:SetPos(right - SEARCH_WIDTH, glassY)
    bar:SetSize(SEARCH_WIDTH, SEARCH_BUTTON)
    return PAD, { bottom = glassY + SEARCH_BUTTON, left = right - SEARCH_BUTTON }
end

-- Workaround: a separate panel's page is drawn after its search is made, and its conversations' panels
-- would cover the glass (and take its clicks); so the glasses are raised after each render.
local function raisePageSearches()
    for _, entry in pairs(searchBars) do
        if not entry.inTabs then entry.bar:MoveToFront() end
    end
end

-- A tab's contents, built on page: a tab in the reader, or a separate tab's panel (separate), whose page
-- has the search at the right of its first row.
local function buildTab(key, page, separate)
    State.pages[key] = page
    local search = nil
    if key ~= "settings" then
        if separate then
            search = addSearchBar(key, page.content, false)
        else
            addSearchBar(key, State.tabs.root, true)
        end
    end
    if key == "dialogue" then
        State.dialogueFlow = Flow.new(page, PAD, true)
        if search ~= nil then
            search.place = function()
                if search.right then placeDialogueSearch(search, search.right) end -- (once drawn)
            end
            State.dialogueFlow.placeSearch = function(right) return placeDialogueSearch(search, right) end
        end
        -- Back where the last window was being read, if it was made again; else at the newest end.
        State.pendingView, State.savedView = State.savedView or { stick = true }, nil
    elseif key == "books" then
        -- (In a separate panel, the dropdown leaves room at its right for the search's glass: from PrettyUI's
        -- left padding to the glass, with a gap each side of it.)
        local comboWidth = separate and -(PRETTYUI_PADDING + SEARCH_BUTTON + SEARCH_GAP * 2) or nil
        State.bookCombo = page:AddComboBox({
            width = comboWidth, widthAnchor = comboWidth and 1.0 or nil,
            entries = {},
            onChange = function(_, entryID, _, eventType)
                if State.suppressBookCombo or not SettingsPage.isSelected(eventType) then return end
                local bookKey = BooksTab.bookKeys[entryID]
                if bookKey ~= nil and bookKey ~= State.selectedBook then
                    State.selectedBook = bookKey
                    State.pending.books = true
                end
            end,
        })
        -- A new dropdown: a new cover over it, if one's wanted. The player opening it: the cover off.
        BooksTab.titleCover.forget()
        State.bookCombo.root:Subscribe(ui.Hook.ONCLICK, function()
            BooksTab.titleCover.wanted = false
            BooksTab.titleCover.hide()
            return false
        end)
        State.bookFlow = Flow.new(page, State.bookCombo.root.y + State.bookCombo.root.height + 12, true)
        if search ~= nil then -- (at the right of the page, level with the dropdown)
            local combo = State.bookCombo.root
            search.bar:SetPos(-(SEARCH_WIDTH + SEARCH_GAP), combo.y + math.floor((combo.height - SEARCH_BUTTON) / 2),
                1.0)
        end
    else
        SettingsPage.buildSettings(page)
    end
end

-- What a tab's page holds, forgotten as the page goes (its window destroyed or its content let go): the
-- Dialogue tab's view saved for the next page (State.savedView), its flow and flashes; the Books tab's flow,
-- dropdown and the cover over it.
local function forgetTabState(key)
    if key == "dialogue" then
        -- (no flow if its build failed part way)
        if State.dialogueFlow ~= nil then State.savedView = DialogueTab.captureView(State.dialogueFlow) end
        State.dialogueFlow = nil
        DialogueTab.forgetFlashes()
    elseif key == "books" then
        State.bookFlow, State.bookCombo = nil, nil
        BooksTab.titleCover.forget()
    end
    State.pages[key] = nil
end

-- A search box and its button (their Destroy also unbinds their tooltips).
local function destroySearch(entry)
    entry.field:Destroy()
    entry.button:Destroy()
end

local function forgetTab(key)
    local entry = searchBars[key]
    if entry ~= nil then
        destroySearch(entry)
        searchBars[key] = nil
    end
    if key == "dialogue" then
        PassThrough.release() -- (the game's buttons laid under its lines, and its components let clicks through)
    end
    forgetTabState(key)
end

local function anySeparateOpen()
    for _, own in pairs(State.separate) do
        if own.window:IsActive() then return true end
    end
    return false
end

local function closeReader()
    State.wantOpen, State.readerClosed = false, false
    Settings.set("windowOpen", false)
end

-- The reader moved or resized (WindowStyle.onLaidOut): its place saved, and a new size rewraps its tabs.
local function readerLaidOut(window)
    if window ~= State.window then return end -- (one being destroyed or replaced: WindowStyle.onLaidOut)
    local root = window.root
    Settings.trackWindow("window", root)
    local width, height = root.width, root.height
    local lastWidth, lastHeight = State.lastWidth, State.lastHeight
    if width == lastWidth and height == lastHeight then return end
    -- The new size noted before the pages are refreshed: refreshing a page's scroll lays the window's overlays out
    -- again (PrettyUI's SetScrollPosition), which calls this again, and it must find the size already handled.
    State.lastWidth, State.lastHeight = width, height
    for _, key in ipairs(State.tabKeys) do State.refreshScroll(State.pages[key]) end
    if width ~= lastWidth then
        -- (only the reader's own tabs: the separate windows and the current dialogue's keep their widths)
        for _, key in ipairs(State.tabKeys) do
            if key ~= "settings" then State.pending[key] = true end
        end
        -- Resized (not just opened): the Settings page made again once it stops changing, its labels
        -- re-wrapped (the font menus' entries fitted to the new width then too, not on every step of the resize).
        -- (in a window of its own the Settings page keeps its width)
        if lastWidth ~= nil and State.separate.settings == nil then SettingsPage.sections.rewrapIn = 0.25 end
    end
    -- A conversation filling the Dialogue tab (in the reader) follows its height.
    if height ~= lastHeight and State.pages.dialogue ~= nil and State.separate.dialogue == nil
        and DialogueTab.singleConversation() then
        State.pending.dialogue = true
    end
end

-- A separate tab's NIS panel. PrettyUI keeps its place, size, docking and whether it's enabled (by id);
-- the place it was kept in before is only its first. Its X (or its ribbon button) turns it off till the
-- reader is next opened (Reader.show) or it's turned on from the ribbon; the X closes the reader with it if
-- the reader was already closed. top: made in the top plugin layer (WindowStyle.parentLayer).
local function createSeparate(tab, parent, top)
    local saved = Settings.values[tab.geometry]
    local x, y, width, height = Settings.fitToScreen(saved.x, saved.y, saved.width, saved.height,
        parent.width, parent.height)
    local own = { tab = tab, top = top }
    own.window = State.PrettyUI.NisPanel.new(parent, {
        id = "read_later:" .. tab.key,
        tabText = tab.label,
        x = x, y = y, width = width, height = height,
        minHeight = Reader.minHeightFor("separate:" .. tab.key, WindowStyle.MIN_HEIGHT),
        buildContent = function(panel)
            buildTab(tab.key, State.pageOver(panel), true)
            State.renderSoon(tab.key)
            return function() forgetTab(tab.key) end
        end,
        onClose = function()
            if State.readerClosed and not anySeparateOpen() then closeReader() end
        end,
    })
    WindowStyle.attachPanel(own.window)
    -- Resized: its text fitted to the new size (while its page is made).
    WindowStyle.onLaidOut(own.window, function()
        if State.separate[tab.key] ~= own then return end -- (being destroyed or replaced: WindowStyle.onLaidOut)
        local ownRoot = own.window.root
        if ownRoot.width == own.width and ownRoot.height == own.height then return end
        own.width, own.height = ownRoot.width, ownRoot.height
        local page = State.pages[tab.key]
        if page ~= nil then
            State.refreshScroll(page)
            State.pending[tab.key] = true
        end
    end)
    State.separate[tab.key] = own
end

local function destroySeparate(key)
    local own = State.separate[key]
    State.separate[key] = nil
    WindowStyle.detach(own.window)
    own.window:Destroy() -- (its content's cleanup forgets the tab: forgetTab)
end

-- The tabs set to panels of their own, each in the layer WindowStyle.parentLayer gives it now. They're
-- kept as the reader is made again; one is made again only to change layer (PrettyUI allows one live
-- panel per id, so the old one goes first), and made or destroyed as its setting is turned on or off.
-- The ones to go are destroyed before the reader's tabs are built (dropSeparate), as a tab coming back
-- into the reader is built there (and their cleanup would forget it); the new ones after (addSeparate).
local function dropSeparate()
    for _, tab in ipairs(TABS) do
        local own = tab.setting and State.separate[tab.key]
        if own and (not Settings.values[tab.setting]
            or own.top ~= WindowStyle.onTopLayer("separate:" .. tab.key)) then
            destroySeparate(tab.key)
        end
    end
end

local function addSeparate()
    for _, tab in ipairs(TABS) do
        if tab.setting and Settings.values[tab.setting] and State.separate[tab.key] == nil then
            local key = "separate:" .. tab.key
            createSeparate(tab, WindowStyle.parentLayer(key), WindowStyle.onTopLayer(key))
        end
    end
end

-- The reader's smallest height: its title bar, the tab row (TABS_TOP down, TAB_ROW high), its bottom
-- border, and at least WindowStyle.MIN_CONTENT of the tab's contents.
local READER_MIN_HEIGHT = TITLE_BAR + TABS_TOP + TAB_ROW + WINDOW_BORDER + WindowStyle.MIN_CONTENT

local function create()
    local parent = WindowStyle.parentLayer("reader")
    if parent == nil then return false end
    State.madeOnTop = OptionButtons.enabled and Reader.targetKey() or nil -- (Reader.targetChanged)
    dropSeparate()

    -- Where it was left (the middle of the screen until moved), kept on the screen.
    local x, y, width, height = Settings.readerRect(parent.width, parent.height)
    x, y, width, height = Settings.fitToScreen(x, y, width, height, parent.width, parent.height)
    local minHeight = Reader.minHeightFor("reader", READER_MIN_HEIGHT)

    State.window = State.PrettyUI.Window.new(parent, {
        categoryID = "auto",
        title = "Read Later",
        x = x,
        y = y,
        width = width,
        height = height,
        minWidth = WindowStyle.MIN_WIDTH,
        minHeight = minHeight,
        resizable = true,
        scrollable = false,
        useNativeTransparency = true,
        -- With more than one tab, only the tab shown is closed (until the reader's next opened: Reader.show):
        -- the reader made again without it, on the next frame. The last one closes the reader, but while a
        -- tab's own window is still open only the reader is hidden: that window (where the dialogue may be
        -- picked, with the game's box replaced) stays in use.
        onClose = function()
            if #State.tabKeys > 1 then
                Reader.closedTabs[State.openTabKey] = true
                for _, key in ipairs(State.tabKeys) do
                    if not Reader.closedTabs[key] then
                        State.openTabKey = key
                        break
                    end
                end
                State.layoutPending = true
                return
            end
            if anySeparateOpen() then
                State.readerClosed = true
                return
            end
            closeReader()
        end,
    })

    -- The tabs in the reader (not those closed with its X); the others in windows of their own.
    local entries, openIndex = {}, 1
    for _, tab in ipairs(TABS) do
        if not (tab.setting and Settings.values[tab.setting]) and not Reader.closedTabs[tab.key] then
            -- (no hover cursor: PrettyUI's tabs would show its green "go to" arrow)
            State.tabKeys[#State.tabKeys + 1] = tab.key
            entries[#entries + 1] = { text = tab.label, hoverCursor = -1 }
            if tab.key == State.openTabKey then openIndex = #State.tabKeys end
        end
    end
    State.openTabKey = State.tabKeys[openIndex]

    State.tabs = State.PrettyUI.Tabs.new(State.window.content, entries, {
        categoryID = "auto",
        x = 0,
        y = TABS_TOP,
        width = 0,
        widthAnchor = 1.0,
        height = -TABS_TOP,
        heightAnchor = 1.0,
        scrollable = true,
        activeIndex = openIndex, -- (the tab it was on, if it's been made again)
        onChange = function(_, index)
            State.openTabKey = State.tabKeys[index]
            if State.openTabKey == "dialogue" then
                -- (chosen while it flashed for the dialogue waiting: shown at the end where that is)
                if DialogueTab.tabFlashing() then State.pendingView = { stick = true } end
                State.pending.dialogue = true
            end
            showTabSearch()
        end,
    })
    for index, key in ipairs(State.tabKeys) do buildTab(key, State.tabs:GetPage(index), false) end
    showTabSearch()
    addSeparate()

    -- (all new sizes: the tabs drawn for them now, and again whenever the reader is moved or resized)
    State.lastWidth, State.lastHeight = nil, nil
    local window = State.window
    readerLaidOut(window)
    WindowStyle.onLaidOut(window, function() readerLaidOut(window) end)
    WindowStyle.attach(State.window)
    if State.readerClosed or State.swapping then State.window:Hide() end -- (swapping: shown once drawn)
    return true
end

function Reader.init(prettyui)
    State.PrettyUI = prettyui
end

-- Opens the window now, or as soon as the game interface exists.
function Reader.show()
    State.wantOpen, State.readerClosed = true, false
    Settings.set("windowOpen", true)
    -- (tabs closed with its X back: the reader made again with them)
    if next(Reader.closedTabs) ~= nil then
        Reader.closedTabs = {}
        if State.window ~= nil then State.layoutPending = true end
    end
    if State.window ~= nil then
        State.window:Show()
        for _, own in pairs(State.separate) do own.window:Show() end
        return
    end
    State.sinceOpenAttempt = OPEN_RETRY
end

-- The smallest a window can be made: default, or, for the window the game's dialogue box is laid under
-- (the game's box replaced: the one the dialogue is picked in, by its key), DIALOGUE_BOX_HEIGHT from
-- its top to its bottom border. Shorter than its own chat area, the game squeezes the box into it, its
-- options' rows closing up (measured: a 40 header, 18 high buttons, 28 apart with room, closer as it
-- shrinks); each option is matched to the button under the middle of its label, which holds while the
-- rows are more than half a button apart. 113 leaves a five-option box's rows about 10 apart.
local DIALOGUE_BOX_HEIGHT = 113

function Reader.minHeightFor(key, default)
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
    local values = Settings.values
    local arrowRoom = 0
    if OptionButtons.enabled and not values.hideContinueArrow then
        local tall = Flow.Measure("A", Settings.font(false), 1000) * Flow.ARROW.lines
        arrowRoom = Flow.arrowWidth(tall) + Flow.ARROW.gap
    end
    return math.max(WindowStyle.MIN_WIDTH, values.size + arrowRoom
        + SCROLLBAR_RESERVE + PAD * 2 + PANEL_PAD * 2 + WINDOW_BORDER * 2)
end

-- A window's smallest size set (width, height; nil: left as it is), and it made at least that big if
-- it's smaller (as when the setting calling for it was just turned on).
function Reader.keepMinimum(window, minimumWidth, minimumHeight)
    if window == nil then return end
    if minimumWidth ~= nil and window.minWidth ~= minimumWidth then
        window.minWidth = minimumWidth
        window.resize.minWidth = minimumWidth
    end
    if minimumHeight ~= nil and window.minHeight ~= minimumHeight then
        window.minHeight = minimumHeight
        window.resize.minHeight = minimumHeight
    end
    local width, height = window.root.width, window.root.height
    if (minimumWidth ~= nil and width < minimumWidth) or (minimumHeight ~= nil and height < minimumHeight) then
        window:SetSize(width, height) -- (PrettyUI's SetSize raises it to the smallest size)
    end
end

-- With the game's box replaced in the reader ("In the reader"), the window the dialogue is picked in (the reader, or
-- the separate dialogue window) kept as big as the game's box laid under it and the dialogue need
-- (Reader.minHeightFor, Reader.dialogueMinWidth); the other windows (and in the other modes) back to their own.
-- Worked out only when what they depend on changes: a setting they depend on (Reader.settingsChanged: key, the one
-- changed, or nil for any) or the windows they're set on (made again); PrettyUI's resizing keeps a window to its
-- minimum in between.
local minimumsOn = {}
local MINIMUM_KEYS = { family = true, size = true, hideContinueArrow = true, dialogueMode = true,
    gameFullScreenDialogue = true, separateDialogue = true, readDialogueBoxes = true }
function Reader.settingsChanged(key)
    if key == nil or MINIMUM_KEYS[key] then State.minimumsPending = true end
    -- (a chat head panel closed with its X turns its "always show" off: its checkbox shown as it is now)
    local controls = State.settingsControls
    local headsKey = key == "chatHeadsAlwaysNpc" or key == "chatHeadsAlwaysPlayer"
    if headsKey and controls ~= nil and controls.headsAlways ~= nil then
        controls.headsAlways:SetSelected(key, Settings.values[key], false)
    end
end
local function tickMinimums()
    local own = State.separate.dialogue
    local ownWindow = own and own.window or nil
    if not State.minimumsPending and minimumsOn.reader == State.window and minimumsOn.own == ownWindow then return end
    State.minimumsPending = false
    minimumsOn.reader, minimumsOn.own = State.window, ownWindow
    local target = OptionButtons.enabled and Reader.targetKey() or nil
    Reader.keepMinimum(State.window, target == "reader" and Reader.dialogueMinWidth() or WindowStyle.MIN_WIDTH,
        Reader.minHeightFor("reader", READER_MIN_HEIGHT))
    if ownWindow ~= nil then
        Reader.keepMinimum(ownWindow,
            target == "separate:dialogue" and Reader.dialogueMinWidth() or WindowStyle.MIN_WIDTH,
            Reader.minHeightFor("separate:dialogue", WindowStyle.MIN_HEIGHT))
    end
end

-- The key of the window the dialogue is picked and continued in (liveTarget), as the windows are made
-- with it (WindowStyle.parentLayer): the current dialogue's own window, the separate dialogue window, or
-- the reader.
function Reader.targetKey()
    if State.activeWindowOn() then return "active" end
    if Settings.values.separateDialogue then return "separate:dialogue" end
    return "reader"
end

-- The reader and the current dialogue's window, and what goes with them, taken out of State to be
-- destroyed (destroyWindows); the separate tabs' panels stay (syncSeparate). The Dialogue tab's view, if
-- it's in the reader, is saved for the next windows (State.savedView).
local function takeWindows()
    local taken = { window = State.window, tabs = State.tabs, active = State.active.window, searchBars = {} }
    for _, key in ipairs(State.tabKeys) do
        taken.searchBars[key], searchBars[key] = searchBars[key], nil
        forgetTabState(key)
    end
    -- (the window whose X is hidden forgotten only if it's one taken: a separate panel stays, and its X is
    -- shown again by placeBox once the box goes)
    if State.closeLocked == taken.window or State.closeLocked == taken.active then State.closeLocked = nil end
    State.window, State.tabs, State.settingsControls = nil, nil, nil
    State.tabKeys, State.active = {}, {}
    return taken
end

-- Each window's Destroy takes what's inside it; only PrettyUI parts the window doesn't own are destroyed
-- here: the tabs (made on its content, their pages' scroll parts beside the window) and the search box
-- and button (their Destroy also unbinds their tooltips; their bar goes with the window).
local function destroyWindows(taken)
    for _, entry in pairs(taken.searchBars) do destroySearch(entry) end
    if taken.tabs ~= nil then taken.tabs:Destroy() end
    if taken.window ~= nil then WindowStyle.destroy(taken.window) end
    if taken.active ~= nil then WindowStyle.destroy(taken.active) end
end

-- Windows being made again (Reader.rebuild): { old = takeWindows(), view, frames }, view: the Dialogue
-- tab's view in the old windows, for new ones made again before they're shown. The old windows stay on
-- screen while the new ones are made hidden and drawn; then the new ones are shown and the old ones
-- destroyed in the same frame, so nothing blinks away. Meanwhile the game's box stays where it was laid.
-- The new windows count as drawn once nothing waits to be drawn and their views are back in place
-- (the follow done, a few frames: dialogue_tab.lua); at most SWAP_MAX_FRAMES, in case they never settle.
local swap = nil
local SWAP_MIN_FRAMES, SWAP_MAX_FRAMES = 2, 10

local function settled(flow)
    return flow == nil or flow.follow == nil
end

local function tickSwap()
    swap.frames = swap.frames + 1
    local pending = State.pending
    local drawn = (State.window ~= nil or not State.wantOpen)
        and not (pending.dialogue or pending.books or pending.active)
        and settled(State.dialogueFlow) and settled(State.active.flow)
    if (drawn and swap.frames >= SWAP_MIN_FRAMES) or swap.frames >= SWAP_MAX_FRAMES then
        -- (the new windows shown, those that are wanted)
        if State.window ~= nil and State.wantOpen and not State.readerClosed then State.window:Show() end
        if State.active.window ~= nil and State.active.shown then State.active.window:Show() end
        destroyWindows(swap.old)
        swap, State.swapping = nil, false
    end
end

-- The windows made again, in the layer WindowStyle.parentLayer gives now, as they were: the reader if it
-- was open, the current dialogue's window when wanted. With windows on screen, the new ones replace them
-- without a gap (swap); without, they're made on the next frame. The separate tabs' panels are kept, or
-- made again only to change layer, as the reader is made (syncSeparate).
-- A setting the window the dialogue is picked in depends on changed (the Dialogue box mode, or reading the boxes;
-- the separate dialogue window makes them again anyway): the windows made
-- again, once, if that window changed, as it goes in the top plugin layer (WindowStyle.onTop) and the others
-- don't.
function Reader.targetChanged()
    local key = OptionButtons.enabled and Reader.targetKey() or nil
    if key ~= State.madeOnTop then State.layoutPending = true end
end

function Reader.rebuild()
    PassThrough.release() -- (it changed the old windows' components)
    if swap ~= nil then
        -- (new ones not shown yet: dropped, the old ones still waiting for their replacements)
        destroyWindows(takeWindows())
        State.savedView, swap.frames = swap.view, 0
    elseif State.window ~= nil or State.active.window ~= nil then
        swap = { old = takeWindows(), frames = 0 }
        swap.view = State.savedView
        State.swapping = true -- (the new windows made hidden, shown by tickSwap once drawn)
    else
        local open = State.wantOpen
        Reader.destroy()
        State.wantOpen = open
    end
    State.sinceOpenAttempt = OPEN_RETRY -- (made on the next tick)
    State.sinceRender = RENDER_INTERVAL -- (and drawn at once)
end

function Reader.isOpen()
    return State.window ~= nil and State.wantOpen
end

-- Opens at login if it was open last time.
function Reader.restore()
    if Settings.values.windowOpen then
        State.wantOpen = true
        State.sinceOpenAttempt = OPEN_RETRY
    end
end

-- Logout or shutdown. Reopening waits for Reader.restore or Reader.show.
function Reader.destroy()
    PassThrough.release()
    OptionButtons.cover(nil)
    destroyWindows(takeWindows())
    for key in pairs(State.separate) do destroySeparate(key) end
    if swap ~= nil then -- (mid-swap, the view is the old windows')
        State.savedView = swap.view
        destroyWindows(swap.old)
        swap, State.swapping = nil, false
    end
    State.wantOpen = false
end

-- The chat access permission granted or revoked: the Settings page made again (on the next frame), the
-- chatbox dialogue setting greyed out without it, or back as it was.
function Reader.chatAccessChanged()
    SettingsPage.sections.pending = true
end

-- The game's box to continue shown or gone: the "click to continue" line with it.
OptionButtons.onContinueChanged = function()
    State.pending.dialogue, State.pending.active = true, true
end

-- Seconds since a dialogue box was last on screen (0 while one is).
function Reader.boxGoneFor()
    return State.boxGoneFor
end

-- A new or changed line: shown on the next frame (the throttle is for things like slider drags).
function Reader.dialogueChanged()
    State.pending.active = true -- (a new line: the current dialogue's own window shows it too)
    State.renderSoon("dialogue")
end

-- The Dialogue box mode, and reading the boxes it relies on, locked while a dialogue box is up (main.lua),
-- their checkboxes greyed out to match.
function Reader.setReplaceLocked(locked)
    if locked == State.replaceLocked then return end
    State.replaceLocked = locked
    local controls = State.settingsControls
    if controls ~= nil and controls.replaceNative ~= nil then
        controls.replaceNative:SetDisabled(State.dialogueMenuDisabled())
    end
    if controls ~= nil and controls.readBoxes ~= nil then controls.readBoxes:SetDisabled(locked) end
end

-- The dialogue box's chat heads changed (Capture.heads): Native + shows them in its box.
function Reader.headsChanged(heads)
    State.nativeHeads = heads
    if Settings.nativePlus() then State.pending.active = true end
end

-- A book page saved: that book shown. key: History.bookKey (a book with no source known: its title).
function Reader.bookChanged(key)
    State.selectedBook = key
    BooksTab.titleCover.wanted = true -- (the dropdown's box shows its title: titleCover)
    State.pending.books = true
end

function Reader.historyReloaded()
    State.selectedBook = nil
    BooksTab.forgetPlaces()
    -- (the Dialogue tab's place, kept by conversation id, belongs to the history before)
    State.savedView, State.pendingView = nil, nil
    State.requestRenderAll()
end

-- The game's box replaced without the current dialogue's own window: the dialogue is picked in
-- the reader (or the Dialogue tab's own window), with the game's dialogue box laid under it. That
-- window is fully opaque, so the box can't show through; and a dialogue beginning while another tab
-- is shown brings the Dialogue tab up, where it's picked.
local wasInProgress = false

local function tickReplacing()
    local replacing = OptionButtons.enabled and not State.activeWindowOn()
    local target = replacing and State.liveTarget() or nil
    WindowStyle.setOpaque(State.window, target ~= nil and target == State.window)
    for _, own in pairs(State.separate) do
        WindowStyle.setOpaque(own.window, target ~= nil and target == own.window)
    end
    local inProgress = Reader.conversationInProgress()
    if inProgress and not wasInProgress and replacing and State.tabs ~= nil and State.openTabKey ~= "dialogue" then
        local index = State.dialogueTabIndex()
        if index ~= nil then State.tabs:SetActive(index) end -- (onChange follows)
    end
    wasInProgress = inProgress
end

-- Every frame: the reader opened when wanted (retried every OPEN_RETRY seconds while it can't be made). (Its
-- windows' places and sizes are followed as PrettyUI lays them out: readerLaidOut, createSeparate.)
local function tickReader(dt)
    if State.window == nil then
        if not State.wantOpen then return end
        State.sinceOpenAttempt = State.sinceOpenAttempt + dt
        if State.sinceOpenAttempt < OPEN_RETRY then return end
        State.sinceOpenAttempt = 0
        -- (making the windows and building the pages is the one place an error is caught: the reader
        -- gives up rather than trying every second)
        local ok, created = pcall(create)
        if not ok then
            print("[read_later] could not open the reader: " .. tostring(created))
            Reader.destroy()
        end
        if not (ok and created) then return end
    end

    -- The reader closed (only hidden) while a separate panel stayed up, and that panel since turned off from
    -- its ribbon button (which doesn't count as closing it): the reader closed now.
    if State.readerClosed and not anySeparateOpen() then closeReader() end
    if State.dialogueFlow ~= nil then State.dialogueFlow:ApplyFollow() end
    if State.bookFlow ~= nil then State.bookFlow:ApplyFollow() end -- (a book opened where it was left: BooksTab)
    tickReplacing()
end

-- Where the game's dialogue box goes under the window the dialogue is picked in (absolute interface
-- units), or nil while that window isn't shown. It goes within the window's border at the sides and
-- bottom (it would show through the border's artwork there), but from near the window's top: an options
-- box keeps a header strip (about 40) where it puts no buttons, which has to sit under the title bar,
-- not over the first option.
-- Workaround: from the very top, the box's frame showed as a thin line above the window's top border; so
-- it starts BOX_TOP_INSET below.
local BOX_TOP_INSET = 4

local function boxBounds(target, shown)
    if not shown or target.root.hidden then return nil end
    local inside, top = target._scroll.root, target.root.xyGlobal.y + BOX_TOP_INSET
    local bottom = inside.xyGlobal.y + inside.height
    -- (Native +'s text page leaves room for its head rings: the box goes under them too)
    local room = target == State.active.window and State.active.content or nil
    local left, right = room and room.left or 0, room and room.right or 0
    return { x = inside.xyGlobal.x - left, y = top, width = inside.width + left + right, height = bottom - top }
end

-- The game's dialogue box under the window (if the setting is on), then the option buttons in it.
local function placeBox(target, flow, shown)
    local bounds = target ~= nil and boxBounds(target, shown) or nil
    OptionButtons.cover(bounds)
    -- Workaround: the game lays a box out for the size it has when it opens, and doesn't lay it out again
    -- when it goes back to its own place, so a box closed away from under the reader mid-dialogue showed
    -- without its options. So the window the dialogue is picked in has no X while a box is under it, but
    -- the reader only while it shows the Dialogue tab: its other tabs' X closes just that tab.
    local onDialogue = target ~= State.window or State.openTabKey == "dialogue"
    local closeLocked = OptionButtons.covering() and onDialogue and target or nil
    if closeLocked ~= State.closeLocked then
        if State.closeLocked ~= nil then WindowStyle.setCloseHidden(State.closeLocked, false) end
        if closeLocked ~= nil then WindowStyle.setCloseHidden(closeLocked, true) end
        State.closeLocked = closeLocked
    end
    -- The wheel over a laid-out game button scrolls that window's text.
    OptionButtons.onWheel = flow and flow.page._onScrollWheel or nil
    local placed = bounds ~= nil and (PassThrough.placeOptionButtons(target, flow, bounds)
        or PassThrough.placeContinueButton(target, flow, bounds))
    if not placed then PassThrough.release() end
end

-- placeBox only runs while something it depends on may have changed: for SETTLE_FRAMES frames after the
-- window the dialogue is picked in (which one, shown or not, its place and size), its page's scroll, a new
-- render of that page, the tab shown, the box on screen, the box changing as capture reads it (or a server
-- tick's read: the game may have laid it out again; OptionButtons.boxRevision) or the Dialogue box mode
-- changes. (The game lays a box out again a moment after it opens, and a continue button can take a few frames
-- to show: the settling frames cover those.) Otherwise nothing of it runs, even while a box is up.
local SETTLE_FRAMES = 30
local boxState = { frames = 0 }

local function boxStateChanged()
    local target, flow, shown = State.liveTarget()
    local root = target ~= nil and target.root or nil
    local scroll = flow ~= nil and flow.page._scroll or nil
    local box, revision = Reader.boxOnScreen(), OptionButtons.boxRevision()
    local s = boxState
    local changed = target ~= s.target or flow ~= s.flow or shown ~= s.shown or box ~= s.box
        or revision ~= s.revision or OptionButtons.enabled ~= s.enabled or State.openTabKey ~= s.tab
        or (flow ~= nil and (flow.renders ~= s.renders or scroll.scrollY ~= s.scrollY))
        or (root ~= nil and (root.x ~= s.x or root.y ~= s.y or root.width ~= s.width or root.height ~= s.height
            or root.hidden ~= s.hidden))
    if changed then
        s.target, s.flow, s.shown, s.box = target, flow, shown, box
        s.revision, s.enabled, s.tab = revision, OptionButtons.enabled, State.openTabKey
        s.renders, s.scrollY = flow and flow.renders, scroll and scroll.scrollY
        if root ~= nil then
            s.x, s.y, s.width, s.height, s.hidden = root.x, root.y, root.width, root.height, root.hidden
        end
        s.frames = SETTLE_FRAMES
    end
    if s.frames <= 0 then return false end
    s.frames = s.frames - 1
    return true, target, flow, shown
end

-- While a cutscene plays every window is hidden, but the one the dialogue is picked in while a dialogue box is up
-- (the game's box replaced), or was a moment ago (so it doesn't blink out between one box and the next); each
-- shown again as it was once the cutscene ends. key: the window's, as Reader.targetKey gives them ("reader",
-- "separate:<tab>", "active").
-- The reader with its Dialogue tab closed (its X) is hidden too: the dialogue isn't picked in it then (the game's box
-- stays in its own place).
function Reader.hiddenForCutscene(key)
    if not State.inCutscene then return false end
    if key == "reader" and State.dialogueTabIndex() == nil then return true end
    return not (OptionButtons.enabled and key == Reader.targetKey() and State.boxGoneFor < WindowStyle.HIDE_DELAY)
end

-- A cutscene started or ended (main.lua, from Capture.onCutsceneChanged).
function Reader.cutsceneChanged(playing)
    State.inCutscene = playing
end

-- The reader and the tabs' own panels hidden for a cutscene (and shown again after), checked every frame while
-- one plays, as a dialogue box can come and go meanwhile. (The current dialogue's window follows it itself:
-- ActiveWindow.) Only windows showing are hidden, so one closed stays closed after. window -> true while hidden.
local cutsceneHidden = {}

-- panel: a separate tab's NIS panel (showing while enabled), not the reader.
local function followCutscene(window, key, panel)
    if window == nil then return end
    local hide = Reader.hiddenForCutscene(key)
    local showing = panel and window:IsActive() or (not panel and window.root.hidden ~= true)
    if hide and not cutsceneHidden[window] and showing then
        cutsceneHidden[window] = true
        window:Hide()
    elseif not hide and cutsceneHidden[window] then
        cutsceneHidden[window] = nil
        window:Show()
    end
end

local function tickCutscene()
    if not State.inCutscene and next(cutsceneHidden) == nil then return end
    -- (windows made again meanwhile: the old ones forgotten, the new ones hidden in turn)
    for window in pairs(cutsceneHidden) do
        local current = window == State.window
        for _, own in pairs(State.separate) do current = current or own.window == window end
        if not current then cutsceneHidden[window] = nil end
    end
    followCutscene(State.window, "reader")
    for key, own in pairs(State.separate) do followCutscene(own.window, "separate:" .. key, true) end
end

-- Called every frame: the reader and the current dialogue's window, the game's dialogue box laid
-- under whichever of them the dialogue is picked in, and the tabs waiting to be rebuilt. inGame: false
-- outside the game (logged out, the lobby).
local standInReported = nil -- TEMPORARY: the STANDIN line last logged
function Reader.tick(dt, inGame)
    -- (kept once here for everything that waits a moment after a box goes: Reader.boxGoneFor)
    State.boxGoneFor = Reader.boxOnScreen() ~= nil and 0 or State.boxGoneFor + dt
    if Reader.debug and State.inCutscene then -- TEMPORARY: why the reader stops standing in before a cutscene ends
        local line = ("STANDIN|cutscene %s, box %s, conversation in progress %s, dialogue picked in %s, setting %s")
            :format(tostring(State.inCutscene), tostring(Reader.boxOnScreen()),
                tostring(Reader.conversationInProgress()), Reader.targetKey(), tostring(OptionButtons.enabled))
        if line ~= standInReported then
            standInReported = line
            Reader.debug.log(line)
        end
    end
    SettingsPage.tick(dt)
    -- A tab made separate or put back (not from inside its checkbox's click): the windows made again.
    if State.layoutPending then
        State.layoutPending = false
        Reader.rebuild()
    end
    if State.rebuildAllPending then
        State.rebuildAllPending = false
        Reader.onRebuildAll()
    end
    tickReader(dt)
    tickCutscene()
    State.tickSearchCache(dt)
    if State.window ~= nil then tickSearch(dt) end
    -- (the current dialogue's window only in game: with "always show" it would be made again the frame after
    -- logging out)
    if inGame ~= false then ActiveWindow.tickActive(dt) end
    tickMinimums()
    Reader.tickDialogueFlash(dt)
    -- The continue arrows cut to the part of their page in view (as it scrolls).
    if State.dialogueFlow ~= nil then State.dialogueFlow:ClipChevron() end
    if State.active.flow ~= nil then State.active.flow:ClipChevron() end
    if OptionButtons.enabled then PassThrough.tickQuestHighlights() end -- (only while live options are shown)
    if swap ~= nil then tickSwap() end
    if swap == nil then
        -- (nothing to lay under the window with no box up or the setting off; what's still covered put back once)
        local boxUp = OptionButtons.enabled and Reader.boxOnScreen() ~= nil
        if boxUp or OptionButtons.covering() or State.closeLocked ~= nil then
            local changed, target, flow, shown = boxStateChanged()
            if changed then placeBox(target, flow, shown) end
        end
    elseif not OptionButtons.enabled then
        OptionButtons.cover(nil) -- (turned off: the game's box back at once; otherwise left under the old window)
    end

    State.sinceRender = State.sinceRender + dt
    local pending = State.pending
    if (pending.dialogue or pending.books or pending.active) and State.sinceRender >= RENDER_INTERVAL then
        State.sinceRender = 0
        -- (a flag for a flow that isn't there is dropped: a new one, or the window shown again, draws anyway)
        if pending.dialogue then
            pending.dialogue = false
            if State.dialogueFlow ~= nil then DialogueTab.renderDialogue() end
        end
        if pending.books then
            pending.books = false
            if State.bookFlow ~= nil then BooksTab.renderBooks() end
        end
        if pending.active then
            pending.active = false
            if State.active.flow ~= nil and State.active.shown then ActiveWindow.renderActive() end
        end
        raisePageSearches()
    end
end

return Reader
