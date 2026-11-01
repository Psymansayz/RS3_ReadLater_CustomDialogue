-- Captured dialogue and books for the logged-in character, saved in PersistentDB.
--
-- conversations: oldest first, each { id, title, startedAt, lines = { line... } }
--   line: { role = "npc" | "player" | "narration" | "choice", speaker, text, options, time }
-- books: most recently read first, each { id, title, source, updatedAt, pages = { { number, paragraphs, more }... } }
--   (source: what it was opened from, "obj:<id>" / "loc:<id>", nil if not known: books of the same title
--   from different things are kept apart)
--   (more: the book went on past that page when it was read, its next page arrow showing; nil if unknown)
--   paragraph: { text, heading }
--
-- Saved as one entry per conversation and per book, plus an index listing them in order, so a save
-- writes only what changed: a new line rewrites its own conversation, not the whole history.
--   "history:<name>"          { version = 2, conversations = { id... }, books = { id... }, chatIcon }
--   "history:<name>:c:<id>"   a conversation
--   "history:<name>:b:<id>"   a book
-- Before version 2 the whole history was one entry under "history:<name>"; it is split up on load.

local History = {}

local KEY_PREFIX = "history:"
local VERSION = 2
local SAVE_DELAY = 3.0
local MAX_CONVERSATIONS = 200
local MAX_LINES_PER_CONVERSATION = 300
local MAX_BOOKS = 200

History.MAX_CONVERSATIONS = MAX_CONVERSATIONS

History.conversations = {}
History.books = {}

local key = nil       -- the index's key, for the loaded character
local nextID = 1      -- small whole numbers: PersistentDB keeps numbers as 32-bit floats
local changed = {}    -- conversation or book -> true: to be written
local removed = {}    -- entry key -> true: to be deleted
local indexChanged = false
local dirty = false
local current = nil -- the conversation new lines go to (not always the newest: see addLine)
local sinceChange = 0

-- Workaround: the game's Lua has no os library, so in game lines and books have no time (nil); the
-- offline tests have one, and set os to nil where timing matters.
local function now()
    return os ~= nil and os.time() or nil
end

local function markDirty()
    dirty = true
    sinceChange = 0
end

local function conversationKey(id) return key .. ":c:" .. id end
local function bookKey(id) return key .. ":b:" .. id end

-- A conversation or book whose contents changed: written on the next save.
local function changedEntry(entry)
    if entry.id == nil then
        entry.id = nextID
        nextID = nextID + 1
        indexChanged = true -- a new one: the index lists it
    end
    changed[entry] = true
    markDirty()
end

-- The list (or its order) changed: the index is written on the next save.
local function changedIndex()
    indexChanged = true
    markDirty()
end

local function forget(entry, entryKey)
    changed[entry] = nil
    if entry.id ~= nil then removed[entryKey(entry.id)] = true end
    changedIndex()
end

local function forgetConversation(conversation) forget(conversation, conversationKey) end
local function forgetBook(book) forget(book, bookKey) end

local function get(entryKey)
    local ok, value = pcall(function() return PersistentDB:GetStructuredData(entryKey) end)
    return ok and type(value) == "table" and value or nil
end

-- The entries an index lists, in its order (any missing ones skipped).
local function loadList(ids, entryKey)
    local list = {}
    for _, id in ipairs(type(ids) == "table" and ids or {}) do
        id = math.tointeger(id) or math.floor(tonumber(id) or 0)
        local entry = id > 0 and get(entryKey(id)) or nil
        if entry ~= nil then
            entry.id = id
            list[#list + 1] = entry
            if id >= nextID then nextID = id + 1 end
        end
    end
    return list
end

function History.load(characterName)
    History.flush()
    current = nil
    changed, removed, indexChanged, dirty, nextID = {}, {}, false, false, 1
    key = KEY_PREFIX .. (characterName ~= "" and characterName or "_")
    local stored = get(key)
    History.chatIcon = stored ~= nil and stored.chatIcon == true
    if stored ~= nil and stored.version == VERSION then
        History.conversations = loadList(stored.conversations, conversationKey)
        History.books = loadList(stored.books, bookKey)
        return
    end
    -- Migration: saved before version 2 (all in one entry), or nothing saved yet: split up and saved now.
    History.conversations = stored ~= nil and type(stored.conversations) == "table" and stored.conversations or {}
    History.books = stored ~= nil and type(stored.books) == "table" and stored.books or {}
    while #History.conversations > MAX_CONVERSATIONS do table.remove(History.conversations, 1) end
    while #History.books > MAX_BOOKS do table.remove(History.books) end
    if stored == nil then return end
    for _, conversation in ipairs(History.conversations) do changedEntry(conversation) end
    for _, book in ipairs(History.books) do changedEntry(book) end
    changedIndex()
    History.save()
end

-- This character's typed chat carries an icon (so its icon-less public lines are scripted).
History.chatIcon = false

function History.setChatIcon()
    if History.chatIcon then return end
    History.chatIcon = true
    changedIndex()
end

local function ids(list)
    local result = {}
    for index, entry in ipairs(list) do result[index] = entry.id end
    return result
end

-- Writes the conversations and books that changed, then the index if it changed, then deletes
-- the entries no longer listed (so the index never lists one that isn't there).
function History.save()
    dirty = false
    if key == nil then return end
    local failed = nil
    local function write(entryKey, value)
        local ok, err = pcall(function() PersistentDB:SetStructuredData(entryKey, value) end)
        if not ok then failed = failed or err end
    end
    for entry in pairs(changed) do
        local isBook = entry.pages ~= nil
        write((isBook and bookKey or conversationKey)(entry.id), entry)
    end
    changed = {}
    if indexChanged then
        indexChanged = false
        write(key, { version = VERSION, conversations = ids(History.conversations), books = ids(History.books),
            chatIcon = History.chatIcon })
    end
    for entryKey in pairs(removed) do pcall(function() PersistentDB:Delete(entryKey) end) end
    removed = {}
    if failed ~= nil then print("[read_later] could not save history: " .. tostring(failed)) end
end

function History.tick(dt)
    if not dirty then return end
    sinceChange = sinceChange + dt
    if sinceChange >= SAVE_DELAY then History.save() end
end

function History.flush()
    if dirty then History.save() end
end

local function trimConversations()
    while #History.conversations > MAX_CONVERSATIONS do
        local oldest = table.remove(History.conversations, 1)
        if oldest == current then current = nil end
        forgetConversation(oldest)
    end
end

-- Adds a dialogue line. startNew begins a new conversation (the dialogue had been closed for a while).
-- separate: the line is a panel of its own (a game message interrupting a conversation) and the
-- conversation in progress keeps receiving the lines after it.
function History.addLine(line, startNew, separate)
    line.time = now()
    local conversation = current
    if startNew or separate or conversation == nil then
        conversation = { startedAt = line.time, lines = {} }
        History.conversations[#History.conversations + 1] = conversation
        if not separate then current = conversation end
        trimConversations()
    end
    if conversation.title == nil and line.role == "npc" and line.speaker ~= "" then
        conversation.title = line.speaker
    end
    conversation.lines[#conversation.lines + 1] = line
    while #conversation.lines > MAX_LINES_PER_CONVERSATION do table.remove(conversation.lines, 1) end
    changedEntry(conversation)
    return conversation
end

-- Adds a line to a given saved conversation (chatbox dialogue grouped into its own panel). Returns
-- the conversation, or nil if it is gone (deleted or cleared).
function History.appendTo(conversation, line)
    local found = false
    for _, entry in ipairs(History.conversations) do
        if entry == conversation then found = true break end
    end
    if not found then return nil end
    line.time = now()
    if conversation.title == nil and line.role == "npc" and line.speaker ~= "" then
        conversation.title = line.speaker
    end
    conversation.lines[#conversation.lines + 1] = line
    while #conversation.lines > MAX_LINES_PER_CONVERSATION do table.remove(conversation.lines, 1) end
    changedEntry(conversation)
    return conversation
end

local function samePage(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i].text ~= b[i].text or (a[i].heading == true) ~= (b[i].heading == true) then return false end
    end
    return true
end

-- A book's key, telling it from others of the same title: its title, and what it came from if known.
function History.bookKey(book)
    if book.source == nil then return book.title end
    return book.title .. "\1" .. book.source
end

-- Stores one page of a book, keyed by title, source and page number (more, source: see books above).
-- A book of that title saved before its source was known takes this source. Returns true if anything
-- changed, and the book's key.
function History.setBookPage(title, number, paragraphs, more, source)
    local index, unsourced = nil, nil
    for i, book in ipairs(History.books) do
        if book.title == title then
            if book.source == source then index = i break end
            if book.source == nil and unsourced == nil then unsourced = i end
        end
    end
    if index == nil and unsourced ~= nil and source ~= nil then
        index = unsourced
        History.books[index].source = source
    end
    local book = index and History.books[index] or { title = title, source = source, pages = {} }
    local key = History.bookKey(book)

    local page = nil
    for _, existing in ipairs(book.pages) do
        if existing.number == number then page = existing break end
    end
    local unchanged = page ~= nil and samePage(page.paragraphs, paragraphs) and page.more == more
    if unchanged and index == 1 then return false, key end

    if page == nil then
        book.pages[#book.pages + 1] = { number = number, paragraphs = paragraphs, more = more }
        table.sort(book.pages, function(a, b) return a.number < b.number end)
    else
        page.paragraphs, page.more = paragraphs, more
    end
    book.updatedAt = now()
    if index ~= 1 then
        if index ~= nil then table.remove(History.books, index) end
        table.insert(History.books, 1, book)
        changedIndex() -- moved to the top
    end
    while #History.books > MAX_BOOKS do forgetBook(table.remove(History.books)) end
    changedEntry(book)
    return true, key
end

-- A stored line was changed in place (a choice got its chosen option): its conversation is saved
-- again (the one in progress if the line isn't found).
function History.touch(line)
    for index = #History.conversations, 1, -1 do
        local conversation = History.conversations[index]
        for _, entry in ipairs(conversation.lines) do
            if entry == line then
                changedEntry(conversation)
                return
            end
        end
    end
    if current ~= nil then changedEntry(current) end
end

function History.removeConversation(conversation)
    for index, entry in ipairs(History.conversations) do
        if entry == conversation then
            if entry == current then current = nil end
            table.remove(History.conversations, index)
            forgetConversation(entry)
            return
        end
    end
end

-- Deletes the oldest finished conversations past the newest `keep` finished ones (0: every
-- finished one). isGoing(conversation): it hasn't finished yet (kept, and not counted). Returns
-- true if any were deleted.
function History.prune(keep, isGoing)
    local finished, any = 0, false
    for index = #History.conversations, 1, -1 do
        local conversation = History.conversations[index]
        if not isGoing(conversation) then
            finished = finished + 1
            if finished > keep then
                if conversation == current then current = nil end
                table.remove(History.conversations, index)
                forgetConversation(conversation)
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

function History.clearDialogue()
    current = nil
    for _, conversation in ipairs(History.conversations) do forgetConversation(conversation) end
    History.conversations = {}
    changedIndex()
end

function History.clearBooks()
    for _, book in ipairs(History.books) do forgetBook(book) end
    History.books = {}
    changedIndex()
end

return History
