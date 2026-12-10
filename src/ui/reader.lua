-- The reader window, with its Dialogue, Books and Settings tabs, and the public module that main.lua drives.
-- Dialogue and Books can each have a separate window of their own instead. This module makes, rebuilds and hides
-- the windows and decides when each tab is drawn again; the tabs' own modules draw their contents.

local BoxState = require("src/game/box_state")
local Capture = require("src/game/capture")
local Cutscene = require("src/game/cutscene")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")
local PassThrough = require("src/ui/pass_through")
local DialogueTab = require("src/ui/dialogue_tab")
local ReaderFlash = require("src/ui/reader_flash")
local BooksTab = require("src/ui/books_tab")
local SettingsPage = require("src/ui/settings_page")
local Flow = require("src/ui/flow")
local CustomBox = require("src/ui/custom_box")
local Later = require("src/later")
local SearchBar = require("src/ui/search_bar")
local WindowSizes = require("src/ui/window_sizes")
local Reader = State.Reader
local RENDER_INTERVAL = State.RENDER_INTERVAL
local TABS_TOP = State.TABS_TOP

-- The reader's tabs and the module that draws each one, with the settings that give a tab a separate window.
-- Each tab module builds and forgets its page, and all but Settings draw it.
local TABS = {
    { key = "dialogue", label = "Dialogue", module = DialogueTab, search = true, separateSetting = "separateDialogue",
        windowSetting = "separateDialogueWindow", windowKey = State.separateKey("dialogue") },
    { key = "books", label = "Books", module = BooksTab, search = true, separateSetting = "separateBooks",
        windowSetting = "separateBooksWindow", windowKey = State.separateKey("books") },
    { key = "settings", label = "Settings", module = SettingsPage },
}
local TAB_BY_KEY = {}
for _, tab in ipairs(TABS) do TAB_BY_KEY[tab.key] = tab end
-- The keys of the windows this module makes, in the order they're shown.
local TAB_WINDOWS = { "reader", State.separateKey("dialogue"), State.separateKey("books") }

local pages = {} -- The page each tab's contents are built on.
local madeOnTopKey = nil -- The key of the window that was made to sit on top.
-- The tabs whose separate window is shown once made, because its setting was just turned on. One made at start-up
-- or by another rebuild keeps the state PrettyUI remembers for it, so one the player closed stays closed.
local showWhenMade = {}

-- The tabs the player closed, which stay out of the reader until it's next opened.
local closedTabs = {}

-- A rebuild in progress, where the old windows stay on screen until the new hidden ones are drawn.
-- Then the new ones are shown and the old ones destroyed in the same frame, so nothing blinks.
-- A swap has old (the windows taken by takeWindows, destroyed when it ends), frames (how many frames it has waited)
-- and readingPlace (the Dialogue tab's reading place when it began, put back if the rebuild starts over).
-- State.swapping says the same thing for the other modules: it is true exactly while swap isn't nil, and the two
-- are always set together.
local swap = nil
local SWAP_MIN_FRAMES = 2 -- A swap waits at least this many frames, even when the new windows are drawn sooner.
local SWAP_MAX_FRAMES = 10 -- After this many frames the swap is made even if the new windows aren't drawn yet.

-- Window

-- Builds a tab's contents on a page, either in the reader or in the tab's separate window.
local function buildTab(key, page, separate)
    pages[key] = page
    local tab = TAB_BY_KEY[key]
    -- A tab with a search gets it in the reader's tab row, or on the page of its separate window.
    local search = nil
    if tab.search then
        local host = separate and page.content or State.tabs.root
        local inTabs = not separate
        -- The Books tab's search has the scan button beside it.
        search = SearchBar.add(key, host, inTabs, key == "books" and BooksTab.scanToggle or nil)
    end
    -- Only a separate window's page places its search itself, so only it is given the search.
    tab.module.build(page, separate and search or nil)
end

-- Forgets a tab's page when it goes away.
local function forgetTabState(key)
    -- If PrettyUI failed before the tab's page was built, skip the tab's own forget.
    if State.flows[key] ~= nil then TAB_BY_KEY[key].module.forget() end
    pages[key], State.renderWhenShown[key] = nil, nil
end

-- The key of the window kept above the game's interfaces.
Reader.replaceTargetKey = State.replaceTargetKey

-- Whether a window should be hidden for a cutscene. During one, every window is hidden except the one the game's
-- box is laid under, which shows while a box is up or just went. A reader without its Dialogue tab is always hidden.
local function hiddenForCutscene(key)
    if not Cutscene.playing then return false end
    if key == "reader" and State.tabIndex("dialogue") == nil then return true end
    return not (key == State.replaceTargetKey() and BoxState.recentlyUp())
end

-- Hides or shows a window again to suit the cutscene state.
local function followCutscene(key, record)
    local window = record.window
    local hide = hiddenForCutscene(key)
    local showing
    if record.kind == "separate" then showing = window:IsActive() else showing = window.root.hidden ~= true end
    if hide and not record.cutsceneHidden and showing then
        record.cutsceneHidden = true
        window:Hide()
    elseif not hide and record.cutsceneHidden then
        record.cutsceneHidden = nil
        window:Show()
    end
end

-- Hides the reader and the separate windows when a cutscene starts and shows those it hid when it ends. main.lua
-- calls this for the start and end, and Reader.onFrame for a dialogue box coming or going during one.
local function followCutsceneAll()
    for _, key in ipairs(TAB_WINDOWS) do
        local record = State.windows[key]
        if record ~= nil then followCutscene(key, record) end
    end
end
Reader.cutsceneChanged = followCutsceneAll

-- Shows a window, unless a cutscene is keeping it hidden for now.
local function showUnlessCutscene(key)
    local record = State.windows[key]
    if record == nil then return end
    if hiddenForCutscene(key) then
        record.cutsceneHidden = true
    else
        record.window:Show()
    end
end

-- PrettyUI can only hide a separate window by turning it off, so one hidden for a cutscene still counts as open.
local function anySeparateOpen()
    for _, record in pairs(State.windows) do
        if record.kind == "separate" and (record.window:IsActive() or record.cutsceneHidden) then return true end
    end
    return false
end

-- Records whether the player wants the reader open, and saves it for the next load. It shows and hides nothing
-- itself.
local function setReaderOpen(open)
    State.wantOpen, State.readerDismissed = open, false
    Settings.set("readerOpen", open)
end

-- Draws a page that changed while it was hidden, now that it's shown.
local function renderIfChanged(key)
    if not State.renderWhenShown[key] then return end
    State.renderWhenShown[key] = nil
    -- The Settings page has no render. All it puts off while hidden is updating its locked controls.
    if key == "settings" then SettingsPage.lockChanged() else State.pending[key] = true end
end

-- Redraws a tab to fit its resized window. The Dialogue tab depends on the height while it shows one conversation.
local function tabResized(key, widthChanged, heightChanged)
    if TAB_BY_KEY[key].module.render
        and (widthChanged or (heightChanged and key == "dialogue" and DialogueTab.singleConversation())) then
        State.pending[key] = true
    end
end

-- Redraws the reader's tabs to fit when the reader is resized.
local function readerResized(widthChanged, heightChanged)
    pages[State.openTabKey]._scroll:Refresh()
    for _, key in ipairs(State.tabKeys) do tabResized(key, widthChanged, heightChanged) end
end

-- Makes the window that the game's dialogue box sits under fully opaque, so the box can't show through.
local function updateTargetOpacity()
    local target = Settings.dialogueMode() == "reader" and State.targetWindow() or nil
    for _, record in pairs(State.windows) do
        -- The custom dialogue box has its own opaque backdrop.
        if record.kind ~= "customBox" then WindowStyle.setOpaque(record.window, target == record.window) end
    end
end

-- Makes a tab's separate window, a NIS panel whose place and size PrettyUI keeps from then on.
local function createSeparate(tab)
    local key = tab.windowKey
    local parent = WindowStyle.parentLayer(key)
    local saved = Settings.values[tab.windowSetting]
    local x, y, width, height = Settings.fitToScreen(saved.x, saved.y, saved.width, saved.height,
        parent.width, parent.height)
    local separateRecord = { kind = "separate", onTopLayer = WindowStyle.onTopLayer(key) }
    separateRecord.window = State.PrettyUI.NisPanel.new(parent, {
        id = "read_later:" .. tab.key,
        tabText = tab.label,
        x = x, y = y, width = width, height = height,
        minHeight = WindowStyle.MIN_HEIGHT,
        buildContent = function(panel)
            buildTab(tab.key, panel, true)
            State.renderSoon(tab.key)
            return function()
                SearchBar.destroyFor(tab.key)
                -- The game's buttons go back in place when the separate Dialogue window closes.
                if tab.key == "dialogue" then PassThrough.release() end
                forgetTabState(tab.key)
                -- Closing the last open separate window while the reader is hidden closes the reader too.
                if State.windows[key] == separateRecord and State.readerDismissed and not anySeparateOpen() then
                    setReaderOpen(false)
                end
            end
        end,
    })
    WindowStyle.attachNisPanel(separateRecord.window)
    -- Redraws the window's text to fit when it is resized.
    WindowStyle.follow(separateRecord.window, {
        isCurrent = function() return State.windows[key] == separateRecord end,
        resized = function(widthChanged, heightChanged)
            local page = pages[tab.key]
            if page == nil then return end
            page._scroll:Refresh()
            tabResized(tab.key, widthChanged, heightChanged)
        end,
    })
    State.windows[key] = separateRecord
    followCutscene(key, separateRecord)
end

local function destroySeparate(key)
    local separateRecord = State.windows[key]
    State.windows[key] = nil
    if State.closeHiddenWindow == separateRecord.window then State.closeHiddenWindow = nil end
    -- A window hidden for a cutscene is turned back on first, so it isn't saved as off.
    if separateRecord.cutsceneHidden then separateRecord.window:Show() end
    WindowStyle.destroy(separateRecord.window)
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
                closedTabs[State.openTabKey] = true -- The rebuild then shows the first tab left.
                Reader.rebuildSoon()
                return
            end
            if anySeparateOpen() then
                State.readerDismissed = true
                return
            end
            setReaderOpen(false)
        end,
    })
    local record = { window = window, kind = "reader" }
    State.windows.reader = record
    madeOnTopKey = State.replaceTargetKey()
    -- Destroys the separate windows that are turned off or need to change layer, and lists the reader's tabs: those
    -- neither closed nor in a separate window.
    local entries, openIndex = {}, 1
    for _, tab in ipairs(TABS) do
        local key = tab.windowKey
        local separateRecord = State.windows[key]
        if separateRecord and (not Settings.values[tab.separateSetting]
            or separateRecord.onTopLayer ~= WindowStyle.onTopLayer(key)) then
            destroySeparate(key)
        end
        if not Settings.values[tab.separateSetting] and not closedTabs[tab.key] then
            State.tabKeys[#State.tabKeys + 1] = tab.key
            -- The hover cursor is turned off because PrettyUI's would be a misleading arrow.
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
            if key == "dialogue" then DialogueTab.onOpened() end
            renderIfChanged(key)
            SearchBar.showTab()
        end,
    })
    for index, key in ipairs(State.tabKeys) do buildTab(key, State.tabs:GetPage(index), false) end
    SearchBar.showTab()
    -- Makes the separate windows that are turned on but don't exist yet, showing those whose setting was just
    -- turned on.
    for _, tab in ipairs(TABS) do
        local key = tab.windowKey
        if Settings.values[tab.separateSetting] and State.windows[key] == nil then
            createSeparate(tab)
            if showWhenMade[tab.key] then showUnlessCutscene(key) end
        end
        showWhenMade[tab.key] = nil
    end

    -- Saves the reader's place and redraws its tabs as needed, laying it out once now.
    WindowStyle.follow(window, {
        isCurrent = function() return State.windows.reader == record end,
        save = "readerWindow",
        laidOut = function() renderIfChanged(State.openTabKey) end,
        resized = readerResized,
    })()
    updateTargetOpacity()
    WindowSizes.applyMinimums()
    if State.readerDismissed or State.swapping then window:Hide() end -- A replacement window is shown once drawn.
    followCutscene("reader", record)
end

function Reader.init(prettyui)
    State.PrettyUI = prettyui
end

-- Opens the reader, which is made on the next frame if it doesn't exist yet.
function Reader.show()
    setReaderOpen(true)
    local hadClosed = next(closedTabs) ~= nil
    closedTabs = {} -- Brings back the closed tabs.
    if hadClosed and State.windows.reader ~= nil then Reader.rebuildSoon() end
    -- Separate windows can outlive a reader destroyed while it was closed, and are shown again with it.
    for _, key in ipairs(TAB_WINDOWS) do showUnlessCutscene(key) end
end

-- Settings changes

-- What each setting's change requires of the windows, such as redrawing some views or making the windows again.
local ALL_VIEWS = { "dialogue", "books", "customBox" }
local DIALOGUE_VIEWS = { "dialogue", "customBox" }
local RESTYLE_ALL = { restyle = ALL_VIEWS }
local RESTYLE_DIALOGUE = { restyle = DIALOGUE_VIEWS }
local RENDER_DIALOGUE = { render = DIALOGUE_VIEWS }
local RETARGET = { target = true, refreshSettings = true, restyle = DIALOGUE_VIEWS }
local RENDER_DIALOGUE_TAB = { render = { "dialogue" } }
local REFRESH_SETTINGS = { refreshSettings = true }
-- A reaction's fields: restyle (views rendered again from scratch), render (views rendered again), rebuild (the
-- windows made again), separate (the tab whose separate window is shown once made), target (the windows are made
-- again if a different one should now sit on top) and refreshSettings (the Settings page's controls brought up to
-- date).
local REACTIONS = {
    textSize = RESTYLE_ALL, nameSize = RESTYLE_ALL, paragraphGap = RESTYLE_ALL, gameColours = RESTYLE_ALL,
    textColour = RESTYLE_ALL, accentColour = RESTYLE_ALL, searchColour = RESTYLE_ALL,
    playerColour = RESTYLE_DIALOGUE, messageColour = RESTYLE_DIALOGUE, centreNamesReader = RESTYLE_DIALOGUE,
    optionColour = RESTYLE_DIALOGUE, boxTextColour = RESTYLE_DIALOGUE, optionButtons = RESTYLE_DIALOGUE,
    boxBackgroundColour = RENDER_DIALOGUE, hideContinueArrow = RENDER_DIALOGUE,
    gameBackground = { render = DIALOGUE_VIEWS, refreshSettings = true },
    npcNameColours = { restyle = DIALOGUE_VIEWS, refreshSettings = true },
    showMessages = RENDER_DIALOGUE_TAB, showNarration = RENDER_DIALOGUE_TAB, showChatbox = RENDER_DIALOGUE_TAB,
    captureDialogueBoxes = RETARGET, dialogueMode = RETARGET, fullScreenDialogue = RETARGET,
    chatHeadPanels = REFRESH_SETTINGS, chatHeadsAlwaysNpc = REFRESH_SETTINGS, chatHeadsAlwaysPlayer = REFRESH_SETTINGS,
    separateDialogue = { rebuild = true, separate = "dialogue" },
    separateBooks = { rebuild = true, separate = "books" },
}

-- Updates the windows after a setting changes.
function Reader.settingsChanged(key)
    if key == nil or WindowSizes.DEPENDS_ON_SETTINGS[key] then WindowSizes.applyMinimums() end
    updateTargetOpacity()
    -- With no key every setting may have changed. That happens at load, before any window is made, and when the
    -- defaults are restored, where the Settings page makes the windows again on the next frame. So a restyle of the
    -- views is all that is needed here.
    local reaction = key == nil and RESTYLE_ALL or REACTIONS[key]
    if reaction == nil then return end
    -- A restyle draws the views again from scratch: raising the generation makes the Dialogue tab's kept panels stale.
    if reaction.restyle then
        State.renderGeneration = State.renderGeneration + 1
        for _, view in ipairs(reaction.restyle) do State.pending[view] = true end
    end
    for _, view in ipairs(reaction.render or {}) do State.renderSoon(view) end
    if reaction.separate then showWhenMade[reaction.separate] = Settings.values[key] or nil end
    -- Makes the windows again when asked, or when a different window should now sit on top.
    if reaction.rebuild or (reaction.target and State.replaceTargetKey() ~= madeOnTopKey) then Reader.rebuildSoon() end
    if reaction.refreshSettings then SettingsPage.refresh() end
end

-- Rebuilding and destroying

-- Takes the reader, and the custom dialogue box if it can't stay, out of the state so they can be destroyed.
-- With includeCustomBox the custom dialogue box is taken even if it could stay.
local function takeWindows(includeCustomBox)
    local customBox = (includeCustomBox or not CustomBox.canStay()) and State.customBox.window or nil
    local taken = { reader = State.windowOf("reader"), tabs = State.tabs, customBox = customBox, searches = {} }
    for _, key in ipairs(State.tabKeys) do
        taken.searches[key] = SearchBar.take(key)
        forgetTabState(key)
    end
    -- The hidden close button is forgotten only if its window is one being taken.
    local hidden = State.closeHiddenWindow
    if hidden == taken.reader then State.closeHiddenWindow = nil end
    State.windows.reader, State.tabs, State.settingsUpdates = nil, nil, nil
    State.tabKeys = {}
    if customBox ~= nil then State.windows.customBox, State.customBox = nil, {} end
    return taken
end

-- Destroys taken windows along with the tabs and search bars, which the windows don't own.
local function destroyWindows(taken)
    for _, search in pairs(taken.searches) do SearchBar.destroy(search) end
    if taken.tabs ~= nil then taken.tabs:Destroy() end
    if taken.reader ~= nil then WindowStyle.destroy(taken.reader) end
    if taken.customBox ~= nil then WindowStyle.destroy(taken.customBox) end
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
        destroyWindows(takeWindows()) -- (leaving a custom dialogue box that can stay)
        State.savedReadingPlace, swap.frames = swap.readingPlace, 0
    elseif State.windows.reader ~= nil or State.customBox.window ~= nil then
        local reader = State.windows.reader
        local reshow = reader ~= nil and not reader.cutsceneHidden and State.wantOpen and not State.readerDismissed
        local taken = takeWindows() -- (leaving a custom dialogue box that can stay)
        -- Closing a tab hides the reader, so it's shown again until the new one is drawn.
        if reshow and taken.reader.root.hidden then taken.reader:Show() end
        if taken.reader ~= nil or taken.customBox ~= nil then
            -- Taking the windows has just saved the Dialogue tab's reading place (DialogueTab.forget).
            swap = { old = taken, frames = 0, readingPlace = State.savedReadingPlace }
            State.swapping = true
        end
    else
        -- With no reader or custom dialogue box on screen there is nothing to swap. The separate windows are
        -- destroyed, and keeping the wish to be open lets the next frame make the windows again.
        local open = State.wantOpen
        Reader.destroy()
        State.wantOpen = open
    end
    State.sinceRender = RENDER_INTERVAL -- Lets the next frame render at once.
end

-- Opens at load if it was open last time.
function Reader.restore()
    State.wantOpen = Settings.values.readerOpen
end

-- Destroys every window, which stay closed until the reader is restored or shown.
function Reader.destroy()
    SettingsPage.closeConfirm()
    PassThrough.release()
    OptionButtons.cover(nil)
    destroyWindows(takeWindows(true)) -- (the custom dialogue box too)
    for key in pairs(State.windows) do destroySeparate(key) end -- Only the separate windows are left by now.
    if swap ~= nil then
        State.savedReadingPlace = swap.readingPlace
        destroyWindows(swap.old)
        swap, State.swapping = nil, false
    end
    State.wantOpen = false
end

-- Changes reported by main.lua and the game

-- Updates the Settings page when the chat access permission changes.
Reader.chatAccessChanged = SettingsPage.refresh

-- Follows the game's continue button appearing or going. The Dialogue tab shows or hides its continue arrow, and
-- the custom dialogue box is rendered again. BoxState calls this when the box read changes, and Reader.onFrame
-- when the box has gone.
local function continueChanged()
    DialogueTab.continueChanged()
    State.pending.customBox = true
end
BoxState.onContinueChanged = continueChanged

-- Redraws the dialogue when a conversation starts or ends, and brings up the Dialogue tab, scrolled to the newest
-- dialogue, if it's picked there.
function Reader.conversationChanged()
    Reader.dialogueChanged()
    if not Capture.inConversation() then
        State.nativeHeads = {} -- Native +'s heads go with its text at the next redraw.
        return
    end
    if Settings.dialogueMode() ~= "reader" then return end
    local index = State.openTabKey ~= "dialogue" and State.tabIndex("dialogue")
    if index then
        DialogueTab.showNewest()
        State.tabs:SetActive(index)
    end
end

-- Redraws the dialogue views after a line is added or changed.
function Reader.dialogueChanged()
    State.pending.customBox = true
    State.renderSoon("dialogue")
end

-- Passes the dialogue box's chat heads on to Native +.
function Reader.headsChanged(heads)
    State.nativeHeads = heads
    if Settings.nativePlus() then CustomBox.headsChanged() end
end

-- Shows the Books tab's scan button as off once the scan has ended by itself.
Reader.scanEnded = function() SearchBar.setScan(false) end

-- Shows the book whose page was just saved, flashing the Books tab if it isn't on screen.
function Reader.bookChanged(key)
    State.selectedBookKey = key
    State.pending.books = true
    if not State.tabOnScreen("books") then State.bookWaiting = true end
end

-- Each frame

-- Runs every frame to finish the tabs' scrolling and to make the reader when it's wanted. The scrolling comes
-- first, so a scroll asked for while pages are built or drawn this frame waits for the next, once PrettyUI knows
-- their height.
local function readerFrame()
    for _, tab in ipairs(TABS) do
        -- The Settings tab's entry is its scroll record, { page, pendingScroll }, rather than a flow.
        local flow = State.flows[tab.key]
        if flow ~= nil then Flow.applyPendingScroll(flow) end
    end
    if State.windows.reader == nil and State.wantOpen then
        -- If PrettyUI fails to make the reader, destroy the windows and stop trying until it's opened again.
        if not State.makeWindow("reader", createReader) then Reader.destroy() end
    end
end

-- Runs every frame to keep the windows, the game's dialogue box under them and the pending redraws up to date.
function Reader.onFrame(dt)
    local boxUp = BoxState.onScreen ~= nil
    -- The dialogue box mode is locked while a box is up, because changing it would move the box mid-line.
    local recentlyUp = BoxState.recentlyUp()
    if recentlyUp ~= State.replaceLocked then
        State.replaceLocked = recentlyUp
        SettingsPage.lockChanged()
        -- The panel standing in for the box on the Dialogue tab follows it, so the tab is rendered again.
        if Settings.dialogueMode() == "reader" then State.renderSoon("dialogue") end
        -- Once the box has gone, the continue arrow is hidden and the custom dialogue box rendered again.
        if not recentlyUp then continueChanged() end
        -- During a cutscene, a box coming or going shows or hides the window the dialogue is picked in.
        if Cutscene.playing then followCutsceneAll() end
    end
    readerFrame()
    CustomBox.onFrame()
    ReaderFlash.onFrame(dt, boxUp)
    if OptionButtons.optionsOpen() then PassThrough.followQuestHighlights(dt) end
    local pending = State.pending
    if swap ~= nil then
        -- Finishes a rebuild once the new windows are drawn; if they aren't within a few frames, swaps anyway.
        swap.frames = swap.frames + 1
        local drawn = (State.windows.reader ~= nil or not State.wantOpen)
            and not (pending.dialogue or pending.books or pending.customBox)
            and (State.flows.dialogue == nil or State.flows.dialogue.pendingScroll == nil)
            and (State.customBox.flow == nil or State.customBox.flow.pendingScroll == nil)
        if (drawn and swap.frames >= SWAP_MIN_FRAMES) or swap.frames >= SWAP_MAX_FRAMES then
            if State.wantOpen and not State.readerDismissed then showUnlessCutscene("reader") end
            if State.customBox.window ~= nil and State.customBox.wanted then State.customBox.window:Show() end
            destroyWindows(swap.old)
            swap, State.swapping = nil, false
        end
    end
    if swap ~= nil then
        -- While a rebuild is still swapping windows, the game's box is only put back if the setting was turned off.
        if not Settings.replacing() then OptionButtons.cover(nil) end
    elseif (boxUp and Settings.replacing()) or OptionButtons.covering() or State.closeHiddenWindow ~= nil then
        -- Keeps the game's box under the window while it's up, and puts things back once after it goes.
        local window, flow, onScreen = State.targetWindow()
        PassThrough.placeBox(window, flow, onScreen)
    end

    -- Draws the views waiting to be drawn again, at most once per render interval.
    State.sinceRender = State.sinceRender + dt
    if (pending.dialogue or pending.books or pending.customBox) and State.sinceRender >= RENDER_INTERVAL then
        State.sinceRender = 0
        local renderedSeparate = false -- Whether a separate window's page was drawn, covering its search.
        for _, tab in ipairs(TABS) do
            local key = tab.key
            -- A tab's page waiting to be drawn is drawn if it's on screen, or else marked to draw once it shows.
            if pending[key] then
                pending[key] = false
                if State.flows[key] ~= nil and not State.tabOnScreen(key) then
                    State.renderWhenShown[key] = true
                elseif State.flows[key] ~= nil then
                    tab.module.render()
                    State.renderWhenShown[key] = nil
                    if State.windows[tab.windowKey] ~= nil then renderedSeparate = true end
                end
            end
        end
        if pending.customBox then
            pending.customBox = false
            if State.customBox.flow ~= nil and State.customBox.wanted then CustomBox.render() end
        end
        if renderedSeparate then SearchBar.raiseSeparate() end
    end
end

return Reader
