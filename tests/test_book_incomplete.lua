local F = require("tests/reader_fixture")({ sampleLines = true })
local pages, page, texts, spriteNames, Settings = F.pages, F.page, F.texts, F.spriteNames, F.Settings
local History, Reader = F.History, F.Reader
local splitPart = require("tests/locals")(History, "splitPart")
F.init()

-- Books with pages not read yet: "(incomplete)" after their title in the dropdown (and the title laid
-- over it), and an arrow at the end whose hover says to flip through all the pages.
History.setBookPage("Note", nil, { { text = "A single note." } })
History.setBookPage("Late", 3, { { text = "Page three." } })
History.setBookPage("Late", 4, { { text = "Page four." } })
History.setBookPage("Gappy", 1, { { text = "One." } })
History.setBookPage("Gappy", 2, { { text = "Two." } }, true) -- (its arrow showing, page 3 then skipped)
History.setBookPage("Gappy", 5, { { text = "Five." } })
History.setBookPage("Gappy", 6, { { text = "Six." } })
History.setBookPage("Short", 1, { { text = "Begin." } }, true) -- (its next page arrow showing)
History.setBookPage("Short", 2, { { text = "Middle." } }, true)
History.setBookPage("Full", 1, { { text = "Start." } })
History.setBookPage("Full", 2, { { text = "End." } })
Reader.show()
local function frames(n) for _ = 1, n do Reader.onFrame(0.5) end end
frames(2)
tabsMade[#tabsMade].onChange(nil, 2) -- (the Books tab opened: a tab not shown is drawn once it's opened)
frames(1)
-- (the books dropdown in use: it's made again to show another book, BooksTab.render)
local combo = setmetatable({}, { __index = function(_, key) return F.booksCombo()[key] end,
    __newindex = function(_, key, value) F.booksCombo()[key] = value end })
assert(combo ~= nil, "the books dropdown")
combo.root.entryText = { rgba = 0xF2E2BCFF, font = 77, isShadowed = true, alpha = 1 }
combo.root.x, combo.root.y, combo.root.width, combo.root.height = 12, 10, 300, 30
local labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Full"] and labels["Note"], "complete books as they are")
assert(labels["Gappy (incomplete)"], "a page read with its arrow showing, the next one not read: incomplete")
assert(labels["Late"], "starting past page 1 isn't counted (books always open at page 1)")
assert(labels["Short (incomplete)"], "more pages after the last read (the arrow was showing): incomplete")
local page = pages[2]
local function arrows()
    local found = {}
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and c.spriteID ~= nil and spriteNames[c.spriteID] == "RS3_ICON_DIRECTION_DOWN_32PX_2" then
            found[#found + 1] = c
        end
    end
    return found
end
local function tipOn(target)
    for _, t in ipairs(tooltips) do if t.target == target then return t.text end end
end
-- Full is shown (the last read): no arrow.
assert(#arrows() == 0, "no arrow for a complete book")
-- Gappy: pages skipped in the middle get a note, not an arrow, which belongs only after the last page.
Reader.bookChanged("Gappy")
frames(2)
assert(#arrows() == 0, "no arrow in the middle: " .. #arrows())
local function textY(s)
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and c.content == s then return c.y end
    end
end
local gapY = textY("Pages 3-4 not read yet")
assert(gapY and gapY > textY("Two.") and gapY < textY("Page 5") and textY("Page 5") < textY("Five."),
    "the skipped pages noted between page 2 and page 5")
-- Short: its last page read with the arrow showing, so an arrow at the end, with the tip.
Reader.bookChanged("Short")
frames(2)
local found = arrows()
assert(#found == 1 and found[1].y > textY("Middle."), "an arrow after the last page: " .. #found)
local tip = tipOn(found[1])
assert(tip and tip:find("flip through all", 1, true), "its tip: " .. tostring(tip))
-- A single page skipped is named on its own.
History.setBookPage("Gappy", 4, { { text = "Four." } })
Reader.bookChanged("Gappy")
frames(2)
assert(textY("Page 3 not read yet") ~= nil, "one page skipped")
-- The dropdown (made again showing it) says so too.
local shownTitle
for _, e in ipairs(combo.options.entries) do if e.id == combo.options.selectedID then shownTitle = e.label end end
assert(shownTitle == "Gappy (incomplete)", "the dropdown's title: " .. tostring(shownTitle))
-- Every page read now: no longer marked.
History.setBookPage("Gappy", 3, { { text = "Three." } })
History.setBookPage("Gappy", 4, { { text = "Four." } })
Reader.bookChanged("Gappy")
frames(2)
assert(#arrows() == 0, "no arrow once complete")
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Gappy"] and not labels["Gappy (incomplete)"], "no longer marked")
-- Short's last pages read (no arrow): complete; and re-reading an early page (arrow showing) doesn't
-- undo that.
History.setBookPage("Short", 3, { { text = "Close." } }, false)
History.setBookPage("Short", 4, { { text = "Fin." } }, false)
Reader.bookChanged("Short")
frames(2)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Short"] and #arrows() == 0, "complete once its last pages are read")
History.setBookPage("Short", 1, { { text = "Begin." } }, true)
Reader.bookChanged("Short")
frames(2)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Short"], "re-reading an early page doesn't make it incomplete again")
-- A title naming a part ("... page 2", "... (Part 3)", any case): split into the book's title, the part, and the
-- title any part has.
local base, part, format = splitPart("Behemoth Notes (Part 3)")
assert(base == "Behemoth Notes" and part == 3 and format == "Behemoth Notes (Part %d)", "(Part 3): " .. tostring(format))
base, part, format = splitPart("Custodian's log page 12")
assert(base == "Custodian's log" and part == 12 and format == "Custodian's log page %d", "page 12: " .. tostring(format))
assert(splitPart("A journal page") == nil and splitPart("Page 2") == nil, "not parts")
-- A book in parts: one book under the title without the part (whatever item each part was read from), each
-- part's title over its pages, and the parts not read yet noted where they're missing (parts start at 1).
local _, key = History.setBookPage("Custodian's log page 2", 1, { { text = "Prison log." } }, false, "obj:1")
History.setBookPage("Custodian's log page 4", 1, { { text = "Page four, one." } }, false, "obj:2")
History.setBookPage("Custodian's log page 4", 2, { { text = "Page four, two." } }, false, "obj:2")
assert(key == "Custodian's log", "one book, by the title without the part: " .. tostring(key))
local count = 0
for _, book in ipairs(History.books) do if book.title == "Custodian's log" then count = count + 1 end end
assert(count == 1, "the parts in one book: " .. count)
Reader.bookChanged(key)
frames(2)
local function shownInOrder()
    local texts = {}
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and type(c.content) == "string" and c.content ~= "" then texts[#texts + 1] = c.content end
    end
    return table.concat(texts, " | ")
end
local text = shownInOrder()
local function at(s) return text:find(s, 1, true) or math.huge end
assert(at("Custodian's log page 1 not read yet") < at("Custodian's log page 2 |") and at("Custodian's log page 2 |") < at("Prison log.")
    and at("Prison log.") < at("Custodian's log page 3 not read yet") and at("Custodian's log page 3 not read yet")
    < at("Custodian's log page 4 |") and at("Custodian's log page 4 |") < at("Page four, two."), "parts in order: " .. text)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Custodian's log"] and not labels["Custodian's log (incomplete)"],
    "parts not read yet: not incomplete (they may not be the player's yet)")
-- A part read with its arrow showing, its next page not read: incomplete.
History.setBookPage("Custodian's log page 2", 2, { { text = "More of two." } }, true, "obj:1")
Reader.bookChanged(key)
frames(2)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Custodian's log (incomplete)"], "a part's arrow showing: incomplete")
-- Another part follows, so a note just after that part's page says the rest of it isn't read, rather than an arrow.
local function yOf(s)
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and c.content == s then return c.y end
    end
end
local restY = yOf("The rest of Custodian's log page 2 not read yet")
assert(#arrows() == 0 and restY and restY > yOf("More of two.") and restY < yOf("Custodian's log page 4"),
    "a note after the page it's for: " .. shownInOrder())
-- The book's last page read with its arrow showing: the arrow at the end.
History.setBookPage("Custodian's log page 4", 2, { { text = "Page four, two." } }, true, "obj:2")
Reader.bookChanged(key)
frames(2)
local partArrows = arrows()
assert(#partArrows == 1 and partArrows[1].y > yOf("Page four, two."), "the arrow at the end: " .. #partArrows)
History.setBookPage("Custodian's log page 4", 3, { { text = "Page four, three." } }, false, "obj:2")
History.setBookPage("Custodian's log page 2", 3, { { text = "The rest of two." } }, false, "obj:1")
History.setBookPage("Custodian's log page 1", 1, { { text = "The first." } }, false, "obj:3")
History.setBookPage("Custodian's log page 3", 1, { { text = "The third." } }, false, "obj:4")
Reader.bookChanged(key)
frames(2)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Custodian's log"] and not shownInOrder():find("not read yet", 1, true), "every part read: none noted")
-- The game's colours shown (with "keep the game's colours" on), and each line the game broke a paragraph into a
-- label of its own.
History.setBookPage("Coloured", 1, { { text = "A red word.\nThe next line.", markup = "A <col=ff0000>red</col> word.\nThe next line." } })
Reader.bookChanged("Coloured")
frames(2)
text = shownInOrder()
assert(text:find("A <col=ff0000>red</col> word. | The next line.", 1, true), "colours and line breaks: " .. text)
Settings.values.gameColours = false
Reader.bookChanged("Coloured")
frames(2)
assert(shownInOrder():find("A red word. | The next line.", 1, true), "the setting off: plain: " .. shownInOrder())
Settings.values.gameColours = true
-- An underline with no colour of its own (the game draws it black): in the text's colour.
History.setBookPage("Underlined", 1, { { text = "Ork teeth:", markup = "<u>Ork teeth:</u>" } })
Reader.bookChanged("Underlined")
frames(2)
local underline = ("<u=%06x>Ork teeth:</u>"):format(Settings.values.textColour >> 8)
assert(shownInOrder():find(underline, 1, true), "underlined in the text's colour: " .. shownInOrder())
print("ok")
