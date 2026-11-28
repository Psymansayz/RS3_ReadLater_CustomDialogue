-- A box still showing the line already captured is skipped before the line is built: the player's name is
-- read only for a new line, and an open book's paragraphs are worked out only for a new view.
local LABEL = 4
local function label(text, x, y)
    return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = x, y = y }, height = 20 }
end
local nameReads = 0
Player = { GetEntity = function() nameReads = nameReads + 1 return { displayName = "Hero" } end }
local interfaces = require("tests/box_fixture")()
local C = require("src/game/capture")
require("tests/callback_stubs")()
local Chatbox = require("src/game/chatbox")
Chatbox.hasAccess = true -- (chat access granted, as main.lua reports it)
local Documents = require("src/game/documents")
Documents.onRead = function() end
local function poll() C.readBox(C.boxOnScreen()) C.onServerTick() Chatbox.onServerTick() Documents.onServerTick() end -- (as main.lua's server tick)
local lines, pages = {}, {}
C.onLine = function(line) lines[#lines + 1] = line end
Documents.onBookPage = function(title, number, paragraphs) pages[#pages + 1] = { title = title, number = number } end

-- Speech: the name is read once, for the new line.
interfaces[1184] = { [4] = label("Bob", 0, 0), [10] = label("<col=ff0000>Hello</col> there.", 0, 20) }
poll()
assert(#lines == 1 and lines[1].markup == "<col=ff0000>Hello</col> there.", "captured with its markup")
local reads = nameReads
for _ = 1, 5 do poll() end
assert(#lines == 1, "not captured again")
assert(nameReads == reads, "the same line doesn't read the player's name: " .. nameReads - reads)

-- Options: the same.
interfaces[1184] = nil
interfaces[1188] = { [3] = label("Select an Option", 0, 0), [5] = label("Yes", 0, 20), [6] = label("No", 0, 40) }
poll()
assert(#lines == 2 and lines[2].role == "options", "options captured")
reads = nameReads
for _ = 1, 5 do poll() end
assert(#lines == 2 and nameReads == reads, "the same options don't read the player's name")

-- A book: one report per view, with its title worked out.
interfaces[1188] = nil
interfaces[960] = { [79] = label("A Tale", 0, 0), [77] = label("1", 10, 300), [30] = label("Once upon a time.", 10, 50) }
poll() -- (its first view skipped: the window can still show the page it was left on)
poll()
assert(#pages == 1 and pages[1].title == "A Tale" and pages[1].number == 1, "page reported")
for _ = 1, 5 do poll() end
assert(#pages == 1, "the same view isn't reported again")
interfaces[960][30] = label("The end.", 10, 50)
poll()
assert(#pages == 2, "a new view is")
print("ok")
