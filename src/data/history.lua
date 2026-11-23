-- Captured dialogue and books for the logged-in character, saved in PersistentDB.
--
-- conversations: oldest first, each { id, title, lines = { line... } }
--   line: { role = "npc" | "player" | "narration" | "choice", speaker, text, options }
-- books: most recently read first, each { id, title, source, partFormat, pages = { { number, paragraphs, more,
--   part }... } }
--   (a book in parts, "Custodian's log page 2", "Behemoth Notes (Part 3)": one book under the title without the
--   part, its pages in part order, each page's part kept (part), and partFormat the title a part has, with
--   "%d" for its number; nil for a book in one part)
--   (source: what it was opened from, "obj:<id>" / "loc:<id>", nil if not known: books of the same title
--   from different things are kept apart)
--   (more: the book went on past that page when it was read, its next page arrow showing; nil if unknown)
--   paragraph: { text, heading, markup } (text: "\n" where the game broke the line; markup: the same with the
--   game's colours, nil without any)
-- (No times: the game's Lua has no clock a plugin can read. GitHub issue #4.)
--
-- Saved as one entry per conversation and per book, plus an index listing them in order, so a save
-- writes only what changed: a new line rewrites its own conversation, not the whole history.
--   "history:<name>"          { conversations = { id... }, books = { id... }, chatIcon }
--   "history:<name>:c:<id>"   a conversation
--   "history:<name>:b:<id>"   a book

local Settings = require("src/data/settings")

local DelayedSave = require("src/data/delayed_save")
local History = {}

local KEY_PREFIX = "history:"
local SAVE_DELAY = 3.0
local MAX_LINES_PER_CONVERSATION = 500 -- (longer only by looping a dialogue on purpose)
local MAX_BOOKS = 200

History.conversations = {}
History.books = {}

local indexKey = nil  -- the index's entry key, for the loaded character
local nextID = 1      -- small whole numbers: PersistentDB keeps numbers as 32-bit floats
local changed = {}    -- conversation or book -> true: to be written
local removed = {}    -- entry key -> true: to be deleted
local indexChanged = false
local current = nil -- the conversation new lines go to (not always the newest: see addLine)
local saver = nil -- (DelayedSave: made once save is defined below)

local function conversationEntryKey(entryID) return indexKey .. ":c:" .. entryID end
local function bookEntryKey(entryID) return indexKey .. ":b:" .. entryID end

-- How many times each conversation or book has changed this session (not saved): what's drawn of it is only made
-- again when this moves (the Dialogue tab keeps the panels of conversations that didn't change).
local revisions = setmetatable({}, { __mode = "k" })
function History.revision(entry)
    return revisions[entry] or 0
end

-- A conversation or book whose contents changed: written on the next save.
local function changedEntry(entry)
    revisions[entry] = (revisions[entry] or 0) + 1
    if entry.id == nil then
        entry.id = nextID
        nextID = nextID + 1
        indexChanged = true -- a new one: the index lists it
    end
    changed[entry] = true
    saver.mark()
end

-- The list (or its order) changed: the index is written on the next save.
local function changedIndex()
    indexChanged = true
    saver.mark()
end

local function forget(entry, entryKey)
    changed[entry] = nil
    removed[entryKey(entry.id)] = true
    changedIndex()
end

local function forgetConversation(conversation) forget(conversation, conversationEntryKey) end
local function forgetBook(book) forget(book, bookEntryKey) end

-- The conversation at index taken out of the history, its entry deleted on the next save.
local function dropConversation(index)
    local conversation = table.remove(History.conversations, index)
    if conversation == current then current = nil end
    forgetConversation(conversation)
end

local function get(entryKey)
    local ok, value = pcall(function() return PersistentDB:GetStructuredData(entryKey) end)
    return ok and value or nil
end

-- The entries an index lists, in its order (any missing ones skipped: a save cut short).
local function loadList(entryIDs, entryKey)
    local list = {}
    for _, entryID in ipairs(entryIDs) do
        local entry = get(entryKey(entryID))
        if entry ~= nil then
            entry.id = entryID
            list[#list + 1] = entry
            if entryID >= nextID then nextID = entryID + 1 end
        end
    end
    return list
end

function History.load(characterName)
    indexKey = KEY_PREFIX .. characterName
    local stored = get(indexKey)
    if stored == nil then
        History.conversations, History.books, History.chatIcon = {}, {}, false
        return
    end
    History.chatIcon = stored.chatIcon == true
    History.conversations = loadList(stored.conversations, conversationEntryKey)
    History.books = loadList(stored.books, bookEntryKey)
end

-- This character's typed chat carries an icon (so its icon-less public lines are scripted).
History.chatIcon = false

function History.setChatIcon()
    if History.chatIcon then return end
    History.chatIcon = true
    changedIndex()
end

-- Forgotten ("Restore default settings"): found again from the chat input or the next typed line.
function History.clearChatIcon()
    if not History.chatIcon then return end
    History.chatIcon = false
    changedIndex()
end

local function ids(list)
    local result = {}
    for index, entry in ipairs(list) do result[index] = entry.id end
    return result
end

-- Writes the conversations and books that changed, then the index if it changed, then deletes
-- the entries no longer listed (so the index never lists one that isn't there).
local function save()
    if indexKey == nil then return end
    local failed = nil
    local function store(action)
        local ok, err = pcall(action)
        if not ok then failed = failed or err end
    end
    for entry in pairs(changed) do
        local entryKey = (entry.pages ~= nil and bookEntryKey or conversationEntryKey)(entry.id)
        store(function() PersistentDB:SetStructuredData(entryKey, entry) end)
    end
    changed = {}
    if indexChanged then
        indexChanged = false
        local index = { conversations = ids(History.conversations), books = ids(History.books),
            chatIcon = History.chatIcon }
        store(function() PersistentDB:SetStructuredData(indexKey, index) end)
    end
    for entryKey in pairs(removed) do store(function() PersistentDB:Delete(entryKey) end) end
    removed = {}
    if failed ~= nil then print("[read_later] could not save history: " .. tostring(failed)) end
end

saver = DelayedSave.new("history save", save, SAVE_DELAY)
History.flush = saver.flush

-- A conversation takes its title from the first named NPC.
local function nameAfter(conversation, line)
    if conversation.title == nil and line.role == "npc" and line.speaker ~= "" then
        conversation.title = line.speaker
    end
end

-- A line added to the end of a conversation, the oldest dropped past MAX_LINES_PER_CONVERSATION.
local function appendLine(conversation, line)
    nameAfter(conversation, line)
    local lines = conversation.lines
    lines[#lines + 1] = line
    if #lines > MAX_LINES_PER_CONVERSATION then table.remove(lines, 1) end
    changedEntry(conversation)
end

-- Adds a dialogue line. startNew begins a new conversation (the dialogue had been closed for a while).
-- separate: the line is a panel of its own (a game message interrupting a conversation) and the
-- conversation in progress keeps receiving the lines after it.
function History.addLine(line, startNew, separate)
    local conversation = current
    if startNew or separate or conversation == nil then
        conversation = { lines = {} }
        History.conversations[#History.conversations + 1] = conversation
        if not separate then current = conversation end
        if #History.conversations > Settings.KEEP_MAX then dropConversation(1) end
    end
    appendLine(conversation, line)
    return conversation
end

-- Where `entry` is in `list`, or nil.
local function indexOf(list, entry)
    for index, listed in ipairs(list) do
        if listed == entry then return index end
    end
    return nil
end

-- Adds a line to a given saved conversation (chatbox dialogue grouped into its own panel). Returns
-- the conversation, or nil if it is gone (deleted or cleared).
function History.appendTo(conversation, line)
    if indexOf(History.conversations, conversation) == nil then return nil end
    appendLine(conversation, line)
    return conversation
end

local function samePage(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i].text ~= b[i].text or a[i].markup ~= b[i].markup or (a[i].heading == true) ~= (b[i].heading == true) then
            return false
        end
    end
    return true
end

-- A book's key, telling it from others of the same title: its title, and what it came from if known.
function History.bookKey(book)
    if book.source == nil then return book.title end
    return book.title .. "\1" .. book.source
end

-- A book title naming one part of a book ("Custodian's log page 2", "Behemoth Notes (Part 3)", any case):
-- the title without it, the part's number, and the title as a format with "%d" for the number (for parts not
-- read yet). Not a part: nil.
local PART_PATTERNS = {
    "^(.-)%s*%(%s*part%s+()(%d+)()%s*%)$", -- "... (Part 3)"
    "^(.-)%s*%(%s*page%s+()(%d+)()%s*%)$", -- "... (Page 3)"
    "^(.-)[%s,:%-]+part%s+()(%d+)()$",     -- "... part 3", "..., part 3"
    "^(.-)[%s,:%-]+page%s+()(%d+)()$",     -- "... page 3"
}
local function splitPart(title)
    local lower = title:lower()
    for _, pattern in ipairs(PART_PATTERNS) do
        local base, numberStart, number, numberEnd = lower:match(pattern)
        if base ~= nil and base ~= "" then
            local format = title:sub(1, numberStart - 1):gsub("%%", "%%%%") .. "%d"
                .. title:sub(numberEnd):gsub("%%", "%%%%")
            return title:sub(1, #base), math.tointeger(tonumber(number)), format
        end
    end
    return nil
end

local function pageOrder(a, b)
    if (a.part or 0) ~= (b.part or 0) then return (a.part or 0) < (b.part or 0) end
    return a.number < b.number
end

-- Where the book a page of that title and source goes is in History.books (nil for a new one), and whether it's one
-- of that title read before its source was known (which takes this source as the page is saved). title, source: as
-- they'd be saved (bookPlace).
local function findBook(title, source)
    local unsourced = nil
    for i, book in ipairs(History.books) do
        if book.title == title then
            if book.source == source then return i, false end
            if book.source == nil and unsourced == nil then unsourced = i end
        end
    end
    if unsourced ~= nil and source ~= nil then return unsourced, true end
    return nil, false
end

-- The title and source a page is saved under, and its part, partFormat (splitPart): one part of a book is saved in
-- the book under the title without the part (its parts are items of their own, so what each was read from doesn't
-- keep them apart).
local function bookPlace(title, source)
    local base, part, partFormat = splitPart(title)
    if base ~= nil then return base, nil, part, partFormat end
    return title, source, nil, nil
end

-- Stores one page of a book, keyed by title, source and page number (more, source: see books above).
-- A book of that title read before its source was known takes this source. Returns true if anything
-- changed, and the book's key.
function History.setBookPage(title, number, paragraphs, more, source)
    local part, partFormat
    title, source, part, partFormat = bookPlace(title, source)
    local index, adopted = findBook(title, source)
    if adopted then History.books[index].source = source end
    local book = index and History.books[index] or { title = title, source = source, pages = {} }
    local bookID = History.bookKey(book)
    local newFormat = partFormat ~= nil and book.partFormat ~= partFormat
    if partFormat ~= nil then book.partFormat = partFormat end

    local page = nil
    for _, existing in ipairs(book.pages) do
        if existing.number == number and existing.part == part then page = existing break end
    end
    local unchanged = page ~= nil and samePage(page.paragraphs, paragraphs) and page.more == more and not newFormat
    if unchanged and index == 1 and not adopted then return false, bookID end

    if page == nil then
        book.pages[#book.pages + 1] = { number = number, paragraphs = paragraphs, more = more, part = part }
        table.sort(book.pages, pageOrder)
    else
        page.paragraphs, page.more = paragraphs, more
    end
    if index ~= 1 then
        if index ~= nil then table.remove(History.books, index) end
        table.insert(History.books, 1, book)
        changedIndex() -- moved to the top
    end
    if #History.books > MAX_BOOKS then forgetBook(table.remove(History.books)) end
    -- (an unchanged page of an older book only moves it to the top: just the index is written)
    if not unchanged or adopted then changedEntry(book) end
    return true, bookID
end

-- The book saved under oldTitle (and source) moved under newTitle (Documents.onRetitle): renamed, or, if a book of
-- that title and source is saved already, its pages that one doesn't have added to it, and it deleted. (Titles naming
-- a part aren't moved: the book under the stand-in title keeps them.)
function History.retitleBook(oldTitle, newTitle, source)
    if splitPart(oldTitle) ~= nil or splitPart(newTitle) ~= nil then return end
    local fromIndex = findBook(oldTitle, source)
    if fromIndex == nil then return end
    local from = History.books[fromIndex]
    local toIndex, adopted = findBook(newTitle, source)
    if toIndex == nil then
        from.title = newTitle
        changedEntry(from)
        return
    end
    local to = History.books[toIndex]
    if adopted then to.source = source end
    local held = {}
    for _, page in ipairs(to.pages) do held[(page.part or 0) .. ":" .. page.number] = true end
    for _, page in ipairs(from.pages) do
        if not held[(page.part or 0) .. ":" .. page.number] then to.pages[#to.pages + 1] = page end
    end
    table.sort(to.pages, pageOrder)
    changedEntry(to)
    History.removeBook(from)
end

-- A stored line was changed in place (a choice got its chosen option): its conversation is saved
-- again. A line no longer in the history (its conversation deleted) has nothing to save.
-- (looked for from the newest end: it's nearly always one of the last lines of the conversation going on)
local function holds(conversation, line)
    local lines = conversation.lines
    for index = #lines, 1, -1 do
        if lines[index] == line then return true end
    end
    return false
end

-- (from the newest conversation: nearly always the one going on)
function History.touch(line)
    for index = #History.conversations, 1, -1 do
        local conversation = History.conversations[index]
        if holds(conversation, line) then
            nameAfter(conversation, line) -- (a line named after it was added, from its box's heads)
            changedEntry(conversation)
            return
        end
    end
end

function History.removeConversation(conversation)
    local index = indexOf(History.conversations, conversation)
    if index ~= nil then dropConversation(index) end
end

-- Deletes the oldest finished conversations past the newest `keep` finished ones (0: every
-- finished one). isGoing(conversation): it hasn't finished yet (kept, and not counted). Returns
-- true if any were deleted.
function History.prune(keep, isGoing)
    local finished, any = 0, false
    for index = #History.conversations, 1, -1 do
        if not isGoing(History.conversations[index]) then
            finished = finished + 1
            if finished > keep then
                dropConversation(index)
                any = true
            end
        end
    end
    return any
end

-- The conversation new lines go to, if any.
function History.currentConversation()
    return current
end

-- Deletes every conversation but those still going (isGoing(conversation): the dialogue in progress, or the chatbox
-- scene in progress), which keep receiving their lines.
function History.clearDialogue(isGoing)
    for index = #History.conversations, 1, -1 do
        if not isGoing(History.conversations[index]) then dropConversation(index) end
    end
end

-- Deletes one book (the Books tab's "Delete this book").
function History.removeBook(book)
    local index = indexOf(History.books, book)
    if index == nil then return end
    table.remove(History.books, index)
    forgetBook(book)
end

function History.clearBooks()
    for _, book in ipairs(History.books) do forgetBook(book) end
    History.books = {}
    changedIndex()
end

return History
