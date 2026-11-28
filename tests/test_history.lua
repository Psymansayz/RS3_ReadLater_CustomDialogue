id = { VarPlayer = {} } -- (no player variables known)
PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end,
    Delete = function() end }
local H = require("src/data/history")
H.load("x")
H.addLine({ role = "npc", speaker = "Bob", text = "One" }, true)
H.addLine({ role = "npc", speaker = "Ann", text = "Two" }, true)
H.removeConversation(H.conversations[2])       -- delete the conversation in progress
H.addLine({ role = "npc", speaker = "Ann", text = "Three" }, false)
assert(#H.conversations == 2 and #H.conversations[1].lines == 1 and H.conversations[2].lines[1].text == "Three")
print("ok")

-- A book saved under the item's name moved under the window's own title (History.retitleBook): renamed when there's
-- no such book, else its pages that one lacks added to it and it deleted.
H.clearBooks()
H.setBookPage("Captain's journal", 1, { { text = "Index." } }, true, "obj:9")
local key = H.retitleBook("Captain's journal", "Captain's Journal", "obj:9")
assert(#H.books == 1 and H.books[1].title == "Captain's Journal", "renamed")
assert(key == H.bookKey(H.books[1]), "the renamed book's key, for the reader to follow")
H.setBookPage("Captain's journal", 1, { { text = "Index." } }, true, "obj:9")
H.setBookPage("Captain's journal", 9, { { text = "Ninth." } }, true, "obj:9")
H.setBookPage("Captain's Journal", 2, { { text = "Second." } }, true, "obj:9")
key = H.retitleBook("Captain's journal", "Captain's Journal", "obj:9")
assert(#H.books == 1 and H.books[1].title == "Captain's Journal", "merged into one: " .. #H.books)
assert(key == H.bookKey(H.books[1]), "the book merged into")
local numbers = {}
for _, page in ipairs(H.books[1].pages) do numbers[#numbers + 1] = page.number end
assert(table.concat(numbers, ",") == "1,2,9", "its pages and the ones it lacked: " .. table.concat(numbers, ","))
-- A part title moves the pages into that part of the book's own title, renamed or merged.
H.clearBooks()
H.setBookPage("Dusty journal", 1, { { text = "Two." } }, false, "obj:5")
key = H.retitleBook("Dusty journal", "Old Notes (Part 2)", "obj:5")
local book = H.books[1]
assert(#H.books == 1 and book.title == "Old Notes" and book.openedFrom == nil and book.pages[1].part == 2, "renamed part")
assert(key == H.bookKey(book) and book.partFormat:format(2) == "Old Notes (Part 2)", "part format kept")
H.setBookPage("Old Notes (Part 1)", 1, { { text = "One." } }, false, "obj:4")
H.setBookPage("Dusty journal", 1, { { text = "Three." } }, false, "obj:6")
key = H.retitleBook("Dusty journal", "Old Notes (Part 3)", "obj:6")
assert(#H.books == 1 and key == H.bookKey(H.books[1]), "merged part: " .. #H.books)
local parts = {}
for _, page in ipairs(H.books[1].pages) do parts[#parts + 1] = page.part end
assert(table.concat(parts, ",") == "1,2,3", "each part in order: " .. table.concat(parts, ","))
-- An item named as the parts book's own title is saved apart from it, then moved into its part, keeping the others.
H.setBookPage("Old Notes", 1, { { text = "Four." } }, false, "obj:7")
assert(#H.books == 2, "not saved into the parts book: " .. #H.books)
key = H.retitleBook("Old Notes", "Old Notes (Part 4)", "obj:7")
parts = {}
for _, page in ipairs(H.books[1].pages) do parts[#parts + 1] = page.part end
assert(#H.books == 1 and key == H.bookKey(H.books[1]) and table.concat(parts, ",") == "1,2,3,4",
    "merged as part 4: " .. #H.books .. " " .. table.concat(parts, ","))
-- A book saved under a part title (the item's name) is found as it was saved, under the book's own title: its only
-- part is renamed, and one part of several moves out on its own, leaving the others.
H.clearBooks()
H.setBookPage("Faded Notes (Part 2)", 1, { { text = "Two." } }, false, "obj:5")
key = H.retitleBook("Faded Notes (Part 2)", "The Faded Notes", "obj:5")
book = H.books[1]
assert(#H.books == 1 and book.title == "The Faded Notes" and book.openedFrom == "obj:5", "the only part renamed")
assert(key == H.bookKey(book) and book.partFormat == nil and book.pages[1].part == nil, "no longer in parts")
assert(not H.setBookPage("The Faded Notes", 1, { { text = "Two." } }, false, "obj:5") and #H.books == 1,
    "its page saved again under the new title changes nothing")
H.clearBooks()
H.setBookPage("Faded Notes (Part 1)", 1, { { text = "One." } }, false, "obj:4")
H.setBookPage("Faded Notes (Part 2)", 1, { { text = "Two." } }, false, "obj:5")
key = H.retitleBook("Faded Notes (Part 2)", "The Faded Notes", "obj:5")
assert(#H.books == 2 and key == "The Faded Notes\1obj:5", "the part moved to a book of its own: " .. #H.books)
for _, kept in ipairs(H.books) do
    assert(#kept.pages == 1 and kept.pages[1].part == (kept.title == "Faded Notes" and 1 or nil),
        "one page each, the other part left in its book: " .. kept.title)
end
assert(H.retitleBook("Faded Notes (Part 7)", "Elsewhere", "obj:9") == nil and #H.books == 2, "an unsaved part: nothing")
print("ok")

-- Pages without numbers (nil): each new text added after the book's pages, the same text seen again adding
-- nothing; a numbered page still replaces the page of its number.
H.clearBooks()
local function pageList()
    local t = {}
    for _, page in ipairs(H.books[1].pages) do t[#t + 1] = page.number .. "=" .. page.paragraphs[1].text end
    return table.concat(t, ", ")
end
assert(H.setBookPage("Scroll", nil, { { text = "First." } }), "the first view saved")
H.setBookPage("Scroll", nil, { { text = "Second." } })
assert(pageList() == "1=First., 2=Second.", "two views, two pages: " .. pageList())
assert(not H.setBookPage("Scroll", nil, { { text = "First." } }), "seen again: nothing changed")
assert(pageList() == "1=First., 2=Second.", "nothing added: " .. pageList())
H.setBookPage("Scroll", 2, { { text = "Second, revised." } })
assert(pageList() == "1=First., 2=Second, revised.", "a numbered page replaces: " .. pageList())
H.setBookPage("Scroll", nil, { { text = "Third." } })
assert(pageList() == "1=First., 2=Second, revised., 3=Third.", "after the last: " .. pageList())
print("ok")
