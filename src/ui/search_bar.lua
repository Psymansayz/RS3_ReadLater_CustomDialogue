-- The search box on the reader's Dialogue and Books pages. Each search is a magnifying glass button that opens a
-- text box beside it and filters the page by what is typed; the reader creates them along with its pages. The box
-- can't be given the keyboard from code, so the player clicks into it to type. A page can add a toggle button of its
-- own to the right of the glass.

local TextClean = require("src/data/text_clean")
local State = require("src/ui/reader_state")
local Later = require("src/later")
local PAD = State.PAD
local PANEL_PAD = State.PANEL_PAD
local TAB_ROW = State.TAB_ROW

local SearchBar = {}

-- The sizes of the search box and its button, and how long an emptied box waits before closing.
local SEARCH_FIELD_WIDTH, SEARCH_FIELD_HEIGHT = 150, 24
SearchBar.BUTTON = 24
SearchBar.GAP = 4
SearchBar.WIDTH = SEARCH_FIELD_WIDTH + SearchBar.GAP + SearchBar.BUTTON
local SEARCH_HIDE_DELAY = 1.5

local bars = {} -- Each page's search, by tab key.

-- PrettyUI raises its tab buttons over the search box, so the box is raised again whenever it opens or a tab changes.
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
    -- The separate Dialogue panel's search moves to or from its own row, so the conversations move with it.
    if changed and entry.right then
        SearchBar.placeDialogue(entry, entry.right)
        State.renderSoon(entry.key)
    end
end

local function isBlank(entry)
    return TextClean.plain(entry.field:GetText()) == ""
end

-- Shows only the open tab's search in the tab row, closing any empty box on a tab the player has left.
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

-- Closes an emptied search box after a short delay, once the player is no longer typing in it.
local function closeSoon(entry)
    Later.run("search " .. entry.key, SEARCH_HIDE_DELAY, function()
        if bars[entry.key] == entry and not entry.focused and isBlank(entry) then
            setOpen(entry, false)
        end
    end)
end

-- Creates a page's search in either the reader's tab row or a separate panel's page, and returns it. The toggle, if
-- given, has its sprites while on and off, a tooltip, a function saying whether it is on and one called when it's
-- clicked.
function SearchBar.add(key, host, inTabs, toggle)
    local rowHeight = inTabs and TAB_ROW or SearchBar.BUTTON
    local toggleRoom = toggle and SearchBar.BUTTON + SearchBar.GAP or 0
    local width = SearchBar.WIDTH + toggleRoom
    local bar = State.PrettyUI.NewComponent(ui.Layer, host)
    bar.clickthrough = true
    bar:SetPos(-(width + SearchBar.GAP), 0, 1.0)
    bar:SetSize(width, rowHeight)
    local entry = { key = key, bar = bar, inTabs = inTabs, width = width }
    raise(entry)
    local function apply(text)
        text = TextClean.plain(text)
        if text == State.search[key] then return end
        State.search[key] = text
        State.renderSoon(key)
    end
    entry.field = State.PrettyUI.TextField.new(bar, {
        x = 0, y = math.floor((rowHeight - SEARCH_FIELD_HEIGHT) / 2),
        width = -(SearchBar.GAP + SearchBar.BUTTON + toggleRoom), widthAnchor = 1.0, height = SEARCH_FIELD_HEIGHT,
        categoryID = "auto",
        placeholder = "Search", text = State.search[key], maxLength = 100,
        onChange = function(_, reason, content)
            -- The game can't say whether the box has the keyboard, so it is inferred from how the text changed.
            local results = ui.InputFieldActionResult
            entry.focused = reason ~= results.SUBMIT_ON_FOCUS_LOSS and reason ~= results.SUBMIT_ON_ESCAPE
            if TextClean.plain(content) == "" then
                apply("")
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
    local buttonY = math.floor((rowHeight - SearchBar.BUTTON) / 2)
    entry.button = State.PrettyUI.SpriteButton.new(bar, "SEARCH", function()
        if not entry.open then return setOpen(entry, true) end
        local text = entry.field:GetText()
        apply(text)
        if TextClean.plain(text) == "" then setOpen(entry, false) end
    end, {
        x = -(SearchBar.BUTTON + toggleRoom), xAnchor = 1.0, y = buttonY,
        -- PrettyUI can't host the tooltip inside the bar, so it is created in the host instead.
        categoryID = "auto", size = SearchBar.BUTTON, tooltip = { text = "Search", parent = host },
    })
    if toggle then
        local sprite = State.PrettyUI.NewComponent(ui.Sprite, bar)
        sprite:SetPos(-SearchBar.BUTTON, buttonY, 1.0)
        sprite:SetSize(SearchBar.BUTTON, SearchBar.BUTTON)
        sprite.clickthrough = false
        entry.toggle = { sprite = sprite, spec = toggle, on = toggle.isOn() }
        sprite.spriteID = entry.toggle.on and toggle.on or toggle.off
        sprite:Subscribe(ui.Hook.ONCLICK, function()
            SearchBar.setToggle(key, not entry.toggle.on)
            toggle.onClick(entry.toggle.on)
            return false
        end)
        -- PrettyUI can't host the tooltip inside the bar, so it is created in the host instead.
        entry.toggle.tooltip = State.PrettyUI.Tooltip.attach(sprite, host, { text = toggle.tooltip })
    end
    setOpen(entry, State.search[key] ~= "") -- A search still in progress keeps its box open.
    bars[key] = entry
    return entry
end

-- Places the separate Dialogue panel's search beside the first conversation, or on its own row when open.
-- Returns where the conversations should start and the corner they must keep clear of, if any.
function SearchBar.placeDialogue(entry, right)
    entry.right = right
    local bar = entry.bar
    if entry.open then
        bar:SetPos(PAD, PAD)
        bar:SetSize(right - PAD, SearchBar.BUTTON)
        return PAD + SearchBar.BUTTON + PAD, nil
    end
    local glassY = PAD + PANEL_PAD + math.floor((State.ICON_SIZE - SearchBar.BUTTON) / 2)
    bar:SetPos(right - entry.width, glassY)
    bar:SetSize(entry.width, SearchBar.BUTTON)
    return PAD, { bottom = glassY + SearchBar.BUTTON, left = right - SearchBar.BUTTON }
end

-- A separate panel's conversations are drawn over its search, so the searches are raised after each render.
function SearchBar.raisePanels()
    for _, entry in pairs(bars) do
        if not entry.inTabs then entry.bar:MoveToFront() end
    end
end

-- Shows a page's toggle as on or off.
function SearchBar.setToggle(key, on)
    local entry = bars[key]
    local toggle = entry and entry.toggle
    if toggle == nil or toggle.on == on then return end
    toggle.on = on
    toggle.sprite.spriteID = on and toggle.spec.on or toggle.spec.off
end

local function destroy(entry)
    entry.field:Destroy()
    entry.button:Destroy()
    if entry.toggle then entry.toggle.tooltip:Destroy() end
end

-- Destroys a tab's search along with its page.
function SearchBar.forget(key)
    local entry = bars[key]
    if entry == nil then return end
    destroy(entry)
    bars[key] = nil
end

-- Hands over a tab's search so it can be destroyed later, once its replacement is showing.
function SearchBar.take(key)
    local entry = bars[key]
    bars[key] = nil
    return entry
end

SearchBar.destroy = destroy

return SearchBar
