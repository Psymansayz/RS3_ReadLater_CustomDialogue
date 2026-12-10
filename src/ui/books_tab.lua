-- The Books tab, which shows the books the player has read in game. A dropdown picks the book and its saved pages
-- are laid out below it, with notes for any pages or parts not read yet.

local Documents = require("src/game/documents")
local History = require("src/data/history")
local Settings = require("src/data/settings")
local TextClean = require("src/data/text_clean")
local Flow = require("src/ui/flow")
local State = require("src/ui/reader_state")
local SearchText = require("src/ui/search_text")
local SearchBar = require("src/ui/search_bar")
local PageControls = require("src/ui/page_controls")
local ICON_SIZE = State.ICON_SIZE
local PAD = State.PAD
local SPRITES = State.SPRITES

local BooksTab = {}

local PRETTYUI_PADDING = 14 -- PrettyUI's default padding at the sides of a page.
local COMBO_GAP = 12 -- The space between the dropdown and the book below it.
local HEADING_GAP = 6 -- The extra space above a heading inside a book's page.

-- The tab's state. BooksTab.build sets tabPage, combo and comboWidth before anything is rendered, and
-- BooksTab.forget clears tabPage and combo when the page goes. makeCombo and BooksTab.render rely on them being set.
local tabPage = nil -- The tab's page while the tab is open.
local combo = nil -- The page's dropdown, which render makes again whenever its entries or selection change.
local comboWidth = nil -- The dropdown's width, narrowed to leave room for a separate window's search.
-- Each book's dropdown label and sort order, cached until the book changes or starts or stops sharing its title.
local labels = setmetatable({}, { __mode = "k" })
-- How far each book was scrolled this session, so a book picked again opens where the player left it.
-- BooksTab.forgetScrollPositions clears it.
local scrollPositions = {}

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

-- A book's first few words, used to tell apart books with the same title.
local FIRST_WORDS = 4
local function firstWords(book)
    local text = book.pages[1].paragraphs[1].text
    local words = {}
    for word in text:gmatch("%S+") do
        if #words == FIRST_WORDS then return table.concat(words, " ") .. "..." end
        words[#words + 1] = word
    end
    return table.concat(words, " ")
end

-- How a book is named in the dropdown, telling apart shared titles and marking incomplete books.
-- Returns the label and its lower-case version for sorting.
local function bookLabel(book, counts)
    local shared, revision = counts[book.title] > 1, History.revision(book)
    local cached = labels[book]
    if cached == nil or cached.revision ~= revision or cached.shared ~= shared then
        local label = book.title
        if shared then label = label .. " (" .. firstWords(book) .. ")" end
        label = label .. (next(incompletePages(book)) ~= nil and " (incomplete)" or "")
        cached = { revision = revision, shared = shared, label = label, order = label:lower() }
        labels[book] = cached
    end
    return cached.label, cached.order
end

-- The dropdown's first entry, which shows a blank page instead of a book. BLANK_KEY takes a book's key's place as
-- the selection.
local BLANK_KEY, BLANK_LABEL = "blank:", "(Blank page)"

-- The texts a book is searched by, which are its title and every paragraph.
local function bookTexts(book)
    local texts = { book.title }
    for _, page in ipairs(book.pages) do
        for _, paragraph in ipairs(page.paragraphs) do texts[#texts + 1] = paragraph.text end
    end
    return texts
end

-- Forgets every book's scroll position, for when the saved books are cleared.
function BooksTab.forgetScrollPositions()
    scrollPositions = {}
    if State.flows.books ~= nil then State.flows.books.shownBookKey = nil end
end

local INCOMPLETE_TIP = "Not every page of this book has been read yet. Open it in game and flip through all of its "
    .. "pages to save the rest here."

-- Lays out the shown book's pages, or a message when there is no book to show.
local function layOut(flow, book, shownKey, query)
    local values = Settings.values
    local bodyFont = Settings.textFont(false)
    local headingFont = Settings.nameFont()
    local gap = values.paragraphGap
    local sectionGap = gap * 2 + 10 -- The larger space that separates a book's sections.
    -- Centred headings for titles and dimmed notes for page numbers and unread parts.
    local function heading(text, headingGap)
        flow:add(SearchText.highlight(TextClean.escape(text), query), { font = headingFont,
            colour = values.accentColour, gap = headingGap, align = ui.AlignMode.CENTRE, maxLines = Flow.TITLE_LINES })
    end
    local function note(text)
        flow:add(text, { font = bodyFont, colour = State.dimmed(values.textColour), gap = sectionGap,
            align = ui.AlignMode.CENTRE })
    end
    if book == nil and #History.books > 0 then
        State.addNoMatches(flow, State.searchText.books, "books")
    elseif book == nil then
        flow:add("No books yet. Open a book in game and turn its pages; every page you see is saved here.",
            { font = bodyFont, colour = State.dimmed(values.textColour) })
    else
        heading(book.title, 0)
        local incomplete = incompletePages(book)
        local previousNumber, currentPart = nil, nil
        -- A book of just its first page needs no page number.
        local showPageNumbers = #book.pages > 1 or book.pages[1].number > 1
        for index, page in ipairs(book.pages) do
            -- A book in parts gets a title for each part, after a note on any parts skipped.
            if page.part ~= nil and page.part ~= currentPart then
                if page.part > (currentPart or 0) + 1 then
                    -- A note naming the range of parts that haven't been read yet.
                    local firstMissing, lastMissing = (currentPart or 0) + 1, page.part - 1
                    local missing = book.partFormat:format(firstMissing)
                    if lastMissing > firstMissing then
                        missing = missing .. " to " .. book.partFormat:format(lastMissing)
                    end
                    note(missing .. " not read yet")
                end
                heading(book.partFormat:format(page.part), sectionGap)
                currentPart, previousNumber = page.part, nil
            end
            -- A note on the pages skipped since the last one read, as indexed books let the player jump ahead.
            if previousNumber ~= nil and page.number > previousNumber + 1 then
                local firstMissing, lastMissing = previousNumber + 1, page.number - 1
                note((lastMissing > firstMissing and ("Pages " .. firstMissing .. "-" .. lastMissing)
                    or ("Page " .. firstMissing)) .. " not read yet")
            end
            if showPageNumbers then note("Page " .. page.number) end
            previousNumber = page.number
            for _, paragraph in ipairs(page.paragraphs) do
                local isHeading = paragraph.heading == true
                -- Each line the game broke the paragraph into becomes its own label.
                local displayText = (values.gameColours and paragraph.markup) or TextClean.escape(paragraph.text)
                local first = true
                for line in (displayText .. "\n"):gmatch("(.-)\n") do
                    flow:add(SearchText.highlight(line, query), {
                        font = isHeading and headingFont or bodyFont,
                        colour = isHeading and values.accentColour or values.textColour,
                        gap = first and (isHeading and gap + HEADING_GAP or gap) or 0,
                    })
                    first = false
                end
            end
            -- The Dialogue tab's "expanded" arrow, which points down, marks unread pages after the book's last saved
            -- page. Earlier in the book a note says so instead: the next page's note on the pages skipped, or this one
            -- when the next saved page starts another part.
            -- If the game lacks the arrow sprite, the last page gets no arrow.
            local nextPage = book.pages[index + 1]
            if incomplete[page] and nextPage ~= nil and nextPage.part ~= page.part then
                note((page.part ~= nil and ("The rest of " .. book.partFormat:format(page.part)) or "Later pages")
                    .. " not read yet")
            elseif incomplete[page] and nextPage == nil and SPRITES.expanded ~= nil then
                flow.y = flow.y + sectionGap
                local x = PAD + math.floor((flow:width() - ICON_SIZE) / 2)
                local arrow = flow:sprite(SPRITES.expanded, x, flow.top + flow.y, ICON_SIZE)
                flow:tooltip(arrow, INCOMPLETE_TIP)
                flow.y = flow.y + ICON_SIZE
            end
        end
        -- A button at the end deletes the book from the saved books.
        flow.y = flow.y + sectionGap
        flow:button("Delete this book", function()
            History.removeBook(book)
            scrollPositions[shownKey] = nil
            if State.selectedBookKey == shownKey then State.selectedBookKey = nil end
            State.renderSoon("books")
        end)
    end
end

-- Creates the dropdown with the given entries and selection, on the page and at the width BooksTab.build set.
local function makeCombo(entries, selectedID)
    return tabPage:AddComboBox({
        width = comboWidth, widthAnchor = comboWidth and 1.0 or nil,
        entries = entries, selectedID = selectedID,
        onChange = function(_, entryID, _, eventType)
            if eventType ~= ui.SelectionChangeEvent.SELECTED then return end
            local bookKey = entries[entryID].key
            if bookKey ~= State.selectedBookKey then
                State.selectedBookKey = bookKey
                State.pending.books = true
            end
        end,
    })
end

-- Redraws the Books tab, refreshing the dropdown and laying out the chosen book.
function BooksTab.render()
    -- How many books share each title.
    local counts = {}
    for _, titledBook in ipairs(History.books) do counts[titledBook.title] = (counts[titledBook.title] or 0) + 1 end
    -- Only books matching the search are listed. Show the chosen book if it is listed, or otherwise the first listed
    -- one (the most recently read), without forgetting the choice.
    local query = SearchText.query(State.searchText.books)
    local showBlank = State.selectedBookKey == BLANK_KEY
    local listed, book, shownKey = {}, nil, nil
    for _, listedBook in ipairs(History.books) do
        if query == "" or SearchText.entryMatches(listedBook, query, bookTexts) then
            local key = History.bookKey(listedBook)
            local label, order = bookLabel(listedBook, counts)
            listed[#listed + 1] = { label = label, order = order, key = key, book = listedBook }
            if key == State.selectedBookKey then book, shownKey = listedBook, key end
        end
    end
    -- The list is still in History's order here, newest first, so its first entry is the most recently read.
    if book == nil and not showBlank and listed[1] ~= nil then
        book, shownKey = listed[1].book, listed[1].key
        if State.selectedBookKey == nil then State.selectedBookKey = shownKey end
    end
    -- The dropdown lists the blank page first and then the books in alphabetical order.
    table.sort(listed, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.key < b.key
    end)
    -- Each entry's id is its place in the list, since the dropdown is made again whenever the list changes.
    local entries = { { label = BLANK_LABEL, id = 1, key = BLANK_KEY } }
    local entrySignatures = { BLANK_KEY .. "=" .. BLANK_LABEL }
    local selectedID = showBlank and 1 or nil
    for _, listedEntry in ipairs(listed) do
        local entryID = #entries + 1
        entries[entryID] = { label = listedEntry.label, id = entryID, key = listedEntry.key }
        entrySignatures[entryID] = listedEntry.key .. "=" .. listedEntry.label
        if listedEntry.key == shownKey then selectedID = entryID end
    end

    -- The dropdown can't show a selection made by code, so it is made again whenever its entries or selection change.
    -- Remaking it resets the page's height and scroll, so it is done before the book is laid out and scrolled back.
    -- The entries the dropdown was made with are kept on it, in a field of our own, to tell when they change.
    local keptY = nil
    local signature = table.concat(entrySignatures, "\n")
    if signature ~= combo.readLaterSignature or combo:GetSelectedID() ~= selectedID then
        keptY = tabPage._scroll.scrollY
        combo = PageControls.replace(tabPage, combo, function() return makeCombo(entries, selectedID) end)
        combo.readLaterSignature = signature
    end
    local flow = State.flows.books
    -- When the book changes, remember where the old one was left and open the new one where it was left.
    if shownKey ~= flow.shownBookKey then
        if flow.shownBookKey ~= nil then scrollPositions[flow.shownBookKey] = flow.page._scroll.scrollY end
        flow.shownBookKey = shownKey
        flow.pendingScroll = { position = scrollPositions[shownKey] or 0 }
    end
    -- The book is laid out again, and a remade dropdown's page goes back to where it was scrolled.
    flow:clear()
    if not showBlank then layOut(flow, book, shownKey, query) end -- The blank page shows nothing.
    if keptY ~= nil then flow.pendingScroll = flow.pendingScroll or { position = keptY } end
    flow:finish()
    flow:scrollNow()
end

-- The scan button beside the search, which looks for the rarer document windows until the player clicks away from
-- the document or it closes.
-- If the game lacks either scan sprite, the button is left out.
BooksTab.scanToggle = SPRITES.scanOn and SPRITES.scanOff and {
    onSprite = SPRITES.scanOn, offSprite = SPRITES.scanOff,
    tooltip = "Scan for an open book. Use this for books, scrolls and notes that aren't saved by themselves.",
    isOn = Documents.scanning,
    onClick = Documents.setScanning,
}

-- Builds the Books tab on a page with the dropdown on top, leaving room beside it for a separate window's search.
function BooksTab.build(page, search)
    -- The room left assumes the search has its scan toggle beside the glass, so it fits two buttons and their gaps.
    comboWidth = search and -(PRETTYUI_PADDING + SearchBar.BUTTON_SIZE * 2 + SearchBar.GAP * 3) or nil
    tabPage = page
    combo = makeCombo({}, nil)
    local top = combo.root.y + combo.root.height + COMBO_GAP
    State.flows.books = Flow.new(page, { top = top, besideScrollbar = true })
    if search ~= nil then
        search.bar:SetPos(-(search.width + SearchBar.GAP),
            combo.root.y + math.floor((combo.root.height - SearchBar.BUTTON_SIZE) / 2), 1.0)
    end
end

-- Lets go of the tab's page once it is gone, remembering where the shown book was scrolled to.
function BooksTab.forget()
    local flow = State.flows.books
    if flow.shownBookKey ~= nil then scrollPositions[flow.shownBookKey] = flow.page._scroll.scrollY end
    State.flows.books, combo, tabPage = nil, nil, nil
end

return BooksTab
