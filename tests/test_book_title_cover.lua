-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")({ sampleLines = true })
local page, combos, History, Reader = F.page, F.combos, F.History, F.Reader
F.init()

-- A book opened in game: the books dropdown is made again with it selected (its closed box doesn't show a
-- selection made by code), where the old one was; the old one destroyed. Not again when nothing changed, nor for
-- the player's own pick, which it shows already.
History.setBookPage("Prifddinas Report", 1, { { text = "The city stands." } })
History.setBookPage("Notes", nil, { { text = "Some notes." } })
Reader.show()
local function frames(n) for _ = 1, n do Reader.tick(0.5) end end
frames(1)
tabsMade[#tabsMade].onChange(nil, 2) -- (the Books tab opened: a tab not shown is drawn once it's opened)
frames(1)
local BooksTab = require("src/ui/books_tab")
local function liveCombos()
    local count = 0
    for _, c in ipairs(combos) do
        local entry = not c.destroyed and c.options.entries and c.options.entries[1]
        if entry and entry.label == BooksTab.BLANK_LABEL then count = count + 1 end
    end
    return count
end
-- The label the dropdown was made showing (as it was made: its selectedID).
local function madeShowing(combo)
    for _, e in ipairs(combo.options.entries) do if e.id == combo.options.selectedID then return e.label end end
end
local first = BooksTab.combo
assert(madeShowing(first) == "Notes", "made showing the last book read: " .. tostring(madeShowing(first)))
assert(liveCombos() == 1, "one dropdown")
frames(2)
assert(BooksTab.combo == first, "not made again with nothing changed")
History.setBookPage("Prifddinas Report", 2, { { text = "More of the city." } })
Reader.bookChanged("Prifddinas Report")
frames(2)
local second = BooksTab.combo
assert(second ~= first and first.destroyed == true and liveCombos() == 1, "made again, the old one gone")
assert(madeShowing(second) == "Prifddinas Report", "showing the open book: " .. tostring(madeShowing(second)))
-- The player picking a book in it: shown, the dropdown kept (it shows the pick already).
local notesID
for _, e in ipairs(second.entries) do if e.label == "Notes" then notesID = e.id end end
second.selected = notesID
second.options.onChange(second, notesID, nil, "SELECTED")
frames(2)
assert(BooksTab.combo == second and not second.destroyed, "kept for the player's pick")
assert(require("src/ui/reader_state").selectedBookKey == "Notes", "the pick shown")
-- Another book opened in game later: made again.
History.setBookPage("Prifddinas Report", 3, { { text = "Still more city." } })
Reader.bookChanged("Prifddinas Report")
frames(2)
assert(BooksTab.combo ~= second and madeShowing(BooksTab.combo) == "Prifddinas Report", "made again for the next book")
-- A search with no books: made again showing none (only the blank page listed).
buttons[2].action() -- (opens the search box)
fields[2].type(fields[2], "nothing at all")
buttons[2].action()
frames(2)
local none = BooksTab.combo
assert(#none.options.entries == 1 and none.options.selectedID == nil and liveCombos() == 1, "no book shown")
print("ok")
