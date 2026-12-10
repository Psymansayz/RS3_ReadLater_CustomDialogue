-- Reads books, scrolls, letters and other documents from the game's windows once per server tick. Only the windows
-- that many items open are watched all the time. The rest come up once or twice in quests, so they are looked for
-- only while the player has the Books tab's scan on. The scan goes on until it finds a document, and then until the
-- player clicks outside the document or it closes.
-- The windows and their layouts are listed in src/data/document_windows.lua. A few windows have a known layout and
-- are read part by part. Every other document window is read generically by collecting its visible labels, leaving
-- out the title and buttons, splitting them into left and right pages and sorting them into lines from top to bottom.

local Dev = require("src/dev")
local Settings = require("src/data/settings")
local DocumentWindows = require("src/data/document_windows")
local GameIDs = require("src/game/game_ids")
local InterfaceText = require("src/game/interface_text")
local TextClean = require("src/data/text_clean")

local Documents = {}

-- Callbacks, all set by main.lua.
-- Called with each newly read page of a book and its number.
Documents.onBookPage = nil
-- Called with a page saved under a stand-in title (its title, openedFrom and paragraphs) once the window's own title
-- shows, to take it back out.
Documents.onPageWithdrawn = nil
-- Called once after each new read, so its pages and any page taken back out are saved together.
Documents.onRead = nil
-- Called when the scan ends by itself, because the player clicked away or the document closed.
Documents.onScanEnded = nil

local partID, plainOf = InterfaceText.partID, InterfaceText.plainOf
local labelContentAndPlace = InterfaceText.labelContentAndPlace

-- The module's state

-- What the player last acted on, such as an item or a bookcase, so a document it opens can be named after it. It is
-- a table of its name and openedFrom (which item or object it was), or nil when the last action had no name.
local lastSubject = nil
-- How many server ticks (about 10 seconds) after the player's last action a document that opens is still named
-- after it. Time is counted in server ticks because the game's Lua has no clock.
local SUBJECT_TICKS = 17
local ticksSinceAction = SUBJECT_TICKS + 1 -- Server ticks since the player's last action.

local scanning = false -- Whether every listed window is being looked for, not just the common ones.
local scanFound = false -- Whether the scan has read a document, after which a click away or its closing ends it.
-- The document window that is open now, with what it was opened from and what has been read from it.
-- Its fields: spec (the window), subject (what it was opened from), partIDs (the parts of a window read generically),
-- signature (the text last reported), standInPages (each page reported under a title that isn't the window's own,
-- with that title) and empty (the last read found no text).
local openDocument = nil

local documentInterfaceIDs = {} -- The interface ids of the document windows, as a set, filled in at load below.

-- The scan

-- Whether a document window is open in game with something read in it.
function Documents.documentOpen()
    return openDocument ~= nil and not openDocument.empty
end

function Documents.scanning()
    return scanning
end

-- Starts or stops looking for every listed document window, dropping a window only the scan looks for once it's off.
function Documents.setScanning(on)
    scanning, scanFound = on, false
    if not on and openDocument ~= nil and not openDocument.spec.common then openDocument = nil end
end

-- Ends a scan that has found its document and tells the Books tab. A scan still looking goes on.
local function endScan()
    if not scanFound then return end
    Documents.setScanning(false)
    Documents.onScanEnded()
end

-- Remembers what the player just acted on, in case it opens a document. A click inside a document window, such as
-- turning a page, keeps what opened it, since a scan may only find the document afterwards. Any other click ends a
-- scan that has found its document, as it ends a conversation.
function Documents.acted(entry)
    local entryType = entry.actionEntryType
    local componentData = entryType == MiniMenuEntryType.INTERFACE and entry.componentData or nil
    local clickedInterfaceID = componentData and componentData.component and componentData.component.interfaceID
    -- A click inside a document window changes nothing.
    if documentInterfaceIDs[clickedInterfaceID] then return end
    -- Finds the name of what the player acted on and which thing it was, so items sharing a name stay apart.
    local name, openedFrom = nil, nil
    local function from(kind, objectConfig)
        if objectConfig == nil or (name ~= nil and name ~= "") then return end
        name = objectConfig.name
        if objectConfig.id ~= nil then openedFrom = kind .. ":" .. tostring(objectConfig.id) end
    end
    from("obj", componentData and componentData.objConfig) -- An item in an interface.
    from("obj", entry.objData and entry.objData.config)    -- An item on the floor.
    from("loc", entry.locData and entry.locData.config)    -- A thing in the world.
    -- If none of them has a name, use the menu entry's subject text.
    if (name == nil or name == "") and (entryType == MiniMenuEntryType.INTERFACE or entryType == MiniMenuEntryType.OBJ
        or entryType == MiniMenuEntryType.LOC) then
        name = entry.subjectText
    end
    -- A click on something without a name leaves no subject.
    name = TextClean.plain(name)
    lastSubject = name ~= "" and { name = name, openedFrom = openedFrom } or nil
    ticksSinceAction = 0
    endScan()
end

-- The document windows

-- Looks up a known document's part ids by name. A window without a listed layout keeps none and is read generically.
local function resolveDocument(spec)
    local parts = spec.parts
    if parts == nil then return end
    local titleID = partID(spec, parts.title)
    local firstLineID, lastLineID = partID(spec, parts.firstLine), partID(spec, parts.lastLine)
    local pageNumberIDs = {}
    for _, part in ipairs(parts.pageNumbers) do pageNumberIDs[#pageNumberIDs + 1] = partID(spec, part) end
    -- If the game renames or drops one of the layout's parts, read the document generically.
    if titleID == nil or firstLineID == nil or lastLineID == nil or #pageNumberIDs ~= #parts.pageNumbers then return end
    spec.titleID, spec.firstLineID, spec.lastLineID = titleID, firstLineID, lastLineID
    spec.pageNumberIDs = pageNumberIDs
end

-- The document windows looked for, each with its name and interface id, and the common ones watched every tick.
local allWindows
local commonWindows = {}
-- Builds the list of document windows to look for, using the ids the game currently gives their names.
do
    local listed = {}
    local function list(name, common)
        local spec = DocumentWindows.layouts[name] or {}
        spec.name, spec.common = name, common
        listed[#listed + 1] = spec
    end
    local isCommon = true
    for _, name in ipairs(DocumentWindows.common) do list(name, isCommon) end
    for _, name in ipairs(DocumentWindows.scanned) do list(name, nil) end
    -- If the game no longer knows a window's name, leave that window out.
    allWindows = GameIDs.withInterfaces(listed)
    -- The common windows are listed first, so each has the same index in both lists.
    for index, spec in ipairs(allWindows) do
        spec.index = index
        resolveDocument(spec)
        spec.nextPageID = partID(spec, spec.nextPage)
        spec.indexButtonID = partID(spec, spec.indexButton)
        -- If the game knows none of the chapter buttons, no page counts as an index page, so "Index" is always
        -- left out.
        if spec.chapterButtons ~= nil then
            local buttons = spec.chapterButtons
            local statics = GameIDs.numberedStaticIDs(spec.name .. "__" .. buttons.prefix, "", buttons.count)
            spec.chapterButtonIDs = {}
            for _, staticID in pairs(statics) do spec.chapterButtonIDs[staticID] = true end
        end
        documentInterfaceIDs[spec.interfaceID] = true
        if spec.common then commonWindows[#commonWindows + 1] = spec end
    end
end

-- Finds a loaded document window other than the open one, searching onward from it so every window gets a turn.
local function nextLoadedWindow()
    local candidates = scanning and allWindows or commonWindows
    local count = #candidates
    -- The search starts just after the open window's place in the list, or at the top with none open.
    local start = openDocument and openDocument.spec.index or 0
    for step = 1, count do
        local spec = candidates[(start + step - 1) % count + 1]
        if spec ~= (openDocument and openDocument.spec) and ui.Interfaces:GetInterface(spec.interfaceID) ~= nil then
            return spec
        end
    end
    return nil
end

-- Reading a window

-- Joins wrapped lines into paragraphs, treating blank lines as breaks and "-- Heading --" lines as headings.
local function joinParagraphs(lines)
    local result = {}
    -- The paragraph being built, as its text and markup, whether any of its lines is coloured and whether it is a
    -- heading.
    local current, currentMarkup, coloured, heading = nil, nil, false, false

    -- Ends the paragraph being built, adding it to the result unless it is empty.
    local function flush()
        if current ~= nil then
            local text = current
            if heading then text = text:gsub("^%-%- *", ""):gsub(" *%-%-$", "") end
            if text ~= "" then
                result[#result + 1] = { text = text, heading = heading or nil,
                    markup = (coloured and not heading) and currentMarkup or nil }
            end
        end
        current, currentMarkup, coloured, heading = nil, nil, false, false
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
                current, currentMarkup = current .. line, currentMarkup .. markup -- A word hyphenated across lines.
            else
                current, currentMarkup = current .. " " .. line, currentMarkup .. " " .. markup
            end
            if heading and line:match("%-%-$") then flush() end
        end
    end
    flush()
    return result
end

-- Splits a label's text into lines for paragraphs, keeping the game's line breaks and colours.
local function labelBlocks(raw)
    local result = {}
    -- The run of lines with text being built, which a blank line ends.
    local texts, markups, coloured = {}, {}, false
    -- Ends the run being built, adding it to the result as one entry with its lines' breaks kept.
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
            texts[#texts + 1] = text
            markups[#markups + 1] = markup or TextClean.escape(text)
        end
    end
    flush()
    return result
end

-- Document windows show their labels' own names until they're filled, so such text means nothing is loaded yet.
local function isDocumentPlaceholder(text)
    return InterfaceText.PLACEHOLDERS[text] or text == "Book Title" or text:match("^%l+%d+$") ~= nil
end

-- Reads a document with a known layout, returning its title, its text labels (each with its text, raw text and place
-- on screen) and its page numbers (each with its place across the window). It returns nil while the window isn't
-- filled yet.
local function readKnownDocument(spec)
    local title = InterfaceText.labelText(spec.interfaceID, spec.titleID)
    -- If the title is missing or still a placeholder, the window isn't filled yet.
    if title == nil or isDocumentPlaceholder(title) then return nil end
    -- The text is in the visible labels from the layout's first line part to its last.
    local labels = {}
    for staticID = spec.firstLineID, spec.lastLineID do
        local component = ui.Interfaces:GetComponent(spec.interfaceID, staticID)
        if component ~= nil then
            local raw, x, y = labelContentAndPlace(component)
            if raw ~= nil then
                local text = plainOf(raw)
                if isDocumentPlaceholder(text) then return nil end
                labels[#labels + 1] = { text = text, raw = raw, x = x, y = y }
            end
        end
    end
    -- A page number part that is hidden, or doesn't hold a number, gives its page no number.
    local pageNumbers = {}
    for _, staticID in ipairs(spec.pageNumberIDs) do
        local component = InterfaceText.labelComponent(spec.interfaceID, staticID)
        if component ~= nil then
            local raw, x = labelContentAndPlace(component)
            local value = tonumber(plainOf(raw))
            if value then pageNumbers[#pageNumbers + 1] = { number = math.tointeger(value) or value, x = x } end
        end
    end
    return title, labels, pageNumbers
end

-- A generic read needs this much text to count, so menus that merely share a word with books are ignored.
local MIN_DOCUMENT_CHARS = 40
-- The highest part id looked at in a window read generically.
local MAX_DOCUMENT_SCAN_ID = 200
-- More than this many missing part ids in a row end that search, since a window's parts can have gaps between them.
local MAX_DOCUMENT_GAP = 60
-- The category and dynamic id of the child that holds a generic window's own title (see docs/NOTES.md).
local TITLE_CATEGORY = 0
local TITLE_DYNAMIC = 14
-- The text of a document window's buttons, which is not part of the document.
local BUTTON_TEXT = {
    ["Close"] = true, ["Next"] = true, ["Previous"] = true, ["Prev"] = true, ["Back"] = true,
    ["Continue"] = true, ["Click here to continue"] = true,
}

-- Reads any other document window by collecting its visible labels, returning the same as readKnownDocument. It
-- returns nil while the window isn't filled yet or when it holds too little text to be a document.
local function readGenericDocument(spec)
    local title = nil
    local labels, pageNumbers = {}, {}
    local textLength = 0
    -- An indexed book's button back to its index is part of the text only on the index pages, where its chapter
    -- buttons show, so its label is held aside until the read knows whether this is one.
    local indexLabel, onIndexPage = nil, false
    -- Collects one label into the title, the page numbers or the text labels. staticID is the part's own id, or nil
    -- for a dynamic child. It returns false when the label still holds a placeholder, which means the window isn't
    -- filled yet and the whole read is given up; true carries on, whether the component was collected or skipped.
    local function collectLabel(component, isTitle, staticID)
        local raw, x, y = labelContentAndPlace(component)
        -- A component that isn't a visible label is skipped.
        if raw == nil then return true end
        local text = plainOf(raw)
        -- An "X" here is the close button rather than a loading placeholder, so it is just skipped.
        if text == "X" then return true end
        if isDocumentPlaceholder(text) then return false end
        if isTitle then
            if title == nil and text ~= "" then title = text end
        elseif BUTTON_TEXT[text] then
            return true
        elseif staticID ~= nil and staticID == spec.indexButtonID then
            indexLabel = { text = text, raw = raw, x = x, y = y }
        elseif text:match("^%d+$") then
            -- A label holding only digits is a page number.
            pageNumbers[#pageNumbers + 1] = { number = tonumber(text), x = x }
        else
            if staticID ~= nil and spec.chapterButtonIDs ~= nil and spec.chapterButtonIDs[staticID] then
                onIndexPage = true
            end
            labels[#labels + 1] = { text = text, raw = raw, x = x, y = y }
            textLength = textLength + #text
        end
        return true
    end

    -- The window's parts are scanned once per opening, then each part and its dynamic children are collected.
    openDocument.partIDs = openDocument.partIDs or InterfaceText.scanParts(spec.interfaceID,
        MAX_DOCUMENT_SCAN_ID, MAX_DOCUMENT_GAP)
    for _, staticID in ipairs(openDocument.partIDs) do
        local component = ui.Interfaces:GetComponent(spec.interfaceID, staticID)
        if component ~= nil then
            local isTitle = false -- the title is only ever a dynamic child
            if not collectLabel(component, isTitle, staticID) then return nil end
            for _, child in ipairs(InterfaceText.dynamicChildren(component)) do
                isTitle = child.categoryID == TITLE_CATEGORY and child.dynamicID == TITLE_DYNAMIC
                if not collectLabel(child, isTitle, nil) then return nil end
            end
        end
    end
    if indexLabel ~= nil and onIndexPage then labels[#labels + 1] = indexLabel end
    if textLength < MIN_DOCUMENT_CHARS then return nil end
    return title, labels, pageNumbers
end

-- Reporting what was read

-- Window titles that say only what kind of document it is, so a better name is looked for.
local GENERIC_TITLES = { ["Scroll"] = true, ["Book"] = true, ["Message"] = true, ["Note"] = true, ["Letter"] = true }
-- The most characters of a document's first line that go into a title made from it.
local SHORT_TITLE_LENGTH = 40

-- Chooses a document's title, using the item it came from or its first line when the window's title is generic.
-- title is the window's own title, labels its text labels, hasNumbers whether its pages are numbered and subjectName
-- the name of what it was opened from. Returns the title and whether it is the window's own (nil counts as not).
local function documentTitle(title, labels, hasNumbers, subjectName)
    -- If neither the window nor what opened it gives a name, there is no title.
    if title == nil and subjectName == nil then return nil end
    local generic = title == nil or GENERIC_TITLES[title]
    -- A missing or generic window title gives way to the name of what opened it, unless that is generic too.
    if generic and subjectName ~= nil and not GENERIC_TITLES[subjectName] then return subjectName, false end
    -- The window's own title is used as it is. So is a generic one when the pages are numbered, because a title made
    -- from the first line would change from page to page.
    if title ~= nil and (not generic or hasNumbers) then return title, not generic end
    -- Otherwise the title is made from the top label with text.
    local first, firstY = nil, math.huge
    for _, label in ipairs(labels) do
        if label.text ~= "" and label.y < firstY then first, firstY = label.text, label.y end
    end
    -- If every label is blank, use the window's title as it is, or none.
    if first == nil then return title end
    -- A long first line is cut at its last space within SHORT_TITLE_LENGTH, or at that length if it has no space.
    if #first > SHORT_TITLE_LENGTH then
        first = (first:sub(1, SHORT_TITLE_LENGTH):match("^(.*) ") or first:sub(1, SHORT_TITLE_LENGTH)) .. "..."
    end
    return (title or "Untitled") .. ": " .. first
end

-- Labels spread wider than this many pixels sit on two facing pages rather than one.
local FACING_PAGES_SPREAD = 40

-- Splits a document's text labels into left and right pages and reports each page with text.
local function emitDocument(title, labels, pageNumbers, hasNextPage)
    -- A window with no text has nothing to report.
    if #labels == 0 then return end
    local spec, subject = openDocument.spec, openDocument.subject
    local subjectName, openedFrom = subject and subject.name, subject and subject.openedFrom
    -- Page numbers go from left to right, so the first belongs to the left page.
    table.sort(pageNumbers, function(a, b) return a.x < b.x end)

    -- Labels spread across both halves of the window are split at its middle into a left and a right page.
    local minX, maxX = math.huge, -math.huge
    for _, label in ipairs(labels) do
        minX = math.min(minX, label.x)
        maxX = math.max(maxX, label.x)
    end
    local twoPages = maxX - minX > FACING_PAGES_SPREAD
    local middle = (minX + maxX) / 2
    local columns = twoPages and { {}, {} } or { {} }
    for _, label in ipairs(labels) do
        local column = (twoPages and label.x > middle) and columns[2] or columns[1]
        column[#column + 1] = label
    end
    -- Some windows are read from the right page to the left.
    if twoPages and spec.rightFirst then columns[1], columns[2] = columns[2], columns[1] end

    -- The raw text is compared first so a book left open isn't parsed again every tick.
    local signatureParts = { tostring(title) }
    for index, column in ipairs(columns) do
        table.sort(column, function(a, b) return a.y < b.y end)
        local rawTexts = {}
        for _, label in ipairs(column) do rawTexts[#rawTexts + 1] = label.raw end
        local number = pageNumbers[index] and pageNumbers[index].number
        signatureParts[#signatureParts + 1] = tostring(number) .. ":" .. table.concat(rawTexts, "\n")
    end
    -- The next page arrow can appear a tick after the text, so it is part of the comparison too.
    signatureParts[#signatureParts + 1] = tostring(hasNextPage)
    local signature = table.concat(signatureParts, "\n\n")
    -- Nothing changed since the last report, so there is nothing new to report.
    if signature == openDocument.signature then return end
    openDocument.signature = signature

    -- Each page's labels are broken into lines, keeping the game's line breaks and colours.
    -- Two sides without page numbers are one sheet, so they are saved as a single page with a paragraph break between.
    local oneSheet = #columns == 2 and #pageNumbers == 0
    local pageLines = {} -- each page's lines, as labelBlocks gives them
    for index, column in ipairs(columns) do
        -- On one sheet the second side carries on the first page's lines after a blank line. The first side finds
        -- no page yet and starts one, as every side of numbered pages does.
        local lines = oneSheet and pageLines[1] or {}
        if oneSheet and index == 2 then lines[#lines + 1] = { text = "" } end
        for _, label in ipairs(column) do
            for _, line in ipairs(labelBlocks(label.raw)) do lines[#lines + 1] = line end
        end
        pageLines[oneSheet and 1 or index] = lines
    end

    local ownTitle
    local hasNumbers = #pageNumbers > 0
    title, ownTitle = documentTitle(title, labels, hasNumbers, subjectName)
    -- If neither the window nor what opened it gives a title, the pages aren't saved.
    if title == nil then return end
    -- A window's own title may show after its text, so pages saved under a stand-in title meanwhile are taken back
    -- out. They are reported again under the window's title below.
    if ownTitle and openDocument.standInPages ~= nil then
        for _, page in ipairs(openDocument.standInPages) do
            Documents.onPageWithdrawn(page.title, openedFrom, page.paragraphs)
        end
        openDocument.standInPages = nil
    end
    -- Reports each page that has text, and remembers the title it went under.
    for index, lines in ipairs(pageLines) do
        local pageParagraphs = joinParagraphs(lines)
        if #pageParagraphs > 0 then
            -- A page without a number is reported with none, and the history adds it unless its text is saved.
            local number = pageNumbers[index] and pageNumbers[index].number
            if Dev.log then
                Dev.log("captured '" .. title .. "' page " .. (number or "without a number") .. " from " .. spec.name)
            end
            if not ownTitle then
                openDocument.standInPages = openDocument.standInPages or {}
                local standIns = openDocument.standInPages
                standIns[#standIns + 1] = { title = title, paragraphs = pageParagraphs }
            end
            Documents.onBookPage(title, number, pageParagraphs, hasNextPage, openedFrom)
        end
    end
    Documents.onRead()
end

-- Each server tick

-- Runs every server tick to read the open document window and report any page not seen yet.
function Documents.onServerTick()
    ticksSinceAction = ticksSinceAction + 1
    if not Settings.values.captureBooks then return end
    -- Forgets the open document once its window closes, which also ends a scan that found it.
    if openDocument ~= nil and ui.Interfaces:GetInterface(openDocument.spec.interfaceID) == nil then
        openDocument = nil
        endScan()
    end
    -- Whether the player acted recently enough, or a scan is on, for the last thing acted on to name a document.
    local subjectCounts = scanning or ticksSinceAction <= SUBJECT_TICKS
    -- If a window stays loaded but empty (RAND_BOOK does), look past it soon after a click and all through a scan.
    if openDocument == nil or (openDocument.empty and subjectCounts) then
        local spec = nextLoadedWindow()
        if spec ~= nil then
            -- Tracks the window that opened, named after what the player recently acted on (or ever, in a scan).
            local subject = subjectCounts and lastSubject or nil
            if Dev.log then
                Dev.log("document " .. spec.name .. " opened from: "
                    .. (subject and (subject.name .. " (" .. tostring(subject.openedFrom) .. ")") or "nothing"))
                if Dev.capture then Dev.capture.documentParts(spec) end -- Lists its parts to help find its arrow.
            end
            openDocument = { spec = spec, subject = subject }
            -- A document window briefly shows the page it was left on before the game fills it, so its first view is
            -- skipped.
            return
        end
        if openDocument == nil then return end
    end
    -- Reads the open window, by its layout if resolveDocument found one, and reports what is new in it.
    local spec = openDocument.spec
    local readDocument = spec.firstLineID ~= nil and readKnownDocument or readGenericDocument
    local title, labels, pageNumbers = readDocument(spec)
    openDocument.empty = labels == nil
    if labels ~= nil then
        scanFound = scanFound or scanning
        -- Only some common windows list their next page arrow; if the game no longer names it, the book is never
        -- marked incomplete.
        local hasNextPage = spec.nextPageID and InterfaceText.shownComponent(spec.interfaceID, spec.nextPageID) ~= nil
        emitDocument(title, labels, pageNumbers, hasNextPage)
    end
end

return Documents
