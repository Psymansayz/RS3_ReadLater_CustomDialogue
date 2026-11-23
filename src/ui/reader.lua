-- The reader: Dialogue, Books and Settings tabs in a PrettyUI window (Dialogue and Books each optionally
-- a window of its own), and the public module main.lua drives. The tabs' contents are drawn by their own
-- modules (src/ui/dialogue_tab.lua, books_tab.lua, settings_page.lua; src/ui/flow.lua lays out their text);
-- the current dialogue's own window is src/ui/active_window.lua.

local BoxState = require("src/game/box_state")
local Dev = require("src/dev")
local Capture = require("src/game/capture")
local Cutscene = require("src/game/cutscene")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")
local PassThrough = require("src/ui/pass_through")
local DialogueTab = require("src/ui/dialogue_tab")
local DialogueFlash = require("src/ui/dialogue_flash")
local BooksTab = require("src/ui/books_tab")
local SettingsPage = require("src/ui/settings_page")
local Flow = require("src/ui/flow")
local ActiveWindow = require("src/ui/active_window")
local Later = require("src/later")
local SearchBar = require("src/ui/search_bar")
local WindowSizes = require("src/ui/window_sizes")
local Reader = State.Reader
local RENDER_INTERVAL = State.RENDER_INTERVAL
local TABS_TOP = State.TABS_TOP

-- The reader's tabs. Dialogue and Books can each be a NIS panel of its own instead ("separate dialogue
-- window", "separate books window": setting; geometry: its first place, as PrettyUI keeps it from then
-- on); Settings stays in the reader. search: the tab has a search bar. Each tab's module draws its contents, the
-- same way for all:
--   build(page, search): its contents made on page (search: a separate panel's search bar, nil in the reader), with
--     its flow (State.flows[key]) and its place back where its last page left it;
--   forget(): the page gone, its place kept for the next and its flow let go;
--   render(): drawn again once State.pending[key] is set (only the Dialogue and Books tabs: the Settings page
--     re-wraps itself);
--   shown(), if it has one: its tab chosen; panelClosed(), if it has one: its own panel turned off.
local TABS = {
    { key = "dialogue", label = "Dialogue", module = DialogueTab, search = true,
        setting = "separateDialogue", geometry = "dialogueWindow" },
    { key = "books", label = "Books", module = BooksTab, search = true,
        setting = "separateBooks", geometry = "booksWindow" },
    { key = "settings", label = "Settings", module = SettingsPage },
}
local TAB_BY_KEY = {}
for _, tab in ipairs(TABS) do TAB_BY_KEY[tab.key] = tab end
-- The windows this module makes (State.windows' keys), in the order they're shown, the last on top.
local READER_WINDOWS = { "reader", "separate:dialogue", "separate:books" }

-- Kept here, for the reader alone:
local pages = {} -- key -> the page a tab's contents are built on (in the reader's tabs, or its own panel while
                 -- PrettyUI has its content made)
local madeOnTop = nil -- the key of the window made to be on top (Reader.targetChanged), nil for none
local opening = { wait = 0 } -- (State.openWhenPossible)

-- The reader's tabs closed with its X (key -> true), left out of it until it's next opened.
Reader.closedTabs = {}

-- Window

-- A tab's contents, built on page: a tab in the reader, or a separate tab's panel (separate), whose page
-- has the search at the right of its first row.
local function buildTab(key, page, separate)
    pages[key] = page
    local tab, search = TAB_BY_KEY[key], nil
    if tab.search and separate then
        search = SearchBar.add(key, page.content, false)
    elseif tab.search then
        SearchBar.add(key, State.tabs.root, true)
    end
    tab.module.build(page, search)
end

-- What a tab's page holds, forgotten as the page goes (its window destroyed or its content let go), each tab's place
-- kept for the next page (its module's forget).
local function forgetTabState(key)
    TAB_BY_KEY[key].module.forget()
    pages[key], State.drawWhenShown[key] = nil, nil
end

-- The reader and the tabs' own panels hidden for a cutscene (Reader.hiddenForCutscene), and shown again after. Each is
-- set as it's made or shown (create, createSeparate, showUnlessCutscene), and set again only when what that depends
-- on changes: whether a cutscene plays, and during one whether a dialogue box is up (Reader.tick, followCutscenes).
-- (The current dialogue's window folds the same rule into whether it's wanted: ActiveWindow.) Only windows showing are
-- hidden, so one closed stays closed after. A window's record has cutsceneHidden while it's hidden for one.
-- Workaround: PrettyUI hides a separate tab's NIS panel only by turning it off, as its ribbon button does, and saves
-- that at once. So one hidden for a cutscene still counts as open (anySeparateOpen: the reader closed with its X isn't
-- closed for good meanwhile), and is turned back on before it's destroyed (destroySeparate: a reload or logout
-- mid-cutscene doesn't leave it off).
local followedCutscene = { playing = false, boxUp = false } -- (what the windows were last set for)

-- The reader or a separate panel (record, by key) hidden or shown again for the cutscene as it is now.
local function followCutscene(key, record)
    local window = record.window
    local hide = Reader.hiddenForCutscene(key)
    local showing
    if record.kind == "panel" then showing = window:IsActive() else showing = window.root.hidden ~= true end
    if hide and not record.cutsceneHidden and showing then
        record.cutsceneHidden = true
        window:Hide()
    elseif not hide and record.cutsceneHidden then
        record.cutsceneHidden = nil
        window:Show()
    end
end

local function followCutscenes()
    for _, key in ipairs(READER_WINDOWS) do
        local record = State.windows[key]
        if record ~= nil then followCutscene(key, record) end
    end
end

-- A window shown (Reader.show, a swap's new reader): kept hidden instead while a cutscene hides it, to be shown once
-- the cutscene lets it.
local function showUnlessCutscene(key)
    local record = State.windows[key]
    if record == nil then return end
    if Reader.hiddenForCutscene(key) then
        record.cutsceneHidden = true
    else
        record.window:Show()
    end
end

local function anySeparateOpen()
    for _, record in pairs(State.windows) do
        if record.kind == "panel" and (record.window:IsActive() or record.cutsceneHidden) then return true end
    end
    return false
end

local function closeReader()
    State.wantOpen, State.readerClosed = false, false
    Settings.set("windowOpen", false)
end

-- A page that changed while it wasn't on screen (State.drawWhenShown) drawn now that it's shown.
local function drawIfChanged(key)
    if State.drawWhenShown[key] then
        State.drawWhenShown[key] = nil
        State.pending[key] = true
    end
end

-- Whether a tab's page follows its window's height: the Dialogue tab while one conversation fills it.
local function followsHeight(key)
    return key == "dialogue" and pages.dialogue ~= nil and DialogueTab.singleConversation()
end

-- The reader resized (WindowStyle.follow): a new width rewraps its tabs (the one shown now, the others once they're
-- opened: State.drawWhenShown).
local function readerResized(widthChanged, heightChanged)
    -- (the others' scroll is refreshed by PrettyUI as they're shown)
    State.refreshScroll(pages[State.openTabKey])
    if widthChanged then
        -- (only the reader's own tabs: the separate windows and the current dialogue's keep their widths; the
        -- Settings page re-wraps itself)
        for _, key in ipairs(State.tabKeys) do
            if TAB_BY_KEY[key].module.render then State.pending[key] = true end
        end
    end
    if heightChanged and State.windows["separate:dialogue"] == nil and followsHeight("dialogue") then
        State.pending.dialogue = true
    end
end

-- Set below: which window is fully opaque (applyOpacity), worked out as the windows are made and as the settings it
-- depends on change.
local applyOpacity

-- A separate tab's NIS panel. PrettyUI keeps its place, size, docking and whether it's enabled (by id);
-- the place it was kept in before is only its first. Its X turns it off till the
-- reader is next opened (Reader.show) or it's turned on from the ribbon; the X closes the reader with it if
-- the reader was already closed. Its record: { window, kind = "panel", tab, top }, top: made in the top plugin layer
-- (WindowStyle.parentLayer).
local function createSeparate(tab)
    local key = "separate:" .. tab.key
    local parent = WindowStyle.parentLayer(key)
    local saved = Settings.values[tab.geometry]
    local x, y, width, height = Settings.fitToScreen(saved.x, saved.y, saved.width, saved.height,
        parent.width, parent.height)
    local own = { kind = "panel", tab = tab, top = WindowStyle.onTopLayer(key) }
    own.window = State.PrettyUI.NisPanel.new(parent, {
        id = "read_later:" .. tab.key,
        tabText = tab.label,
        x = x, y = y, width = width, height = height,
        minHeight = WindowStyle.MIN_HEIGHT, -- (the separate dialogue window's own: WindowSizes.apply)
        buildContent = function(panel)
            buildTab(tab.key, State.pageOver(panel), true)
            State.renderSoon(tab.key)
            return function()
                SearchBar.forget(tab.key)
                if tab.module.panelClosed then tab.module.panelClosed() end
                forgetTabState(tab.key)
                -- Turned off by its X (PrettyUI marks it off, then lets its content go), or by the reader's setting
                -- (destroySeparate). If its X closed it while the reader was closed (only hidden), and no other panel
                -- is open, the reader is closed now. (Not as it's destroyed: it's no longer the current one then.)
                if State.windows[key] == own and State.readerClosed and not anySeparateOpen() then
                    -- TEMPORARY (PANELOFF): confirms in game that turning the last panel off closes the reader.
                    if Dev.log then Dev.log("PANELOFF|" .. key .. " off: the reader closed") end
                    closeReader()
                end
            end
        end,
    })
    WindowStyle.attachPanel(own.window)
    -- Resized: its text fitted to a new width (while its page is made), and to a new height if it follows that.
    WindowStyle.follow(own.window, {
        isCurrent = function() return State.windows[key] == own end,
        resized = function(widthChanged, heightChanged)
            local page = pages[tab.key]
            if page == nil then return end
            State.refreshScroll(page)
            if widthChanged or (heightChanged and followsHeight(tab.key)) then State.pending[tab.key] = true end
        end,
    })
    State.windows[key] = own
    followCutscene(key, own)
end

local function destroySeparate(key)
    local own = State.windows[key]
    State.windows[key] = nil
    if own.cutsceneHidden then own.window:Show() end -- (on again before it goes, so it isn't saved off)
    WindowStyle.detach(own.window)
    own.window:Destroy() -- (its content's cleanup forgets the tab: createSeparate)
end

-- The tabs set to panels of their own, each in the layer WindowStyle.parentLayer gives it now. They're
-- kept as the reader is made again; one is made again only to change layer (PrettyUI allows one live
-- panel per id, so the old one goes first), and made or destroyed as its setting is turned on or off.
-- The ones to go are destroyed before the reader's tabs are built (dropSeparate), as a tab coming back
-- into the reader is built there (and their cleanup would forget it); the new ones after (addSeparate).
local function dropSeparate()
    for _, tab in ipairs(TABS) do
        local key = "separate:" .. tab.key
        local own = State.windows[key]
        if own and (not Settings.values[tab.setting] or own.top ~= WindowStyle.onTopLayer(key)) then
            destroySeparate(key)
        end
    end
end

local function addSeparate()
    for _, tab in ipairs(TABS) do
        if tab.setting and Settings.values[tab.setting] and State.windows["separate:" .. tab.key] == nil then
            createSeparate(tab)
        end
    end
end

local function create()
    -- Where it was left (the middle of the screen until moved).
    local window = WindowStyle.newWindow(State.PrettyUI, "reader", Settings.readerRect, {
        title = "Read Later",
        minHeight = WindowSizes.READER_MIN_HEIGHT, -- (more for the dialogue: WindowSizes.apply, below)
        scrollable = false,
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
    if window == nil then return false end
    local record = { window = window, kind = "reader" }
    State.windows.reader = record
    madeOnTop = State.replaceTarget() -- (Reader.targetChanged)
    dropSeparate()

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

    State.tabs = State.PrettyUI.Tabs.new(window.content, entries, {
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
            local key = State.tabKeys[index]
            State.openTabKey = key
            local shown = TAB_BY_KEY[key].module.shown
            if shown then shown() end
            drawIfChanged(key)
            SearchBar.showTab()
        end,
    })
    for index, key in ipairs(State.tabKeys) do buildTab(key, State.tabs:GetPage(index), false) end
    SearchBar.showTab()
    addSeparate()

    -- Moved or resized: its place saved, a tab that changed while it was closed or hidden drawn now that it's shown,
    -- and a new size rewraps its tabs (readerResized). Laid out once now, all its sizes being new.
    WindowStyle.follow(window, {
        isCurrent = function() return State.windows.reader == record end,
        save = "window",
        laidOut = function() drawIfChanged(State.openTabKey) end,
        resized = readerResized,
    })()
    applyOpacity()
    WindowSizes.apply()
    if State.readerClosed or State.swapping then window:Hide() end -- (swapping: shown once drawn)
    followCutscene("reader", record)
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
        if State.windows.reader ~= nil then Reader.rebuildSoon() end
    end
    if State.windows.reader ~= nil then
        for _, key in ipairs(READER_WINDOWS) do showUnlessCutscene(key) end
        return
    end
    opening.wait = 0
end

-- What a setting's change calls for in the windows, wherever it was changed (the Settings page, a chat head panel's X,
-- the game's dialogue style): Reader.settingsChanged runs it. (The modules' own copies of settings are main.lua's:
-- syncModules.)
--   restyle: the views drawn again, nothing drawn before kept (State.restyle); render: the views drawn again, keeping
--   the Dialogue tab's panels that look the same (for a setting only the conversation in progress uses, which is
--   never kept); refresh: the Settings page's controls that depend on other settings put right (greyed out, unticked,
--   "i"); target: the window the dialogue is picked in may have changed (Reader.targetChanged); rebuild: the windows
--   made again; stick: the Dialogue tab jumps to where the newest things are; checkbox: a control changed from
--   elsewhere shown as it is now.
-- (A font family is set with its size, Settings.set telling the size: the size's reaction covers both.)
-- The Books tab uses only the fonts, paragraph spacing, text, accent and search colours and the game's colours.
local ALL_VIEWS = { "dialogue", "books", "active" }
local DIALOGUE_VIEWS = { "dialogue", "active" }
local LOOK = { restyle = ALL_VIEWS }
local DIALOGUE_LOOK = { restyle = DIALOGUE_VIEWS }
local IN_PROGRESS = { render = DIALOGUE_VIEWS }
local MODE = { target = true, refresh = true, restyle = DIALOGUE_VIEWS }
local SHOWN = { render = { "dialogue" } }
local REACTIONS = {
    size = LOOK, nameSize = LOOK, paragraphGap = LOOK, gameColours = LOOK,
    textColour = LOOK, accentColour = LOOK, searchColour = LOOK,
    playerColour = DIALOGUE_LOOK, messageColour = DIALOGUE_LOOK, centreNamesReader = DIALOGUE_LOOK,
    optionColour = IN_PROGRESS, activeBackground = IN_PROGRESS, activeTextColour = IN_PROGRESS,
    hideContinueArrow = IN_PROGRESS,
    gameBackground = { render = DIALOGUE_VIEWS, refresh = true }, -- (the background colour greyed out or not)
    npcNameColours = { restyle = DIALOGUE_VIEWS, refresh = true }, -- (the accent colour's label changes)
    newestOnTop = { restyle = DIALOGUE_VIEWS, stick = true },
    showMessages = SHOWN, showNarration = SHOWN, showChatbox = SHOWN,
    readDialogueBoxes = MODE, dialogueMode = MODE, fullScreenDialogue = MODE,
    chatHeadPanels = { refresh = true }, -- (the other chat head settings greyed out or not with it)
    separateDialogue = { rebuild = true }, separateBooks = { rebuild = true },
    chatHeadsAlwaysNpc = { checkbox = "headsAlways" }, chatHeadsAlwaysPlayer = { checkbox = "headsAlways" },
}

function Reader.settingsChanged(key)
    if key == nil or WindowSizes.KEYS[key] then WindowSizes.apply() end
    applyOpacity()
    local reaction = key ~= nil and REACTIONS[key] or nil
    if reaction == nil then return end
    if reaction.stick then DialogueTab.showNewest() end
    if reaction.restyle then State.restyle(table.unpack(reaction.restyle)) end
    for _, view in ipairs(reaction.render or {}) do State.renderSoon(view) end
    if reaction.target then Reader.targetChanged() end
    -- (on the next frame: a change made in a click can't destroy the window it's in)
    if reaction.rebuild then Reader.rebuildSoon() end
    if reaction.refresh then SettingsPage.refresh() end
    local controls = State.settingsControls -- (none while the reader isn't made)
    if reaction.checkbox and controls ~= nil then
        controls[reaction.checkbox]:SetSelected(key, Settings.values[key], false)
    end
end
-- The reader, and the current dialogue's window if it's to go too (all, or it can't stay: ActiveWindow.canStay), and
-- what goes with them, taken out of State to be destroyed (destroyWindows); the separate tabs' panels stay
-- (dropSeparate, addSeparate). The Dialogue tab's view, if it's in the reader, is saved for the next windows
-- (State.savedView).
local function takeWindows(all)
    local active = (all or not ActiveWindow.canStay()) and State.active.window or nil
    local taken = { window = State.windowOf("reader"), tabs = State.tabs, active = active, searchBars = {} }
    for _, key in ipairs(State.tabKeys) do
        taken.searchBars[key] = SearchBar.take(key)
        forgetTabState(key)
    end
    -- (the window whose X is hidden forgotten only if it's one taken: a separate panel stays, and its X is
    -- shown again by PassThrough.placeBox once the box goes)
    if State.closeLocked == taken.window or State.closeLocked == taken.active then State.closeLocked = nil end
    State.windows.reader, State.tabs, State.settingsControls = nil, nil, nil
    State.tabKeys = {}
    if active ~= nil then State.windows.active, State.active = nil, {} end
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
    local drawn = (State.windows.reader ~= nil or not State.wantOpen)
        and not (pending.dialogue or pending.books or pending.active)
        and settled(State.flows.dialogue) and settled(State.active.flow)
    if (drawn and swap.frames >= SWAP_MIN_FRAMES) or swap.frames >= SWAP_MAX_FRAMES then
        -- (the new windows shown, those that are wanted)
        if State.wantOpen and not State.readerClosed then showUnlessCutscene("reader") end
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
-- made again only to change layer, as the reader is made (dropSeparate, addSeparate), and so is the current
-- dialogue's window (takeWindows).
function Reader.rebuild()
    PassThrough.release() -- (it changed the old windows' components)
    if swap ~= nil then
        -- (new ones not shown yet: dropped, the old ones still waiting for their replacements)
        destroyWindows(takeWindows())
        State.savedView, swap.frames = swap.view, 0
    elseif State.windows.reader ~= nil or State.active.window ~= nil then
        local taken = takeWindows()
        if taken.window ~= nil or taken.active ~= nil then -- (else only a current dialogue window kept)
            swap = { old = taken, frames = 0, view = State.savedView }
            State.swapping = true -- (the new windows made hidden, shown by tickSwap once drawn)
        end
    else
        local open = State.wantOpen
        Reader.destroy()
        State.wantOpen = open
    end
    opening.wait = 0 -- (made on the next tick)
    State.sinceRender = RENDER_INTERVAL -- (and drawn at once)
end

-- Opens at login if it was open last time.
function Reader.restore()
    if Settings.values.windowOpen then
        State.wantOpen = true
        opening.wait = 0
    end
end

-- Logout or shutdown. Reopening waits for Reader.restore or Reader.show.
function Reader.destroy()
    SettingsPage.closeConfirm()
    PassThrough.release()
    OptionButtons.cover(nil)
    destroyWindows(takeWindows(true))
    for key in pairs(State.windows) do destroySeparate(key) end -- (only the separate panels are left)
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

-- A conversation started or ended (Capture.onConversationChanged): its X shown or hidden. With the game's box
-- replaced in the reader, one beginning while another tab is shown brings the Dialogue tab up, where it's picked.
function Reader.conversationChanged()
    Reader.dialogueChanged()
    if not Capture.inConversation() or not Settings.replacing() or Settings.activeWindowOn() then return end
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

-- The Dialogue box mode, and reading the boxes it relies on, locked while a dialogue box is up (Reader.tick),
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
    State.pending.books = true
end

-- The game's box replaced without the current dialogue's own window: the dialogue is picked in the reader (or the
-- Dialogue tab's own window), with the game's dialogue box laid under it. That window is fully opaque, so the box
-- can't show through.
applyOpacity = function()
    local target = Settings.replacing() and not Settings.activeWindowOn() and State.liveTarget() or nil
    for _, record in pairs(State.windows) do
        -- (the current dialogue's own window is always opaque, by its own backdrop)
        if record.kind ~= "active" then WindowStyle.setOpaque(record.window, target == record.window) end
    end
end

-- Every frame: the reader opened when wanted (State.openWhenPossible; one that fails is let go, and opened again by
-- Reader.show), and the tabs' scrolls waiting for this frame done (Flow:ApplyFollow). (Its windows' places and sizes
-- are followed as PrettyUI lays them out: WindowStyle.follow.)
local function tickReader(dt)
    if State.windows.reader == nil then
        if not State.wantOpen then return end
        local made, failed = State.openWhenPossible(opening, dt, "reader", create)
        if failed then Reader.destroy() end
        if not made then return end
    end
    for _, tab in ipairs(TABS) do
        local flow = State.flows[tab.key]
        if flow ~= nil then Flow.ApplyFollow(flow) end
    end
end

-- While a cutscene plays every window is hidden, but the one the dialogue is picked in while a dialogue box is up
-- (the game's box replaced), or was a moment ago (so it doesn't blink out between one box and the next); each
-- shown again as it was once the cutscene ends. key: the window's, as State.targetKey gives them ("reader",
-- "separate:<tab>", "active").
-- The reader with its Dialogue tab closed (its X) is hidden too: the dialogue isn't picked in it then (the game's box
-- stays in its own place).
function Reader.hiddenForCutscene(key)
    if not Cutscene.playing then return false end
    if key == "reader" and State.dialogueTabIndex() == nil then return true end
    return not (key == State.replaceTarget() and BoxState.recentlyUp())
end

-- The key of the window kept above the game's interfaces (main.lua: WindowStyle.onTop), or nil.
Reader.replaceTarget = State.replaceTarget

-- Called every frame: the reader and the current dialogue's window, the game's dialogue box laid
-- under whichever of them the dialogue is picked in, and the tabs waiting to be rebuilt. inGame: false
-- outside the game (logged out, the lobby).
function Reader.tick(dt, inGame)
    State.frame = State.frame + 1
    local boxUp = BoxState.onScreen ~= nil
    -- Switching the Dialogue box mode during a dialogue moves the game's box between the reader and the chatbox
    -- mid-line, so it's locked while a box is up. It's freed only once no box has been up for a moment, so the menu
    -- doesn't flicker between one box and the next.
    local recentlyUp = BoxState.recentlyUp()
    Reader.setReplaceLocked(recentlyUp)
    tickReader(dt)
    -- (during a cutscene, a box coming or going brings back or hides the window the dialogue is picked in)
    local boxDuringCutscene = Cutscene.playing and recentlyUp
    if Cutscene.playing ~= followedCutscene.playing or boxDuringCutscene ~= followedCutscene.boxUp then
        followedCutscene.playing, followedCutscene.boxUp = Cutscene.playing, boxDuringCutscene
        followCutscenes()
    end
    -- (the current dialogue's window only in game: with "always show" it would be made again the frame after
    -- logging out)
    if inGame ~= false then ActiveWindow.tickActive(dt) end
    DialogueFlash.tick(dt, boxUp)
    if OptionButtons.optionsOpen() then PassThrough.tickQuestHighlights() end
    if swap ~= nil then tickSwap() end
    if swap == nil then
        -- (nothing to lay under the window with no box up or the setting off; what's still covered put back once)
        -- Every frame while a box is up, laid under a window or keeping a window's X hidden: PassThrough.placeBox's
        -- own checks (OptionButtons.cover, placeAll: each part still where it was put) skip what's already in place.
        if (boxUp and Settings.replacing()) or OptionButtons.covering() or State.closeLocked ~= nil then
            PassThrough.placeBox(State.liveTarget())
        end
    elseif not Settings.replacing() then
        OptionButtons.cover(nil) -- (turned off: the game's box back at once; otherwise left under the old window)
    end

    State.sinceRender = State.sinceRender + dt
    local pending = State.pending
    if (pending.dialogue or pending.books or pending.active) and State.sinceRender >= RENDER_INTERVAL then
        State.sinceRender = 0
        -- (a flag for a flow that isn't there is dropped: a new one draws anyway; a page not on screen is drawn once
        -- it's shown: State.drawWhenShown)
        local function drawTab(key, flow, render)
            pending[key] = false
            if flow == nil then return end
            if State.tabOnScreen(key) then
                render()
                State.drawWhenShown[key] = nil
            else
                State.drawWhenShown[key] = true
            end
        end
        for _, tab in ipairs(TABS) do
            if pending[tab.key] then drawTab(tab.key, State.flows[tab.key], tab.module.render) end
        end
        if pending.active then
            pending.active = false
            if State.active.flow ~= nil and State.active.shown then ActiveWindow.renderActive() end
        end
        SearchBar.raisePanels()
    end
end

return Reader
