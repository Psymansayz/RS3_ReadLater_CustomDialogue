-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")({ sampleLines = true })
local pages, Settings, History, Reader = F.pages, F.Settings, F.History, F.Reader
Settings.values.dialogueMode = "reader" -- (written when this defaulted to off)
F.init()

-- A paragraph break before each new speaker's name in the transcript: the paragraph spacing and a
-- blank line of text; lines from the same speaker as before.
History.addLine({ role = "npc", speaker = "Ted", text = "One." }, true)
History.addLine({ role = "npc", speaker = "Ted", text = "Two." }, false)
History.addLine({ role = "player", speaker = "Zezima", text = "Three." }, false)
History.addLine({ role = "npc", speaker = "Ted", text = "Four." }, false)
-- A pair box naming an NPC and the player: each name in its own colour.
Settings.values.npcNameColours = true
History.addLine({ role = "npc", speaker = "Snotgut and Zezima", text = "Five.",
    speakers = { { name = "Snotgut" }, { name = "Zezima", player = true } } }, false)
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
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
local line = Settings.font(false).size + 4 + 2 -- (a line of text in these mocks, as Flow.Measure gives it)
local one, two, three, four = label("One."), label("Two."), label("Three."), label("Four.")
local zezima, ted2 = label("Zezima"), label("Ted", three)
-- The same speaker: as before (spacing and the small space in place of the name).
local repeatGap = math.floor(line * 0.24)
assert(two.y - (one.y + one.height) == gap + repeatGap, ("same speaker: %d"):format(two.y - (one.y + one.height)))
-- A new speaker: a paragraph break before the name.
assert(zezima.y - (two.y + two.height) == gap + line, ("before a new name: %d"):format(zezima.y - (two.y + two.height)))
assert(ted2.y - (three.y + three.height) == gap + line, "and back to the first speaker")
-- The name and its line: together, as before.
assert(three.y == zezima.y + zezima.height, "a name right above its line")
local State = require("src/ui/reader_state")
local pairName = ("<col=%06x>Snotgut</col> and <col=%06x>Zezima</col>"):format(require("src/ui/name_colours").npcColour("Snotgut") >> 8,
    Settings.values.playerColour >> 8)
label(pairName) -- (errors if it isn't there)
print("ok")
