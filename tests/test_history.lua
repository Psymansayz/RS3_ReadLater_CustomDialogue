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

-- A page saved under a stand-in title taken back out (History.removePage): its book deleted once empty, a page saved
-- before (other paragraphs) never touched, and a page of a part found under the book's own title.
H.clearBooks()
local first = { { text = "Index." } }
H.setBookPage("Captain's journal", 1, first, true, "obj:9")
assert(H.removePage("Captain's journal", "obj:9", first) and #H.books == 0, "the stand-in book deleted")
H.setBookPage("Captain's journal", 1, { { text = "Read last time." } }, true, "obj:9")
local again = { { text = "Read last time." } }
H.setBookPage("Captain's journal", 2, again, true, "obj:9")
assert(not H.removePage("Captain's journal", "obj:9", { { text = "Read last time." } }), "other paragraphs: not removed")
assert(H.removePage("Captain's journal", "obj:9", again) and #H.books == 1 and #H.books[1].pages == 1,
    "only the page holding them: " .. #H.books[1].pages)
local partPage = { { text = "Part two." } }
H.setBookPage("Old Notes (Part 2)", 1, partPage, false, "obj:5")
assert(H.removePage("Old Notes (Part 2)", "obj:5", partPage) and #H.books == 1, "a part's page, found as it was saved")
assert(not H.removePage("Unread book", nil, partPage), "no such book: nothing")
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
