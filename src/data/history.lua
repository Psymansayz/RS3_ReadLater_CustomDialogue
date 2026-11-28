-- The captured dialogue and books for the logged-in character, saved in PersistentDB.
--
-- Conversations are kept oldest first, each with a title and a list of lines. Every line has a role (npc, player,
-- narration, message or options), a speaker, its text and any options. A line from a cutscene's subtitles or the
-- chatbox also says so (openedFrom).
-- Books are kept most recently read first, each with a title, the object it was opened from and its pages. Books
-- that come in numbered parts are stored as one book with each page remembering its part.
--
-- Each conversation and book is saved as its own entry, with an index listing them in order, so a save only writes
-- what changed. PersistentDB writes are slow and dialogue comes often, so a conversation is only written once it has
-- ended. Books are rarer and are written once per read of the document window (History.saveBooks), so both pages
-- of a spread go in one save. Deletions are written straight away.
-- With "this session's dialogue only" on, conversations are neither loaded nor written, and the index keeps the list
-- of saved ones as it was, so they come back when it is turned off. Books are saved either way.
-- The keys are "history:<name>" for the index, "history:<name>:c:<id>" for a conversation and "history:<name>:b:<id>"
-- for a book.

local Settings = require("src/data/settings")

local History = {}

local KEY_PREFIX = "history:"
local MAX_LINES_PER_CONVERSATION = 500
local MAX_BOOKS = 200

History.conversations = {}
History.books = {}

local indexKey = nil  -- The loaded character's index key.
local nextID = 1      -- Ids stay small whole numbers because saved numbers lose precision.
local changed = {}    -- Conversations and books waiting to be written.
local removed = {}    -- Entry keys waiting to be deleted.
local indexChanged = false -- Whether the index of saved entries needs writing.
local current = nil -- The conversation new lines go to.
local written = setmetatable({}, { __mode = "k" }) -- The entries PersistentDB holds.
local loaded = setmetatable({}, { __mode = "k" }) -- The entries read from PersistentDB rather than made this session.
local storedConversationIDs = {} -- The saved conversations, kept for the index while dialogue isn't being saved.

-- Whether conversations are kept for this session only, never loaded or written.
History.sessionOnly = false

local function conversationEntryKey(entryID) return indexKey .. ":c:" .. entryID end
local function bookEntryKey(entryID) return indexKey .. ":b:" .. entryID end

-- Counts changes to each conversation or book, so the display only rebuilds what changed.
local revisions = setmetatable({}, { __mode = "k" })
function History.revision(entry)
    return revisions[entry] or 0
end

-- Marks a conversation or book to be written.
local function markChanged(entry)
    revisions[entry] = (revisions[entry] or 0) + 1
    if entry.id == nil then
        entry.id = nextID
        nextID = nextID + 1
    end
    changed[entry] = true
end

-- Stops saving an entry and deletes its written copy.
local function forget(entry, keyFor)
    changed[entry] = nil
    if not written[entry] then return end
    written[entry] = nil
    removed[keyFor(entry.id)] = true
    indexChanged = true
end

local function indexOf(list, entry)
    for index, listed in ipairs(list) do
        if listed == entry then return index end
    end
    return nil
end

-- Removes a conversation from the history.
local function dropConversation(index)
    local conversation = table.remove(History.conversations, index)
    if conversation == current then current = nil end
    -- While dialogue isn't being saved the index is written from the list of saved conversations, so one saved
    -- earlier this session leaves that list too.
    local storedIndex = History.sessionOnly and indexOf(storedConversationIDs, conversation.id)
    if storedIndex then table.remove(storedConversationIDs, storedIndex) end
    forget(conversation, conversationEntryKey)
end

local function loadEntry(entryID, keyFor)
    local entry = PersistentDB:GetStructuredData(keyFor(entryID))
    -- If the index lists an entry that was never written, as after a client crash, skip it.
    if entry == nil then return nil end
    entry.id = entryID
    written[entry], loaded[entry] = true, true
    return entry
end

-- Loads the entries an index lists.
local function loadList(entryIDs, keyFor)
    local list = {}
    for _, entryID in ipairs(entryIDs) do list[#list + 1] = loadEntry(entryID, keyFor) end
    return list
end

-- Loads the character's books, and their conversations unless dialogue is kept for this session only.
function History.load(characterName)
    indexKey = KEY_PREFIX .. characterName
    History.sessionOnly = Settings.values.sessionOnlyDialogue
    local stored = PersistentDB:GetStructuredData(indexKey) or { conversations = {}, books = {} }
    storedConversationIDs = stored.conversations
    -- New ids follow every saved one, so a conversation from this session never takes a saved one's id.
    for _, list in ipairs({ stored.conversations, stored.books }) do
        for _, entryID in ipairs(list) do nextID = math.max(nextID, entryID + 1) end
    end
    History.conversations = History.sessionOnly and {} or loadList(stored.conversations, conversationEntryKey)
    History.books = loadList(stored.books, bookEntryKey)
end

local function ids(list)
    local result = {}
    for index, entry in ipairs(list) do result[index] = entry.id end
    return result
end

-- Writes the changed books and the conversations that have ended, then the index and the deletions. The index can list
-- a conversation that hasn't ended, which loading skips until it is written.
function History.save(notEnded)
    local failed = nil
    -- If a write fails, keep its error to print and go on with the other writes.
    local function store(action)
        local ok, err = pcall(action)
        if not ok then failed = failed or err end
    end
    for entry in pairs(changed) do
        if entry.pages ~= nil or not (History.sessionOnly or notEnded(entry)) then
            changed[entry] = nil
            if not written[entry] then
                written[entry] = true
                indexChanged = true -- A new entry has to be added to the index.
            end
            local entryKey = (entry.pages ~= nil and bookEntryKey or conversationEntryKey)(entry.id)
            store(function() PersistentDB:SetStructuredData(entryKey, entry) end)
        end
    end
    if indexChanged then
        indexChanged = false
        local conversations = History.sessionOnly and storedConversationIDs or ids(History.conversations)
        local index = { conversations = conversations, books = ids(History.books) }
        store(function() PersistentDB:SetStructuredData(indexKey, index) end)
    end
    for entryKey in pairs(removed) do store(function() PersistentDB:Delete(entryKey) end) end
    removed = {}
    -- If any write failed, print the first error; the failed writes aren't tried again.
    if failed ~= nil then print("[read_later] could not save history: " .. tostring(failed)) end
end

-- Writes the changed books and the deletions, leaving the conversations, whose end isn't known here.
function History.saveBooks() History.save(function() return true end) end

-- Turns "this session's dialogue only" on, hiding the saved conversations, or off, bringing them back with this
-- session's after them, to be saved as they end.
function History.setSessionOnly(on)
    History.sessionOnly = on
    if on then
        local fresh = {}
        storedConversationIDs = {}
        for _, conversation in ipairs(History.conversations) do
            if written[conversation] then storedConversationIDs[#storedConversationIDs + 1] = conversation.id end
            if not loaded[conversation] then fresh[#fresh + 1] = conversation end
        end
        History.conversations = fresh
        return
    end
    local session = {}
    for _, conversation in ipairs(History.conversations) do session[conversation.id] = conversation end
    local merged = {}
    for _, entryID in ipairs(storedConversationIDs) do
        merged[#merged + 1] = session[entryID] or loadEntry(entryID, conversationEntryKey)
        session[entryID] = nil
    end
    for _, conversation in ipairs(History.conversations) do
        if session[conversation.id] then merged[#merged + 1] = conversation end
    end
    History.conversations = merged
    indexChanged = true
end

-- A conversation takes its title from the first named NPC.
local function nameAfter(conversation, line)
    if conversation.title == nil and line.role == "npc" and line.speaker ~= "" then
        conversation.title = line.speaker
    end
end

-- Adds a line to the end of a conversation, dropping the oldest once it gets too long.
local function appendLine(conversation, line)
    nameAfter(conversation, line)
    local lines = conversation.lines
    lines[#lines + 1] = line
    if #lines > MAX_LINES_PER_CONVERSATION then table.remove(lines, 1) end
    markChanged(conversation)
end

-- Adds a dialogue line to the current conversation, a new one, or a conversation of its own that doesn't interrupt it.
function History.addLine(line, startNew, separate)
    local conversation = current
    if startNew or separate or conversation == nil then
        conversation = { lines = {} }
        History.conversations[#History.conversations + 1] = conversation
        if not separate then current = conversation end
    end
    appendLine(conversation, line)
    return conversation
end

-- Adds a line to a given conversation.
function History.appendTo(conversation, line)
    if indexOf(History.conversations, conversation) == nil then return nil end
    appendLine(conversation, line)
    return conversation
end

local function sameParagraphs(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i].text ~= b[i].text or a[i].markup ~= b[i].markup or a[i].heading ~= b[i].heading then
            return false
        end
    end
    return true
end

-- A key that tells a book apart from others with the same title.
function History.bookKey(book)
    return book.openedFrom and book.title .. "\1" .. book.openedFrom or book.title
end

-- Splits "Behemoth Notes (Part 3)" into its title, part number and a format for part titles.
local PART_PATTERNS = {
    "^(.-)%s*%(%s*part%s+()(%d+)()%s*%)$",
    "^(.-)%s*%(%s*page%s+()(%d+)()%s*%)$",
    "^(.-)[%s,:%-]+part%s+()(%d+)()$",
    "^(.-)[%s,:%-]+page%s+()(%d+)()$",
}
local function splitPart(title)
    local lower = title:lower()
    for _, pattern in ipairs(PART_PATTERNS) do
        local bookTitle, numberStart, number, numberEnd = lower:match(pattern)
        if bookTitle ~= nil and bookTitle ~= "" then
            local partTitleFormat = title:sub(1, numberStart - 1):gsub("%%", "%%%%") .. "%d"
                .. title:sub(numberEnd):gsub("%%", "%%%%")
            return title:sub(1, #bookTitle), tonumber(number), partTitleFormat
        end
    end
    return nil
end

local function pageOrder(a, b)
    if (a.part or 0) ~= (b.part or 0) then return (a.part or 0) < (b.part or 0) end
    return a.number < b.number
end

-- Finds the saved book a page belongs to, and whether it is one whose openedFrom wasn't known yet.
local function findBook(title, openedFrom)
    local unsourced = nil
    for i, book in ipairs(History.books) do
        if book.title == title then
            if book.openedFrom == openedFrom then return i, false end
            -- A book in parts never gains a openedFrom, since its parts are saved without one.
            if book.openedFrom == nil and book.partFormat == nil and unsourced == nil then unsourced = i end
        end
    end
    if unsourced ~= nil and openedFrom ~= nil then return unsourced, true end
    return nil
end

-- Finds a book's page by number, or by text when it has none; an unsaved unnumbered page gets the next number.
local function findPage(book, number, part, paragraphs)
    local lastNumber = 0
    for _, page in ipairs(book.pages) do
        if page.part == part then
            if (number == nil and sameParagraphs(page.paragraphs, paragraphs)) or page.number == number then
                return page, page.number
            end
            lastNumber = math.max(lastNumber, page.number)
        end
    end
    return nil, number or lastNumber + 1
end

-- Stores one page of a book and moves the book to the top, returning whether anything changed and the book's key.
-- History.saveBooks writes it.
function History.setBookPage(title, number, paragraphs, more, openedFrom)
    -- Every part of a book is saved under the book's own title, with no openedFrom, so they all go into one book.
    local bookTitle, part, partFormat = splitPart(title)
    if bookTitle ~= nil then title, openedFrom = bookTitle, nil end
    local index, gainsSource = findBook(title, openedFrom)
    if gainsSource then History.books[index].openedFrom = openedFrom end
    local book = index and History.books[index] or { title = title, openedFrom = openedFrom, pages = {} }
    local bookKey = History.bookKey(book)
    local formatChanged = partFormat ~= nil and book.partFormat ~= partFormat
    if partFormat ~= nil then book.partFormat = partFormat end

    local page
    page, number = findPage(book, number, part, paragraphs)
    local unchanged = page ~= nil and sameParagraphs(page.paragraphs, paragraphs) and page.more == more
        and not formatChanged
    if unchanged and index == 1 and not gainsSource then return false, bookKey end

    if page == nil then
        book.pages[#book.pages + 1] = { number = number, paragraphs = paragraphs, more = more, part = part }
        table.sort(book.pages, pageOrder)
    else
        page.paragraphs, page.more = paragraphs, more
    end
    if index ~= 1 then
        if index ~= nil then table.remove(History.books, index) end
        table.insert(History.books, 1, book)
        indexChanged = true
    end
    if #History.books > MAX_BOOKS then forget(table.remove(History.books), bookEntryKey) end
    -- An unchanged page only moves its book to the top, so just the index needs writing.
    if not unchanged or gainsSource then markChanged(book) end
    return true, bookKey
end

-- Renames a book, merging its pages into an existing book of the new title if there is one. The change is written by
-- History.saveBooks.
function History.retitleBook(oldTitle, newTitle, openedFrom)
    -- A book saved under a part title is found as History.setBookPage saved it: under the book's own title, with no
    -- openedFrom. Only that part's pages move, and the book's other parts stay where they are.
    local oldBookTitle, oldPart = splitPart(oldTitle)
    local fromIndex = findBook(oldBookTitle or oldTitle, oldBookTitle == nil and openedFrom or nil)
    if fromIndex == nil then return end
    local from = History.books[fromIndex]
    local moving, staying = from.pages, {}
    if oldPart ~= nil then
        moving = {}
        for _, page in ipairs(from.pages) do
            local list = page.part == oldPart and moving or staying
            list[#list + 1] = page
        end
        if #moving == 0 then return end
    end
    -- A part title moves the pages into that part of the book's own title, as History.setBookPage saves parts.
    local bookTitle, part, partFormat = splitPart(newTitle)
    if bookTitle ~= nil then newTitle, openedFrom = bookTitle, nil end
    for _, page in ipairs(moving) do
        if oldPart ~= nil then page.part = part else page.part = page.part or part end
    end
    local toIndex, gainsSource = findBook(newTitle, openedFrom)
    local to = toIndex and History.books[toIndex]
    if gainsSource then to.openedFrom = openedFrom end
    -- With no book of the new title, the book is renamed, or its moving part becomes a new book.
    if not to and #staying == 0 then
        to = from
    elseif not to then
        to = { title = newTitle, openedFrom = openedFrom, pages = {} }
        table.insert(History.books, 1, to)
        indexChanged = true
    end
    -- Adds the moving pages that the other book lacks, and deletes the old book if none of its pages stay.
    if to ~= from then
        local held = {}
        for _, page in ipairs(to.pages) do held[(page.part or 0) .. ":" .. page.number] = true end
        for _, page in ipairs(moving) do
            if not held[(page.part or 0) .. ":" .. page.number] then to.pages[#to.pages + 1] = page end
        end
        from.pages = staying
        if #staying == 0 then
            table.remove(History.books, indexOf(History.books, from))
            forget(from, bookEntryKey)
        else
            markChanged(from)
        end
    end
    to.title = newTitle
    if bookTitle ~= nil then
        to.openedFrom, to.partFormat = nil, partFormat
    elseif oldPart == nil then
        to.partFormat = from.partFormat or to.partFormat
    elseif to == from and #staying == 0 then
        -- A part renamed to a title of its own is no longer a book in parts.
        to.openedFrom, to.partFormat = openedFrom, nil
    end
    table.sort(to.pages, pageOrder)
    markChanged(to)
    return History.bookKey(to)
end

-- Whether a conversation holds a line, searching from the end where it nearly always is.
local function holds(conversation, line)
    local lines = conversation.lines
    for index = #lines, 1, -1 do
        if lines[index] == line then return true end
    end
    return false
end

-- Saves the conversation of a line that was changed in place, such as an options line getting its chosen option.
function History.lineChanged(line)
    for index = #History.conversations, 1, -1 do
        local conversation = History.conversations[index]
        if holds(conversation, line) then
            nameAfter(conversation, line) -- The line may have been given its speaker after it was added.
            markChanged(conversation)
            return
        end
    end
end

function History.removeConversation(conversation)
    local index = indexOf(History.conversations, conversation)
    if index ~= nil then dropConversation(index) end
    History.saveBooks()
end

-- Deletes the oldest finished conversations beyond the number to keep, returning whether any were deleted.
function History.prune(keepCount, notEnded)
    local finished, deletedAny = 0, false
    for index = #History.conversations, 1, -1 do
        if not notEnded(History.conversations[index]) then
            finished = finished + 1
            if finished > keepCount then
                dropConversation(index)
                deletedAny = true
            end
        end
    end
    return deletedAny
end

-- The conversation new lines go to.
function History.currentConversation()
    return current
end

-- Deletes every conversation except the ones that haven't ended.
function History.clearDialogue(notEnded)
    History.prune(0, notEnded)
    History.saveBooks()
end

-- Deletes one book.
function History.removeBook(book)
    local index = indexOf(History.books, book)
    if index ~= nil then
        table.remove(History.books, index)
        forget(book, bookEntryKey)
    end
    History.saveBooks()
end

function History.clearBooks()
    for _, book in ipairs(History.books) do forget(book, bookEntryKey) end
    History.books = {}
    History.saveBooks()
end

return History
