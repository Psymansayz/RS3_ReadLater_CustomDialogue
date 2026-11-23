-- Documents: books, scrolls and the like, read from the game's windows once per server tick (Documents.poll).
-- BOOK_BIG has a known layout. Every other document window is read generically: all visible
-- labels, minus the frame title and buttons, split into pages by x and sorted into lines by y.
-- The frame title of these windows sits in dynamic child 0.14 (seen on BOOK_BIG and MESSAGESCROLL).

local Dev = require("src/dev")
local DocumentArrows = require("src/data/document_arrows")
local DocumentWindows = require("src/data/document_windows")
local GameIDs = require("src/game/game_ids")
local InterfaceText = require("src/game/interface_text")
local TextClean = require("src/data/text_clean")

local Documents = {}

Documents.enabled = true
-- Set by main.lua: function(title, pageNumber, paragraphs, more, source): more = the book goes on past this view (its
-- next page arrow showing), nil if that can't be told; source = what it was opened from ("obj:<id>", "loc:<id>"),
-- nil if not known.
Documents.onBookPage = nil
-- Set by main.lua: function(oldTitle, newTitle, source): the book saved under a stand-in title (oldTitle: the item's
-- name, as documentTitle gives it) while its window's own title wasn't there yet, moved under that title.
Documents.onRetitle = nil
local PLACEHOLDERS = InterfaceText.PLACEHOLDERS
local partID, get, visibleLabel, findLabel = InterfaceText.partID, InterfaceText.get, InterfaceText.visibleLabel,
    InterfaceText.findLabel
local plainOf, labelText, isLoaded = InterfaceText.plainOf, InterfaceText.labelText, InterfaceText.isLoaded
local scanParts, dynamicChildren = InterfaceText.scanParts, InterfaceText.dynamicChildren

local ticks = 0 -- server ticks (Documents.poll calls)

local ENTRY_INTERFACE, ENTRY_OBJ, ENTRY_LOC = MiniMenuEntryType.INTERFACE, MiniMenuEntryType.OBJ,
    MiniMenuEntryType.LOC

-- What the player last acted on (an item read from the inventory or the floor, a bookcase searched...),
-- for a document it opens to be named after it: { name, source, at = ticks then }, nil after an action
-- on nothing named. A document opening more than SUBJECT_TICKS server ticks (about 10 s) after it
-- wasn't opened by it. (Counted in ticks: the game's Lua has no os library, so no clock.)
local lastSubject = nil
local SUBJECT_TICKS = 17
local lastActionAt = -SUBJECT_TICKS - 1 -- (ticks then: the player's last action, named or not)

-- Its name, and which thing it is ("obj:<id>" for an item, "loc:<id>" for a thing in the world, nil
-- if not known): two different items can share a name ("Notes"), and their documents are kept apart.
local function subjectOf(entry, entryType)
    local name, source = nil, nil
    local function from(kind, read)
        if name ~= nil and name ~= "" then return end
        pcall(function()
            local config = read()
            name = config.name
            if config.id ~= nil then source = kind .. ":" .. tostring(config.id) end
        end)
    end
    from("obj", function() return entry.componentData.objConfig end) -- an item in an interface (the inventory)
    from("obj", function() return entry.objData.config end)           -- on the floor
    from("loc", function() return entry.locData.config end)           -- in the world
    local namedEntry = entryType == ENTRY_INTERFACE or entryType == ENTRY_OBJ or entryType == ENTRY_LOC
    if (name == nil or name == "") and namedEntry then
        pcall(function() name = TextClean.plain(entry.subjectText) end)
    end
    name = TextClean.plain(name)
    if name == "" then return nil end
    return name, source
end

-- The player did something in the game other than continue a dialogue (main.lua, as Capture.onMiniMenuEntrySelected
-- tells): what they acted on remembered, for a document it opens.
function Documents.acted(entry)
    local name, source = subjectOf(entry, entry.actionEntryType)
    lastSubject = name and { name = name, source = source, at = ticks } or nil
    lastActionAt = ticks
end

local KNOWN_DOCUMENTS = {
    -- (by its parts' names, their static ids found once: titleID, pageNumberIDs, firstLine to lastLine (its
    -- lines are the parts in between), nextPageIDs. RIGHT_ARROW: its next page arrow, bottom right: shown
    -- while there are more pages, not on the last ones. Seen in its layout at pages 1-2, 3-4 and 5-6 of two
    -- books.)
    { name = "BOOK_BIG", parts = { title = "MAINMODAL_WINDOW_BORDER",
        pageNumbers = { "PAGENUM_RIGHT", "PAGENUM_LEFT" }, firstLine = "LINE2A", lastLine = "LINE1F",
        nextPage = "RIGHT_ARROW" } },
    -- (the same, its title in a label of its own; seen in game with Behemoth Notes)
    { name = "RAND_BOOK", parts = { title = "BOOK_TITLE", pageNumbers = { "PAGENUM_RIGHT", "PAGENUM_LEFT" },
        firstLine = "LINE1A", lastLine = "LINE1V", nextPage = "RIGHT_ARROW" } },
    -- (pages without numbers, flipped with its next and back buttons: numbered as they're first seen, countPages.
    -- Each sheet is one page, its right side first, rightFirst: its heading, then the left side's text about it;
    -- seen in game)
    { name = "FT3_DOSSIER", countPages = true, rightFirst = true },
}

-- A known document's parts' static ids, from their names; all of them known, or it's read generically.
local function resolveDocument(spec)
    local parts = spec.parts
    if parts == nil then return end
    local titleID, nextPageID = partID(spec, parts.title), partID(spec, parts.nextPage)
    local firstLine, lastLine = partID(spec, parts.firstLine), partID(spec, parts.lastLine)
    local pageNumberIDs = {}
    for _, part in ipairs(parts.pageNumbers) do pageNumberIDs[#pageNumberIDs + 1] = partID(spec, part) end
    if titleID == nil or firstLine == nil or lastLine == nil or nextPageID == nil
        or #pageNumberIDs ~= #parts.pageNumbers then return end
    spec.titleID, spec.firstLine, spec.lastLine, spec.nextPageIDs = titleID, firstLine, lastLine, { nextPageID }
    spec.pageNumberIDs = pageNumberIDs
end

-- The other document windows (src/data/document_windows.lua) are read generically. A generic read only counts once
-- it holds MIN_DOCUMENT_CHARS of text, so menus that merely share a word with books are ignored.
local MIN_DOCUMENT_CHARS = 40
local MAX_DOCUMENT_SCAN_ID = 200
local MAX_DOCUMENT_GAP = 60
local TITLE_CATEGORY, TITLE_DYNAMIC = 0, 14
local GENERIC_TITLES = { ["Scroll"] = true, ["Book"] = true, ["Message"] = true, ["Note"] = true, ["Letter"] = true }
local BUTTON_TEXT = {
    ["Close"] = true, ["Next"] = true, ["Previous"] = true, ["Prev"] = true, ["Back"] = true,
    ["Continue"] = true, ["Click here to continue"] = true,
}
local SHORT_TITLE_LENGTH = 40

local documents = nil -- specs being watched, built on the first poll

-- The document window open now, nil while none is (the game shows one at a time). Forgotten when it closes:
--   spec;
--   subject: what it was opened from, { name, source }, or false if not known; every page it shows goes under it;
--   signature: of the last view reported, so a book left open isn't reported again every tick;
--   counted: a document whose pages have no numbers but are flipped through (spec.countPages) has each page
--     numbered in the order it's first seen, a page seen again keeping its number (it opens at its first page, so
--     the numbers follow the book): { count, [page text] = number };
--   savedTitle, ownTitle: the title its pages were last saved under, and whether that was its window's own;
--   parts: the static ids its window has, looked up once (readGenericDocument), not on every tick it stays open;
--   empty: its last read found nothing (Documents.poll looks for another window then).
local open = nil

local function countedPage(entries)
    local texts = {}
    for _, entry in ipairs(entries) do texts[#texts + 1] = entry.text end
    local key = table.concat(texts, "\n")
    local counted = open.counted
    if counted == nil then
        counted = { count = 0 }
        open.counted = counted
    end
    if counted[key] == nil then
        counted.count = counted.count + 1
        counted[key] = counted.count
    end
    return counted[key]
end

-- The known documents and the listed ones, by the ids the game gives their names now (a name it no longer knows
-- left out).
local function buildDocuments()
    documents = GameIDs.withInterfaces(KNOWN_DOCUMENTS)
    for _, spec in ipairs(documents) do resolveDocument(spec) end
    local listed = {}
    for index, name in ipairs(DocumentWindows) do listed[index] = { name = name } end
    for _, spec in ipairs(GameIDs.withInterfaces(listed)) do documents[#documents + 1] = spec end
    table.sort(documents, function(a, b) return a.interfaceID < b.interfaceID end)
    -- Their next page arrows, where known (src/data/document_arrows.lua), as static ids.
    for _, spec in ipairs(documents) do
        local arrows = DocumentArrows[spec.name]
        if arrows ~= nil then
            spec.nextPageIDs = {}
            for _, part in ipairs(arrows) do spec.nextPageIDs[#spec.nextPageIDs + 1] = partID(spec, part) end
        end
    end
end

-- Names of the watched document interfaces, for the debug log.
function Documents.names()
    if documents == nil then buildDocuments() end
    local names = {}
    for _, spec in ipairs(documents) do names[#names + 1] = spec.name .. " (" .. spec.interfaceID .. ")" end
    return names
end

-- Joins wrapped lines into paragraphs. Blank lines end a paragraph; "-- Heading --" lines
-- (possibly wrapped over several lines) become their own heading paragraph. Each line is
-- { text, markup } (labelLines): a "\n" in it, a line break the game made, is kept, and markup (the game's
-- colours) is joined alongside, kept on the paragraph if any of its lines had colour.
local function paragraphs(lines)
    local result = {}
    local current, currentMarkup, coloured = nil, nil, false
    local heading = false

    local function flush()
        if current ~= nil then
            local text = current
            if heading then text = text:gsub("^%-%- *", ""):gsub(" *%-%-$", "") end
            if text ~= "" then
                result[#result + 1] = { text = text, heading = heading or nil,
                    markup = (coloured and not heading) and currentMarkup or nil }
            end
        end
        current, currentMarkup, coloured = nil, nil, false
        heading = false
    end

    for _, entry in ipairs(lines) do
        local line, markup = entry.text, entry.markup
        if markup ~= nil then coloured = true end
        markup = markup or TextClean.escape(line)
        if line == "" then
            flush()
        else
            if line:match("^%-%-") and not heading then
                flush()
                heading = true
            end
            if current == nil then
                current, currentMarkup = line, markup
            elseif current:match("%a%-$") and not current:match("%-%-$") then
                current, currentMarkup = current .. line, currentMarkup .. markup -- word hyphenated across lines
            else
                current, currentMarkup = current .. " " .. line, currentMarkup .. " " .. markup
            end
            if heading and line:match("%-%-$") then flush() end
        end
    end
    flush()
    return result
end

-- A label's text as lines for paragraphs: the game's line breaks (<br>) kept as "\n" within a line, a blank
-- line (<br><br>) ending a paragraph; each line { text, markup } (markup: the game's colours, nil without).
local function labelLines(raw)
    local result = {}
    local texts, markups, coloured = {}, {}, false
    local function flush()
        if #texts > 0 then
            result[#result + 1] = { text = table.concat(texts, "\n"),
                markup = coloured and table.concat(markups, "\n") or nil }
        end
        texts, markups, coloured = {}, {}, false
    end
    for segment in (raw .. "<br>"):gmatch("(.-)<[bB][rR] */?>") do
        local text = TextClean.plain(segment)
        if text == "" then
            flush()
            result[#result + 1] = { text = "" }
        else
            local markup = TextClean.markup(segment)
            if markup ~= nil then coloured = true end
            texts[#texts + 1], markups[#markups + 1] = text, markup or TextClean.escape(text)
        end
    end
    flush()
    return result
end

-- Workaround: a document window shows its labels' own names as their text until it's filled ("Book Title",
-- "line15" in RAND_BOOK, "lj63" in LETTER_LJ, seen in game), and stays loaded with them; such text means
-- it's still loading (or holds no book).
local function isDocumentPlaceholder(text)
    return text == "Book Title" or text:match("^%l+%d+$") ~= nil
end

-- More pages after these: one of its next page arrows (spec.nextPageIDs: a known document's own, or from
-- src/data/document_arrows.lua) showing, or nil if none is known for it (can't be told).
local function moreShown(spec)
    local arrows = spec.nextPageIDs
    if arrows == nil then return nil end
    for _, staticID in ipairs(arrows) do
        if InterfaceText.shows(spec.interfaceID, staticID) then return true end
    end
    return false
end

-- Known layout. Returns title, lines { text, x, y }, numbers { number, x }, more (moreShown); nil while loading.
local function readKnownDocument(spec)
    local title = labelText(spec.interfaceID, spec.titleID)
    if title == nil or isDocumentPlaceholder(title) then return nil end
    local lines = {}
    for staticID = spec.firstLine, spec.lastLine do
        local component = get(spec.interfaceID, staticID)
        if component ~= nil then
            local raw, x, y = visibleLabel(component)
            if raw ~= nil then
                local text = plainOf(raw)
                if PLACEHOLDERS[text] or isDocumentPlaceholder(text) then return nil end
                lines[#lines + 1] = { text = text, raw = raw, x = x, y = y }
            end
        end
    end
    local numbers = {}
    for _, staticID in ipairs(spec.pageNumberIDs) do
        local component = findLabel(spec.interfaceID, staticID)
        if component ~= nil then
            local raw, x = visibleLabel(component)
            local value = tonumber(plainOf(raw))
            if value then numbers[#numbers + 1] = { number = math.tointeger(value) or value, x = x } end
        end
    end
    return title, lines, numbers, moreShown(spec)
end

-- Unknown layout. Same results as readKnownDocument (`more` from its known arrows: moreShown), or nil while
-- loading or too short to be a document.
local function readGenericDocument(spec)
    local title = nil
    local lines, numbers = {}, {}
    local chars = 0
    local function add(component, isTitle)
        local raw, x, y = visibleLabel(component)
        if raw == nil then return true end
        local text = plainOf(raw)
        -- Workaround: an "X" label in a document window is its close button, not the placeholder a dialogue
        -- box shows; so it is skipped, not taken as "still loading".
        if text == "X" then return true end
        if PLACEHOLDERS[text] or isDocumentPlaceholder(text) then return false end
        if isTitle then
            if title == nil and text ~= "" then title = text end
        elseif BUTTON_TEXT[text] then
            return true
        elseif text:match("^%d+$") then
            numbers[#numbers + 1] = { number = math.tointeger(tonumber(text)), x = x }
        else
            lines[#lines + 1] = { text = text, raw = raw, x = x, y = y }
            chars = chars + #text
        end
        return true
    end

    open.parts = open.parts or scanParts(spec.interfaceID, MAX_DOCUMENT_SCAN_ID, MAX_DOCUMENT_GAP)
    for _, staticID in ipairs(open.parts) do
        local component = get(spec.interfaceID, staticID)
        if component ~= nil then
            if not add(component, false) then return nil end
            local children = dynamicChildren(component)
            if children then
                for _, child in ipairs(children) do
                    local isTitle = child.categoryID == TITLE_CATEGORY and child.dynamicID == TITLE_DYNAMIC
                    if not add(child, isTitle) then return nil end
                end
            end
        end
    end
    if chars < MIN_DOCUMENT_CHARS then return nil end
    return title, lines, numbers, moreShown(spec)
end

-- A generic title ("Scroll") would merge every scroll into one, so a document with one (or none) is
-- named after the item it was opened from (subject), if that's known and not generic itself; failing
-- that, a single-page one is named after its first line as well. One with neither a title nor a subject
-- isn't a document (an interface that only shares a word with books, opened by nothing read): nil.
-- Returns the title, and whether it's the window's own (not generic).
local function documentTitle(title, lines, hasNumbers, subject)
    if title == nil and subject == nil then return nil end
    local generic = title == nil or GENERIC_TITLES[title]
    if generic and subject ~= nil and not GENERIC_TITLES[subject] then return subject, false end
    if title ~= nil and (not generic or hasNumbers) then return title, not generic end
    local first, firstY = nil, math.huge -- the top line with text
    for _, line in ipairs(lines) do
        if line.text ~= "" and line.y < firstY then first, firstY = line.text, line.y end
    end
    if first == nil then return title end
    if #first > SHORT_TITLE_LENGTH then
        first = (first:sub(1, SHORT_TITLE_LENGTH):match("^(.*) ") or first:sub(1, SHORT_TITLE_LENGTH)) .. "..."
    end
    return (title or "Untitled") .. ": " .. first
end

-- Splits lines into one or two pages by x (left and right page of an open book), each sorted by y,
-- and reports every page with text. Skips views already reported, before the title and paragraphs
-- are worked out (the subject is left out of the comparison: it stays the same while the document is open).
local function emitDocument(spec, title, lines, numbers, subject, more, source)
    if #lines == 0 then return end
    table.sort(numbers, function(a, b) return a.x < b.x end)

    local minX, maxX = math.huge, -math.huge
    for _, line in ipairs(lines) do
        minX = math.min(minX, line.x)
        maxX = math.max(maxX, line.x)
    end
    local twoPages = maxX - minX > 40
    local middle = (minX + maxX) / 2
    local columns = twoPages and { {}, {} } or { {} }
    for _, line in ipairs(lines) do
        local column = (twoPages and line.x > middle) and columns[2] or columns[1]
        column[#column + 1] = line
    end
    if twoPages and spec.rightFirst then columns[1], columns[2] = columns[2], columns[1] end

    -- Compared by the raw text first (colours and breaks too), so a book left open isn't parsed again every tick.
    local signatureParts = { tostring(title) }
    for index, column in ipairs(columns) do
        table.sort(column, function(a, b) return a.y < b.y end)
        local texts = {}
        for _, line in ipairs(column) do texts[#texts + 1] = line.raw end
        local number = numbers[index] and numbers[index].number or nil
        signatureParts[#signatureParts + 1] = tostring(number) .. ":" .. table.concat(texts, "\n")
    end
    -- The next page arrow too: it can show a tick after the text, and the book then isn't complete.
    signatureParts[#signatureParts + 1] = tostring(more)
    local signature = table.concat(signatureParts, "\n\n")
    if signature == open.signature then return end
    open.signature = signature

    local pageTexts = {}
    for index, column in ipairs(columns) do
        local entries = {}
        for _, line in ipairs(column) do
            for _, entry in ipairs(labelLines(line.raw)) do entries[#entries + 1] = entry end
        end
        pageTexts[index] = entries
    end

    local ownTitle
    title, ownTitle = documentTitle(title, lines, #numbers > 0, subject)
    if title == nil then return end
    -- Workaround: a generic window's own title can show a tick after its text (seen in the saved books: the first
    -- pages of Captain Dulcin's Journal and the Construction guide saved again under the item's name). So the book
    -- saved under the item's name meanwhile is moved under the window's title once that shows.
    if open.savedTitle ~= nil and open.savedTitle ~= title and not open.ownTitle and ownTitle then
        if Dev.log then -- TEMPORARY (DOCTITLE): confirms in game the window's title coming after its text
            Dev.log("DOCTITLE|" .. spec.name .. ": '" .. open.savedTitle .. "' moved under its own title '" .. title
                .. "'")
        end
        if Documents.onRetitle then Documents.onRetitle(open.savedTitle, title, source) end
    end
    -- Two sides with no page numbers are one sheet (seen in game: the clockwork book, and each sheet of the Fairy
    -- dossier), so one page: left side, then right (or right first: spec.rightFirst). As two unnumbered pages, the
    -- right would replace the left (both page 0).
    if #pageTexts == 2 and #numbers == 0 then
        local both = pageTexts[1]
        both[#both + 1] = { text = "" } -- (a paragraph break between the sides)
        for _, entry in ipairs(pageTexts[2]) do both[#both + 1] = entry end
        pageTexts = { both }
    end
    for index, texts in ipairs(pageTexts) do
        local pageParagraphs = paragraphs(texts)
        if #pageParagraphs > 0 then
            -- Unnumbered pages are stored as page 0 and replaced by the next unnumbered view.
            local number = numbers[index] and numbers[index].number
                or (spec.countPages and countedPage(texts)) or 0
            if Dev.log then
                Dev.log("captured '" .. title .. "' page " .. tostring(number) .. " from " .. spec.name)
            end
            open.savedTitle, open.ownTitle = title, ownTitle
            if Documents.onBookPage then Documents.onBookPage(title, number, pageParagraphs, more, source) end
        end
    end
end

-- A document window just opened, named after what the player last acted on if that was recent.
local function opened(spec)
    local recent = lastSubject ~= nil and ticks - lastSubject.at <= SUBJECT_TICKS
    local subject = recent and { name = lastSubject.name, source = lastSubject.source } or false
    if Dev.log then
        Dev.log("document " .. spec.name .. " opened from: "
            .. (subject and (subject.name .. " (" .. tostring(subject.source) .. ")") or "false"))
        if Dev.capture then Dev.capture.documentParts(spec) end -- (its parts' names, to find its arrow)
    end
    return { spec = spec, subject = subject, fresh = true }
end

-- Every server tick: the open document window read, a page reported (Documents.onBookPage) when it shows one not
-- reported yet. While none is open, the windows are checked for one that opened (there's no event for that).
-- Workaround: some document windows stay loaded after use, showing only their placeholders (isDocumentPlaceholder),
-- so the one found open may hold nothing while another opens. A document opens after something the player does (and
-- a click outside one closes it), so while the open window shows nothing, the others are checked again for
-- SUBJECT_TICKS after each action, from the one after it in turn (so two such windows don't keep handing over to
-- each other, never reaching a third).
local function otherOpen()
    local count, start = #documents, 0
    if open ~= nil then
        for index, spec in ipairs(documents) do
            if spec == open.spec then start = index end
        end
    end
    for step = 1, count do
        local spec = documents[(start + step - 1) % count + 1]
        if spec ~= (open and open.spec) and isLoaded(spec.interfaceID) then return spec end
    end
    return nil
end

function Documents.poll()
    ticks = ticks + 1
    if not Documents.enabled then return end
    if documents == nil then buildDocuments() end
    if open ~= nil and not isLoaded(open.spec.interfaceID) then open = nil end
    if open == nil or (open.empty and ticks - lastActionAt <= SUBJECT_TICKS) then
        local spec = otherOpen()
        if spec ~= nil then open = opened(spec) end
        if open == nil then return end
    end
    -- A document window still shows the page it was left on when it opens, until the game fills it a tick later
    -- (seen with FT3_DOSSIER: its last sheet, then its first with no click between), so its first view is skipped.
    if open.fresh then
        open.fresh = false
        return
    end
    local spec = open.spec
    local read = spec.firstLine ~= nil and readKnownDocument or readGenericDocument
    local title, lines, numbers, more = read(spec)
    open.empty = lines == nil
    local subject = open.subject or nil
    if lines ~= nil then
        emitDocument(spec, title, lines, numbers, subject and subject.name, more, subject and subject.source)
    end
end

Documents.paragraphs = paragraphs -- (for the offline tests)

return Documents
