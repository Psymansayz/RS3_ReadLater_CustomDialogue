-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")({ sampleLines = true })
local pages, Settings, Reader = F.pages, F.Settings, F.Reader
Settings.values.gameBackground = false -- (the colour behind the dialogue, as these checks start from)
Settings.values.dialogueMode = "reader" -- (written when this defaulted to off)
F.init()

-- Text shadow: only light text on a light background. The reader's own background is dark: none.
-- The panel standing in for the game's dialogue box (the current dialogue window's background, light
-- by default) gives its light text one.
local OptionButtons = package.loaded["src/game/option_buttons"]
Settings.values.dialogueMode = "native" -- (the box not replaced)
local inProgress = false
require("src/game/capture").inConversation = function() return inProgress end
local BoxStateStub = require("src/game/box_state")
local boxRecentlyUp = BoxStateStub.recentlyUp
BoxStateStub.recentlyUp = function() return inProgress or boxRecentlyUp() end -- (its box up while it goes)
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
local function labels()
    local found = {}
    for _, c in ipairs(pages[1].content.children) do
        if not c.destroyed and type(c.content) == "string" then found[#found + 1] = c end
    end
    return found
end
local function label(text)
    for _, c in ipairs(labels()) do if c.content == text then return c end end
    error("no label " .. text)
end
for _, c in ipairs(labels()) do assert(c.isShadowed == false, "no shadow on the dark reader: " .. c.content) end

-- Standing in for the game's box (replace native dialogue UI, no window of its own): Bob's is the
-- dialogue in progress, in the current dialogue's text colour (light here, to need a shadow).
Settings.values.activeTextColour = 0xF0F0F0FF
require("src/data/settings").values.dialogueMode = "reader"
Settings.values.dialogueMode = "reader"
inProgress = true
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(label("Axes!").isShadowed == true, "light text on its light background: a shadow")
assert(label("Hello there, friend.").isShadowed == false, "the other panels: none")
-- A dark background for it: no shadow.
Settings.values.activeBackground = 0x202020FF
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(label("Axes!").isShadowed == false, "light text on a dark background: none")
-- Dark text on the light one: none.
Settings.values.activeBackground = 0xCCBA9AFF
Settings.values.activeTextColour = 0x202020FF
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(label("Axes!").isShadowed == false, "dark text on a light background: none")
print("ok")
