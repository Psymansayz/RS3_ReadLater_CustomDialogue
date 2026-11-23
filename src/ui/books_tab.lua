-- The Books tab: the books read in game, chosen from a dropdown, and their pages.

local Dev = require("src/dev")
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

-- Workaround: the dropdown's list changes as books are read, deleted or searched for, so position-based ids
-- would shift, and the dropdown would keep showing the old title under the reused id; so each book gets an id
-- of its own that stays with it.
local bookIDs, bookKeys, nextBookID = {}, {}, 1

local function bookEntryID(key)
    local entryID = bookIDs[key]
    if entryID == nil then
        entryID = nextBookID
        nextBookID = nextBookID + 1
        bookIDs[key], bookKeys[entryID] = entryID, key
    end
    return entryID
end

-- A book the player can finish reading: a page read with its next page arrow showing (page.more) whose next
-- page hasn't been read, in the same part. Nothing else counts: missing parts, or pages missing with no arrow
-- seen, may not be the player's to read yet (parts are often handed out one at a time). Unnumbered pages
-- (single-page documents) never count.
-- Returns those pages ({ [page] = true }; empty for a complete book).
local function incompletePages(book)
    local read = {} -- part (0 for none) -> { [page number] = true }
    for _, page in ipairs(book.pages) do
        local part = page.part or 0
        read[part] = read[part] or {}
        read[part][page.number] = true
    end
    local found = {}
    for _, page in ipairs(book.pages) do
        if page.more == true and page.number > 0 and not read[page.part or 0][page.number + 1] then
            found[page] = true
        end
    end
    return found
end

-- Parts first to last not read yet, as one line ("Custodian's log page 1 not read yet", or "... page 2 to ...
-- page 4 not read yet").
local function missingParts(book, first, last)
    local text = book.partFormat:format(first)
    if last > first then text = text .. " to " .. book.partFormat:format(last) end
    return text .. " not read yet"
end

-- A book's first few words (of its first page's first paragraph), for telling books of the same title
-- apart.
local FIRST_WORDS = 4
local function firstWords(book)
    local paragraph = book.pages[1].paragraphs[1]
    local text = paragraph and paragraph.text or "" -- (stored plain)
    local words = {}
    for word in text:gmatch("%S+") do
        if #words == FIRST_WORDS then return table.concat(words, " ") .. "..." end
        words[#words + 1] = word
    end
    return table.concat(words, " ")
end

-- How many books of each title there are.
local function titleCounts()
    local counts = {}
    for _, book in ipairs(History.books) do counts[book.title] = (counts[book.title] or 0) + 1 end
    return counts
end

-- How a book is listed in the dropdown: its title (with its first few words when another book has the
-- same title), marked if not every page has been read.
-- counts: titleCounts().
local function bookLabel(book, counts)
    local label = book.title
    if counts[book.title] > 1 then
        local words = firstWords(book)
        if words ~= "" then label = label .. " (" .. words .. ")" end
    end
    return label .. (next(incompletePages(book)) ~= nil and " (incomplete)" or "")
end

-- The dropdown's first entry, always there: no book, the page left blank. Its key is no book's.
BooksTab.BLANK_BOOK, BooksTab.BLANK_LABEL = "blank:", "(Blank page)" -- (book keys are titles, or obj:/loc: ids)

-- What a book is searched by: its title and every paragraph.
local function bookTexts(book)
    local texts = { book.title }
    for _, page in ipairs(book.pages) do
        for _, paragraph in ipairs(page.paragraphs) do texts[#texts + 1] = paragraph.text end
    end
    return texts
end

-- How far down each book's page was scrolled (by History.bookKey), for this session: a book picked again
-- opens where it was left (Flow.scrollNextFrame).
local places = {}

-- Forgotten with the books they belong to ("Clear books").
function BooksTab.forgetPlaces()
    places = {}
    if State.flows.books ~= nil then State.flows.books.shownBook = nil end
end

-- The book shown kept where it's scrolled to, as another is shown or its page goes (the windows made again): it opens
-- there next. (Nothing if the page was never drawn: what was kept stays.)
local function keepPlace(flow)
    if flow.shownBook ~= nil then places[flow.shownBook] = flow.page._scroll.scrollY end
end

local INCOMPLETE_TIP = "Not every page of this book has been read yet. Open it in game and flip through all of its "
    .. "pages to save the rest here."

-- The page of the book shown (or the blank page, no matches, or no books yet) laid out in flow.
local function layOut(flow, book, blank, shownKey, query)
    local values = Settings.values
    local body = Settings.font(false)
    local headingFont = Settings.nameFont()
    local gap = values.paragraphGap
    local sectionGap = gap * 2 + 10 -- (before a page's number, a part's title, an arrow and the button)
    -- A heading (the book's title, a part's), and a dimmed note (a page's number, the parts not read yet), centred.
    local function heading(text, headingGap)
        flow:Add(SearchText.highlight(TextClean.escape(text), query), { font = headingFont,
            colour = values.accentColour, gap = headingGap, align = ui.AlignMode.CENTRE, maxLines = Flow.TITLE_LINES })
    end
    local function note(text)
        flow:Add(text, { font = body, colour = State.dimmed(values.textColour), gap = sectionGap,
            align = ui.AlignMode.CENTRE })
    end
    if blank then
        -- (the blank page: nothing)
    elseif book == nil and #History.books > 0 then
        State.noMatches(flow, State.search.books, "books")
    elseif book == nil then
        flow:Add("No books yet. Open a book in game and turn its pages; every page you see is saved here.",
            { font = body, colour = State.dimmed(values.textColour) })
    else
        heading(book.title, 0)
        -- Each page whose next page can still be read: an arrow just after it (as many as there are), its hover
        -- saying how to get the rest.
        local incomplete = SPRITES.expanded ~= nil and incompletePages(book) or {}
        local previous, part = nil, nil
        for _, page in ipairs(book.pages) do
            -- A book in parts: each part's title over its pages, and the parts not read yet before it.
            if page.part ~= nil and page.part ~= part then
                if page.part > (part or 0) + 1 then note(missingParts(book, (part or 0) + 1, page.part - 1)) end
                heading(book.partFormat:format(page.part), sectionGap)
                part, previous = page.part, nil
            end
            if page.number > 0 then
                local label = "Page " .. page.number
                if previous ~= nil and previous > 0 and page.number > previous + 1 then
                    label = "Pages " .. (previous + 1) .. "-" .. (page.number - 1) .. " not read yet  |  " .. label
                end
                note(label)
            end
            previous = page.number
            for _, paragraph in ipairs(page.paragraphs) do
                local heading = paragraph.heading == true
                -- In the game's colours if it had any and the setting keeps them (as the Dialogue tab); each line
                -- the game broke it into ("\n") a label of its own, straight under the last.
                local shown = (values.gameColours and paragraph.markup) or TextClean.escape(paragraph.text)
                local first = true
                for line in (shown .. "\n"):gmatch("(.-)\n") do
                    flow:Add(SearchText.highlight(line, query), {
                        font = heading and headingFont or body,
                        colour = heading and values.accentColour or values.textColour,
                        gap = first and (heading and gap + 6 or gap) or 0,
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
        -- At the end of the book: a button deleting it from the saved books (the next one read is shown).
        flow.y = flow.y + sectionGap
        flow:Button("Delete this book", function()
            History.removeBook(book)
            places[shownKey] = nil
            if State.selectedBook == shownKey then State.selectedBook = nil end
            State.renderSoon("books")
        end)
    end
end

-- (only with its flow made: Reader.tick checks)
local function renderBooks()

    -- Searching: only the books with the text in a paragraph (or the title), the one shown among them.
    -- (listed: most recently read first, which picks the book shown when none is chosen; the dropdown lists
    -- them A to Z)
    local query = SearchText.plain(State.search.books)
    local listed = {}
    for _, book in ipairs(History.books) do
        if query == "" or SearchText.entryMatches(book, query, bookTexts) then listed[#listed + 1] = book end
    end
    -- The book shown: the one chosen if it's listed, else the first listed (unless the blank page is chosen). A search
    -- that leaves the chosen book out shows another without forgetting the choice; with none chosen, the one shown
    -- becomes it.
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
    -- The dropdown: the blank page first, then the books A to Z by how they're listed (ignoring case).
    local counts = titleCounts()
    local sorted = {}
    for index, listedBook in ipairs(listed) do
        local label = bookLabel(listedBook, counts)
        sorted[index] = { label = label, order = label:lower(), key = keys[index] }
    end
    table.sort(sorted, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.key < b.key
    end)
    local blankID = bookEntryID(BooksTab.BLANK_BOOK)
    local entries, selectedID = { { label = BooksTab.BLANK_LABEL, id = blankID } }, blank and blankID or nil
    for _, item in ipairs(sorted) do
        local entryID = bookEntryID(item.key)
        entries[#entries + 1] = { label = item.label, id = entryID }
        if item.key == shownKey then selectedID = entryID end
    end

    -- The dropdown, made again when what it should show changed (but for the player's own pick, which it shows
    -- already).
    -- Workaround: a dropdown's closed box doesn't show a selection made by code (docs/NOTES.md lists what was tried
    -- to make it), and its entries can only be given again with one. So the dropdown is made again, with its entries
    -- and the shown book selected as it's made, only to update the title it shows.
    -- Made before the book's text is laid out: PrettyUI lays the page's own controls out again as it's placed, and
    -- that sets the page's content height to theirs (only the dropdown's), which would leave the book with no scroll
    -- (no scrollbar, and its place lost at the top). The flow's own height is set after it (Flow:Finish), and the
    -- book put back where it was scrolled to (that height cut its scroll to the top).
    local combo = BooksTab.combo -- (made with the flow, BooksTab.build)
    local keptY = nil
    local parts = {}
    for _, entry in ipairs(entries) do parts[#parts + 1] = entry.id .. "=" .. entry.label end
    local signature = table.concat(parts, "\n")
    if signature ~= combo.readLaterEntries or combo:GetSelectedID() ~= selectedID then
        if Dev.log then -- TEMPORARY (BOOKCOMBO): how often it's made again, and why
            Dev.log(("BOOKCOMBO|made again|entries changed=%s|selected %s, wanted %s"):format(
                tostring(signature ~= combo.readLaterEntries), tostring(combo:GetSelectedID()), tostring(selectedID)))
        end
        keptY = BooksTab.page._scroll.scrollY
        combo = ViewLayout.replace(BooksTab.page, combo, function() return BooksTab.makeCombo(entries, selectedID) end)
        combo.readLaterEntries = signature
        BooksTab.combo = combo
    end
    local flow = State.flows.books
    -- Another book shown: where the last one was left remembered, and this one opened where it was left.
    if shownKey ~= flow.shownBook then
        keepPlace(flow)
        flow.shownBook = shownKey
        Flow.scrollNextFrame(flow, shownKey ~= nil and places[shownKey] or 0)
    end
    flow:Clear()
    layOut(flow, book, blank, shownKey, query)
    flow:Finish()
    if keptY ~= nil and flow.follow == nil then flow.page:SetScrollPosition(keptY) end
end

BooksTab.render = renderBooks

local PRETTYUI_PADDING = 14 -- PrettyUI's page padding at the sides (its layout's default)

-- The Books tab built on page (a tab in the reader, or its own panel): the dropdown, and the book's flow under it.
-- search: the panel's search, placed at the right of the page level with the dropdown (the dropdown leaving room for
-- its glass: from PrettyUI's left padding to the glass, with a gap each side of it); nil in the reader, whose search
-- is in its tab row.
function BooksTab.build(page, search)
    local comboWidth = search and -(PRETTYUI_PADDING + SearchBar.BUTTON + SearchBar.GAP * 2) or nil
    -- The dropdown with these entries, and one selected (or none: nil).
    function BooksTab.makeCombo(entries, selectedID)
        return page:AddComboBox({
            width = comboWidth, widthAnchor = comboWidth and 1.0 or nil,
            entries = entries, selectedID = selectedID,
            onChange = function(_, entryID, _, eventType)
                if not State.isSelected(eventType) then return end
                local bookKey = bookKeys[entryID]
                if bookKey ~= nil and bookKey ~= State.selectedBook then
                    State.selectedBook = bookKey
                    State.pending.books = true
                end
            end,
        })
    end
    local combo = BooksTab.makeCombo({}, nil)
    BooksTab.page, BooksTab.combo = page, combo
    State.flows.books = Flow.new(page, combo.root.y + combo.root.height + 12, true)
    if search ~= nil then
        search.bar:SetPos(-(SearchBar.WIDTH + SearchBar.GAP),
            combo.root.y + math.floor((combo.root.height - SearchBar.BUTTON) / 2), 1.0)
    end
end

-- The tab's page gone: the book's place kept for the next (keepPlace), its flow and dropdown let go.
function BooksTab.forget()
    if State.flows.books ~= nil then keepPlace(State.flows.books) end
    State.flows.books, BooksTab.combo, BooksTab.page, BooksTab.makeCombo = nil, nil, nil, nil
end

return BooksTab
