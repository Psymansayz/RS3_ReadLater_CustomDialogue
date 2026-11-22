-- The reader: Dialogue, Books and Settings tabs in a PrettyUI window (Dialogue and Books each optionally
-- a window of its own), and the public module main.lua drives. The tabs' contents are drawn by their own
-- modules (src/ui/dialogue_tab.lua, books_tab.lua, settings_page.lua; src/ui/flow.lua lays out their text);
-- the current dialogue's own window is src/ui/active_window.lua.

local BoxState = require("src/game/box_state")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local PassThrough = require("src/ui/pass_through")
local DialogueTab = require("src/ui/dialogue_tab")
local DialogueFlash = require("src/ui/dialogue_flash")
local BooksTab = require("src/ui/books_tab")
local SettingsPage = require("src/ui/settings_page")
local ActiveWindow = require("src/ui/active_window")
local Later = require("src/later")
local SearchBar = require("src/ui/search_bar")
local WindowSizes = require("src/ui/window_sizes")
local Reader = State.Reader
local OPEN_RETRY = State.OPEN_RETRY
local PAD = State.PAD
local RENDER_INTERVAL = State.RENDER_INTERVAL
local TABS_TOP = State.TABS_TOP

-- The reader's tabs. Dialogue and Books can each be a NIS panel of its own instead ("separate dialogue
-- window", "separate books window": setting; geometry: its first place, as PrettyUI keeps it from then
-- on); Settings stays in the reader.
local TABS = {
    { key = "dialogue", label = "Dialogue", setting = "separateDialogue", geometry = "dialogueWindow" },
    { key = "books", label = "Books", setting = "separateBooks", geometry = "booksWindow" },
    { key = "settings", label = "Settings" },
}

-- Kept here, for the reader alone:
local pages = {} -- key -> the page a tab's contents are built on (in the reader's tabs, or its own panel while
                 -- PrettyUI has its content made)
local inCutscene = false -- a cutscene playing: the windows hidden but the one needed (Reader.hiddenForCutscene)
local madeOnTop = nil -- the key of the window made to be on top (Reader.targetChanged), nil for none
local sinceOpenAttempt = State.OPEN_RETRY
local lastWidth, lastHeight = nil, nil -- the reader's size last laid out
local settingsScroll = nil -- the Settings page's scroll, kept while the windows are made again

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
-- Whether the optional chat access permission is granted (the Settings page greys out chatbox dialogue
-- without it).
Reader.hasChatAccess = function() return false end
-- Makes every window again, the chat head panels too (the settings restored).
Reader.onRebuildAll = function() end
-- What else "Restore default settings" resets, beyond the settings: the remembered chat icon.
Reader.onDefaultsRestored = function() end

-- Window

local PRETTYUI_PADDING = 14 -- PrettyUI's page padding at the sides (its layout's default)

-- A tab's contents, built on page: a tab in the reader, or a separate tab's panel (separate), whose page
-- has the search at the right of its first row.
local function buildTab(key, page, separate)
    pages[key] = page
    local search = nil
    if key ~= "settings" then
        if separate then
            search = SearchBar.add(key, page.content, false)
        else
            SearchBar.add(key, State.tabs.root, true)
        end
    end
    if key == "dialogue" then
        State.dialogueFlow = Flow.new(page, PAD, true)
        if search ~= nil then
            search.place = function()
                if search.right then SearchBar.placeDialogue(search, search.right) end -- (once drawn)
            end
            State.dialogueFlow.placeSearch = function(right) return SearchBar.placeDialogue(search, right) end
        end
        -- Back where the last window was being read, if it was made again; else at the newest end.
        State.pendingView, State.savedView = State.savedView or { stick = true }, nil
    elseif key == "books" then
        -- (In a separate panel, the dropdown leaves room at its right for the search's glass: from PrettyUI's
        -- left padding to the glass, with a gap each side of it.)
        local comboWidth = separate and -(PRETTYUI_PADDING + SearchBar.BUTTON + SearchBar.GAP * 2) or nil
        BooksTab.combo = page:AddComboBox({
            width = comboWidth, widthAnchor = comboWidth and 1.0 or nil,
            entries = {},
            onChange = function(_, entryID, _, eventType)
                if BooksTab.suppressCombo or not SettingsPage.isSelected(eventType) then return end
                local bookKey = BooksTab.bookKeys[entryID]
                if bookKey ~= nil and bookKey ~= State.selectedBook then
                    State.selectedBook = bookKey
                    State.pending.books = true
                end
            end,
        })
        -- A new dropdown: a new cover over it, if one's wanted. The player opening it: the cover off.
        BooksTab.titleCover.forget()
        BooksTab.combo.root:Subscribe(ui.Hook.ONCLICK, function()
            BooksTab.titleCover.wanted = false
            BooksTab.titleCover.hide()
            return false
        end)
        BooksTab.flow = Flow.new(page, BooksTab.combo.root.y + BooksTab.combo.root.height + 12, true)
        if search ~= nil then -- (at the right of the page, level with the dropdown)
            local combo = BooksTab.combo.root
            search.bar:SetPos(-(SearchBar.WIDTH + SearchBar.GAP),
                combo.y + math.floor((combo.height - SearchBar.BUTTON) / 2), 1.0)
        end
    else
        SettingsPage.buildSettings(page)
        -- Back where it was scrolled to, if the windows were made again: on the next frame, once the page has
        -- its size.
        local scrollY = settingsScroll
        settingsScroll = nil
        if scrollY ~= nil and scrollY > 0 then
            Later.run("settings scroll", 0, function()
                if pages.settings == page then page:SetScrollPosition(scrollY) end
            end)
        end
    end
end

-- What a tab's page holds, forgotten as the page goes (its window destroyed or its content let go), each tab's place
-- kept for the next page: the Dialogue tab's view (State.savedView; the one it was given, if it was never drawn),
-- its flow and flashes; the Books tab's book's place (BooksTab.keepPlace), flow, dropdown and the cover over it;
-- the Settings page's scroll.
local function forgetTabState(key)
    if key == "dialogue" then
        -- (no flow if its build failed part way)
        if State.dialogueFlow ~= nil then
            State.savedView = State.pendingView or DialogueTab.captureView(State.dialogueFlow)
        end
        State.dialogueFlow, State.pendingView = nil, nil
        DialogueFlash.forget()
    elseif key == "books" then
        if BooksTab.flow ~= nil then BooksTab.keepPlace(BooksTab.flow) end
        BooksTab.flow, BooksTab.combo = nil, nil
        BooksTab.titleCover.forget()
    elseif pages.settings ~= nil then
        settingsScroll = pages.settings._scroll.scrollY
    end
    pages[key], State.resizedHidden[key] = nil, nil
end

local function forgetTab(key)
    SearchBar.forget(key)
    if key == "dialogue" then
        PassThrough.release() -- (the game's buttons laid under its lines, and its components let clicks through)
    end
    forgetTabState(key)
end

-- The reader and the tabs' own panels hidden for a cutscene (and shown again after), checked every frame while
-- one plays, as a dialogue box can come and go meanwhile (tickCutscene). (The current dialogue's window follows it
-- itself: ActiveWindow.) Only windows showing are hidden, so one closed stays closed after. window -> true while hidden.
-- Workaround: PrettyUI hides a separate tab's NIS panel only by turning it off, as its ribbon button does, and saves
-- that at once. So one hidden for a cutscene still counts as open (anySeparateOpen: the reader closed with its X isn't
-- closed for good meanwhile), and is turned back on before it's destroyed (destroySeparate: a reload or logout
-- mid-cutscene doesn't leave it off).
local cutsceneHidden = {}

local function anySeparateOpen()
    for _, own in pairs(State.separate) do
        if own.window:IsActive() or cutsceneHidden[own.window] then return true end
    end
    return false
end

local function closeReader()
    State.wantOpen, State.readerClosed = false, false
    Settings.set("windowOpen", false)
end

-- A tab of the reader drawn again: now if it's the one shown, or else once it's opened.
local function redrawTab(key)
    if key == State.openTabKey then State.pending[key] = true else State.resizedHidden[key] = true end
end

-- The reader moved or resized (WindowStyle.onLaidOut): its place saved, and a new size rewraps the tab shown (the
-- others once they're opened).
local function readerLaidOut(window)
    if window ~= State.window then return end -- (one being destroyed or replaced: WindowStyle.onLaidOut)
    local root = window.root
    Settings.trackWindow("window", root)
    local width, height = root.width, root.height
    local wasWidth, wasHeight = lastWidth, lastHeight
    if width == wasWidth and height == wasHeight then return end
    -- The new size noted before the pages are refreshed: refreshing a page's scroll lays the window's overlays out
    -- again (PrettyUI's SetScrollPosition), which calls this again, and it must find the size already handled.
    lastWidth, lastHeight = width, height
    -- (the others' scroll is refreshed by PrettyUI as they're shown)
    State.refreshScroll(pages[State.openTabKey])
    if width ~= wasWidth then
        -- (only the reader's own tabs: the separate windows and the current dialogue's keep their widths; the
        -- Settings page re-wraps itself)
        for _, key in ipairs(State.tabKeys) do
            if key ~= "settings" then redrawTab(key) end
        end
    end
    -- A conversation filling the Dialogue tab (in the reader) follows its height.
    if height ~= wasHeight and pages.dialogue ~= nil and State.separate.dialogue == nil
        and DialogueTab.singleConversation() then
        redrawTab("dialogue")
    end
end

-- Set below: which window is fully opaque (applyOpacity), worked out as the windows are made and as the settings it
-- depends on change.
local applyOpacity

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
        minHeight = WindowSizes.minHeightFor("separate:" .. tab.key, WindowStyle.MIN_HEIGHT),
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
    -- Resized: its text fitted to a new width (while its page is made), and the Dialogue tab's to a new height while
    -- one conversation fills it (as the reader's: readerLaidOut).
    WindowStyle.onLaidOut(own.window, function()
        if State.separate[tab.key] ~= own then return end -- (being destroyed or replaced: WindowStyle.onLaidOut)
        local ownRoot = own.window.root
        local width, height = ownRoot.width, ownRoot.height
        if width == own.width and height == own.height then return end
        local widthChanged = width ~= own.width
        own.width, own.height = width, height
        local page = pages[tab.key]
        if page == nil then return end
        State.refreshScroll(page)
        if widthChanged or (tab.key == "dialogue" and DialogueTab.singleConversation()) then
            State.pending[tab.key] = true
        end
    end)
    State.separate[tab.key] = own
end

local function destroySeparate(key)
    local own = State.separate[key]
    State.separate[key] = nil
    if cutsceneHidden[own.window] then
        cutsceneHidden[own.window] = nil
        own.window:Show() -- (on again before it goes, so it isn't saved off)
    end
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

local function create()
    local parent = WindowStyle.parentLayer("reader")
    if parent == nil then return false end
    madeOnTop = State.replaceTarget() -- (Reader.targetChanged)
    dropSeparate()

    -- Where it was left (the middle of the screen until moved), kept on the screen.
    local x, y, width, height = Settings.readerRect(parent.width, parent.height)
    x, y, width, height = Settings.fitToScreen(x, y, width, height, parent.width, parent.height)
    local minHeight = WindowSizes.minHeightFor("reader", WindowSizes.READER_MIN_HEIGHT)
    local minWidth = madeOnTop == "reader" and WindowSizes.dialogueMinWidth() or WindowStyle.MIN_WIDTH

    State.window = State.PrettyUI.Window.new(parent, {
        categoryID = "auto",
        title = "Read Later",
        x = x,
        y = y,
        width = width,
        height = height,
        minWidth = minWidth,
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
                Reader.rebuildSoon()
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
            if State.openTabKey == "settings" then SettingsPage.shown() end
            if State.resizedHidden[State.openTabKey] then -- (resized while it wasn't shown)
                State.resizedHidden[State.openTabKey] = nil
                State.pending[State.openTabKey] = true
            end
            if State.openTabKey == "dialogue" then
                -- (chosen while it flashed for the dialogue waiting: shown at the end where that is)
                if DialogueFlash.tabFlashing() then State.pendingView = { stick = true } end
                State.pending.dialogue = true
            end
            SearchBar.showTab()
        end,
    })
    for index, key in ipairs(State.tabKeys) do buildTab(key, State.tabs:GetPage(index), false) end
    SearchBar.showTab()
    addSeparate()

    -- (all new sizes: the tabs drawn for them now, and again whenever the reader is moved or resized)
    lastWidth, lastHeight = nil, nil
    local window = State.window
    readerLaidOut(window)
    WindowStyle.onLaidOut(window, function() readerLaidOut(window) end)
    WindowStyle.attach(State.window)
    applyOpacity()
    WindowSizes.apply() -- (the separate dialogue window's: the reader was made with its own)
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
        if State.window ~= nil then Reader.rebuildSoon() end
    end
    if State.window ~= nil then
        State.window:Show()
        for _, own in pairs(State.separate) do own.window:Show() end
        return
    end
    sinceOpenAttempt = OPEN_RETRY
end

-- What a setting's change calls for in the windows, wherever it was changed (the Settings page, a chat head panel's X,
-- the game's dialogue style): Reader.settingsChanged runs it. (The modules' own copies of settings are main.lua's:
-- syncModules.)
--   restyle: the views drawn again, nothing drawn before kept (State.restyle); render: a view drawn again;
--   refresh: the Settings page's controls that depend on other settings put right (greyed out, unticked, "i");
--   target: the window the dialogue is picked in may have changed (Reader.targetChanged); rebuild: the windows made
--   again; stick: the Dialogue tab jumps to where the newest things are; continueArrow: the dialogue in progress
--   drawn again with or without its arrow; checkbox: a control changed from elsewhere shown as it is now.
local ALL_VIEWS = { "dialogue", "books", "active" }
local DIALOGUE_VIEWS = { "dialogue", "active" }
local LOOK = { restyle = ALL_VIEWS }
local MODE = { target = true, refresh = true, restyle = ALL_VIEWS }
local SHOWN = { render = "dialogue" }
local REACTIONS = {
    family = LOOK, size = LOOK, nameFamily = LOOK, nameSize = LOOK, paragraphGap = LOOK, gameColours = LOOK,
    textColour = LOOK, accentColour = LOOK, playerColour = LOOK, messageColour = LOOK, optionColour = LOOK,
    searchColour = LOOK, activeBackground = LOOK, activeTextColour = LOOK,
    centreNamesReader = { restyle = DIALOGUE_VIEWS },
    gameBackground = { restyle = DIALOGUE_VIEWS, refresh = true }, -- (the background colour greyed out or not)
    npcNameColours = { restyle = DIALOGUE_VIEWS, refresh = true }, -- (the accent colour's label changes)
    newestOnTop = { restyle = DIALOGUE_VIEWS, stick = true },
    showMessages = SHOWN, showNarration = SHOWN, showChatbox = SHOWN,
    readDialogueBoxes = MODE, dialogueMode = MODE, fullScreenDialogue = MODE,
    chatHeadPanels = { refresh = true }, -- (the other chat head settings greyed out or not with it)
    hideContinueArrow = { continueArrow = true },
    separateDialogue = { rebuild = true }, separateBooks = { rebuild = true },
    chatHeadsAlwaysNpc = { checkbox = "headsAlways" }, chatHeadsAlwaysPlayer = { checkbox = "headsAlways" },
}

function Reader.settingsChanged(key)
    if key == nil or WindowSizes.KEYS[key] then WindowSizes.apply() end
    applyOpacity()
    local reaction = key ~= nil and REACTIONS[key] or nil
    if reaction == nil then return end
    if reaction.stick then State.pendingView = { stick = true } end
    if reaction.restyle then State.restyle(table.unpack(reaction.restyle)) end
    if reaction.render then State.renderSoon(reaction.render) end
    if reaction.target then Reader.targetChanged() end
    -- (on the next frame: a change made in a click can't destroy the window it's in)
    if reaction.rebuild then Reader.rebuildSoon() end
    if reaction.continueArrow and OptionButtons.onContinueChanged then OptionButtons.onContinueChanged() end
    if reaction.refresh then SettingsPage.refresh() end
    local controls = State.settingsControls -- (none while the reader isn't made)
    if reaction.checkbox and controls ~= nil then
        controls[reaction.checkbox]:SetSelected(key, Settings.values[key], false)
    end
end
-- The reader and the current dialogue's window, and what goes with them, taken out of State to be
-- destroyed (destroyWindows); the separate tabs' panels stay (dropSeparate, addSeparate). The Dialogue tab's view, if
-- it's in the reader, is saved for the next windows (State.savedView).
local function takeWindows()
    local taken = { window = State.window, tabs = State.tabs, active = State.active.window, searchBars = {} }
    for _, key in ipairs(State.tabKeys) do
        taken.searchBars[key] = SearchBar.take(key)
        forgetTabState(key)
    end
    -- (the window whose X is hidden forgotten only if it's one taken: a separate panel stays, and its X is
    -- shown again by PassThrough.placeBox once the box goes)
    if State.closeLocked == taken.window or State.closeLocked == taken.active then State.closeLocked = nil end
    State.window, State.tabs, State.settingsControls = nil, nil, nil
    State.tabKeys, State.active = {}, {}
    return taken
end

-- Each window's Destroy takes what's inside it; only PrettyUI parts the window doesn't own are destroyed
-- here: the tabs (made on its content, their pages' scroll parts beside the window) and the search box
-- and button (their Destroy also unbinds their tooltips; their bar goes with the window).
local function destroyWindows(taken)
    for _, entry in pairs(taken.searchBars) do SearchBar.destroy(entry) end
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

-- A setting the window the dialogue is picked in depends on changed (the Dialogue box mode, or reading the boxes;
-- the separate dialogue window makes them again anyway): the windows made
-- again, once, if that window changed, as it goes in the top plugin layer (WindowStyle.onTop) and the others
-- don't.
function Reader.targetChanged()
    if State.replaceTarget() ~= madeOnTop then Reader.rebuildSoon() end
end

-- The windows made again on the next frame: asked for inside a click (a tab closed or made separate), which
-- can't destroy what it's in.
function Reader.rebuildSoon()
    Later.run("rebuild windows", 0, Reader.rebuild)
end

-- The windows made again, in the layer WindowStyle.parentLayer gives now, as they were: the reader if it
-- was open, the current dialogue's window when wanted. With windows on screen, the new ones replace them
-- without a gap (swap); without, they're made on the next frame. The separate tabs' panels are kept, or
-- made again only to change layer, as the reader is made (dropSeparate, addSeparate).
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
    sinceOpenAttempt = OPEN_RETRY -- (made on the next tick)
    State.sinceRender = RENDER_INTERVAL -- (and drawn at once)
end

-- Opens at login if it was open last time.
function Reader.restore()
    if Settings.values.windowOpen then
        State.wantOpen = true
        sinceOpenAttempt = OPEN_RETRY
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

-- The chat access permission granted or revoked: the chatbox dialogue setting greyed out without it, or back as
-- it was.
function Reader.chatAccessChanged()
    SettingsPage.refresh()
end

-- The game's box to continue shown or gone: the "click to continue" line with it.
OptionButtons.onContinueChanged = function()
    State.pending.dialogue, State.pending.active = true, true
end

-- Seconds since a dialogue box was last on screen (0 while one is).

-- A conversation started or ended (Capture.onConversationChanged): its X shown or hidden. With the game's box
-- replaced in the reader, one beginning while another tab is shown brings the Dialogue tab up, where it's picked.
function Reader.conversationChanged()
    Reader.dialogueChanged()
    if not Reader.conversationInProgress() or not OptionButtons.enabled or Settings.activeWindowOn() then return end
    if State.tabs ~= nil and State.openTabKey ~= "dialogue" then
        local index = State.dialogueTabIndex()
        if index ~= nil then State.tabs:SetActive(index) end -- (onChange follows)
    end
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
    SettingsPage.lockChanged()
end

-- The dialogue box's chat heads changed (Capture.heads): Native + shows them in its box.
function Reader.headsChanged(heads)
    State.nativeHeads = heads
    if Settings.nativePlus() then ActiveWindow.headsChanged() end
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

-- The game's box replaced without the current dialogue's own window: the dialogue is picked in the reader (or the
-- Dialogue tab's own window), with the game's dialogue box laid under it. That window is fully opaque, so the box
-- can't show through.
applyOpacity = function()
    local target = OptionButtons.enabled and not Settings.activeWindowOn() and State.liveTarget() or nil
    if State.window ~= nil then WindowStyle.setOpaque(State.window, target == State.window) end
    for _, own in pairs(State.separate) do WindowStyle.setOpaque(own.window, target == own.window) end
end

-- Every frame: the reader opened when wanted (retried every OPEN_RETRY seconds while it can't be made). (Its
-- windows' places and sizes are followed as PrettyUI lays them out: readerLaidOut, createSeparate.)
local function tickReader(dt)
    if State.window == nil then
        if not State.wantOpen then return end
        sinceOpenAttempt = sinceOpenAttempt + dt
        if sinceOpenAttempt < OPEN_RETRY then return end
        sinceOpenAttempt = 0
        -- (making the windows and building their pages is a boundary: an error there is caught and reported, and
        -- the reader gives up rather than trying every second)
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
    if BooksTab.flow ~= nil then BooksTab.flow:ApplyFollow() end -- (a book opened where it was left: BooksTab)
end

-- While a cutscene plays every window is hidden, but the one the dialogue is picked in while a dialogue box is up
-- (the game's box replaced), or was a moment ago (so it doesn't blink out between one box and the next); each
-- shown again as it was once the cutscene ends. key: the window's, as State.targetKey gives them ("reader",
-- "separate:<tab>", "active").
-- The reader with its Dialogue tab closed (its X) is hidden too: the dialogue isn't picked in it then (the game's box
-- stays in its own place).
function Reader.hiddenForCutscene(key)
    if not inCutscene then return false end
    if key == "reader" and State.dialogueTabIndex() == nil then return true end
    return not (key == State.replaceTarget() and BoxState.recentlyUp())
end

-- The key of the window kept above the game's interfaces (main.lua: WindowStyle.onTop), or nil.
Reader.replaceTarget = State.replaceTarget

-- A cutscene started or ended (main.lua, from Capture.onCutsceneChanged).
function Reader.cutsceneChanged(playing)
    inCutscene = playing
end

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
    if not inCutscene and next(cutsceneHidden) == nil then return end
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
function Reader.tick(dt, inGame)
    local boxUp = BoxState.onScreen ~= nil
    -- Switching the Dialogue box mode during a dialogue moves the game's box between the reader and the chatbox
    -- mid-line, so it's locked while a box is up. It's freed only once no box has been up for a moment, so the menu
    -- doesn't flicker between one box and the next.
    Reader.setReplaceLocked(BoxState.recentlyUp())
    tickReader(dt)
    tickCutscene()
    -- (the current dialogue's window only in game: with "always show" it would be made again the frame after
    -- logging out)
    if inGame ~= false then ActiveWindow.tickActive(dt) end
    DialogueFlash.tick(dt, boxUp)
    -- The continue arrows cut to the part of their page in view (as it scrolls).
    if State.dialogueFlow ~= nil then State.dialogueFlow:ClipChevron() end
    if State.active.flow ~= nil then State.active.flow:ClipChevron() end
    if OptionButtons.optionsOpen() then PassThrough.tickQuestHighlights() end
    if swap ~= nil then tickSwap() end
    if swap == nil then
        -- (nothing to lay under the window with no box up or the setting off; what's still covered put back once)
        -- Every frame while a box is up, laid under a window or keeping a window's X hidden: PassThrough.placeBox's own checks
        -- (OptionButtons.cover, placeAll: each part still where it was put) skip what's already in place.
        if (boxUp and OptionButtons.enabled) or OptionButtons.covering() or State.closeLocked ~= nil then
            PassThrough.placeBox(State.liveTarget())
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
            State.resizedHidden.dialogue = nil -- (drawn for its size now)
        end
        if pending.books then
            pending.books = false
            if BooksTab.flow ~= nil then BooksTab.renderBooks() end
            State.resizedHidden.books = nil
        end
        if pending.active then
            pending.active = false
            if State.active.flow ~= nil and State.active.shown then ActiveWindow.renderActive() end
        end
        SearchBar.raisePanels()
    end
end

return Reader
