-- Reads books, scrolls, letters and other documents from the game's windows once per server tick. Only the windows
-- that many items open are watched all the time. The rest come up once or twice in quests, so they are looked for
-- only while the player has the Books tab's scan on. The scan goes on until it finds a document, and then until the
-- player clicks outside the document or it closes.
-- The windows and their layouts are listed in src/data/document_windows.lua. A few windows have a known layout and
-- are read part by part. Every other document window is read generically by
-- collecting its visible labels, leaving out the title and buttons, splitting them into left and right pages and
-- sorting them into lines from top to bottom.

local Dev = require("src/dev")
local DocumentWindows = require("src/data/document_windows")
local GameIDs = require("src/game/game_ids")
local InterfaceText = require("src/game/interface_text")
local TextClean = require("src/data/text_clean")

local Documents = {}

Documents.enabled = true
-- Called with each newly read page of a book and its number, which is nil when the page shows none.
Documents.onBookPage = nil
-- Called when a book saved under a stand-in title turns out to have a title of its own.
Documents.onRetitle = nil
-- Called once after a read that reported pages or a new title, so they can be saved together.
Documents.onRead = nil
-- Called when the scan ends by itself, because the player clicked away or the document closed.
Documents.onScanEnded = nil
local PLACEHOLDERS = InterfaceText.PLACEHOLDERS
local partID, getComponent = InterfaceText.partID, InterfaceText.getComponent
local visibleLabel, findLabel = InterfaceText.visibleLabel, InterfaceText.findLabel
local plainOf, labelText, isLoaded = InterfaceText.plainOf, InterfaceText.labelText, InterfaceText.isLoaded
local scanParts, dynamicChildren = InterfaceText.scanParts, InterfaceText.dynamicChildren

local ticks = 0 -- Server ticks counted so far.

local ENTRY_INTERFACE, ENTRY_OBJ, ENTRY_LOC = MiniMenuEntryType.INTERFACE, MiniMenuEntryType.OBJ,
    MiniMenuEntryType.LOC

-- What the player last acted on, such as an item or a bookcase, so a document it opens can be named after it, or nil
-- when the last action had no name. Time is counted in server ticks because the game's Lua has no clock.
local lastSubject = nil
local SUBJECT_TICKS = 17
local lastActionAt = -SUBJECT_TICKS - 1 -- The tick of the player's last action.

-- Returns the name of what the player acted on and which thing it was, so items sharing a name stay apart.
local function subjectOf(entry, entryType)
    local name, source = nil, nil
    local function from(kind, read)
        if name ~= nil and name ~= "" then return end
        pcall(function()
            local objectConfig = read()
            name = objectConfig.name
            if objectConfig.id ~= nil then source = kind .. ":" .. tostring(objectConfig.id) end
        end)
    end
    from("obj", function() return entry.componentData.objConfig end) -- An item in an interface.
    from("obj", function() return entry.objData.config end)           -- An item on the floor.
    from("loc", function() return entry.locData.config end)           -- A thing in the world.
    local namedEntry = entryType == ENTRY_INTERFACE or entryType == ENTRY_OBJ or entryType == ENTRY_LOC
    if (name == nil or name == "") and namedEntry then
        pcall(function() name = TextClean.plain(entry.subjectText) end)
    end
    name = TextClean.plain(name)
    if name == "" then return nil end
    return name, source
end

local scanning = false -- Whether every listed window is being looked for, not just the common ones.
local scanFound = false -- Whether the scan has read a document, after which a click away or its closing ends it.
-- The document window that is open now, with what it was opened from and what has been read from it.
local openDocument = nil

function Documents.scanning()
    return scanning
end

-- Stops reading a window that only the scan looks for, once the scan is over.
local function dropScanned()
    if openDocument ~= nil and not openDocument.spec.common then openDocument = nil end
end

-- Starts or stops looking for every listed document window.
function Documents.setScanning(on)
    scanning, scanFound = on, false
    if not on then dropScanned() end
end

local function endScan()
    if not scanFound then return end
    scanning, scanFound = false, false
    dropScanned()
    if Documents.onScanEnded then Documents.onScanEnded() end
end

local documentInterfaceIDs = {} -- The interface ids of the document windows, filled in once they're looked up.

-- Remembers what the player just acted on, in case it opens a document. A click inside a document window, such as
-- turning a page, keeps what opened it, since a scan may only find the document afterwards. Any other click ends a
-- scan that has found its document, as it ends a conversation.
function Documents.acted(entry)
    local entryType = entry.actionEntryType
    local componentData = entryType == ENTRY_INTERFACE and entry.componentData or nil
    local clickedInterfaceID = componentData and componentData.component and componentData.component.interfaceID
    if documentInterfaceIDs[clickedInterfaceID] then return end
    local name, source = subjectOf(entry, entryType)
    lastSubject = name and { name = name, source = source } or nil
    lastActionAt = ticks
    endScan()
end

-- Looks up a known document's part ids by name, leaving it to be read generically if any are missing.
local function resolveDocument(spec)
    local parts = spec.parts
    if parts == nil then return end
    local titleID = partID(spec, parts.title)
    local firstLineID, lastLineID = partID(spec, parts.firstLine), partID(spec, parts.lastLine)
    local pageNumberIDs = {}
    for _, part in ipairs(parts.pageNumbers) do pageNumberIDs[#pageNumberIDs + 1] = partID(spec, part) end
    if titleID == nil or firstLineID == nil or lastLineID == nil or #pageNumberIDs ~= #parts.pageNumbers then return end
    spec.titleID, spec.firstLineID, spec.lastLineID = titleID, firstLineID, lastLineID
    spec.pageNumberIDs = pageNumberIDs
end

-- A generic read needs this much text to count, so menus that merely share a word with books are ignored.
local MIN_DOCUMENT_CHARS = 40
-- The highest part id looked at in a window read generically.
local MAX_DOCUMENT_SCAN_ID = 200
-- More than this many missing part ids in a row end that search, since a window's parts can have gaps between them.
local MAX_DOCUMENT_GAP = 60
-- The category and dynamic id of the child that holds a generic window's own title (see docs/NOTES.md).
local TITLE_CATEGORY, TITLE_DYNAMIC = 0, 14
-- Lines spread wider than this many pixels sit on two facing pages rather than one.
local FACING_PAGES_SPREAD = 40
local GENERIC_TITLES = { ["Scroll"] = true, ["Book"] = true, ["Message"] = true, ["Note"] = true, ["Letter"] = true }
local BUTTON_TEXT = {
    ["Close"] = true, ["Next"] = true, ["Previous"] = true, ["Prev"] = true, ["Back"] = true,
    ["Continue"] = true, ["Click here to continue"] = true,
}
local SHORT_TITLE_LENGTH = 40

-- Builds the list of document windows to look for, using the ids the game currently gives their names.
local function buildDocuments()
    local listed = {}
    local function list(name, common)
        local layout = DocumentWindows.layouts[name] or {}
        listed[#listed + 1] = { name = name, common = common, parts = layout.parts, rightFirst = layout.rightFirst,
            nextPage = layout.nextPage }
    end
    for _, name in ipairs(DocumentWindows.common) do list(name, true) end
    for _, name in ipairs(DocumentWindows.scanned) do list(name, nil) end
    local documents = GameIDs.withInterfaces(listed)
    for _, spec in ipairs(documents) do
        resolveDocument(spec)
        spec.nextPageID = partID(spec, spec.nextPage)
    end
    table.sort(documents, function(a, b) return a.interfaceID < b.interfaceID end)
    return documents
end

-- The document windows looked for, each with its name and interface id, and the common ones watched every tick.
local documents = buildDocuments()
Documents.windows = documents
local commonDocuments = {}
for _, spec in ipairs(documents) do
    documentInterfaceIDs[spec.interfaceID] = true
    if spec.common then commonDocuments[#commonDocuments + 1] = spec end
end

-- Joins wrapped lines into paragraphs, treating blank lines as breaks and "-- Heading --" lines as headings.
local function joinParagraphs(lines)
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

-- Document windows show their labels' own names until they're filled, so such text means nothing is loaded yet.
local function isDocumentPlaceholder(text)
    return text == "Book Title" or text:match("^%l+%d+$") ~= nil
end

-- Whether the document shows a next page arrow, or nil if that isn't known. The rare windows come in too many
-- layouts, many without page numbers, to tell reliably whether one has been read to the end, so it is never told
-- for them and they are never marked incomplete.
local function nextPageShown(spec)
    if spec.nextPageID == nil or not spec.common then return nil end
    return InterfaceText.shownComponent(spec.interfaceID, spec.nextPageID) ~= nil
end

-- Reads a document with a known layout, returning its title, lines, page numbers and whether more pages follow.
local function readKnownDocument(spec)
    local title = labelText(spec.interfaceID, spec.titleID)
    if title == nil or isDocumentPlaceholder(title) then return nil end
    local lines = {}
    for staticID = spec.firstLineID, spec.lastLineID do
        local component = getComponent(spec.interfaceID, staticID)
        if component ~= nil then
            local raw, x, y = visibleLabel(component)
            if raw ~= nil then
                local text = plainOf(raw)
                if PLACEHOLDERS[text] or isDocumentPlaceholder(text) then return nil end
                lines[#lines + 1] = { text = text, raw = raw, x = x, y = y }
            end
        end
    end
    local pageNumbers = {}
    for _, staticID in ipairs(spec.pageNumberIDs) do
        local component = findLabel(spec.interfaceID, staticID)
        if component ~= nil then
            local raw, x = visibleLabel(component)
            local value = tonumber(plainOf(raw))
            if value then pageNumbers[#pageNumbers + 1] = { number = math.tointeger(value) or value, x = x } end
        end
    end
    return title, lines, pageNumbers, nextPageShown(spec)
end

-- Reads any other document window by collecting its visible labels, or returns nil if it isn't ready or too short.
local function readGenericDocument(spec)
    local title = nil
    local lines, pageNumbers = {}, {}
    local textLength = 0
    -- Collects one label into the title, page numbers or lines, returning false when the window isn't loaded yet.
    local function collectLabel(component, isTitle)
        local raw, x, y = visibleLabel(component)
        if raw == nil then return true end
        local text = plainOf(raw)
        -- An "X" here is the close button rather than a loading placeholder, so it is just skipped.
        if text == "X" then return true end
        if PLACEHOLDERS[text] or isDocumentPlaceholder(text) then return false end
        if isTitle then
            if title == nil and text ~= "" then title = text end
        elseif BUTTON_TEXT[text] then
            return true
        elseif text:match("^%d+$") then
            pageNumbers[#pageNumbers + 1] = { number = math.tointeger(tonumber(text)), x = x }
        else
            lines[#lines + 1] = { text = text, raw = raw, x = x, y = y }
            textLength = textLength + #text
        end
        return true
    end

    openDocument.partIDs = openDocument.partIDs or scanParts(spec.interfaceID, MAX_DOCUMENT_SCAN_ID, MAX_DOCUMENT_GAP)
    for _, staticID in ipairs(openDocument.partIDs) do
        local component = getComponent(spec.interfaceID, staticID)
        if component ~= nil then
            if not collectLabel(component, false) then return nil end
            local children = dynamicChildren(component)
            if children then
                for _, child in ipairs(children) do
                    local isTitle = child.categoryID == TITLE_CATEGORY and child.dynamicID == TITLE_DYNAMIC
                    if not collectLabel(child, isTitle) then return nil end
                end
            end
        end
    end
    if textLength < MIN_DOCUMENT_CHARS then return nil end
    return title, lines, pageNumbers, nextPageShown(spec)
end

-- Chooses a document's title, using the item it came from or its first line when the window's title is generic.
-- Returns the title and whether it is the window's own.
local function documentTitle(title, lines, hasNumbers, subject)
    if title == nil and subject == nil then return nil end
    local generic = title == nil or GENERIC_TITLES[title]
    if generic and subject ~= nil and not GENERIC_TITLES[subject] then return subject, false end
    if title ~= nil and (not generic or hasNumbers) then return title, not generic end
    local first, firstY = nil, math.huge -- The top line with text.
    for _, line in ipairs(lines) do
        if line.text ~= "" and line.y < firstY then first, firstY = line.text, line.y end
    end
    if first == nil then return title end
    if #first > SHORT_TITLE_LENGTH then
        first = (first:sub(1, SHORT_TITLE_LENGTH):match("^(.*) ") or first:sub(1, SHORT_TITLE_LENGTH)) .. "..."
    end
    return (title or "Untitled") .. ": " .. first
end

-- Splits a document's lines into left and right pages and reports each page with text.
-- Views that were already reported are skipped early, so a book left open costs little.
local function emitDocument(spec, title, lines, pageNumbers, subject, hasNextPage, source)
    if #lines == 0 then return end
    table.sort(pageNumbers, function(a, b) return a.x < b.x end)

    -- Lines spread across both halves of the window are split at its middle into a left and a right page.
    local minX, maxX = math.huge, -math.huge
    for _, line in ipairs(lines) do
        minX = math.min(minX, line.x)
        maxX = math.max(maxX, line.x)
    end
    local twoPages = maxX - minX > FACING_PAGES_SPREAD
    local middle = (minX + maxX) / 2
    local columns = twoPages and { {}, {} } or { {} }
    for _, line in ipairs(lines) do
        local column = (twoPages and line.x > middle) and columns[2] or columns[1]
        column[#column + 1] = line
    end
    if twoPages and spec.rightFirst then columns[1], columns[2] = columns[2], columns[1] end

    -- The raw text is compared first so a book left open isn't parsed again every tick.
    local signatureParts = { tostring(title) }
    for index, column in ipairs(columns) do
        table.sort(column, function(a, b) return a.y < b.y end)
        local texts = {}
        for _, line in ipairs(column) do texts[#texts + 1] = line.raw end
        local number = pageNumbers[index] and pageNumbers[index].number or nil
        signatureParts[#signatureParts + 1] = tostring(number) .. ":" .. table.concat(texts, "\n")
    end
    -- The next page arrow can appear a tick after the text, so it is part of the comparison too.
    signatureParts[#signatureParts + 1] = tostring(hasNextPage)
    local signature = table.concat(signatureParts, "\n\n")
    if signature == openDocument.signature then return end
    openDocument.signature = signature

    -- Each page's labels are broken into lines, keeping the game's line breaks and colours.
    local pageTexts = {}
    for index, column in ipairs(columns) do
        local entries = {}
        for _, line in ipairs(column) do
            for _, entry in ipairs(labelLines(line.raw)) do entries[#entries + 1] = entry end
        end
        pageTexts[index] = entries
    end

    local ownTitle
    title, ownTitle = documentTitle(title, lines, #pageNumbers > 0, subject)
    if title == nil then return end
    -- A window's own title can appear a tick after its text, so a book saved under the item's name is then moved.
    if openDocument.savedTitle ~= nil and openDocument.savedTitle ~= title and not openDocument.ownTitle
        and ownTitle then
        if Documents.onRetitle then Documents.onRetitle(openDocument.savedTitle, title, source) end
    end
    -- Two sides without page numbers are one sheet, so they are saved as a single page.
    if #pageTexts == 2 and #pageNumbers == 0 then
        local both = pageTexts[1]
        both[#both + 1] = { text = "" } -- A paragraph break between the sides.
        for _, entry in ipairs(pageTexts[2]) do both[#both + 1] = entry end
        pageTexts = { both }
    end
    for index, texts in ipairs(pageTexts) do
        local pageParagraphs = joinParagraphs(texts)
        if #pageParagraphs > 0 then
            -- A page without a number is reported with none, and the history adds it unless its text is saved.
            local number = pageNumbers[index] and pageNumbers[index].number
            if Dev.log then
                Dev.log("captured '" .. title .. "' page " .. (number or "without a number") .. " from " .. spec.name)
            end
            openDocument.savedTitle, openDocument.ownTitle = title, ownTitle
            if Documents.onBookPage then Documents.onBookPage(title, number, pageParagraphs, hasNextPage, source) end
        end
    end
    if Documents.onRead then Documents.onRead() end
end

-- Starts tracking a document window that just opened, naming it after what the player recently acted on. A scan
-- can start well after the document opened, so then the last thing acted on counts however long ago it was.
local function startTracking(spec)
    local recent = scanning or ticks - lastActionAt <= SUBJECT_TICKS
    local subject = recent and lastSubject or nil
    if Dev.log then
        Dev.log("document " .. spec.name .. " opened from: "
            .. (subject and (subject.name .. " (" .. tostring(subject.source) .. ")") or "nothing"))
        if Dev.capture then Dev.capture.documentParts(spec) end -- Lists its parts to help find its arrow.
    end
    return { spec = spec, subject = subject, fresh = true }
end

-- Finds a loaded document window other than the open one, searching onward from it so every window gets a turn.
-- Some document windows stay loaded but empty after use, so an empty open window doesn't stop the search.
local function nextLoadedWindow()
    local candidates = scanning and documents or commonDocuments
    local count, start = #candidates, 0
    if openDocument ~= nil then
        for index, spec in ipairs(candidates) do
            if spec == openDocument.spec then start = index end
        end
    end
    for step = 1, count do
        local spec = candidates[(start + step - 1) % count + 1]
        if spec ~= (openDocument and openDocument.spec) and isLoaded(spec.interfaceID) then return spec end
    end
    return nil
end

-- Runs every server tick to read the open document window and report any page not seen yet.
function Documents.poll()
    ticks = ticks + 1
    if not Documents.enabled then return end
    if openDocument ~= nil and not isLoaded(openDocument.spec.interfaceID) then
        openDocument = nil
        endScan()
    end
    -- RAND_BOOK stays loaded with nothing in it (seen in game), so an empty window is looked past soon after a click
    -- and all through a scan.
    if openDocument == nil or (openDocument.empty and (scanning or ticks - lastActionAt <= SUBJECT_TICKS)) then
        local spec = nextLoadedWindow()
        if spec ~= nil then openDocument = startTracking(spec) end
        if openDocument == nil then return end
    end
    -- A document window briefly shows the page it was left on before the game fills it, so its first view is skipped.
    if openDocument.fresh then
        openDocument.fresh = false
        return
    end
    local spec = openDocument.spec
    local readDocument = spec.firstLineID ~= nil and readKnownDocument or readGenericDocument
    local title, lines, pageNumbers, hasNextPage = readDocument(spec)
    openDocument.empty = lines == nil
    if scanning and lines ~= nil then scanFound = true end
    local subject = openDocument.subject
    if lines ~= nil then
        emitDocument(spec, title, lines, pageNumbers, subject and subject.name, hasNextPage, subject and subject.source)
    end
end

Documents.joinParagraphs = joinParagraphs -- Exposed for the offline tests.

return Documents
