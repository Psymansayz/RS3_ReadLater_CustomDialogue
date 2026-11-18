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

-- Workaround: the dropdown's list is ordered by when each book was last read, so position-based ids would
-- shift whenever a book moves to the top, and the dropdown would keep showing the old title under the
-- reused id; so each book gets an id of its own that stays with it.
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

function titleCover.hide()
    local saved = titleCover.saved
    titleCover.saved = nil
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
    -- as the box is high) at the right; in its font and colour.
    label:SetPos(root.x + 8, root.y)
    label:SetSize(math.max(1, root.width - 8 - root.height), root.height)
    label.font = root.entryText.font
    label.rgba = titleCover.saved[1]
    label.isShadowed = titleCover.saved.isShadowed
    label.content = TextClean.escape(title)
    label.hidden = false
    label:MoveToFront()
end

-- A book with pages not read yet: a gap between pages seen (books always open at page 1, so the first
-- is never missing), or more after the last one seen (its next page arrow was showing when it was
-- read: page.more). Unnumbered pages (single-page documents) never count.
local function bookIncomplete(book)
    local previous, last = nil, nil
    for _, page in ipairs(book.pages) do -- (in page order)
        local number = page.number
        if number ~= nil and number > 0 then
            if previous ~= nil and number > previous + 1 then return true end
            previous, last = number, page
        end
    end
    return last ~= nil and last.more == true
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
    return label .. (bookIncomplete(book) and " (incomplete)" or "")
end

-- The dropdown's first entry, always there: no book, the page left blank. Its key is no book's.
Reader.BLANK_BOOK, Reader.BLANK_LABEL = "blank:", "(Blank page)" -- (book keys are titles, or obj:/loc: ids)

-- Whether the searched text (query, as State.searchText makes it) is in a book's title or a paragraph,
-- ignoring case. Both are stored plain, so they are only lowered, not cleaned again.
local function bookMatches(book, query)
    if book.title:lower():find(query, 1, true) then return true end
    for _, page in ipairs(book.pages) do
        for _, paragraph in ipairs(page.paragraphs) do
            if paragraph.text:lower():find(query, 1, true) then return true end
        end
    end
    return false
end

local INCOMPLETE_TIP = "Not every page of this book has been read yet. Open it in game and flip through all of its "
    .. "pages to save the rest here."

local function renderBooks()
    if State.bookFlow == nil then return end
    local values = Settings.values
    local body = Settings.font(false)
    local headingFont = Settings.nameFont()
    local gap = values.paragraphGap

    -- Searching: only the books with the text in a paragraph (or the title), the one shown among them.
    local query = State.searchText(State.search.books)
    local listed = {}
    for _, book in ipairs(History.books) do
        if query == "" or bookMatches(book, query) then listed[#listed + 1] = book end
    end
    -- The book shown: the one chosen if it's listed, else the first listed (unless the blank page is chosen).
    local blank = State.selectedBook == Reader.BLANK_BOOK
    local keys, book = {}, nil
    for index, listedBook in ipairs(listed) do
        keys[index] = History.bookKey(listedBook)
        if keys[index] == State.selectedBook then book = listedBook end
    end
    if book == nil and not blank and listed[1] ~= nil then
        State.selectedBook, book = keys[1], listed[1]
    end
    local counts = titleCounts()
    local blankID = bookEntryID(Reader.BLANK_BOOK)
    local entries, selectedID = { { label = Reader.BLANK_LABEL, id = blankID } }, blank and blankID or nil
    for index, listedBook in ipairs(listed) do
        local entryID = bookEntryID(keys[index])
        entries[#entries + 1] = { label = bookLabel(listedBook, counts), id = entryID }
        if keys[index] == State.selectedBook then selectedID = entryID end
    end
    local combo = State.bookCombo
    if combo ~= nil then
        State.suppressBookCombo = true
        combo:SetEntries(entries, selectedID)
        if selectedID ~= nil and combo:GetSelectedID() ~= selectedID then combo:Select(selectedID, false) end
        State.suppressBookCombo = false
        if titleCover.wanted and book ~= nil then
            titleCover.show(bookLabel(book, counts))
        else
            titleCover.hide()
        end
    end

    local flow = State.bookFlow
    flow:Clear()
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
        local previous = nil
        for _, page in ipairs(book.pages) do
            if page.number ~= nil and page.number > 0 then
                local label = "Page " .. page.number
                if previous ~= nil and previous > 0 and page.number > previous + 1 then
                    label = "Pages " .. (previous + 1) .. "-" .. (page.number - 1) .. " not read yet  |  " .. label
                end
                flow:Add(label, { font = body, colour = State.dimmed(values.textColour), gap = gap * 2 + 10,
                    align = ui.AlignMode.CENTRE })
            end
            previous = page.number
            for _, paragraph in ipairs(page.paragraphs) do
                local heading = paragraph.heading == true
                flow:Add(State.highlight(TextClean.escape(paragraph.text), query), {
                    font = heading and headingFont or body,
                    colour = heading and values.accentColour or values.textColour,
                    gap = heading and gap + 6 or gap,
                })
            end
        end
        -- Not every page read: an arrow at the end, its hover saying how to get the rest.
        if bookIncomplete(book) and SPRITES.expanded ~= nil then
            flow.y = flow.y + gap * 2 + 10
            local x = PAD + math.floor((flow:Width() - ICON_SIZE) / 2)
            local arrow = flow:Sprite(SPRITES.expanded, x, flow.top + flow.y, ICON_SIZE)
            flow:Tooltip(arrow, INCOMPLETE_TIP)
            flow.y = flow.y + ICON_SIZE
        end
    end
    if flow:Finish() then return renderBooks() end -- (laid out again for the scrollbar)
end

BooksTab.bookKeys = bookKeys
BooksTab.renderBooks = renderBooks
BooksTab.titleCover = titleCover

return BooksTab
