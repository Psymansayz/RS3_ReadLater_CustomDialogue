id = { VarPlayer = {}, Font = setmetatable({ NOTOSANS_16 = 116, CINZEL_13PT_BOLD = 113, CINZEL_15PT_BOLD = 115 }, { __index = function() return -1 end }) }
config = { Font = { FromID = function() return { baseline = 0 } end } }
-- History saved as one entry per conversation and book plus an index: only what changed is written.
local store, writes, deletes = {}, {}, {}
local function copy(v)
    if type(v) ~= "table" then return v end
    local r = {} for k, x in pairs(v) do r[k] = copy(x) end return r
end
PersistentDB = {
    GetStructuredData = function(_, k) return copy(store[k]) end,
    SetStructuredData = function(_, k, v) store[k] = copy(v) writes[#writes + 1] = k end,
    Delete = function(_, k) store[k] = nil deletes[#deletes + 1] = k return true end,
}
local function reset() writes, deletes = {}, {} end
local function count() local n = 0 for _ in pairs(store) do n = n + 1 end return n end

-- Two conversations and a book, saved: an entry each, and the index listing them.
local H = require("src/data/history")
H.load("Zez")
local function flush() H.save(function() return false end) end -- (as at shutdown: everything written)
-- The plugin started again (the lobby or a world hop, the only way the character changes): the history module
-- loaded afresh, for a character.
local function restart(name)
    package.loaded["src/data/history"] = nil
    H = require("src/data/history")
    H.load(name)
end
assert(#H.conversations == 0 and #H.books == 0, "nothing saved yet")
H.addLine({ role = "npc", speaker = "Hans", text = "Hi." }, true)
H.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
H.setBookPage("Diary", 1, { { text = "Day one." } })
flush()
restart("Zez")
assert(#H.conversations == 2 and #H.books == 1, "saved and loaded")
assert(store["history:Zez:c:1"].title == "Hans" and store["history:Zez:c:2"].title == "Bob", "a conversation per entry")
assert(store["history:Zez:b:3"].title == "Diary", "a book per entry")
assert(store["history:Zez"].conversations[2] == 2 and store["history:Zez"].books[1] == 3, "index lists them")

-- A new line in a conversation: only that conversation is written.
reset()
H.appendTo(H.conversations[1], { role = "npc", speaker = "Hans", text = "Bye." })
flush()
assert(#writes == 1 and writes[1] == "history:Zez:c:1", "only its own entry: " .. table.concat(writes, ","))
assert(#store["history:Zez:c:1"].lines == 2, "with the new line")

-- A new conversation: it and the index.
reset()
local new = H.addLine({ role = "npc", speaker = "Cook", text = "Help!" }, true)
flush()
table.sort(writes)
assert(#writes == 2 and writes[1] == "history:Zez" and writes[2] == "history:Zez:c:4", "new one + index: " .. table.concat(writes, ","))

-- A choice picked: its conversation again.
reset()
H.addLine({ role = "options", speaker = "", text = "?", options = { "a", "b" } }, false)
flush()
reset()
local choice = new.lines[2]
choice.chosen = 1
H.lineChanged(choice)
flush()
assert(#writes == 1 and writes[1] == "history:Zez:c:4", "touched: its conversation")

-- Deleting one: its entry goes, and the index.
reset()
H.removeConversation(H.conversations[2])
flush()
assert(#deletes == 1 and deletes[1] == "history:Zez:c:2" and #writes == 1 and writes[1] == "history:Zez", "deleted")
assert(store["history:Zez:c:2"] == nil, "gone from the store")

-- Reading a book's page again at the top: only the book.
reset()
H.setBookPage("Diary", 2, { { text = "Day two." } })
flush()
assert(#writes == 1 and writes[1] == "history:Zez:b:3", "the book alone (already first): " .. table.concat(writes, ","))

-- Nothing changed: nothing written.
reset()
flush()
assert(#writes == 0, "nothing to save")

-- An older book's page read again unchanged: moved to the top, nothing written.
H.setBookPage("Letter", 1, { { text = "Dear all." } })
flush()
reset()
H.setBookPage("Diary", 2, { { text = "Day two." } })
flush()
assert(H.books[1].title == "Diary", "moved to the top")
assert(#writes == 0, "a move alone isn't written: " .. table.concat(writes, ","))

-- A changed line no longer in the history: nothing written.
reset()
H.lineChanged({ role = "options", options = { "a" }, chosen = 1 })
flush()
assert(#writes == 0, "a line not stored: nothing to save")

-- Reload: the same history, in order.
restart("Zez")
assert(#H.conversations == 2 and H.conversations[1].title == "Hans" and H.conversations[2].title == "Cook", "reloaded in order")
assert(H.conversations[2].lines[2].chosen == 1 and #H.books[2].pages == 2, "with its changes")
-- The move to the top wasn't written, so the books come back in the order last saved.
assert(H.books[1].title == "Letter" and H.books[2].title == "Diary", "the saved order")

-- Past 200 conversations, the oldest go when pruned (as main.lua does), and their entries with them.
for i = 1, 205 do H.addLine({ role = "npc", speaker = "N" .. i, text = "x" }, true) end
H.prune(200, function() return false end)
flush()
assert(#H.conversations == 200 and H.conversations[200].title == "N205", "200 kept")
local entries = 0
for k in pairs(store) do if k:find("^history:Zez:c:") then entries = entries + 1 end end
assert(entries == 200, "200 conversation entries stored: " .. entries)
-- Books: 200.
for i = 1, 210 do H.setBookPage("Book" .. i, 1, { { text = "p" } }) end
flush()
assert(#H.books == 200 and H.books[1].title == "Book210", "200 books kept")
local books = 0
for k in pairs(store) do if k:find("^history:Zez:b:") then books = books + 1 end end
assert(books == 200, "200 book entries stored: " .. books)

-- Clearing deletes every entry; another character's are untouched.
restart("Other")
H.addLine({ role = "npc", speaker = "Z", text = "z" }, true)
flush()
restart("Zez")
H.clearDialogue(function() return false end)
H.clearBooks()
flush()
for k in pairs(store) do assert(not k:find("^history:Zez:"), "left behind: " .. k) end
assert(store["history:Other:c:1"] ~= nil, "the other character's kept")

-- Clearing keeps a conversation still going: it stays, keeps its lines and goes on receiving new ones.
restart("Keep")
local old = H.addLine({ role = "npc", speaker = "A", text = "Old." }, true)
local going = H.addLine({ role = "npc", speaker = "B", text = "Going." }, true)
H.clearDialogue(function(conversation) return conversation == going end)
assert(#H.conversations == 1 and H.conversations[1] == going and H.currentConversation() == going, "the going one kept")
assert(H.addLine({ role = "npc", speaker = "B", text = "Still." }, false) == going and #going.lines == 2, "still receiving")
flush()
local stored = 0
for k in pairs(store) do if k:find("^history:Keep:c:") then stored = stored + 1 end end
assert(stored == 1 and old.lines[1].text == "Old.", "only the going one still stored: " .. stored)

-- The newest book, read again unchanged once its source is known: the source it takes is saved.
restart("Src")
H.setBookPage("Map", 1, { { text = "North." } })
flush()
reset()
local changed, key = H.setBookPage("Map", 1, { { text = "North." } }, nil, "obj:42")
assert(changed and key == "Mapobj:42", "the source taken counts as a change")
flush()
assert(#writes > 0, "written")
restart("Src")
assert(#H.books == 1 and H.books[1].openedFrom == "obj:42", "the source kept after loading")
assert(not H.setBookPage("Map", 1, { { text = "North." } }, nil, "obj:42"), "then unchanged")

-- A conversation is written only once it has ended; a book once per read of its window (both pages of a spread in one
-- save).
restart("Ends")
local talk = H.addLine({ role = "npc", speaker = "Hans", text = "Hi." }, true)
reset()
local talking = true
local function going(conversation) return talking and conversation == talk end
H.save(going)
assert(#writes == 0, "nothing written while it goes on: " .. table.concat(writes, ","))
H.addLine({ role = "npc", speaker = "Hans", text = "More." }, false)
H.setBookPage("Ledger", 1, { { text = "Sums." } })
H.setBookPage("Ledger", 2, { { text = "More sums." } })
assert(#writes == 0, "the pages only marked: " .. table.concat(writes, ","))
H.saveBooksAndIndex()
assert(#writes == 2 and store["history:Ends:c:1"] == nil, "the book written once, with its index: "
    .. table.concat(writes, ","))
assert(#store["history:Ends:b:2"].pages == 2, "both pages in it")
talking = false
H.save(going)
assert(#store["history:Ends:c:1"].lines == 2, "written whole once ended")
-- None kept: a conversation pruned as it ends is never written, and costs nothing to delete.
restart("None")
local brief = H.addLine({ role = "npc", speaker = "Ann", text = "Bye." }, true)
reset()
H.prune(0, function() return false end)
H.save(going)
assert(#writes == 0 and #deletes == 0, "nothing written or deleted: " .. table.concat(writes, ",") .. "/"
    .. table.concat(deletes, ","))
assert(#H.conversations == 0 and brief.lines[1].text == "Bye.", "pruned")

-- Pruning deletes ended conversations from the oldest, stepping over one still going on wherever it is. The ones going
-- on count towards the number kept, and an ended one is deleted whether or not it was saved.
restart("Prune")
local a = H.addLine({ role = "npc", speaker = "A", text = "a" }, true)
local scene = H.addLine({ role = "npc", speaker = "S", text = "s" }, false, true)
local b = H.addLine({ role = "npc", speaker = "B", text = "b" }, true)
local c = H.addLine({ role = "npc", speaker = "C", text = "c" }, true)
local function goingOn(conversation) return conversation == scene or conversation == c end
H.save(goingOn)
assert(H.prune(3, goingOn), "one deleted")
assert(#H.conversations == 3 and H.conversations[1] == scene and H.conversations[2] == b, "the oldest ended one went")
assert(H.prune(1, goingOn) and #H.conversations == 2, "every ended one deleted, the two going on kept")
assert(H.conversations[1] == scene and H.conversations[2] == c, "only the ones going on left")
-- Saving off: an ended conversation that was never written is deleted too.
H.setSessionOnly(true)
local unsaved = H.addLine({ role = "npc", speaker = "D", text = "d" }, true)
flush()
assert(H.prune(2, function(conversation) return conversation == unsaved end), "deleted unsaved")
assert(#H.conversations == 2 and H.conversations[1] == c and H.conversations[2] == unsaved, "the oldest ended went")
H.setSessionOnly(false)

-- This session's dialogue only: turning it on deletes every saved conversation and drops the ones from before this
-- session; this session's stay, none are written while it is on, and turned off they are saved again. Books as usual.
restart("Sess")
H.addLine({ role = "npc", speaker = "Old", text = "Saved." }, true)
flush()
restart("Sess")
local earlier = H.addLine({ role = "npc", speaker = "Earlier", text = "Saved this session." }, true)
flush()
local oldID = H.conversations[1].id
reset()
H.setSessionOnly(true)
flush() -- (as main.lua saves straight after)
assert(#H.conversations == 1 and H.conversations[1] == earlier, "only this session's kept")
assert(store["history:Sess:c:" .. oldID] == nil and store["history:Sess:c:" .. earlier.id] == nil, "both deleted")
assert(#store["history:Sess"].conversations == 0, "the index lists none")
reset()
local mine = H.addLine({ role = "npc", speaker = "New", text = "This session." }, true)
H.setBookPage("Almanac", 1, { { text = "Tides." } })
flush()
table.sort(writes)
assert(#writes == 2 and writes[1] == "history:Sess" and writes[2]:find(":b:"), "only the book and the index: "
    .. table.concat(writes, ","))
-- Started again with it on: nothing to load, and no read beyond the index and the book.
local values = require("src/data/settings").values
values.sessionOnlyDialogue = true
restart("Sess")
assert(H.sessionOnly and #H.conversations == 0 and #H.books == 1, "no saved dialogue")
-- Turned off: nothing loaded, and this session's conversations are saved as they end.
mine = H.addLine({ role = "npc", speaker = "New", text = "This session." }, true)
H.setSessionOnly(false)
assert(#H.conversations == 1 and H.conversations[1] == mine, "nothing loaded")
flush()
assert(#store["history:Sess"].conversations == 1 and store["history:Sess:c:" .. mine.id] ~= nil, "now saved")
values.sessionOnlyDialogue = nil

package.loaded["src/data/settings"] = nil
store["settings:x"] = nil
local S = require("src/data/settings")
S.load("x")
assert(S.values.conversationsKept == 200, "default 200")
store["settings:x"] = { textSize = 22, nameSize = 15 }
S.load("x")
assert(S.values.nameSize == 15 and S.values.textSize == 22, "saved sizes kept")
-- A line named after it was added (a pair box's heads showing after its text): its conversation titled then.
local unnamed = { role = "npc", speaker = "", text = "Yes!" }
local paired = H.addLine(unnamed, true)
assert(paired.title == nil, "no name yet: no title")
unnamed.speaker = "Snotgut and Scrambles"
H.lineChanged(unnamed)
assert(paired.title == "Snotgut and Scrambles", "titled once named: " .. tostring(paired.title))
-- A saved size the font doesn't come in (Cinzel has 13 and 15, not 14): the nearest one it has, at load.
store["settings:x"] = { nameSize = 14 }
S.load("x")
assert(S.values.nameSize == 13 or S.values.nameSize == 15, "snapped to a size the font has: " .. S.values.nameSize)
print("ok", count())
