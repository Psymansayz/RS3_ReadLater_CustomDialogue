-- The Books tab, which shows the books the player has read in game. A dropdown picks the book and its saved pages
-- are laid out below it, with notes for any pages or parts not read yet.

local Dev = require("src/dev")
local Documents = require("src/game/documents")
local History = require("src/data/history")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local Flow = require("src/ui/flow")
local State = require("src/ui/reader_state")
local SearchText = require("src/ui/search_text")
local SearchBar = require("src/ui/search_bar")
local ViewLayout = require("src/ui/view_layout")
local Reader = State.Reader
local ICON_SIZE = State.ICON_SIZE
local PAD = State.PAD
local SPRITES = State.SPRITES

local BooksTab = {}

-- Finds the pages whose next page the player could read but hasn't saved yet, which makes the book incomplete.
local function incompletePages(book)
    local read = {}
    for _, page in ipairs(book.pages) do
        local part = page.part or 0
        read[part] = read[part] or {}
        read[part][page.number] = true
    end
    local found = {}
    for _, page in ipairs(book.pages) do
        if page.more == true and not read[page.part or 0][page.number + 1] then
            found[page] = true
        end
    end
    return found
end

-- A note naming a range of parts that haven't been read yet.
local function missingParts(book, first, last)
    local text = book.partFormat:format(first)
    if last > first then text = text .. " to " .. book.partFormat:format(last) end
    return text .. " not read yet"
end

-- A book's first few words, used to tell apart books with the same title.
local FIRST_WORDS = 4
local function firstWords(book)
    local paragraph = book.pages[1].paragraphs[1]
    local text = paragraph and paragraph.text or ""
    local words = {}
    for word in text:gmatch("%S+") do
        if #words == FIRST_WORDS then return table.concat(words, " ") .. "..." end
        words[#words + 1] = word
    end
    return table.concat(words, " ")
end

local function titleCounts()
    local counts = {}
    for _, book in ipairs(History.books) do counts[book.title] = (counts[book.title] or 0) + 1 end
    return counts
end

-- Each book's dropdown label and its sorting order, kept until the book changes or its title stops or starts being
-- shared, so a render doesn't work out every label again.
local labels = setmetatable({}, { __mode = "k" })

-- How a book is named in the dropdown, telling apart shared titles and marking incomplete books.
-- Returns the label and its lower-case version for sorting.
local function bookLabel(book, counts)
    local shared, revision = counts[book.title] > 1, History.revision(book)
    local cached = labels[book]
    if cached ~= nil and cached.revision == revision and cached.shared == shared then
        return cached.label, cached.order
    end
    local label = book.title
    if shared then
        local words = firstWords(book)
        if words ~= "" then label = label .. " (" .. words .. ")" end
    end
    label = label .. (next(incompletePages(book)) ~= nil and " (incomplete)" or "")
    labels[book] = { revision = revision, shared = shared, label = label, order = label:lower() }
    return label, labels[book].order
end

-- The dropdown's first entry, which shows a blank page instead of a book.
BooksTab.BLANK_BOOK, BooksTab.BLANK_LABEL = "blank:", "(Blank page)"

-- The texts a book is searched by, which are its title and every paragraph.
local function bookTexts(book)
    local texts = { book.title }
    for _, page in ipairs(book.pages) do
        for _, paragraph in ipairs(page.paragraphs) do texts[#texts + 1] = paragraph.text end
    end
    return texts
end

-- How far each book was scrolled this session, so a book picked again opens where the player left it.
local places = {}

-- Forgets every book's scroll position, for when the saved books are cleared.
function BooksTab.forgetPlaces()
    places = {}
    if State.flows.books ~= nil then State.flows.books.shownBook = nil end
end

-- Remembers how far the shown book is scrolled so it can reopen there.
local function keepPlace(flow)
    if flow.shownBook ~= nil then places[flow.shownBook] = flow.page._scroll.scrollY end
end

local INCOMPLETE_TIP = "Not every page of this book has been read yet. Open it in game and flip through all of its "
    .. "pages to save the rest here."

-- Lays out the shown book's pages, or a message when there is no book to show.
local function layOut(flow, book, blank, shownKey, query)
    local values = Settings.values
    local body = Settings.font(false)
    local headingFont = Settings.nameFont()
    local gap = values.paragraphGap
    local sectionGap = gap * 2 + 10 -- The larger space that separates a book's sections.
    -- Centred headings for titles and dimmed notes for page numbers and unread parts.
    local function heading(text, headingGap)
        flow:Add(SearchText.highlight(TextClean.escape(text), query), { font = headingFont,
            colour = values.accentColour, gap = headingGap, align = ui.AlignMode.CENTRE, maxLines = Flow.TITLE_LINES })
    end
    local function note(text)
        flow:Add(text, { font = body, colour = State.dimmed(values.textColour), gap = sectionGap,
            align = ui.AlignMode.CENTRE })
    end
    if blank then
        -- The blank page shows nothing.
    elseif book == nil and #History.books > 0 then
        State.noMatches(flow, State.search.books, "books")
    elseif book == nil then
        flow:Add("No books yet. Open a book in game and turn its pages; every page you see is saved here.",
            { font = body, colour = State.dimmed(values.textColour) })
    else
        heading(book.title, 0)
        -- Pages followed by unread pages get an arrow whose tooltip explains how to save the rest.
        local incomplete = SPRITES.expanded ~= nil and incompletePages(book) or {}
        local previous, part = nil, nil
        -- A book of just its first page needs no page number.
        local numbered = #book.pages > 1 or book.pages[1].number > 1
        for _, page in ipairs(book.pages) do
            -- A book in parts gets a title for each part, after a note on any parts skipped.
            if page.part ~= nil and page.part ~= part then
                if page.part > (part or 0) + 1 then note(missingParts(book, (part or 0) + 1, page.part - 1)) end
                heading(book.partFormat:format(page.part), sectionGap)
                part, previous = page.part, nil
            end
            if numbered then
                local label = "Page " .. page.number
                if previous ~= nil and page.number > previous + 1 then
                    label = "Pages " .. (previous + 1) .. "-" .. (page.number - 1) .. " not read yet  |  " .. label
                end
                note(label)
            end
            previous = page.number
            for _, paragraph in ipairs(page.paragraphs) do
                local isHeading = paragraph.heading == true
                -- Each line the game broke the paragraph into becomes its own label.
                local shown = (values.gameColours and paragraph.markup) or TextClean.escape(paragraph.text)
                local first = true
                for line in (shown .. "\n"):gmatch("(.-)\n") do
                    flow:Add(SearchText.highlight(line, query), {
                        font = isHeading and headingFont or body,
                        colour = isHeading and values.accentColour or values.textColour,
                        gap = first and (isHeading and gap + 6 or gap) or 0,
                    })
                    first = false
                end
            end
            if incomplete[page] then
                flow.y = flow.y + sectionGap
                local x = PAD + math.floor((flow:Width() - ICON_SIZE) / 2)
                local arrow = flow:Sprite(SPRITES.expanded, x, flow.top + flow.y, ICON_SIZE)
                flow:Tooltip(arrow, INCOMPLETE_TIP)
                flow.y = flow.y + ICON_SIZE
            end
        end
        -- A button at the end deletes the book from the saved books.
        flow.y = flow.y + sectionGap
        flow:Button("Delete this book", function()
            History.removeBook(book)
            places[shownKey] = nil
            if State.selectedBook == shownKey then State.selectedBook = nil end
            State.renderSoon("books")
        end)
    end
end

local comboWidth = nil -- The dropdown's width, narrowed to leave room for a separate panel's search.

-- Creates the dropdown with the given entries and selection.
local function makeCombo(entries, selectedID)
    return BooksTab.page:AddComboBox({
        width = comboWidth, widthAnchor = comboWidth and 1.0 or nil,
        entries = entries, selectedID = selectedID,
        onChange = function(_, entryID, _, eventType)
            if not State.isSelected(eventType) then return end
            local bookKey = entries[entryID] and entries[entryID].key
            if bookKey ~= nil and bookKey ~= State.selectedBook then
                State.selectedBook = bookKey
                State.pending.books = true
            end
        end,
    })
end

-- Redraws the Books tab, refreshing the dropdown and laying out the chosen book.
local function renderBooks()
    -- Only books matching the search are listed, most recently read first.
    local query = SearchText.plain(State.search.books)
    local listed = {}
    for _, book in ipairs(History.books) do
        if query == "" or SearchText.entryMatches(book, query, bookTexts) then listed[#listed + 1] = book end
    end
    -- Show the chosen book if it is listed, or otherwise the first listed one, without forgetting the choice.
    local blank = State.selectedBook == BooksTab.BLANK_BOOK
    local keys, book, shownKey = {}, nil, nil
    for index, listedBook in ipairs(listed) do
        keys[index] = History.bookKey(listedBook)
        if keys[index] == State.selectedBook then book, shownKey = listedBook, keys[index] end
    end
    if book == nil and not blank and listed[1] ~= nil then
        book, shownKey = listed[1], keys[1]
        if State.selectedBook == nil then State.selectedBook = shownKey end
    end
    -- The dropdown lists the blank page first and then the books in alphabetical order.
    local counts = titleCounts()
    local sorted = {}
    for index, listedBook in ipairs(listed) do
        local label, order = bookLabel(listedBook, counts)
        sorted[index] = { label = label, order = order, key = keys[index] }
    end
    table.sort(sorted, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.key < b.key
    end)
    -- Each entry's id is its place in the list, since the dropdown is made again whenever the list changes.
    local entries = { { label = BooksTab.BLANK_LABEL, id = 1, key = BooksTab.BLANK_BOOK } }
    local selectedID = blank and 1 or nil
    for _, item in ipairs(sorted) do
        local entryID = #entries + 1
        entries[entryID] = { label = item.label, id = entryID, key = item.key }
        if item.key == shownKey then selectedID = entryID end
    end

    -- The dropdown can't show a selection made by code, so it is made again whenever its entries or selection change.
    -- Remaking it resets the page's height and scroll, so it is done before the book is laid out and scrolled back.
    local combo = BooksTab.combo
    local keptY = nil
    local parts = {}
    for _, entry in ipairs(entries) do parts[#parts + 1] = entry.key .. "=" .. entry.label end
    local signature = table.concat(parts, "\n")
    if signature ~= combo.readLaterEntries or combo:GetSelectedID() ~= selectedID then
        keptY = BooksTab.page._scroll.scrollY
        combo = ViewLayout.replace(BooksTab.page, combo, function() return makeCombo(entries, selectedID) end)
        combo.readLaterEntries = signature
        BooksTab.combo = combo
    end
    local flow = State.flows.books
    -- When the book changes, remember where the old one was left and open the new one where it was left.
    if shownKey ~= flow.shownBook then
        keepPlace(flow)
        flow.shownBook = shownKey
        Flow.scrollNextFrame(flow, shownKey ~= nil and places[shownKey] or 0)
    end
    -- The book is laid out again, and a remade dropdown's page goes back to where it was scrolled.
    flow:Clear()
    layOut(flow, book, blank, shownKey, query)
    if keptY ~= nil then flow.follow = flow.follow or { position = keptY } end
    flow:Finish()
    flow:FollowNow()
end

BooksTab.render = renderBooks

local PRETTYUI_PADDING = 14 -- PrettyUI's default padding at the sides of a page.

-- The scan button beside the search, which looks for the rarer document windows until the player clicks away from
-- the document or it closes. It is left out if the game doesn't know its sprites.
BooksTab.searchToggle = SPRITES.scanOn and SPRITES.scanOff and {
    on = SPRITES.scanOn, off = SPRITES.scanOff,
    tooltip = "Scan for an open book. Use this for books, scrolls and notes that aren't saved by themselves.",
    isOn = Documents.scanning,
    onClick = Documents.setScanning,
} or nil

-- Shows the scan button as off once the scan has ended by itself.
function BooksTab.scanEnded()
    SearchBar.setToggle("books", false)
end

-- Builds the Books tab on a page with the dropdown on top, leaving room beside it for a separate panel's search.
function BooksTab.build(page, search)
    comboWidth = search and -(PRETTYUI_PADDING + SearchBar.BUTTON * 2 + SearchBar.GAP * 3) or nil
    BooksTab.page = page
    local combo = makeCombo({}, nil)
    BooksTab.combo = combo
    State.flows.books = Flow.new(page, combo.root.y + combo.root.height + 12, true)
    if search ~= nil then
        search.bar:SetPos(-(search.width + SearchBar.GAP),
            combo.root.y + math.floor((combo.root.height - SearchBar.BUTTON) / 2), 1.0)
    end
end

-- Lets go of the tab's page once it is gone, remembering where the shown book was scrolled to.
function BooksTab.forget()
    if State.flows.books ~= nil then keepPlace(State.flows.books) end
    State.flows.books, BooksTab.combo, BooksTab.page = nil, nil, nil
end

return BooksTab
