-- The Dialogue tab as drawn: a collapsed panel's title in its speaker's colour (the player's, an NPC's) or the
-- game message colour, and a generic options prompt heading unpicked options in place of the player's name.
local F = require("tests/reader_fixture")()
local pages, Settings, History, Reader = F.pages, F.Settings, F.History, F.Reader
Settings.values.dialogueMode = "reader"
F.init()
local NameColours = require("src/ui/name_colours")

History.addLine({ role = "npc", speaker = "Hans", text = "Hi." }, true)
History.addLine({ role = "player", speaker = "Zezima", text = "Hmm." }, true)
History.addLine({ role = "message", speaker = "", text = "You find a coin." }, true)
-- The newest conversation (expanded): options under a generic prompt.
History.addLine({ role = "npc", speaker = "Ted", text = "Hello." }, true)
local ask = { role = "options", speaker = "Zezima", text = "What would you like to say?", options = { "Hi.", "Bye." } }
History.addLine(ask, false)
Reader.show()
local function settle() for _ = 1, 3 do Reader.onFrame(0.5) end end
settle()

local function labels()
    local list = {}
    for _, c in ipairs(pages[1].content.children) do
        if not c.destroyed and type(c.content) == "string" then list[#list + 1] = c end
    end
    table.sort(list, function(a, b) return a.y < b.y end)
    return list
end
local function label(text)
    for _, c in ipairs(labels()) do
        if c.content == text then return c end
    end
    return nil
end
-- The label drawn just above another (the last of that text).
local function above(text)
    local previous, found = nil, nil
    for _, c in ipairs(labels()) do
        if c.content == text then found = previous end
        previous = c
    end
    return found
end
local function shown()
    local list = {}
    for _, c in ipairs(labels()) do list[#list + 1] = c.content end
    return table.concat(list, " | ")
end

-- Collapsed panels' titles: the player's in the player's colour, an NPC's in its own, a game message's in the
-- message colour.
local v = Settings.values
assert(label("Zezima") and label("Zezima").rgba == v.playerColour, "player's title: " .. shown())
assert(label("Hans") and label("Hans").rgba == NameColours.npcColour("Hans"), "an NPC's title")
assert(label("Game message") and label("Game message").rgba == v.messageColour, "game message")
-- NPC colours off: an NPC's title in the accent colour, the player's still in the player's colour.
Settings.set("npcNameColours", false)
settle()
assert(label("Hans").rgba == v.accentColour, "an NPC's title, NPC colours off")
assert(label("Zezima").rgba == v.playerColour, "player's title, NPC colours off")

-- A generic prompt heads the options instead of the player's name, and isn't a line of the text.
local heading = above("1. Hi.")
assert(heading ~= nil and heading.content == "What would you like to say?", "the prompt heads the options: " .. shown())
assert(above("What would you like to say?").content == "Hello.", "not shown as a line too: " .. shown())
-- A real question stays in the text, and the player's name heads the options.
ask.text = "Are you sure?"
History.lineChanged(ask)
Reader.dialogueChanged()
settle()
assert(above("1. Hi.").content == "Zezima" and above("Zezima").content == "Are you sure?",
    "a real question: " .. shown())
-- An option picked: the prompt not shown.
ask.text, ask.chosen = "What would you like to say?", 1
History.lineChanged(ask)
Reader.dialogueChanged()
settle()
assert(label("What would you like to say?") == nil and label("1. Hi.") ~= nil, "an option picked: " .. shown())
print("ok")
