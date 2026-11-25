-- The reader window, with its Dialogue, Books and Settings tabs, and the public module that main.lua drives.
-- Dialogue and Books can each have a separate window of their own instead. This module makes, rebuilds and hides
-- the windows and decides when each tab is drawn again; the tabs' own modules draw their contents.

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

-- The reader's tabs and the module that draws each one, with the settings that give a tab its own window.
-- Every tab module offers the same functions to build, forget and draw its page.
local TABS = {
    { key = "dialogue", label = "Dialogue", module = DialogueTab, search = true, separateSetting = "separateDialogue",
        windowSetting = "dialogueWindow", windowKey = State.separateKey("dialogue") },
    { key = "books", label = "Books", module = BooksTab, search = true, separateSetting = "separateBooks",
        windowSetting = "booksWindow", windowKey = State.separateKey("books") },
    { key = "settings", label = "Settings", module = SettingsPage },
}
local TAB_BY_KEY = {}
for _, tab in ipairs(TABS) do TAB_BY_KEY[tab.key] = tab end
-- The keys of the windows this module makes, in the order they're shown.
local READER_WINDOWS = { "reader", "separate:dialogue", "separate:books" }

local pages = {} -- The page each tab's contents are built on.
local madeOnTop = nil -- The key of the window that was made to sit on top, if any.
-- The tabs whose separate panel is shown once made, because its setting was just turned on. A panel made at start-up
-- or by another rebuild keeps the state PrettyUI remembers for it, so one the player closed stays closed.
local showWhenMade = {}

-- The tabs the player closed, which stay out of the reader until it's next opened.
Reader.closedTabs = {}

-- Window

-- Builds a tab's contents on a page, either in the reader or in the tab's own window.
local function buildTab(key, page, separate)
    pages[key] = page
    local tab, search = TAB_BY_KEY[key], nil
    if tab.search and separate then
        search = SearchBar.add(key, page.content, false, tab.module.searchToggle)
    elseif tab.search then
        SearchBar.add(key, State.tabs.root, true, tab.module.searchToggle)
    end
    tab.module.build(page, search)
end

-- Forgets a tab's page when it goes away.
local function forgetTabState(key)
    TAB_BY_KEY[key].module.forget()
    pages[key], State.drawWhenShown[key] = nil, nil
end

-- The cutscene state the windows were last hidden or shown for.
-- PrettyUI can only hide a separate panel by turning it off, so one hidden for a cutscene still counts as open.
local followedCutscene = { playing = false, boxUp = false }

-- Hides or shows a window again to suit the cutscene state.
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

-- Shows a window, unless a cutscene is keeping it hidden for now.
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

-- Draws a page that changed while it was hidden, now that it's shown.
local function drawIfChanged(key)
    if State.drawWhenShown[key] then
        State.drawWhenShown[key] = nil
        State.pending[key] = true
    end
end

-- Whether a tab's page depends on its window's height, as the Dialogue tab does while showing one conversation.
local function followsHeight(key)
    return key == "dialogue" and pages.dialogue ~= nil and DialogueTab.singleConversation()
end

-- Redraws the reader's tabs to fit when the reader is resized.
local function readerResized(widthChanged, heightChanged)
    State.refreshScroll(pages[State.openTabKey])
    if widthChanged then
        for _, key in ipairs(State.tabKeys) do
            if TAB_BY_KEY[key].module.render then State.pending[key] = true end
        end
    end
    if heightChanged and State.windows["separate:dialogue"] == nil and followsHeight("dialogue") then
        State.pending.dialogue = true
    end
end

local updateTargetOpacity

-- Makes a tab's own window, a NIS panel whose place and size PrettyUI keeps from then on.
local function createSeparate(tab)
    local key = tab.windowKey
    local parent = WindowStyle.parentLayer(key)
    local saved = Settings.values[tab.windowSetting]
    local x, y, width, height = Settings.fitToScreen(saved.x, saved.y, saved.width, saved.height,
        parent.width, parent.height)
    local panelRecord = { kind = "panel", tab = tab, onTopLayer = WindowStyle.onTopLayer(key) }
    panelRecord.window = State.PrettyUI.NisPanel.new(parent, {
        id = "read_later:" .. tab.key,
        tabText = tab.label,
        x = x, y = y, width = width, height = height,
        minHeight = WindowStyle.MIN_HEIGHT,
        buildContent = function(panel)
            buildTab(tab.key, State.pageOver(panel), true)
            State.renderSoon(tab.key)
            return function()
                SearchBar.destroyFor(tab.key)
                if tab.module.panelClosed then tab.module.panelClosed() end
                forgetTabState(tab.key)
                -- Closing the last open panel while the reader is hidden closes the reader too.
                if State.windows[key] == panelRecord and State.readerClosed and not anySeparateOpen() then
                    closeReader()
                end
            end
        end,
    })
    WindowStyle.attachPanel(panelRecord.window)
    -- Redraws the panel's text to fit when it is resized.
    WindowStyle.follow(panelRecord.window, {
        isCurrent = function() return State.windows[key] == panelRecord end,
        resized = function(widthChanged, heightChanged)
            local page = pages[tab.key]
            if page == nil then return end
            State.refreshScroll(page)
            if widthChanged or (heightChanged and followsHeight(tab.key)) then State.pending[tab.key] = true end
        end,
    })
    State.windows[key] = panelRecord
    followCutscene(key, panelRecord)
end

local function destroySeparate(key)
    local panelRecord = State.windows[key]
    State.windows[key] = nil
    if State.closeHiddenWindow == panelRecord.window then State.closeHiddenWindow = nil end
    if panelRecord.cutsceneHidden then panelRecord.window:Show() end -- Turned back on first, so it isn't saved as off.
    WindowStyle.destroy(panelRecord.window)
end

-- Destroys the separate panels that are turned off or need to change layer, before the reader's tabs are built.
local function dropSeparate()
    for _, tab in ipairs(TABS) do
        local key = tab.windowKey
        local panelRecord = State.windows[key]
        if panelRecord and (not Settings.values[tab.separateSetting]
            or panelRecord.onTopLayer ~= WindowStyle.onTopLayer(key)) then
            destroySeparate(key)
        end
    end
end

-- Makes the separate panels that are turned on but don't exist yet, showing those whose setting was just turned on.
local function addSeparate()
    for _, tab in ipairs(TABS) do
        local key = tab.windowKey
        if tab.separateSetting and Settings.values[tab.separateSetting] and State.windows[key] == nil then
            createSeparate(tab)
            if showWhenMade[tab.key] then showUnlessCutscene(key) end
        end
        showWhenMade[tab.key] = nil
    end
end

-- Makes the reader window with its tabs.
local function createReader()
    local window = WindowStyle.newWindow(State.PrettyUI, "reader", Settings.readerRect, {
        title = "Read Later",
        minHeight = WindowSizes.READER_MIN_HEIGHT,
        scrollable = false,
        -- The close button closes only the tab on show, and closes the reader once no tabs are left.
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
    local record = { window = window, kind = "reader" }
    State.windows.reader = record
    madeOnTop = State.replaceTarget()
    dropSeparate()

    -- Only the tabs that are neither closed nor in their own window go in the reader.
    local entries, openIndex = {}, 1
    for _, tab in ipairs(TABS) do
        if not (tab.separateSetting and Settings.values[tab.separateSetting]) and not Reader.closedTabs[tab.key] then
            -- The hover cursor is turned off because PrettyUI's would be a misleading arrow.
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
        activeIndex = openIndex,
        onChange = function(_, index)
            local key = State.tabKeys[index]
            State.openTabKey = key
            local onOpened = TAB_BY_KEY[key].module.onOpened
            if onOpened then onOpened() end
            drawIfChanged(key)
            SearchBar.showTab()
        end,
    })
    for index, key in ipairs(State.tabKeys) do buildTab(key, State.tabs:GetPage(index), false) end
    SearchBar.showTab()
    addSeparate()

    -- Saves the reader's place and redraws its tabs as needed, laying it out once now.
    WindowStyle.follow(window, {
        isCurrent = function() return State.windows.reader == record end,
        save = "window",
        laidOut = function() drawIfChanged(State.openTabKey) end,
        resized = readerResized,
    })()
    updateTargetOpacity()
    WindowSizes.applyMinimums()
    if State.readerClosed or State.swapping then window:Hide() end -- A replacement window is shown once drawn.
    followCutscene("reader", record)
end

function Reader.init(prettyui)
    State.PrettyUI = prettyui
end

-- Opens the reader, which is made on the next frame if it doesn't exist yet.
function Reader.show()
    State.wantOpen, State.readerClosed = true, false
    Settings.set("windowOpen", true)
    -- Brings back the closed tabs.
    if next(Reader.closedTabs) ~= nil then
        Reader.closedTabs = {}
        if State.windows.reader ~= nil then Reader.rebuildSoon() end
    end
    if State.windows.reader ~= nil then
        for _, key in ipairs(READER_WINDOWS) do showUnlessCutscene(key) end
    end
end

-- What each setting's change requires of the windows, such as redrawing some views or making the windows again.
local ALL_VIEWS = { "dialogue", "books", "active" }
local DIALOGUE_VIEWS = { "dialogue", "active" }
local LOOK = { restyle = ALL_VIEWS }
local DIALOGUE_LOOK = { restyle = DIALOGUE_VIEWS }
local IN_PROGRESS = { render = DIALOGUE_VIEWS }
local MODE = { target = true, refreshSettings = true, restyle = DIALOGUE_VIEWS }
local SHOWN = { render = { "dialogue" } }
local REACTIONS = {
    size = LOOK, nameSize = LOOK, paragraphGap = LOOK, gameColours = LOOK,
    textColour = LOOK, accentColour = LOOK, searchColour = LOOK,
    playerColour = DIALOGUE_LOOK, messageColour = DIALOGUE_LOOK, centreNamesReader = DIALOGUE_LOOK,
    optionColour = IN_PROGRESS, activeBackground = IN_PROGRESS, activeTextColour = IN_PROGRESS,
    hideContinueArrow = IN_PROGRESS,
    gameBackground = { render = DIALOGUE_VIEWS, refreshSettings = true },
    npcNameColours = { restyle = DIALOGUE_VIEWS, refreshSettings = true },
    showMessages = SHOWN, showNarration = SHOWN, showChatbox = SHOWN,
    readDialogueBoxes = MODE, dialogueMode = MODE, fullScreenDialogue = MODE,
    chatHeadPanels = { refreshSettings = true },
    separateDialogue = { rebuild = true, panel = "dialogue" }, separateBooks = { rebuild = true, panel = "books" },
    chatHeadsAlwaysNpc = { refreshSettings = true }, chatHeadsAlwaysPlayer = { refreshSettings = true },
}

-- Updates the windows after a setting changes, given its key or nil when any may have changed.
function Reader.settingsChanged(key)
    if key == nil or WindowSizes.DEPENDS_ON_SETTINGS[key] then WindowSizes.applyMinimums() end
    updateTargetOpacity()
    local reaction = key ~= nil and REACTIONS[key] or nil
    if reaction == nil then return end
    if reaction.restyle then State.restyle(table.unpack(reaction.restyle)) end
    for _, view in ipairs(reaction.render or {}) do State.renderSoon(view) end
    if reaction.panel then showWhenMade[reaction.panel] = Settings.values[key] or nil end
    if reaction.target then Reader.targetChanged() end
    if reaction.rebuild then Reader.rebuildSoon() end
    if reaction.refreshSettings then SettingsPage.refresh() end
end
-- Takes the reader, and the current dialogue's window if it can't stay, out of the state so they can be destroyed.
local function takeWindows(includeActive)
    local active = (includeActive or not ActiveWindow.canStay()) and State.active.window or nil
    local taken = { window = State.windowOf("reader"), tabs = State.tabs, active = active, searches = {} }
    for _, key in ipairs(State.tabKeys) do
        taken.searches[key] = SearchBar.take(key)
        forgetTabState(key)
    end
    -- The hidden close button is forgotten only if its window is one being taken.
    local hidden = State.closeHiddenWindow
    if hidden == taken.window or hidden == taken.active then State.closeHiddenWindow = nil end
    State.windows.reader, State.tabs, State.settingsUpdates = nil, nil, nil
    State.tabKeys = {}
    if active ~= nil then State.windows.active, State.active = nil, {} end
    return taken
end

-- Destroys taken windows along with the tabs and search bars, which the windows don't own.
local function destroyWindows(taken)
    for _, search in pairs(taken.searches) do SearchBar.destroy(search) end
    if taken.tabs ~= nil then taken.tabs:Destroy() end
    if taken.window ~= nil then WindowStyle.destroy(taken.window) end
    if taken.active ~= nil then WindowStyle.destroy(taken.active) end
end

-- A rebuild in progress, where the old windows stay on screen until the new hidden ones are drawn.
-- Then the new ones are shown and the old ones destroyed in the same frame, so nothing blinks.
local swap = nil
local SWAP_MIN_FRAMES, SWAP_MAX_FRAMES = 2, 10

-- Whether a flow has finished scrolling to its place.
local function settled(flow)
    return flow == nil or flow.pendingScroll == nil
end

-- Finishes a rebuild once the new windows are drawn, or after a few frames at most.
local function tickSwap()
    swap.frames = swap.frames + 1
    local pending = State.pending
    local drawn = (State.windows.reader ~= nil or not State.wantOpen)
        and not (pending.dialogue or pending.books or pending.active)
        and settled(State.flows.dialogue) and settled(State.active.flow)
    if (drawn and swap.frames >= SWAP_MIN_FRAMES) or swap.frames >= SWAP_MAX_FRAMES then
        if State.wantOpen and not State.readerClosed then showUnlessCutscene("reader") end
        if State.active.window ~= nil and State.active.shown then State.active.window:Show() end
        destroyWindows(swap.old)
        swap, State.swapping = nil, false
    end
end

-- Makes the windows again if a different window should now sit on top.
function Reader.targetChanged()
    if State.replaceTarget() ~= madeOnTop then Reader.rebuildSoon() end
end

-- Makes the windows again on the next frame, since a click can't destroy the window it's in.
function Reader.rebuildSoon()
    Later.schedule("rebuild windows", 0, Reader.rebuild)
end

-- Makes the windows again as they were, replacing any on screen without a gap.
function Reader.rebuild()
    PassThrough.release()
    if swap ~= nil then
        -- The unshown new windows from a rebuild already under way are dropped, and the old ones keep waiting.
        destroyWindows(takeWindows())
        State.savedView, swap.frames = swap.view, 0
    elseif State.windows.reader ~= nil or State.active.window ~= nil then
        local taken = takeWindows()
        if taken.window ~= nil or taken.active ~= nil then
            swap = { old = taken, frames = 0, view = State.savedView }
            State.swapping = true
        end
    else
        local open = State.wantOpen
        Reader.destroy()
        State.wantOpen = open
    end
    State.sinceRender = RENDER_INTERVAL
end

-- Opens at login if it was open last time.
function Reader.restore()
    if Settings.values.windowOpen then State.wantOpen = true end
end

-- Destroys every window, which stay closed until the reader is restored or shown.
function Reader.destroy()
    SettingsPage.closeConfirm()
    PassThrough.release()
    OptionButtons.cover(nil)
    destroyWindows(takeWindows(true))
    for key in pairs(State.windows) do destroySeparate(key) end -- Only the separate panels are left by now.
    if swap ~= nil then
        State.savedView = swap.view
        destroyWindows(swap.old)
        swap, State.swapping = nil, false
    end
    State.wantOpen = false
end

-- Updates the Settings page when the chat access permission changes.
function Reader.chatAccessChanged()
    SettingsPage.refresh()
end

-- Follows the game's continue button appearing or going: the Dialogue tab shows or hides its continue arrow (drawn
-- again only if its options changed with it), and the current dialogue's window is drawn again.
OptionButtons.onContinueChanged = function()
    DialogueTab.continueChanged()
    State.pending.active = true
end

-- Redraws the dialogue when a conversation starts or ends, and brings up the Dialogue tab, scrolled to the newest
-- dialogue, if it's picked there.
function Reader.conversationChanged()
    Reader.dialogueChanged()
    if not Capture.inConversation() or not Settings.replacing() or Settings.activeWindowOn() then return end
    if State.tabs ~= nil and State.openTabKey ~= "dialogue" then
        local index = State.dialogueTabIndex()
        if index ~= nil then
            DialogueTab.showNewest()
            State.tabs:SetActive(index)
        end
    end
end

-- Redraws the dialogue views after a line is added or changed.
function Reader.dialogueChanged()
    State.pending.active = true
    State.renderSoon("dialogue")
end

-- Locks or unlocks the dialogue box mode settings, which can't change while a dialogue box is up.
function Reader.setReplaceLocked(locked)
    if locked == State.replaceLocked then return end
    State.replaceLocked = locked
    SettingsPage.lockChanged()
end

-- Passes the dialogue box's chat heads on to Native +.
function Reader.headsChanged(heads)
    State.nativeHeads = heads
    if Settings.nativePlus() then ActiveWindow.headsChanged() end
end

-- Shows the Books tab's scan button as off once the scan has ended by itself.
Reader.scanEnded = BooksTab.scanEnded

-- Shows the book whose page was just saved.
function Reader.bookChanged(key)
    State.selectedBookKey = key
    State.pending.books = true
end

-- Makes the window that the game's dialogue box sits under fully opaque, so the box can't show through.
updateTargetOpacity = function()
    local target = Settings.replacing() and not Settings.activeWindowOn() and State.targetWindow() or nil
    for _, record in pairs(State.windows) do
        -- The current dialogue's window has its own opaque backdrop.
        if record.kind ~= "active" then WindowStyle.setOpaque(record.window, target == record.window) end
    end
end

-- Runs every frame to make the reader when it's wanted and to finish the tabs' scrolling.
local function tickReader()
    if State.windows.reader == nil then
        if not State.wantOpen then return end
        if not State.makeWindow("reader", createReader) then
            Reader.destroy() -- Stops trying until the reader is opened again.
            return
        end
    end
    for _, tab in ipairs(TABS) do
        local flow = State.flows[tab.key]
        if flow ~= nil then Flow.ApplyPendingScroll(flow) end
    end
end

-- Whether a window should be hidden for a cutscene, which is true for all but the one the dialogue is picked in.
function Reader.hiddenForCutscene(key)
    if not Cutscene.playing then return false end
    if key == "reader" and State.dialogueTabIndex() == nil then return true end
    return not (key == State.replaceTarget() and BoxState.recentlyUp())
end

-- The key of the window kept above the game's interfaces, or nil.
Reader.replaceTarget = State.replaceTarget

-- Runs every frame to keep the windows, the game's dialogue box under them and the pending redraws up to date.
function Reader.tick(dt)
    State.frame = State.frame + 1
    local boxUp = BoxState.onScreen ~= nil
    -- The dialogue box mode is locked while a box is up, because changing it would move the box mid-line.
    local recentlyUp = BoxState.recentlyUp()
    Reader.setReplaceLocked(recentlyUp)
    tickReader()
    -- During a cutscene, a box coming or going shows or hides the window the dialogue is picked in.
    local boxDuringCutscene = Cutscene.playing and recentlyUp
    if Cutscene.playing ~= followedCutscene.playing or boxDuringCutscene ~= followedCutscene.boxUp then
        followedCutscene.playing, followedCutscene.boxUp = Cutscene.playing, boxDuringCutscene
        followCutscenes()
    end
    ActiveWindow.tickActive()
    DialogueFlash.tick(dt, boxUp)
    if OptionButtons.optionsOpen() then PassThrough.tickQuestHighlights(dt) end
    if swap ~= nil then tickSwap() end
    if swap ~= nil then
        -- While a rebuild is still swapping windows, the game's box is only put back if the setting was turned off.
        if not Settings.replacing() then OptionButtons.cover(nil) end
    elseif (boxUp and Settings.replacing()) or OptionButtons.covering() or State.closeHiddenWindow ~= nil then
        -- Keeps the game's box under the window while it's up, and puts things back once after it goes.
        PassThrough.placeBox(State.targetWindow())
    end

    -- Draws the views waiting to be drawn again, at most once per render interval.
    State.sinceRender = State.sinceRender + dt
    local pending = State.pending
    if (pending.dialogue or pending.books or pending.active) and State.sinceRender >= RENDER_INTERVAL then
        State.sinceRender = 0
        -- A hidden page is drawn later, once it's shown. Returns whether the page was drawn.
        local function drawTab(key, flow, render)
            pending[key] = false
            if flow == nil then return false end
            if not State.tabOnScreen(key) then
                State.drawWhenShown[key] = true
                return false
            end
            render()
            State.drawWhenShown[key] = nil
            return true
        end
        local drewPanel = false -- Whether a separate panel's page was drawn, covering its search.
        for _, tab in ipairs(TABS) do
            if pending[tab.key] and drawTab(tab.key, State.flows[tab.key], tab.module.render)
                and State.windows[tab.windowKey] ~= nil then
                drewPanel = true
            end
        end
        if pending.active then
            pending.active = false
            if State.active.flow ~= nil and State.active.shown then ActiveWindow.renderActive() end
        end
        if drewPanel then SearchBar.raisePanels() end
    end
end

return Reader
