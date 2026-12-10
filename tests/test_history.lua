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
