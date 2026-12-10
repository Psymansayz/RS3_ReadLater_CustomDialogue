-- The search box on the reader's Dialogue and Books pages. Each search is a magnifying glass button (the glass) that
-- opens a text box beside it and filters the page by what is typed; the reader creates them along with its pages.
-- The box can't be given the keyboard from code, so the player clicks into it to type. A page can add a toggle
-- button of its own to the right of the glass.

local TextClean = require("src/data/text_clean")
local State = require("src/ui/reader_state")
local Later = require("src/later")
local PAD = State.PAD

local SearchBar = {}

-- The sizes of the search box and its button, and how long an emptied box waits before closing.
local SEARCH_FIELD_WIDTH, SEARCH_FIELD_HEIGHT = 150, 24
SearchBar.BUTTON_SIZE = 24
SearchBar.GAP = 4
local SEARCH_HIDE_DELAY = 1.5

local searches = {} -- Each page's search, by tab key.

-- Opens or closes a search's text box, leaving its glass in place.
local function setOpen(search, open)
    -- The first call, from SearchBar.add, sets the box up and doesn't count as a change.
    local changed = search.open ~= nil and search.open ~= open
    search.open = open
    Later.cancel("search " .. search.key)
    if not open then search.focused = false end
    search.field.root.hidden = not open
    search.field.root.clickthrough = not open
    -- PrettyUI raises its tab buttons over the search box, so the box is raised again as it opens.
    if open then search.bar:MoveToFront() end
    -- The separate Dialogue window's search moves to or from its own row, so the conversations move with it.
    if changed and search.right then
        SearchBar.placeDialogue(search, search.right)
        State.renderSoon(search.key)
    end
end

-- Shows only the open tab's search in the tab row, closing any empty box on a tab the player has left.
function SearchBar.showTab()
    for key, search in pairs(searches) do
        if search.inTabs then
            local shown = key == State.openTabKey
            search.bar.hidden = not shown
            if shown then search.bar:MoveToFront() end -- Over PrettyUI's tab buttons, which rise as tabs change.
            if search.open and not shown and TextClean.plain(search.field:GetText()) == "" then
                setOpen(search, false)
            end
        end
    end
end

-- Shows a search's toggle as on or off.
local function showToggle(toggle, on)
    if toggle.on == on then return end
    toggle.on = on
    toggle.sprite.spriteID = on and toggle.spec.onSprite or toggle.spec.offSprite
end

-- Creates a page's search in either the reader's tab row or a separate window's page, and returns it. The toggle, if
-- given, has its sprites while on and off, a tooltip, a function saying whether it is on and one called when it's
-- clicked.
-- A search's fields: key, bar (its layer), inTabs, width, field, button, toggle ({ sprite, spec, on, tooltip }),
-- open, focused, and right (only on the separate Dialogue window's search, set by placeDialogue).
function SearchBar.add(key, host, inTabs, toggle)
    local rowHeight = inTabs and State.TAB_ROW or SearchBar.BUTTON_SIZE
    local toggleRoom = toggle and SearchBar.BUTTON_SIZE + SearchBar.GAP or 0
    local width = SEARCH_FIELD_WIDTH + SearchBar.GAP + SearchBar.BUTTON_SIZE + toggleRoom
    local bar = State.PrettyUI.NewComponent(ui.Layer, host)
    bar.clickthrough = true
    bar:SetPos(-(width + SearchBar.GAP), 0, 1.0)
    bar:SetSize(width, rowHeight)
    local search = { key = key, bar = bar, inTabs = inTabs, width = width }
    bar:MoveToFront() -- Over PrettyUI's tab buttons.
    local function setSearchText(text)
        text = TextClean.plain(text)
        if text == State.searchText[key] then return end
        State.searchText[key] = text
        State.renderSoon(key)
    end
    search.field = State.PrettyUI.TextField.new(bar, {
        x = 0, y = math.floor((rowHeight - SEARCH_FIELD_HEIGHT) / 2),
        width = -(SearchBar.GAP + SearchBar.BUTTON_SIZE + toggleRoom), widthAnchor = 1.0, height = SEARCH_FIELD_HEIGHT,
        categoryID = "auto",
        placeholder = "Search", text = State.searchText[key], maxLength = 100,
        onChange = function(_, reason, content)
            -- The game can't say whether the box has the keyboard, so it is inferred from how the text changed.
            local results = ui.InputFieldActionResult
            search.focused = reason ~= results.SUBMIT_ON_FOCUS_LOSS and reason ~= results.SUBMIT_ON_ESCAPE
            if TextClean.plain(content) == "" then
                setSearchText("")
                -- Closes the emptied search box after a short delay, once the player is no longer typing in it.
                Later.schedule("search " .. search.key, SEARCH_HIDE_DELAY, function()
                    if searches[search.key] == search and not search.focused
                        and TextClean.plain(search.field:GetText()) == "" then
                        setOpen(search, false)
                    end
                end)
            else
                Later.cancel("search " .. search.key)
            end
        end,
        onSubmit = function(_, content) setSearchText(content) end,
    })
    search.field.root:Subscribe(ui.Hook.ONCLICK, function()
        search.focused = true
        return false
    end)
    local buttonY = math.floor((rowHeight - SearchBar.BUTTON_SIZE) / 2)
    search.button = State.PrettyUI.SpriteButton.new(bar, "SEARCH", function()
        if not search.open then return setOpen(search, true) end
        local text = search.field:GetText()
        setSearchText(text)
        if TextClean.plain(text) == "" then setOpen(search, false) end
    end, {
        x = -(SearchBar.BUTTON_SIZE + toggleRoom), xAnchor = 1.0, y = buttonY,
        -- PrettyUI can't host the tooltip inside the bar, so it is created in the host instead.
        categoryID = "auto", size = SearchBar.BUTTON_SIZE, tooltip = { text = "Search", parent = host },
    })
    if toggle then
        local sprite = State.PrettyUI.NewComponent(ui.Sprite, bar)
        sprite:SetPos(-SearchBar.BUTTON_SIZE, buttonY, 1.0)
        sprite:SetSize(SearchBar.BUTTON_SIZE, SearchBar.BUTTON_SIZE)
        sprite.clickthrough = false
        search.toggle = { sprite = sprite, spec = toggle, on = toggle.isOn() }
        sprite.spriteID = search.toggle.on and toggle.onSprite or toggle.offSprite
        sprite:Subscribe(ui.Hook.ONCLICK, function()
            showToggle(search.toggle, not search.toggle.on)
            toggle.onClick(search.toggle.on)
            return false
        end)
        search.toggle.tooltip = State.PrettyUI.Tooltip.attach(sprite, host, { text = toggle.tooltip })
    end
    setOpen(search, State.searchText[key] ~= "") -- A search still in progress keeps its box open.
    searches[key] = search
    return search
end

-- Places the separate Dialogue window's search beside the first conversation, or on its own row when open.
-- Returns where the conversations should start and the corner they must keep clear of.
function SearchBar.placeDialogue(search, right)
    search.right = right
    local bar = search.bar
    if search.open then
        bar:SetPos(PAD, PAD)
        bar:SetSize(right - PAD, SearchBar.BUTTON_SIZE)
        -- The conversations start below the search's row, with nothing to keep clear of.
        local topBelowRow = PAD + SearchBar.BUTTON_SIZE + PAD
        return topBelowRow, nil
    end
    -- The glass is centred on the first panel's icons.
    local glassY = PAD + State.PANEL_PAD + math.floor((State.ICON_SIZE - SearchBar.BUTTON_SIZE) / 2)
    bar:SetPos(right - search.width, glassY)
    bar:SetSize(search.width, SearchBar.BUTTON_SIZE)
    return PAD, { bottom = glassY + SearchBar.BUTTON_SIZE, left = right - SearchBar.BUTTON_SIZE }
end

-- A separate window's conversations are drawn over its search, so the searches are raised after each render.
function SearchBar.raiseSeparate()
    for _, search in pairs(searches) do
        if not search.inTabs then search.bar:MoveToFront() end
    end
end

-- Shows the Books tab's scan button as on or off.
function SearchBar.setScan(on)
    local search = searches.books
    if search ~= nil and search.toggle ~= nil then showToggle(search.toggle, on) end
end

-- Destroys a search taken from its tab. Only PrettyUI's own controls are destroyed here, which are the field, the
-- button and the toggle's tooltip. The bar and the toggle's sprite are plain components, which go with their host.
function SearchBar.destroy(search)
    search.field:Destroy()
    search.button:Destroy()
    if search.toggle then search.toggle.tooltip:Destroy() end
end

-- Hands over a tab's search so it can be destroyed later, once its replacement is showing.
function SearchBar.take(key)
    local search = searches[key]
    searches[key] = nil
    return search
end

-- Destroys a tab's search along with its page.
function SearchBar.destroyFor(key)
    local search = SearchBar.take(key)
    if search ~= nil then SearchBar.destroy(search) end
end

return SearchBar
