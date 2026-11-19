-- The Books tab: the books read in game, chosen from a dropdown, and their pages.

local History = require("src/data/history")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local State = require("src/ui/reader_state")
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
        local root = State.bookCombo.root
        root.entryText.rgba, root.selectedForegroundRGBA, root.mouseoverForegroundRGBA = saved[1], saved[2], saved[3]
        root.entryText.alpha, root.entryText.isShadowed = saved.alpha, saved.isShadowed
    end
end

function titleCover.show(title)
    local root = State.bookCombo.root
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

local function bookIncomplete(book)
    return next(incompletePages(book)) ~= nil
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
-- Kept per book until it changes (History.revision) or another book comes to share its title (or stops):
-- book -> { revision, shared, label }.
local labelCache = setmetatable({}, { __mode = "k" })
local function bookLabel(book, counts)
    local revision, shared = History.revision(book), counts[book.title] > 1
    local cached = labelCache[book]
    if cached ~= nil and cached.revision == revision and cached.shared == shared then return cached.label end
    local label = book.title
    if shared then
        local words = firstWords(book)
        if words ~= "" then label = label .. " (" .. words .. ")" end
    end
    label = label .. (bookIncomplete(book) and " (incomplete)" or "")
    labelCache[book] = { revision = revision, shared = shared, label = label }
    return label
end

-- The dropdown's first entry, always there: no book, the page left blank. Its key is no book's.
Reader.BLANK_BOOK, Reader.BLANK_LABEL = "blank:", "(Blank page)" -- (book keys are titles, or obj:/loc: ids)

-- What a book is searched by: its title and every paragraph.
local function bookTexts(book)
    local texts = { book.title }
    for _, page in ipairs(book.pages) do
        for _, paragraph in ipairs(page.paragraphs) do texts[#texts + 1] = paragraph.text end
    end
    return texts
end

local function bookMatches(book, query)
    return State.entryMatches(book, query, bookTexts)
end

-- How far down each book's page was scrolled (by History.bookKey), for this session: a book picked again
-- opens where it was left. The Dialogue tab's follow (flow.follow) does the scrolling.
local places = {}

-- Forgotten with the history they belong to (another character's).
function BooksTab.forgetPlaces()
    places = {}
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
        flow:Add(State.highlight(TextClean.escape(book.title), query),
            { font = headingFont, colour = values.accentColour, align = ui.AlignMode.CENTRE })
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
                flow:Add(State.highlight(TextClean.escape(book.partFormat:format(page.part)), query), {
                    font = headingFont, colour = values.accentColour, gap = sectionGap, align = ui.AlignMode.CENTRE,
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
                    flow:Add(State.highlight(line, query), {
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

local function renderBooks()
    if State.bookFlow == nil then return end

    -- Searching: only the books with the text in a paragraph (or the title), the one shown among them.
    -- (listed: most recently read first, which picks the book shown when none is chosen; the dropdown lists
    -- them A to Z)
    local query = State.searchText(State.search.books)
    local listed = {}
    for _, book in ipairs(History.books) do
        if query == "" or bookMatches(book, query) then listed[#listed + 1] = book end
    end
    -- The book shown: the one chosen if it's listed, else the first listed (unless the blank page is chosen).
    local blank = State.selectedBook == Reader.BLANK_BOOK
    local keys, book, shownKey = {}, nil, nil
    for index, listedBook in ipairs(listed) do
        keys[index] = History.bookKey(listedBook)
        if keys[index] == State.selectedBook then book, shownKey = listedBook, keys[index] end
    end
    if book == nil and not blank and listed[1] ~= nil then
        State.selectedBook, book, shownKey = keys[1], listed[1], keys[1]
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
    local blankID = bookEntryID(Reader.BLANK_BOOK)
    local entries, selectedID = { { label = Reader.BLANK_LABEL, id = blankID } }, blank and blankID or nil
    for _, item in ipairs(sorted) do
        local entryID = bookEntryID(item.key)
        entries[#entries + 1] = { label = item.label, id = entryID }
        if item.key == State.selectedBook then selectedID = entryID end
    end

    local flow = State.bookFlow
    -- Another book shown: where the last one was left remembered, and this one opened where it was left.
    if shownKey ~= flow.shownBook then
        if flow.shownBook ~= nil then places[flow.shownBook] = flow.page._scroll.scrollY end
        flow.shownBook = shownKey
        flow.follow = { position = shownKey ~= nil and places[shownKey] or 0 }
    end
    -- Laid out, and again if that made a scrollbar come or go (the search, labels and order above don't change).
    repeat
        flow:Clear()
        layOut(flow, book, blank, shownKey, query)
    until not flow:Finish()
    -- The dropdown, once the page has settled (not again on the pass laid out again for the scrollbar).
    local combo = State.bookCombo
    if combo ~= nil then
        -- (its list given again only when it changed: PrettyUI makes the whole list again each time)
        local parts = { tostring(selectedID) }
        for _, entry in ipairs(entries) do parts[#parts + 1] = entry.id .. "=" .. entry.label end
        local signature = table.concat(parts, "\n")
        if signature ~= combo.readLaterEntries then
            combo.readLaterEntries = signature
            State.suppressBookCombo = true
            combo:SetEntries(entries, selectedID)
            State.suppressBookCombo = false
        end
        if titleCover.wanted and book ~= nil then
            titleCover.show(shownLabel)
        else
            titleCover.hide()
        end
    end
end

BooksTab.bookKeys = bookKeys
BooksTab.renderBooks = renderBooks
BooksTab.titleCover = titleCover

return BooksTab
