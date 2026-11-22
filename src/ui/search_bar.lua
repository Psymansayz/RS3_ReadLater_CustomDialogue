-- The search on the reader's Dialogue and Books pages (src/ui/reader.lua makes them with the pages).

local TextClean = require("src/data/text_clean")
local State = require("src/ui/reader_state")
local Later = require("src/later")
local PAD = State.PAD
local PANEL_PAD = State.PANEL_PAD
local TAB_ROW = State.TAB_ROW

local SearchBar = {}

-- Each is a magnifying glass, in the reader's tab row (at its right,
-- for the tab shown) or at the right of a separate panel's first row (its header is only a thin strip,
-- shown while the interface is unlocked): beside the Books dropdown, or the first conversation (narrowed
-- to keep clear of it). On the separate Dialogue panel, the open box takes a row of its own above the
-- conversations (SearchBar.placeDialogue). Clicking it opens a text box to its left;
-- clicking it again (or Enter) filters the page by what's typed. Emptying the box shows everything
-- again at once and closes the box a moment later (SEARCH_HIDE_DELAY), unless it still has the
-- keyboard (then a moment after it loses it), as does clicking the glass with it empty.
-- Limitation: the box can't be given the keyboard from here: it's clicked into to type.
local SEARCH_FIELD_WIDTH, SEARCH_FIELD_HEIGHT = 150, 24
SearchBar.BUTTON = 24
SearchBar.GAP = 4
SearchBar.WIDTH = SEARCH_FIELD_WIDTH + SearchBar.GAP + SearchBar.BUTTON
local SEARCH_HIDE_DELAY = 1.5

local bars = {} -- key -> { key, bar, field, button, open, focused, inTabs, place, right }

-- Workaround: PrettyUI raises its tab buttons after the bar is made (and whenever a tab is chosen), covering
-- the open box; so the bar is raised again as it opens and after a tab is chosen (SearchBar.showTab).
local function raise(entry)
    entry.bar:MoveToFront()
end

local function setOpen(entry, open)
    local changed = entry.open ~= nil and entry.open ~= open
    entry.open = open
    Later.cancel("search " .. entry.key)
    if not open then entry.focused = false end
    entry.field.root.hidden = not open
    entry.field.root.clickthrough = not open
    if open then raise(entry) end
    -- (moved to its own row at once; the conversations follow on the next render)
    if changed and entry.place then
        entry.place()
        State.renderSoon(entry.key)
    end
end

local function isBlank(entry)
    return TextClean.plain(entry.field:GetText()) == ""
end

-- In the reader's tab row, only the shown tab's (raised over the tabs, which PrettyUI has just raised). A box
-- left blank closes when its tab is switched away from (one still searching stays open, to come back to).
function SearchBar.showTab()
    for key, entry in pairs(bars) do
        if entry.inTabs then
            local shown = key == State.openTabKey
            entry.bar.hidden = not shown
            if shown then raise(entry) end
            if entry.open and not shown and isBlank(entry) then setOpen(entry, false) end
        end
    end
end

-- A box emptied: closed a moment later (SEARCH_HIDE_DELAY) if it's still there and empty. Still typed in, it's left
-- open, and closed a moment after it loses the keyboard (onChange is told then).
local function closeSoon(entry)
    Later.run("search " .. entry.key, SEARCH_HIDE_DELAY, function()
        if bars[entry.key] == entry and not entry.focused and isBlank(entry) then
            setOpen(entry, false)
        end
    end)
end

-- host: the tabs' layer (inTabs) or a separate panel's page content (its row placed as the page is built).
-- Returns the search's entry.
function SearchBar.add(key, host, inTabs)
    local rowHeight = inTabs and TAB_ROW or SearchBar.BUTTON
    local bar = State.PrettyUI.NewComponent(ui.Layer, host)
    bar.clickthrough = true
    bar:SetPos(-(SearchBar.WIDTH + SearchBar.GAP), 0, 1.0)
    bar:SetSize(SearchBar.WIDTH, rowHeight)
    local entry = { key = key, bar = bar, inTabs = inTabs }
    raise(entry) -- (over the tabs)
    local function apply(text)
        text = TextClean.plain(text)
        if text == State.search[key] then return end
        State.search[key] = text
        State.renderSoon(key)
    end
    -- (the box fills the bar left of the glass, so a wider bar widens it)
    entry.field = State.PrettyUI.TextField.new(bar, {
        x = 0, y = math.floor((rowHeight - SEARCH_FIELD_HEIGHT) / 2),
        width = -(SearchBar.GAP + SearchBar.BUTTON), widthAnchor = 1.0, height = SEARCH_FIELD_HEIGHT,
        categoryID = "auto",
        placeholder = "Search", text = State.search[key], maxLength = 100,
        onChange = function(_, reason, content)
            -- Whether it has the keyboard: there's no telling directly, but clicking into it or typing
            -- gives it, and clicking elsewhere (or Esc) is reported when it goes.
            local results = ui.InputFieldActionResult
            entry.focused = reason ~= results.SUBMIT_ON_FOCUS_LOSS and reason ~= results.SUBMIT_ON_ESCAPE
            if TextClean.plain(content) == "" then
                apply("") -- emptied: everything shown again, and the box closed in a moment
                closeSoon(entry)
            else
                Later.cancel("search " .. key)
            end
        end,
        onSubmit = function(_, content) apply(content) end,
    })
    entry.field.root:Subscribe(ui.Hook.ONCLICK, function()
        entry.focused = true
        return false
    end)
    entry.button = State.PrettyUI.SpriteButton.new(bar, "SEARCH", function()
        if not entry.open then return setOpen(entry, true) end
        local text = entry.field:GetText()
        apply(text)
        if TextClean.plain(text) == "" then setOpen(entry, false) end
    end, {
        x = -SearchBar.BUTTON, xAnchor = 1.0, y = math.floor((rowHeight - SearchBar.BUTTON) / 2),
        -- Workaround: a tooltip's box is made in its parent, by default the button's (the bar), which has
        -- an ID of its own (PrettyUI's automatic IDs), and PrettyUI refuses to make it there ("cannot
        -- host a content container"); so it's made in the host (the tab row, or the page's content).
        categoryID = "auto", size = SearchBar.BUTTON, tooltip = { text = "Search", parent = host },
    })
    setOpen(entry, State.search[key] ~= "") -- (still searching when made again: open)
    bars[key] = entry
    return entry
end

-- The separate Dialogue panel's search, placed as its page is drawn (right: the conversations' right edge).
-- Closed, its glass is level with the first conversation's icons and that panel ends left of it; open, the
-- box and glass take a row of their own above the conversations, as wide as they are. Returns the
-- conversations' top and the corner they keep clear of (DialogueTab: flow.corner), if any.
function SearchBar.placeDialogue(entry, right)
    entry.right = right
    local bar = entry.bar
    if entry.open then
        bar:SetPos(PAD, PAD)
        bar:SetSize(right - PAD, SearchBar.BUTTON)
        return PAD + SearchBar.BUTTON + PAD, nil
    end
    local glassY = PAD + PANEL_PAD + math.floor((State.ICON_SIZE - SearchBar.BUTTON) / 2)
    bar:SetPos(right - SearchBar.WIDTH, glassY)
    bar:SetSize(SearchBar.WIDTH, SearchBar.BUTTON)
    return PAD, { bottom = glassY + SearchBar.BUTTON, left = right - SearchBar.BUTTON }
end

-- Workaround: a separate panel's page is drawn after its search is made, and its conversations' panels
-- would cover the glass (and take its clicks); so the glasses are raised after each render.
function SearchBar.raisePanels()
    for _, entry in pairs(bars) do
        if not entry.inTabs then entry.bar:MoveToFront() end
    end
end

-- A search box and its button (their Destroy also unbinds their tooltips).
local function destroy(entry)
    entry.field:Destroy()
    entry.button:Destroy()
end

-- A tab's search destroyed with its page.
function SearchBar.forget(key)
    local entry = bars[key]
    if entry == nil then return end
    destroy(entry)
    bars[key] = nil
end

-- A tab's search taken out, for its window's teardown to destroy (SearchBar.destroy) once the new one is up.
function SearchBar.take(key)
    local entry = bars[key]
    bars[key] = nil
    return entry
end

SearchBar.destroy = destroy

return SearchBar
