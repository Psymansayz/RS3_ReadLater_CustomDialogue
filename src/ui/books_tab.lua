-- The Books tab: the books read in game, chosen from a dropdown, and their pages.

local History = require("src/data/history")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local Flow = require("src/ui/flow")
local State = require("src/ui/reader_state")
local SearchText = require("src/ui/search_text")
local SearchBar = require("src/ui/search_bar")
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

-- The books dropdown's closed box, made to show the title of the book opened in game.
-- Workaround: selecting that book in the dropdown by code never took reliably (docs/NOTES.md lists what
-- was tried); so while the cover is on, the box's own text is made invisible and a label of ours is laid
-- over it with the open book's title. The player clicking the dropdown open puts it back as it was, so its
-- list is as usual. (Not on its change events: it can send those on its own after its list is given.)
local titleCover = { wanted = false, label = nil, saved = nil }

-- Its dropdown gone with the page it was on (the label with it): a new dropdown gets a new cover.
function titleCover.forget()
    titleCover.label, titleCover.saved, titleCover.shown = nil, nil, nil
end

function titleCover.hide()
    local saved = titleCover.saved
    titleCover.saved, titleCover.shown = nil, nil
    if titleCover.label ~= nil then titleCover.label.hidden = true end
    if saved ~= nil then
        local root = BooksTab.combo.root
        root.entryText.rgba, root.selectedForegroundRGBA, root.mouseoverForegroundRGBA = saved[1], saved[2], saved[3]
        root.entryText.alpha, root.entryText.isShadowed = saved.alpha, saved.isShadowed
    end
end

function titleCover.show(title)
    local root = BooksTab.combo.root
    if titleCover.saved == nil then
        -- Invisible: its colours, and its own alpha and shadow too (seen: with only the colours
        -- cleared, the old title still showed, in black).
        titleCover.saved = { root.entryText.rgba, root.selectedForegroundRGBA, root.mouseoverForegroundRGBA,
            alpha = root.entryText.alpha, isShadowed = root.entryText.isShadowed }
        root.entryText.rgba, root.selectedForegroundRGBA, root.mouseoverForegroundRGBA = 0, 0, 0
        root.entryText.alpha, root.entryText.isShadowed = 0, false
    end
    local label = titleCover.label
    if label == nil then
        label = State.PrettyUI.NewComponent(ui.Text, root.parent)
        label.clickthrough = true
        label.maxLines = 1
        label.alignHorizontal = ui.AlignMode.TOPLEFT
        label.alignVertical = ui.AlignMode.CENTRE
        titleCover.label = label
    end
    -- Where the box's own text goes: its 8 inset at the left, clear of its arrow button (as wide
    -- as the box is high) at the right; in its font and colour. Written only when that or the title changed.
    label:MoveToFront()
    local shown = table.concat({ title, root.x, root.y, root.width, root.height, root.entryText.font }, "\0")
    if shown == titleCover.shown then return end
    titleCover.shown = shown
    label:SetPos(root.x + 8, root.y)
    label:SetSize(math.max(1, root.width - 8 - root.height), root.height)
    label.font = root.entryText.font
    label.rgba = titleCover.saved[1]
    label.isShadowed = titleCover.saved.isShadowed
    label.content = TextClean.escape(title)
    label.hidden = false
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
-- opens where it was left. The Dialogue tab's follow (flow.follow) does the scrolling.
local places = {}

-- Forgotten with the history they belong to (another character's).
function BooksTab.forgetPlaces()
    places = {}
    if BooksTab.flow ~= nil then BooksTab.flow.shownBook = nil end
end

-- The book shown kept where it's scrolled to, as its page goes (the windows made again): the new page opens it
-- there. (Nothing if the page was never drawn: what was kept stays.)
function BooksTab.keepPlace(flow)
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
    if blank then
        -- (the blank page: nothing)
    elseif book == nil and #History.books > 0 then
        State.noMatches(flow, State.search.books, "books")
    elseif book == nil then
        flow:Add("No books yet. Open a book in game and turn its pages; every page you see is saved here.",
            { font = body, colour = State.dimmed(values.textColour) })
    else
        flow:Add(SearchText.highlight(TextClean.escape(book.title), query),
            { font = headingFont, colour = values.accentColour, align = ui.AlignMode.CENTRE,
                maxLines = Flow.TITLE_LINES })
        -- Each page whose next page can still be read: an arrow just after it (as many as there are), its hover
        -- saying how to get the rest.
        local incomplete = SPRITES.expanded ~= nil and incompletePages(book) or {}
        local previous, part = nil, nil
        for _, page in ipairs(book.pages) do
            -- A book in parts: each part's title over its pages, and the parts not read yet before it.
            if page.part ~= nil and page.part ~= part then
                if page.part > (part or 0) + 1 then
                    flow:Add(missingParts(book, (part or 0) + 1, page.part - 1), { font = body,
                        colour = State.dimmed(values.textColour), gap = sectionGap, align = ui.AlignMode.CENTRE })
                end
                flow:Add(SearchText.highlight(TextClean.escape(book.partFormat:format(page.part)), query), {
                    font = headingFont, colour = values.accentColour, gap = sectionGap, align = ui.AlignMode.CENTRE,
                    maxLines = Flow.TITLE_LINES,
                })
                part, previous = page.part, nil
            end
            if page.number > 0 then
                local label = "Page " .. page.number
                if previous ~= nil and previous > 0 and page.number > previous + 1 then
                    label = "Pages " .. (previous + 1) .. "-" .. (page.number - 1) .. " not read yet  |  " .. label
                end
                flow:Add(label, { font = body, colour = State.dimmed(values.textColour), gap = sectionGap,
                    align = ui.AlignMode.CENTRE })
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
            titleCover.wanted = true -- (the dropdown's box shows the book shown next: titleCover)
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
    local sorted, shownLabel = {}, nil
    for index, listedBook in ipairs(listed) do
        local label = bookLabel(listedBook, counts)
        if keys[index] == shownKey then shownLabel = label end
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

    local flow = BooksTab.flow
    -- Another book shown: where the last one was left remembered, and this one opened where it was left.
    if shownKey ~= flow.shownBook then
        if flow.shownBook ~= nil then places[flow.shownBook] = flow.page._scroll.scrollY end
        flow.shownBook = shownKey
        flow.follow = { position = shownKey ~= nil and places[shownKey] or 0 }
    end
    flow:Clear()
    layOut(flow, book, blank, shownKey, query)
    flow:Finish()
    -- The dropdown.
    local combo = BooksTab.combo -- (made with the flow, buildTab)
    -- (its list given again only when it changed: PrettyUI makes the whole list again each time)
    local parts = { tostring(selectedID) }
    for _, entry in ipairs(entries) do parts[#parts + 1] = entry.id .. "=" .. entry.label end
    local signature = table.concat(parts, "\n")
    if signature ~= combo.readLaterEntries then
        combo.readLaterEntries = signature
        BooksTab.suppressCombo = true
        combo:SetEntries(entries, selectedID)
        BooksTab.suppressCombo = false
    end
    if titleCover.wanted and book ~= nil then
        titleCover.show(shownLabel)
    else
        titleCover.hide()
    end
end

BooksTab.renderBooks = renderBooks
BooksTab.titleCover = titleCover

local PRETTYUI_PADDING = 14 -- PrettyUI's page padding at the sides (its layout's default)

-- The Books tab built on page (a tab in the reader, or its own panel): the dropdown, and the book's flow under it.
-- search: the panel's search, placed at the right of the page level with the dropdown (the dropdown leaving room for
-- its glass: from PrettyUI's left padding to the glass, with a gap each side of it); nil in the reader, whose search
-- is in its tab row.
function BooksTab.build(page, search)
    local comboWidth = search and -(PRETTYUI_PADDING + SearchBar.BUTTON + SearchBar.GAP * 2) or nil
    local combo = page:AddComboBox({
        width = comboWidth, widthAnchor = comboWidth and 1.0 or nil,
        entries = {},
        onChange = function(_, entryID, _, eventType)
            if BooksTab.suppressCombo or not State.isSelected(eventType) then return end
            local bookKey = bookKeys[entryID]
            if bookKey ~= nil and bookKey ~= State.selectedBook then
                State.selectedBook = bookKey
                State.pending.books = true
            end
        end,
    })
    BooksTab.combo = combo
    -- A new dropdown: a new cover over it, if one's wanted. The player opening it: the cover off.
    titleCover.forget()
    combo.root:Subscribe(ui.Hook.ONCLICK, function()
        titleCover.wanted = false
        titleCover.hide()
        return false
    end)
    BooksTab.flow = Flow.new(page, combo.root.y + combo.root.height + 12, true)
    if search ~= nil then
        search.bar:SetPos(-(SearchBar.WIDTH + SearchBar.GAP),
            combo.root.y + math.floor((combo.root.height - SearchBar.BUTTON) / 2), 1.0)
    end
end

-- The tab's page gone: the book's place kept for the next (BooksTab.keepPlace), its flow, dropdown and cover let go.
function BooksTab.forget()
    if BooksTab.flow ~= nil then BooksTab.keepPlace(BooksTab.flow) end
    BooksTab.flow, BooksTab.combo = nil, nil
    titleCover.forget()
end

return BooksTab
