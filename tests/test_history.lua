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
