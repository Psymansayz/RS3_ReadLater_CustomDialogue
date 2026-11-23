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
H.retitleBook("Captain's journal", "Captain's Journal", "obj:9")
assert(#H.books == 1 and H.books[1].title == "Captain's Journal", "renamed")
H.setBookPage("Captain's journal", 1, { { text = "Index." } }, true, "obj:9")
H.setBookPage("Captain's journal", 9, { { text = "Ninth." } }, true, "obj:9")
H.setBookPage("Captain's Journal", 2, { { text = "Second." } }, true, "obj:9")
H.retitleBook("Captain's journal", "Captain's Journal", "obj:9")
assert(#H.books == 1 and H.books[1].title == "Captain's Journal", "merged into one: " .. #H.books)
local numbers = {}
for _, page in ipairs(H.books[1].pages) do numbers[#numbers + 1] = page.number end
assert(table.concat(numbers, ",") == "1,2,9", "its pages and the ones it lacked: " .. table.concat(numbers, ","))
print("ok")
