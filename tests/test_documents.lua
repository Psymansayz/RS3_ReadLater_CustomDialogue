-- Mock game API with MESSAGESCROLL (220) and BOOK_BIG (960) as seen in the console log.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
Player = { GetEntity = function() return { displayName = "" } end }
local interfaces = {}
local function label(text, x, y, cat, dyn)
  return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = x, y = y }, categoryID = cat or -1, dynamicID = dyn or -1,
    IterateDynamicComponents = function(self, fn) for _, c in ipairs(self.children or {}) do if fn(c) then break end end end }
end
local scroll = {}
local scrollLines = { [0] = "I can't believe I'm going to starve down here.", "", "If you've found this, I hope you have better luck than me.",
  "I was carrying tools for the Death Guard when shadows", "attacked us. The team outside died while I got pulled in to",
  "the Temple and was teleported to this...place.", "", "I've just about given up trying to understand the trees",
  "here. They reflect light, and I could rotate them when I", "first came here, but I just don't have the strength any", "more .", "" }
for i = 0, #scrollLines do scroll[i] = label(scrollLines[i], 100, 50 + i * 16) end
scroll[20] = label("", 0, 0); scroll[20].type = 99; scroll[20].children = { label("Scroll", 120, 10, 0, 14) }
scroll[21] = label("X", 400, 10)
interfaces[220] = scroll

local book = {}
local left = { "Being the book of the names", "", "", "", "", "", "", "for the Tools for Games." }
local right = { "-- Magic Skullball --", "", "", "Foresees the future, suggests", "what to do today or", "recommends colours. The", "skullball can switch between",
  "types of answer and give an", "answer just for you." }
local rightIDs = { 30, 31, 32, 36, 33, 41, 34, 43, 37 } -- scrambled like the log
for i, text in ipairs(left) do book[44 + i] = label(text, 60, 40 + i * 16) end
for i, text in ipairs(right) do book[rightIDs[i]] = label(text, 300, 40 + i * 16) end
book[78] = label("1", 120, 400); book[77] = label("2", 360, 400)
book[79] = label("", 0, 0); book[79].type = 99; book[79].children = { label("The Toolonomicon", 200, 5, 0, 14) }
book[75] = label("", 500, 400); book[75].type = 5 -- its next page arrow (a sprite), shown: more pages

function ui.Interfaces:GetInterface(i)
    return interfaces[i] and { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } or nil
end
function ui.Interfaces:GetComponent(i, s) return interfaces[i] and interfaces[i][s] or nil end
-- (the windows listed in src/data/document_windows.lua found by name; the ability book isn't one)
id = { Interface = setmetatable({}, { __index = function(_, k)
    return ({ MESSAGESCROLL = 220, BOOK_BIG = 960, PARCHMENT_SCROLL = 637, PENG_CLOCKWORK_BOOK_INTERFACE = 503,
      BOOK_INDEXED = 958 })[k] end,
  __pairs = function() local t = { [220] = "MESSAGESCROLL", [960] = "BOOK_BIG", [1884] = "TOPLEVEL_V2_WINDOW_ABILITY_BOOK_MAGIC_ABILITY", [637] = "PARCHMENT_SCROLL",
    [503] = "PENG_CLOCKWORK_BOOK_INTERFACE" }
  return next, t, nil end }) }

os = nil -- (the game's Lua has none)
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
-- (the windows here watched all the time, but FT3_DOSSIER only found by a scan; the real layouts)
local windows = require("src/data/document_windows")
windows.common = { "BOOK_BIG", "MESSAGESCROLL", "PARCHMENT_SCROLL", "PENG_CLOCKWORK_BOOK_INTERFACE", "BOOK_INDEXED" }
-- (an indexed book's button back to its index, and one of its chapter buttons)
id.Component.BOOK_INDEXED__JUMPINDEX = (958 << 16) | 117
id.Component.BOOK_INDEXED__BUTTON7 = (958 << 16) | 62
windows.scanned = { "FT3_DOSSIER" }
-- An older book window's next page arrow, as found in development.
windows.layouts.PARCHMENT_SCROLL = { nextPage = "NEXT_PAGE" }
id.Component.PARCHMENT_SCROLL__NEXT_PAGE = (637 << 16) | 12
local C = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local Documents = require("src/game/documents")
local function none() end
Documents.onRead, Documents.onPageWithdrawn, Documents.onScanEnded = none, none, none
-- (as main.lua's server tick; documents twice, as a window's first view after it opens is skipped)
local function pollOnce() C.readBox(C.boxOnScreen()) C.onServerTick() Chatbox.onServerTick() Documents.onServerTick() end
local function poll() pollOnce() Documents.onServerTick() end
-- (a click, as main.lua passes it on)
local function act(entry) if C.onMiniMenuEntrySelected(entry) then Documents.acted(entry) end end
local got = {}
Documents.onBookPage = function(title, number, paragraphs, more, source) got[#got + 1] = { title = title, number = number, paragraphs = paragraphs, more = more, openedFrom = source } end
require("src/data/settings").values.captureDialogueBoxes = false
-- (one document window open at a time, as in the game: the scroll, then the book)
poll()
poll() -- second poll must not re-report
interfaces[220] = nil
interfaces[960] = book
poll()
poll()
interfaces[960] = nil
interfaces[220] = scroll
for _, g in ipairs(got) do
  print(("%s | page %s"):format(g.title, g.number))
  for _, p in ipairs(g.paragraphs) do print("   " .. (p.heading and "# " or "") .. p.text) end
end
assert(#got == 3, "expected 3 pages, got " .. #got)

-- A document window left loaded with only its placeholders: a book opened after a click is still found.
local stale = {}
for i = 0, 5 do stale[i] = label("lj" .. (60 + i), 100, 50 + i * 16) end
interfaces[220] = nil
interfaces[637] = stale -- (PARCHMENT_SCROLL, before the book in id order)
poll()
interfaces[960] = book
got = {}
poll()
assert(#got == 0, "no action since: the empty window still the one watched")
act({ actionEntryType = 0, actionType = 23, subjectText = "" })
local reads = 0
Documents.onRead = function() reads = reads + 1 end
poll()
Documents.onRead = none
assert(#got == 2 and got[1].title == "The Toolonomicon", "after a click: the book found")
assert(reads == 1, "both pages of the spread reported in one read, saved once: " .. reads)
-- Two such windows left loaded: looked at in turn, so a book after both is still found.
local stale2 = {}
for i = 0, 5 do stale2[i] = label("lj" .. (70 + i), 100, 50 + i * 16) end
interfaces[960] = nil
poll()
interfaces[503] = stale2 -- (PENG_CLOCKWORK_BOOK_INTERFACE, between them in id order)
interfaces[960] = book
got = {}
act({ actionEntryType = 0, actionType = 23, subjectText = "" })
for _ = 1, 4 do poll() end
assert(#got == 2 and got[1].title == "The Toolonomicon", "past two empty windows: the book found")
interfaces[503] = nil
interfaces[637], interfaces[960] = nil, nil
poll()
interfaces[220] = scroll
got = {}
poll()

-- Named after what it was opened from. Without that, a generic "Scroll" is named by its first line.
local function titles() local t = {} for _, g in ipairs(got) do t[#t + 1] = g.title end return table.concat(t, " / ") end
assert(got[1].title:find("^Scroll: I can't believe"), "a generic title, by its first line: " .. got[1].title)
local function reopen()
  interfaces[220] = nil
  poll()
  interfaces[220] = scroll
  got = {}
  poll()
end
local function readItem(name, itemID)
  act({ actionEntryType = 1, actionType = 57, fullText = "Read " .. name, subjectText = name,
    componentData = { component = { interfaceID = 1473, staticID = 5 }, objConfig = { name = name, id = itemID } } })
end
readItem("Ancient scroll")
reopen()
assert(#got == 1 and got[1].title == "Ancient scroll", "named after the item read: " .. titles())
-- Every page while it stays open, too (another page shown: still the item's name).
scroll[3].content = "A different page now."
poll()
assert(got[#got].title == "Ancient scroll", "kept while open: " .. titles())
scroll[3].content = scrollLines[3]
-- A bookcase searched (a thing in the world).
act({ actionEntryType = 3, actionType = 3, subjectText = "Bookcase", locData = { config = { name = "Dusty bookcase" } } })
reopen()
assert(got[1].title == "Dusty bookcase", "named after the bookcase: " .. titles())
-- Walking after reading it: not opened by that.
readItem("Ancient scroll")
act({ actionEntryType = 0, actionType = 23, subjectText = "" })
reopen()
assert(got[1].title:find("^Scroll: "), "a walk in between: by its first line: " .. titles())
-- Read too long ago (it opened by something else): not used.
readItem("Ancient scroll")
interfaces[220] = nil
for _ = 1, 20 do poll() end -- 12 s
reopen()
assert(got[1].title:find("^Scroll: "), "too long ago: " .. titles())
-- An item named generically itself: no better than the first line.
readItem("Scroll")
reopen()
assert(got[1].title:find("^Scroll: "), "a generic item name: " .. titles())
-- A real title of its own is kept.
readItem("Strange book")
interfaces[220] = nil
poll()
interfaces[960] = book
got = {}
poll()
assert(got[1] and got[1].title == "The Toolonomicon", "its own title kept: " .. titles())
-- The book window's next page arrow: told with each page (more after these, or not); a scroll: unknown.
interfaces[960] = nil
poll()
interfaces[960] = book
got = {}
poll()
assert(#got == 2 and got[1].more == true and got[2].more == true, "more pages after these")
interfaces[960] = nil
poll()
book[75].visibleGlobal = false
interfaces[960] = book
got = {}
poll()
assert(#got == 2 and got[1].more == false, "the last pages: no more")
-- The arrow showing a tick after the text, nothing else changed: sent again, now with more pages.
book[75].visibleGlobal = true
got = {}
poll()
assert(#got == 2 and got[1].more == true and got[2].more == true, "the arrow alone: sent again")
book[75].visibleGlobal = false
interfaces[960] = nil
reopen()
assert(got[1].more == nil, "a scroll: can't be told")
-- What it was opened from goes with each page, so two items of the same name keep their documents apart.
readItem("Notes", 101)
reopen()
assert(got[1].title == "Notes" and got[1].openedFrom == "obj:101", "from item 101: " .. tostring(got[1].openedFrom))
readItem("Notes", 202)
reopen()
assert(got[1].openedFrom == "obj:202", "from item 202: " .. tostring(got[1].openedFrom))
act({ actionEntryType = 3, actionType = 3, subjectText = "Bookcase", locData = { config = { name = "Dusty bookcase", id = 77 } } })
reopen()
assert(got[1].openedFrom == "loc:77", "from a bookcase: " .. tostring(got[1].openedFrom))
-- An older book window, read generically: its next page arrow known by the game's name for it (the list made in
-- development), so a book read only part way can be told apart from a finished one.
interfaces[220] = nil
for _ = 1, 20 do poll() end -- (what was last read long forgotten)
local old = {}
for i = 1, 6 do old[i] = label("Line " .. i .. " of an old book, with enough text to count as one.", 100, 40 + i * 16) end
old[9] = label("3", 120, 400)
old[12] = label("", 500, 400); old[12].type = 5 -- (its next page arrow, a sprite)
old[20] = label("", 0, 0); old[20].type = 99; old[20].children = { label("Old tome", 120, 10, 0, 14) }
interfaces[637] = old
got = {}
poll()
assert(got[1] and got[1].title == "Old tome" and got[1].number == 3 and got[1].more == true,
  "its arrow showing: more pages after this one: " .. titles() .. " " .. tostring(got[1] and got[1].more))
interfaces[637] = nil
poll()
old[12].visibleGlobal = false
interfaces[637] = old
got = {}
poll()
assert(got[1] and got[1].more == false, "its arrow hidden: the last page")
-- A window only sharing a word with books, with no title and opened by nothing read: not captured as one.
interfaces[637] = nil
poll()
old[20] = nil
interfaces[637] = old
got = {}
poll()
assert(#got == 0, "no title, nothing read: not a document: " .. titles())
-- A window still showing its labels' own names ("line1", "Book Title"): still loading, nothing captured.
interfaces[637] = nil
poll()
old[20] = label("", 0, 0); old[20].type = 99; old[20].children = { label("Old tome", 120, 10, 0, 14) }
old[1].content = "line1"
interfaces[637] = old
got = {}
poll()
assert(#got == 0, "placeholder text: not captured: " .. titles())
-- All its text in one label (as BRUT_FOUND_DOC's): the game's line breaks kept, a blank line between them a new
-- paragraph, and the game's colours kept beside the plain text.
interfaces[637] = nil
poll()
for i = 2, 6 do old[i] = nil end
old[1].content = "Day one, the first line.<br>The second line of it.<br><br>Day two: <col=ff0000>beware</col> the dark."
interfaces[637] = old
got = {}
poll()
local paras = got[1] and got[1].paragraphs or {}
assert(#paras == 2 and paras[1].text == "Day one, the first line.\nThe second line of it." and paras[1].markup == nil,
  "a line break kept, uncoloured: " .. tostring(paras[1] and paras[1].text))
assert(paras[2].text == "Day two: beware the dark." and paras[2].markup == "Day two: <col=ff0000>beware</col> the dark.",
  "a blank line: a new paragraph, its colour kept: " .. tostring(paras[2] and paras[2].markup))
-- A document whose pages have no numbers but are flipped through (FT3_DOSSIER): each page reported without a number,
-- and saved by the history after the pages it has unless its text is saved already. A rare window: whether more
-- follow is never told.
interfaces[637] = nil
poll()
PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end,
  Delete = function() end }
local History = require("src/data/history")
History.load("x")
local function dossierPages()
  local book = History.books[1]
  local t = {}
  for _, p in ipairs(book.pages) do t[#t + 1] = p.number .. "=" .. p.paragraphs[1].text:match("^[^:]+") end
  return table.concat(t, ", ")
end
local reportPage = Documents.onBookPage
Documents.onBookPage = function(title, number, paragraphs, more, source)
  reportPage(title, number, paragraphs, more, source)
  History.setBookPage(title, number, paragraphs, more, source)
end
readItem("Fairy dossier", 18675)
Documents.setScanning(true) -- (the Books tab's scan: a quest's window)
local dossier = {}
dossier[2] = label("", 0, 0); dossier[2].type = 5 -- (its next button, shown)
dossier[8] = label("Bre'egth: Aggressive female ork found patrolling Zanaris near the windmill.", 100, 50)
dossier[9] = label("Her bragging is well known throughout Zanaris, so she is easy to find.", 100, 120)
interfaces[972] = dossier
got = {}
poll()
assert(got[1] and got[1].title == "Fairy dossier" and got[1].number == nil and got[1].more == nil, "no number")
assert(dossierPages() == "1=Bre'egth", "saved as page 1: " .. dossierPages())
dossier[8].content = "Grubfoot: A young goblin, last seen near the market of Zanaris at dusk."
dossier[2].visibleGlobal = false -- (the last page: no next button)
got = {}
poll()
assert(dossierPages() == "1=Bre'egth, 2=Grubfoot", "flipped: page 2, not page 1 replaced: " .. dossierPages())
dossier[8].content = "Bre'egth: Aggressive female ork found patrolling Zanaris near the windmill."
dossier[2].visibleGlobal = true
got = {}
poll()
assert(#got == 1 and dossierPages() == "1=Bre'egth, 2=Grubfoot", "back to the first: nothing added")
-- Opened again: its window still shows the page it was left on (the last) until the game fills it a tick later
-- (seen in game). That first view is skipped; then each page seen again adds nothing.
interfaces[972] = nil
poll()
readItem("Fairy dossier", 18675)
Documents.setScanning(true) -- (the Books tab's scan: a quest's window)
dossier[8].content = "Grubfoot: A young goblin, last seen near the market of Zanaris at dusk."
dossier[2].visibleGlobal = false
interfaces[972] = dossier
got = {}
pollOnce()
assert(#got == 0, "the view left from last time: skipped")
dossier[8].content = "Bre'egth: Aggressive female ork found patrolling Zanaris near the windmill."
dossier[2].visibleGlobal = true
pollOnce()
assert(#got == 1 and dossierPages() == "1=Bre'egth, 2=Grubfoot", "then its first page: nothing added")
dossier[8].content = "Grubfoot: A young goblin, last seen near the market of Zanaris at dusk."
dossier[2].visibleGlobal = false
pollOnce()
assert(#got == 2 and dossierPages() == "1=Bre'egth, 2=Grubfoot", "its last page: nothing added")
-- Opened again on a sheet not seen yet: added after the others, the first page not overwritten.
interfaces[972] = nil
poll()
readItem("Fairy dossier", 18675)
Documents.setScanning(true) -- (the Books tab's scan: a quest's window)
dossier[8].content = "Snothead: An ork with a loud voice, seen near the cosmic altar."
interfaces[972] = dossier
got = {}
poll()
assert(#got == 1 and dossierPages() == "1=Bre'egth, 2=Grubfoot, 3=Snothead", "a new sheet first: " .. dossierPages())
dossier[8].content = "Bre'egth: Aggressive female ork found patrolling Zanaris near the windmill."
poll()
assert(dossierPages() == "1=Bre'egth, 2=Grubfoot, 3=Snothead", "then the first: kept: " .. dossierPages())
-- A sheet with text on both sides: one page, its right side (the heading) first, then the left.
interfaces[972] = nil
poll()
readItem("Fairy dossier", 18675)
Documents.setScanning(true) -- (the Books tab's scan: a quest's window)
dossier[8] = label("Body text about the ork, on the left side of the sheet.", 100, 50)
dossier[9] = label("Snothead:", 400, 50)
interfaces[972] = dossier
got = {}
poll()
assert(#got == 1 and got[1].number == nil and got[1].paragraphs[1].text == "Snothead:",
  "one page, the right side first: " .. tostring(got[1] and got[1].paragraphs[1].text))
assert(got[1].paragraphs[2].text:find("^Body text"), "then the left")
Documents.onBookPage = reportPage
-- A window's own title showing after its text (seen in game before an update): the pages saved under the item's name
-- meanwhile taken back out (Documents.onPageWithdrawn) and reported again under its title, once.
interfaces[972] = nil
poll()
readItem("Captain Dulcin's journal", 28918)
local withdrawn = {}
Documents.onPageWithdrawn = function(title, source, paragraphs)
  withdrawn[#withdrawn + 1] = { title = title, source = source, paragraphs = paragraphs }
end
local titleChild = scroll[20].children
scroll[20].children = {}
interfaces[220] = scroll
got = {}
poll()
assert(got[1] and got[1].title == "Captain Dulcin's journal" and #withdrawn == 0, "the item's name meanwhile")
local standIn = got[1].paragraphs
scroll[20].children = { label("Captain Dulcin's Journal", 120, 10, 0, 14) }
got = {}
poll()
assert(got[1] and got[1].title == "Captain Dulcin's Journal", "then its own title: " .. tostring(got[1] and got[1].title))
assert(#withdrawn == 1 and withdrawn[1].title == "Captain Dulcin's journal" and withdrawn[1].source == "obj:28918"
  and withdrawn[1].paragraphs == standIn, "the page saved meanwhile taken back out")
scroll[3].content = "Another page of the journal."
poll()
assert(#withdrawn == 1, "only once")
scroll[20].children, scroll[3].content = titleChild, scrollLines[3]
Documents.onPageWithdrawn = none
interfaces[220] = nil
poll()
-- A sheet written on both halves, with no page numbers and no pages to turn (the clockwork book, its layout as seen
-- in game): one page, its left side then its right; not two pages without numbers.
interfaces[972] = nil
poll()
readItem("Clockwork book", 10594)
interfaces[503] = {
  [3] = label("Clockwork Toys - A Clockwork Mechanism, Chapter 1.0", 853, 233),
  [5] = label("Making a clockwork toy is very simple and a good place to start for new crafters.", 878, 380),
  [6] = label("Multi-rotation head for lifelike simulation", 888, 281),
  [9] = label("The clockwork mechanism.", 1225, 289),
  [11] = label("It would be simple to alter the design by adding a piece of silk to the wooden frame.", 1124, 379),
}
got = {}
poll()
assert(#got == 1 and got[1].title == "Clockwork book" and got[1].number == nil, "one page: " .. #got)
local sheet = {}
for _, paragraph in ipairs(got[1].paragraphs) do sheet[#sheet + 1] = paragraph.text end
sheet = table.concat(sheet, " | ")
local leftAt, rightAt = sheet:find("Making a clockwork toy", 1, true), sheet:find("It would be simple", 1, true)
assert(leftAt and rightAt and leftAt < rightAt and sheet:find("The clockwork mechanism.", 1, true),
  "both sides, the left first: " .. sheet)
interfaces[503] = nil
poll()

-- The Books tab's scan. A quest's window isn't looked for without it.
local scanEnded = 0
Documents.onScanEnded = function() scanEnded = scanEnded + 1 end
local function showDossier()
  dossier[8].content = "Bre'egth: Aggressive female ork found patrolling Zanaris near the windmill."
  interfaces[972] = dossier
end
readItem("Fairy dossier", 18675)
showDossier()
got = {}
poll()
assert(#got == 0 and not Documents.scanning(), "no scan: the dossier not read")
-- Scanning: found and read, still named after the item read before, however long ago.
for _ = 1, 20 do poll() end
Documents.setScanning(true)
poll()
assert(#got == 1 and got[1].title == "Fairy dossier", "scanning: read, named after the item: " .. titles())
-- A click inside it (its next button) keeps the scan going.
act({ actionEntryType = 1, actionType = 57, fullText = "Next", subjectText = "",
  componentData = { component = { interfaceID = 972, staticID = 2 } } })
assert(Documents.scanning() and scanEnded == 0, "a click inside it: still scanning")
-- A click anywhere else ends it, as it ends a conversation.
act({ actionEntryType = 0, actionType = 23, subjectText = "" })
assert(not Documents.scanning() and scanEnded == 1, "a click away: ended, told once")
-- So does the window closing.
interfaces[972] = nil
poll()
showDossier()
Documents.setScanning(true)
poll()
interfaces[972] = nil
poll()
assert(not Documents.scanning() and scanEnded == 2, "the window closed: ended")
-- Turned off by the player: not told back, and the dossier no longer read though it's still open.
showDossier()
Documents.setScanning(true)
poll()
Documents.setScanning(false)
assert(scanEnded == 2, "turned off by the player: not told")
dossier[8].content = "Grubfoot: A young goblin, last seen near the market of Zanaris at dusk."
got = {}
poll()
assert(#got == 0, "turned off: the open dossier no longer read")
-- A scan started long after the last click, while an empty window (as RAND_BOOK stays) is the one watched: the
-- dossier still found.
interfaces[972] = nil
interfaces[637] = stale -- (a common window left loaded with nothing in it)
poll()
for _ = 1, 20 do poll() end
-- (the dossier opened from the item, then a page turned in it: the item still what opened it)
readItem("Fairy dossier", 18675)
showDossier()
act({ actionEntryType = 1, actionType = 57, fullText = "Next", subjectText = "",
  componentData = { component = { interfaceID = 972, staticID = 2 } } })
for _ = 1, 20 do poll() end
got = {}
poll()
assert(#got == 0, "no scan: the empty window still the one watched")
Documents.setScanning(true)
poll()
assert(#got == 1 and got[1].title == "Fairy dossier", "a scan: found past the empty window: " .. titles())
Documents.setScanning(false)
interfaces[972], interfaces[637] = nil, nil
poll()
-- Started before the document is open: the click that opens it, or any other, doesn't end a scan that hasn't found
-- anything yet. Once it has, a click away does.
Documents.setScanning(true)
poll()
act({ actionEntryType = 0, actionType = 23, subjectText = "" })
readItem("Fairy dossier", 18675)
assert(Documents.scanning() and scanEnded == 2, "nothing found yet: clicks don't end it")
showDossier()
got = {}
poll()
assert(#got == 1 and got[1].title == "Fairy dossier", "found once it opens: " .. titles())
act({ actionEntryType = 0, actionType = 23, subjectText = "" })
assert(not Documents.scanning() and scanEnded == 3, "found, then a click away: ended")
interfaces[972] = nil
poll()
-- The common windows are watched with no scan.
interfaces[220] = scroll
got = {}
poll()
assert(#got == 1, "a common window: read without a scan")
interfaces[220] = nil
poll()
Documents.onScanEnded = none

-- Wrapped lines are joined into paragraphs, blank lines break them and "-- Heading --" lines are headings.
local function paragraphsOf(texts)
  local window = {}
  for i, text in ipairs(texts) do window[i - 1] = label(text, 100, 50 + i * 16) end
  window[20] = label("", 0, 0); window[20].type = 99; window[20].children = { label("Scroll", 120, 10, 0, 14) }
  interfaces[220] = window
  got = {}
  poll()
  interfaces[220] = nil
  poll()
  assert(#got == 1, "one page: " .. #got)
  return got[1].paragraphs
end
local p = paragraphsOf({ "-- Ticker --", "", "Tick! This device can count", "whatever you want; just tick",
  "it, check the count whenever", "you like and announce it to", "your friends when you need",
  "to. You must reset the ticker", "before you put it in your", "bank.", "", "" })
assert(#p == 2, "ticker paragraphs")
assert(p[1].text == "Ticker" and p[1].heading == true, "heading")
assert(p[2].text == "Tick! This device can count whatever you want; just tick it, check the count whenever you like "
  .. "and announce it to your friends when you need to. You must reset the ticker before you put it in your bank.", "body")
local q = paragraphsOf({ "-- Voting Hat and Counting", "Orb --", "You can change the hat", "colour of a well-", "known hat." })
assert(q[1].text == "Voting Hat and Counting Orb", "wrapped heading")
assert(q[2].text == "You can change the hat colour of a well-known hat.", "hyphen join")

-- An indexed book: its "Index" button is left out of the text except on the index page, where the chapter buttons show.
local function readIndexed(chapter)
  local window = {}
  window[0] = label("", 0, 0); window[0].type = 99; window[0].children = { label("Captain's Journal", 120, 10, 0, 14) }
  window[1] = label("The prison is all but empty. All have died", 100, 66)
  window[2] = label("screaming as they made the sacrifice.", 100, 82)
  if chapter then window[62] = label(chapter, 100, 300) end
  window[117] = label("Index", 100, 360)
  interfaces[958] = window
  got = {}
  poll()
  interfaces[958] = nil
  poll()
  local texts = {}
  for _, g in ipairs(got) do for _, paragraph in ipairs(g.paragraphs) do texts[#texts + 1] = paragraph.text end end
  return table.concat(texts, " / ")
end
local indexedText = readIndexed(nil)
assert(indexedText:find("sacrifice", 1, true) and not indexedText:find("Index", 1, true), "a page: no Index: " .. indexedText)
indexedText = readIndexed("Willing Sacrifice")
assert(indexedText:find("Willing Sacrifice", 1, true) and indexedText:find("Index", 1, true),
  "the index page keeps it: " .. indexedText)
print("ok")
