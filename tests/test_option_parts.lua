-- An options box whose option texts the game names (CHOICE_V2's OPTION_TEXT_1 to _5, seen in game: labels holding
-- the text, the unused rows hidden): only those parts and its prompt are read, not every part of the box.
local LABEL = 4
local reads = {} -- static id -> times read
local function label(text, y, shown)
    return { type = LABEL, visibleGlobal = shown ~= false, content = text, xyGlobal = { x = 0, y = y }, height = 20,
        interfaceID = 1188, IterateDynamicComponents = function() end }
end
local interfaces = {}
-- (a box's outer part always shown)
require("tests/box_fixture")({ boxes = function() return interfaces end, player = "Mage Lady", noDynamic = true,
    onRead = function(i, s) if i == 1188 then reads[s] = (reads[s] or 0) + 1 end end,
    outer = function(i)
        return { interfaceID = i, parent = { interfaceID = 1477 }, visibleGlobal = true, width = 506, height = 130,
            IterateDynamicComponents = function() end }
    end })
-- (the option texts at statics 6, 11, 16, 21, 26, by the game's names)
local TEXT = { 6, 11, 16, 21, 26 }
for index, staticID in ipairs(TEXT) do
    id.Component["CHOICE_V2__OPTION_TEXT_" .. index] = (1188 << 16) | staticID
end
local C = require("src/game/capture")
require("tests/callback_stubs")()
local lines = {}
C.onLine = function(line) lines[#lines + 1] = line end

-- Three options; rows 4 and 5 hidden, still holding old text. Another label in the box (not an option part) isn't read.
interfaces[1188] = {
    [3] = label("Select an Option", 0), -- (BORDER: the prompt)
    [TEXT[1]] = label("Bank", 20), [TEXT[2]] = label("PIN", 40), [TEXT[3]] = label("Collect", 60),
    [TEXT[4]] = label("Old option", 80, false), [TEXT[5]] = label("Older option", 100, false),
    [50] = label("Not an option", 120),
}
C.readBox(C.boxOnScreen())
assert(#lines == 1 and lines[1].role == "options", "the options read")
local options = lines[1].options
assert(#options == 3 and options[1] == "Bank" and options[2] == "PIN" and options[3] == "Collect",
    "its shown option texts, in order: " .. table.concat(options, ", "))
assert(reads[50] == nil, "the box's other parts aren't read")
-- Its options read again (the same box): still only its named parts.
C.readBox(C.boxOnScreen())
assert(#lines == 1 and reads[50] == nil, "the same box, its named parts only")
-- Its option texts' ids given to the option buttons, for Quest Helper's highlights (OptionButtons.pickableInterface).
local OptionButtons = require("src/game/option_buttons")
require("src/data/settings").values.dialogueMode = "reader"
local interfaceID, optionIDs = OptionButtons.pickableInterface(lines[1])
assert(interfaceID == 1188 and optionIDs ~= nil and optionIDs[1] == 6 and optionIDs[5] == 26, "option ids told")
print("ok")
