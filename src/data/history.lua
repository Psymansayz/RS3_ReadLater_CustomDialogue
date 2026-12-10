-- The captured dialogue and books for the logged-in character, saved in PersistentDB.
--
-- Conversations are kept oldest first, each with a title and a list of lines. Every line has a role (npc, player,
-- narration, message or options), a speaker, its text and any options. A line from a cutscene's subtitles or the
-- chatbox also says so (source).
-- Books are kept most recently read first, each with a title, the object it was opened from and its pages. A page
-- has its number, its paragraphs and `more`, which is whether the book goes on after this page. Books that come in
-- numbered parts are stored as one book with each page remembering its part.
--
-- Each conversation and book is saved as its own entry, with an index listing the saved ones in order. PersistentDB
-- is slow, so it is read once, at load, and an entry is written only when it has to be: a conversation once it has
-- ended, and a book when one of its pages is new or changed. Books are written once per read of the document window
-- (History.saveBooksAndIndex), so both pages of a spread go in one save. The index is written only when an entry is
-- added or deleted, so a book moving to the top as it is read again only reaches it with the next such write.
-- Deletions are written straight away.
-- With "this session's dialogue only" on, no conversation is written: turning it on deletes the saved ones, and the
-- ones from before this session leave the history. Books are saved either way.
-- The keys are "history:<name>" for the index, "history:<name>:c:<id>" for a conversation and "history:<name>:b:<id>"
-- for a book.
--
-- An entry is a conversation or a book, and a book is the one with pages. Several functions take `notEnded`, a
-- function that is given a conversation and returns whether it hasn't ended yet.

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
local indexChanged = false -- Whether an entry was added or deleted, so the index needs writing.
local current = nil -- The conversation new lines go to.
local written = setmetatable({}, { __mode = "k" }) -- The entries PersistentDB holds.
local firstSessionID = nil -- The first id given this session, so lower ones are from before it.

-- Whether conversations are kept for this session only, never written.
History.sessionOnly = false

-- What changed and what to write

-- Counts changes to each conversation or book, so the display only rebuilds what changed. Each line added to a
-- conversation raises it by exactly one, which the Dialogue tab relies on to draw only the added lines.
local revisions = setmetatable({}, { __mode = "k" })
function History.revision(entry)
    return revisions[entry] or 0
end

-- Marks a conversation or book to be written, giving it an id the first time.
local function markChanged(entry)
    revisions[entry] = (revisions[entry] or 0) + 1
    if entry.id == nil then
        entry.id = nextID
        nextID = nextID + 1
    end
    changed[entry] = true
end

-- Stops saving an entry and deletes its written copy.
local function forget(entry)
    changed[entry] = nil
    if not written[entry] then return end
    written[entry] = nil
    removed[indexKey .. (entry.pages and ":b:" or ":c:") .. entry.id] = true
    indexChanged = true
end

-- Where an entry is in a list, or nil when it isn't in it.
local function indexOf(list, entry)
    for index, listed in ipairs(list) do
        if listed == entry then return index end
    end
    return nil
end

-- Loading and saving

-- Loads the entries an index lists, kind being ":c:" for conversations or ":b:" for books.
local function loadList(entryIDs, kind)
    local list = {}
    for _, entryID in ipairs(entryIDs) do
        -- New ids follow every saved one, so a new entry never takes a saved one's key.
        nextID = math.max(nextID, entryID + 1)
        local entry = PersistentDB:GetStructuredData(indexKey .. kind .. entryID)
        -- If the index lists an entry that was never written, as after a client crash, it is skipped.
        if entry ~= nil then
            entry.id = entryID
            written[entry] = true
            list[#list + 1] = entry
        end
    end
    return list
end

-- Loads the character's conversations and books. This is the only time history is read from PersistentDB.
function History.load(characterName)
    indexKey = KEY_PREFIX .. characterName
    History.sessionOnly = Settings.values.sessionOnlyDialogue
    local stored = PersistentDB:GetStructuredData(indexKey) or { conversations = {}, books = {} }
    History.conversations = loadList(stored.conversations, ":c:")
    History.books = loadList(stored.books, ":b:")
    firstSessionID = nextID
end

-- The ids of a list's written entries, in the list's order.
local function writtenIDs(list)
    local result = {}
    for _, entry in ipairs(list) do
        if written[entry] then result[#result + 1] = entry.id end
    end
    return result
end

-- PersistentDB's calls crash the client when pcall calls them directly instead of a Lua function, so these wrap them.
local function setEntry(entryKey, value) PersistentDB:SetStructuredData(entryKey, value) end
local function deleteEntry(entryKey) PersistentDB:Delete(entryKey) end

-- Writes the changed books and the conversations that have ended, then the index and the deletions. A conversation
-- that hasn't ended is left for a later save.
function History.save(notEnded)
    local failed = nil
    -- If a write fails, its error is kept to print and the other writes go on.
    local function store(write, ...)
        local ok, err = pcall(write, ...)
        if not ok then failed = failed or err end
    end
    -- Writes every changed book, and every changed conversation that has ended unless dialogue isn't being saved.
    for entry in pairs(changed) do
        local isBook = entry.pages ~= nil
        if isBook or not (History.sessionOnly or notEnded(entry)) then
            changed[entry] = nil
            if not written[entry] then
                written[entry] = true
                indexChanged = true
            end
            store(setEntry, indexKey .. (isBook and ":b:" or ":c:") .. entry.id, entry)
        end
    end
    if indexChanged then
        indexChanged = false
        local index = { conversations = writtenIDs(History.conversations), books = writtenIDs(History.books) }
        store(setEntry, indexKey, index)
    end
    for entryKey in pairs(removed) do store(deleteEntry, entryKey) end
    removed = {}
    -- If any write failed, the first error is printed; the failed writes aren't tried again.
    if failed ~= nil then print("[read_later] could not save history: " .. tostring(failed)) end
end

-- Writes the changed books, the index and the deletions, conversations' as well as books'. It leaves the changed
-- conversations unwritten, since whether they have ended isn't known here.
function History.saveBooksAndIndex() History.save(function() return true end) end

-- Turns "this session's dialogue only" on or off. Turning it on deletes every saved conversation: the ones from
-- before this session leave the history, and this session's stay, to be written again if it is turned off. The
-- deletions and the index are written by main.lua's save straight after.
function History.setSessionOnly(on)
    History.sessionOnly = on
    if not on then return end
    local kept = {}
    for _, conversation in ipairs(History.conversations) do
        forget(conversation)
        -- Every conversation has an id from its first line on.
        if conversation.id >= firstSessionID then
            changed[conversation] = true
            kept[#kept + 1] = conversation
        end
    end
    History.conversations = kept
end

-- Conversations

-- The conversation new lines go to.
function History.currentConversation()
    return current
end

-- A conversation takes its title from the first named NPC.
local function titleFrom(conversation, line)
    if conversation.title == nil and line.role == "npc" and line.speaker ~= "" then
        conversation.title = line.speaker
    end
end

-- Adds a line to the end of a conversation, dropping the oldest once it gets too long.
local function appendLine(conversation, line)
    titleFrom(conversation, line)
    local lines = conversation.lines
    lines[#lines + 1] = line
    if #lines > MAX_LINES_PER_CONVERSATION then table.remove(lines, 1) end
    markChanged(conversation)
end

-- Adds a line to the current conversation and returns the conversation it went to. With startNew the line starts a
-- new conversation, which becomes the current one. With separate it goes in a new conversation of its own and the
-- current one stays current, so it isn't interrupted.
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

-- Adds a line to a given conversation and returns it. It returns nil, adding nothing, when the conversation has
-- been deleted, which main.lua takes as the cue to start a new one.
function History.appendTo(conversation, line)
    if indexOf(History.conversations, conversation) == nil then return nil end
    appendLine(conversation, line)
    return conversation
end

-- Marks the conversation of a line that was changed in place to be written again, such as an options line getting
-- its chosen option.
function History.lineChanged(line)
    -- The line is nearly always near the end of the latest conversation, so both are searched from the end.
    for index = #History.conversations, 1, -1 do
        local conversation = History.conversations[index]
        local lines = conversation.lines
        for lineIndex = #lines, 1, -1 do
            if lines[lineIndex] == line then
                titleFrom(conversation, line) -- The line may have been given its speaker after it was added.
                markChanged(conversation)
                return
            end
        end
    end
end

-- Removes a conversation from the history.
local function dropConversation(index)
    local conversation = table.remove(History.conversations, index)
    if conversation == current then current = nil end
    forget(conversation)
end

-- Deletes one conversation.
function History.removeConversation(conversation)
    local index = indexOf(History.conversations, conversation)
    if index ~= nil then dropConversation(index) end
    History.saveBooksAndIndex() -- Writes the deletion and the index.
end

-- Deletes the oldest ended conversations while there are more than the number to keep, returning whether any were
-- deleted. The ones still going on count towards the number but are never deleted. Saved or not, an ended one is
-- deleted, so pruning before saving means a conversation that won't be kept is never written.
function History.prune(keepCount, notEnded)
    local index, deletedAny = 1, false
    while #History.conversations > keepCount and index <= #History.conversations do
        if notEnded(History.conversations[index]) then
            index = index + 1
        else
            dropConversation(index)
            deletedAny = true
        end
    end
    return deletedAny
end

-- Deletes every conversation except the ones that haven't ended.
function History.clearDialogue(notEnded)
    History.prune(0, notEnded)
    History.saveBooksAndIndex() -- Writes the deletions and the index.
end

-- Books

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

-- Splits "Behemoth Notes (Part 3)" or "Behemoth Notes, page 3" into its title, part number and a format for part
-- titles, or returns nil for a title with no part.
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

-- Orders a book's pages by part, then by page number.
local function pageOrder(a, b)
    if (a.part or 0) ~= (b.part or 0) then return (a.part or 0) < (b.part or 0) end
    return a.number < b.number
end

-- Where the saved book a page belongs to is in the list, and whether it is one whose openedFrom wasn't known yet.
local function findBook(title, openedFrom)
    local withoutOpenedFrom = nil
    for i, book in ipairs(History.books) do
        if book.title == title then
            if book.openedFrom == openedFrom then return i, false end
            -- A book in parts never gains an openedFrom, since its parts are saved without one.
            if book.openedFrom == nil and book.partFormat == nil and withoutOpenedFrom == nil then
                withoutOpenedFrom = i
            end
        end
    end
    if withoutOpenedFrom ~= nil and openedFrom ~= nil then return withoutOpenedFrom, true end
    return nil
end

-- Stores one page of a book and moves the book to the top, returning whether anything changed and the book's key.
-- more is whether the book goes on after this page. History.saveBooksAndIndex writes the change.
function History.setBookPage(title, number, paragraphs, more, openedFrom)
    -- Every part of a book is saved under the book's own title, with no openedFrom, so they all go into one book.
    local bookTitle, part, partFormat = splitPart(title)
    if bookTitle ~= nil then title, openedFrom = bookTitle, nil end
    -- Finds the book, or starts a new one.
    local index, gainsOpenedFrom = findBook(title, openedFrom)
    if gainsOpenedFrom then History.books[index].openedFrom = openedFrom end
    local book = index and History.books[index] or { title = title, openedFrom = openedFrom, pages = {} }
    local bookKey = History.bookKey(book)
    local formatChanged = partFormat ~= nil and book.partFormat ~= partFormat
    if partFormat ~= nil then book.partFormat = partFormat end

    -- Finds the page by number, or by its text when it has none; a new unnumbered page takes the next number.
    local page, lastNumber = nil, 0
    for _, saved in ipairs(book.pages) do
        if saved.part == part then
            if saved.number == number or (number == nil and sameParagraphs(saved.paragraphs, paragraphs)) then
                page = saved
                break
            end
            lastNumber = math.max(lastNumber, saved.number)
        end
    end
    number = page and page.number or number or lastNumber + 1

    -- A page that is already saved the same, in the book already at the top, changes nothing.
    local unchanged = not gainsOpenedFrom and not formatChanged and page ~= nil
        and sameParagraphs(page.paragraphs, paragraphs) and page.more == more
    if unchanged and index == 1 then return false, bookKey end

    -- Adds the page in its place, or replaces what the saved page holds.
    if page == nil then
        book.pages[#book.pages + 1] = { number = number, paragraphs = paragraphs, more = more, part = part }
        table.sort(book.pages, pageOrder)
    else
        page.paragraphs, page.more = paragraphs, more
    end
    -- Moves the book to the top, and deletes the least recently read book beyond the most that are kept. The move
    -- alone isn't written: the dropdown lists books alphabetically, and the order only picks the book shown first.
    if index ~= 1 then
        if index ~= nil then table.remove(History.books, index) end
        table.insert(History.books, 1, book)
    end
    if #History.books > MAX_BOOKS then forget(table.remove(History.books)) end
    if not unchanged then markChanged(book) end
    return true, bookKey
end

-- Takes a page saved under a stand-in title back out, deleting its book if no pages are left, and returns whether it
-- was there. The page is the one holding exactly these paragraphs, so a page saved before is never touched.
-- History.saveBooksAndIndex writes the change.
function History.removePage(title, openedFrom, paragraphs)
    -- The book is found as History.setBookPage saved it.
    local bookTitle = splitPart(title)
    if bookTitle ~= nil then title, openedFrom = bookTitle, nil end
    local index = findBook(title, openedFrom)
    if index == nil then return false end
    local book = History.books[index]
    for pageIndex, page in ipairs(book.pages) do
        if page.paragraphs == paragraphs then
            table.remove(book.pages, pageIndex)
            if #book.pages == 0 then
                table.remove(History.books, index)
                forget(book)
            else
                markChanged(book)
            end
            return true
        end
    end
    return false
end

-- Deletes one book.
function History.removeBook(book)
    local index = indexOf(History.books, book)
    if index ~= nil then
        table.remove(History.books, index)
        forget(book)
    end
    History.saveBooksAndIndex() -- Writes the deletion and the index.
end

-- Deletes every book.
function History.clearBooks()
    for _, book in ipairs(History.books) do forget(book) end
    History.books = {}
    History.saveBooksAndIndex() -- Writes the deletions and the index.
end

return History
