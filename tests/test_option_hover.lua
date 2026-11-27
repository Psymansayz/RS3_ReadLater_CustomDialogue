-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")({ sampleLines = true })
local pages, page, Settings, History, Reader = F.pages, F.page, F.Settings, F.History, F.Reader
F.init()
F.Settings.values.optionButtons = false -- (plain options, as these checks were written for)

-- Options open in game, picked in the reader: the option under the mouse (told by its game button)
-- goes bold, or in a font with no bold, changes colour.
local OptionButtons = package.loaded["src/game/option_buttons"]
require("src/data/settings").values.dialogueMode = "reader"
Settings.values.dialogueMode = "reader"
Settings.values.optionColour = 0xFFFFFFFF -- (written with white options)
require("src/game/capture").inConversation = function() return true end
History.addLine({ role = "choice", speaker = "", text = "Select an Option", options = { "Who are you?", "Bye." } })
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
local page = pages[1]
local function optionLabel(prefix)
    for i = #page.content.children, 1, -1 do
        local c = page.content.children[i]
        if not c.destroyed and type(c.content) == "string" and c.content:sub(1, #prefix) == prefix then return c end
    end
end
local body, bold = Settings.font(false), Settings.font(true)
assert(bold.id ~= body.id, "this font has a bold")
local first = optionLabel("1. ")
local colour = first.rgba
OptionButtons.onHover(1, true)
assert(first.font == bold.id and first.rgba == colour, "bold, same colour")
OptionButtons.onHover(1, false)
assert(first.font == body.id, "back")

-- A font with no bold (its bold is itself): a colour instead.
local realFont = Settings.font
Settings.font = function() return body end
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
first = optionLabel("1. ")
local second = optionLabel("2. ")
assert(first.rgba == Settings.values.optionColour, "in the options' colour to start")
OptionButtons.onHover(1, true)
assert(first.rgba == 0xAAAAAAFF and first.font == body.id, ("white darkened by a third: %08x"):format(first.rgba))
Settings.values.optionColour = 0x203040FF
OptionButtons.onHover(1, true)
assert(first.rgba == 0x8F979FFF, ("a dark colour lightened halfway: %08x"):format(first.rgba))
Settings.values.optionColour = 0xFFFFFFFF
assert(second.rgba == Settings.values.optionColour, "the other unchanged")
OptionButtons.onHover(1, false)
assert(first.rgba == Settings.values.optionColour, "back to the options' colour")
Settings.font = realFont
print("ok")
