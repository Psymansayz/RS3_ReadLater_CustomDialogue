local F = require("tests/reader_fixture")({ sampleLines = true })
local pages, Settings, History, Reader = F.pages, F.Settings, F.History, F.Reader
Settings.values.dialogueMode = "reader" -- (written when this defaulted to off)
F.init()

-- Each new speaker's name in the transcript comes after the paragraph spacing alone, with no blank line (the name sets
-- the lines apart); lines from the same speaker as before.
History.addLine({ role = "npc", speaker = "Ted", text = "One." }, true)
History.addLine({ role = "npc", speaker = "Ted", text = "Two." }, false)
History.addLine({ role = "player", speaker = "Zezima", text = "Three." }, false)
History.addLine({ role = "npc", speaker = "Ted", text = "Four." }, false)
-- A pair box naming an NPC and the player: each name in its own colour.
Settings.values.npcNameColours = true
History.addLine({ role = "npc", speaker = "Snotgut and Zezima", text = "Five.",
    speakers = { { name = "Snotgut" }, { name = "Zezima", player = true } } }, false)
-- An older conversation, collapsed, whose preview line has the game's colours.
History.conversations[2].lines[1].markup = "Hello <col=ff0000>there</col>, friend."
Reader.show()
for _ = 1, 3 do Reader.onFrame(0.5) end
local labels = {}
for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and type(c.content) == "string" then labels[#labels + 1] = c end
end
local function label(text, after)
    for _, c in ipairs(labels) do
        if c.content == text and (after == nil or c.y > after.y) then return c end
    end
    error("no label " .. text)
end
local gap = Settings.values.paragraphGap
assert(gap == 3, "paragraph spacing 3")
local line = Settings.textFont(false).size + 4 + 2 -- (a line of text in these mocks, as Flow.measure gives it)
local one, two, three, four = label("One."), label("Two."), label("Three."), label("Four.")
local zezima, ted2 = label("Zezima"), label("Ted", three)
-- The same speaker: as before (spacing and the small space in place of the name).
local repeatGap = math.floor(line * 0.24)
assert(two.y - (one.y + one.height) == gap + repeatGap, ("same speaker: %d"):format(two.y - (one.y + one.height)))
-- A new speaker: only the paragraph spacing before the name.
assert(zezima.y - (two.y + two.height) == gap, ("before a new name: %d"):format(zezima.y - (two.y + two.height)))
assert(ted2.y - (three.y + three.height) == gap, "and back to the first speaker")
-- The name and its line: together, as before.
assert(three.y == zezima.y + zezima.height, "a name right above its line")
local State = require("src/ui/reader_state")
local pairName = ("<col=%06x>Snotgut</col> and <col=%06x>Zezima</col>"):format(require("src/ui/name_colours").npcColour("Snotgut") >> 8,
    Settings.values.playerColour >> 8)
label(pairName) -- (errors if it isn't there)
-- A collapsed panel's preview keeps the game's colours too, as its expanded lines do.
label("Hello <col=ff0000>there</col>, friend.") -- (errors if it isn't there)
print("ok")
