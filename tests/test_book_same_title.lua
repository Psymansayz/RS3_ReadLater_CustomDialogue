local F = require("tests/reader_fixture")({ sampleLines = true })
local pages, page, screen, Settings, History, Reader = F.pages, F.page, F.screen, F.Settings, F.History, F.Reader
Settings.values.dialogueMode = "reader" -- (written when this defaulted to off)
F.init()

-- Two documents of the same title from different items: kept apart (by what they came from), and told
-- apart in the dropdown by their first few words.
-- An old book of that title, saved before its source was known.
History.setBookPage("Notes", 1, { { text = "Remember to feed the cat." } })
-- The same item read again: that book, now knowing its source (not split in two).
local changed, key = History.setBookPage("Notes", 1, { { text = "Remember to feed the cat today please." } }, nil, "obj:101")
assert(changed and #History.books == 1, "the old one took the source, not a new book")
assert(History.books[1].openedFrom == "obj:101" and key == History.bookKey(History.books[1]), "its key")
-- Another item named Notes: a book of its own.
local _, other = History.setBookPage("Notes", 1, { { text = "The treasure lies under the old oak tree." } }, nil, "obj:202")
assert(#History.books == 2 and other ~= key, "a second Notes, kept apart")
-- Reading the first one again updates it, not the second.
History.setBookPage("Notes", 1, { { text = "Remember to feed the cat today please now." } }, nil, "obj:101")
local first, second
for _, book in ipairs(History.books) do
    if book.openedFrom == "obj:101" then first = book else second = book end
end
assert(first.pages[1].paragraphs[1].text:find("now", 1, true), "the first updated")
assert(second.pages[1].paragraphs[1].text:find("treasure", 1, true), "the second untouched")
-- A book alone under its title: no words added.
History.setBookPage("Atlas", 1, { { text = "Maps of the world." } })

Reader.show()
require("src/ui/reader_state").openTabKey = "books" -- (the Books tab shown: only a page on screen is drawn)
Reader.bookChanged(other)
for _ = 1, 3 do Reader.onFrame(0.5) end
-- (the books dropdown in use: it's made again to show another book, BooksTab.render)
local combo = setmetatable({}, { __index = function(_, key) return F.booksCombo()[key] end,
    __newindex = function(_, key, value) F.booksCombo()[key] = value end })
assert(combo ~= nil, "the books dropdown")
local labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = e.id end
assert(labels["Notes (Remember to feed the...)"], "the first Notes, by its first words")
assert(labels["Notes (The treasure lies under...)"], "the second Notes, by its first words")
assert(labels["Atlas"], "a title of its own: as it is")
local function shown()
    local t = {}
    for _, c in ipairs(pages[2].content.children) do
        if not c.destroyed and type(c.content) == "string" then t[#t + 1] = c.content end
    end
    return table.concat(t, " | ")
end
assert(shown():find("treasure", 1, true), "the one just read is shown: " .. shown())
-- Picking the other Notes in the dropdown: that one shown.
for _ = 1, 3 do Reader.onFrame(0.5) end
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = e.id end
local id = labels["Notes (Remember to feed the...)"]
combo.selected = id
combo.options.onChange(combo, id, nil, "SELECTED")
for _ = 1, 3 do Reader.onFrame(0.5) end
assert(shown():find("feed the cat", 1, true) and not shown():find("treasure", 1, true), "the other shown: " .. shown())
-- The dropdown: the blank page first, then the books A to Z (not by when they were read).
local order = {}
for i, e in ipairs(combo.entries) do order[i] = e.label end
assert(order[1] == "(Blank page)" and order[2] == "Atlas" and order[3] == "Notes (Remember to feed the...)"
    and order[4] == "Notes (The treasure lies under...)", "A to Z: " .. table.concat(order, ", "))
-- Each book opens where it was left: scrolled down this one, another picked, then this one again.
local page = pages[2]
page._scroll.scrollY = 240
id = labels["Atlas"]
combo.selected = id
combo.options.onChange(combo, id, nil, "SELECTED")
for _ = 1, 3 do Reader.onFrame(0.5) end
assert(page.scrolledTo == 0, "a book not read here yet: at its top: " .. tostring(page.scrolledTo))
page._scroll.scrollY = 0
id = labels["Notes (Remember to feed the...)"]
combo.selected = id
combo.options.onChange(combo, id, nil, "SELECTED")
for _ = 1, 3 do Reader.onFrame(0.5) end
assert(page.scrolledTo == 240, "back where it was left: " .. tostring(page.scrolledTo))
-- At the end of the book, a button deleting it: gone from the saved books and the dropdown.
local delete
for _, b in ipairs(SIMPLE_BUTTONS) do if not b.destroyed and b.text == "Delete this book" then delete = b end end
assert(delete ~= nil, "the delete button")
local before = #History.books
delete.action()
for _ = 1, 3 do Reader.onFrame(0.5) end
assert(#History.books == before - 1 and first.openedFrom == "obj:101", "one book deleted")
for _, book in ipairs(History.books) do assert(book ~= first, "the one shown deleted") end
for _, e in ipairs(combo.entries) do assert(e.label ~= "Notes (Remember to feed the...)", "gone from the dropdown") end
assert(not shown():find("feed the cat", 1, true), "no longer shown: " .. shown())
-- Another tab shown: a book page saved meanwhile isn't drawn, only noted, and is drawn once the Books tab shows.
local ReaderState = require("src/ui/reader_state")
local BooksTab = require("src/ui/books_tab")
local renders, renderBooks = 0, BooksTab.render
BooksTab.render = function(...) renders = renders + 1 return renderBooks(...) end
-- The Books tab flashes meanwhile, as the Dialogue tab does for waiting dialogue.
local booksTab = lastTabs.tabs[ReaderState.tabIndex("books")]
local ownColour = booksTab.label.rgba
ReaderState.openTabKey = "dialogue"
History.setBookPage("Atlas", 2, { { text = "More maps." } })
Reader.bookChanged("Atlas")
Reader.onFrame(0.05)
assert(booksTab.label.rgba == 0xFAD794FF, "the Books tab flashes")
for _ = 1, 3 do Reader.onFrame(0.5) end
assert(renders == 0 and ReaderState.renderWhenShown.books == true, "not on screen: not drawn")
-- The book closed in game: the flash stops, the tab back to its own look.
F.documentOpen = false
Reader.onFrame(0.05)
assert(booksTab.label.rgba == ownColour and not ReaderState.bookWaiting, "closed in game: no flash")
-- Another page, then the Books tab chosen: the flash stops there too.
F.documentOpen = true
History.setBookPage("Atlas", 3, { { text = "Even more maps." } })
Reader.bookChanged("Atlas")
Reader.onFrame(0.05)
assert(booksTab.label.rgba == 0xFAD794FF, "flashes again")
ReaderState.openTabKey = "books"
ReaderState.renderWhenShown.books, ReaderState.pending.books = nil, true -- (as choosing the tab does)
for _ = 1, 2 do Reader.onFrame(0.5) end
assert(renders == 1, "drawn once shown")
assert(booksTab.label.rgba == ownColour and not ReaderState.bookWaiting, "shown: no flash")
BooksTab.render = renderBooks
print("ok")
