-- A game without the default fonts (Noto Sans, Cinzel): the first font it has is used, at a size that font comes in,
-- when the settings load and again when the defaults are restored.
id = { VarPlayer = {}, Font = setmetatable({ VERDANA_11PT_REGULAR = 211, VERDANA_13PT_REGULAR = 213 },
    { __index = function() return -1 end }) }
var = { VarPlayer = {} }
config = { Font = { FromID = function() return { baseline = 0 } end } }
PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
local Settings = require("src/data/settings")
Settings.onChanged = function() end
local function usesVerdana(when)
    local values = Settings.values
    assert(values.textFamily == 5 and values.nameFamily == 5, "Verdana " .. when .. ": " .. values.textFamily)
    assert(values.textSize == 15 and values.nameSize == 15, "at a size it comes in: " .. values.textSize)
    assert(Settings.textFont(false).id == 213 and Settings.nameFont().id == 213, "the nearest font the game has")
end
Settings.load("x")
usesVerdana("at load")
Settings.set("textSize", 11)
Settings.restoreDefaults(false)
usesVerdana("after restoring the defaults")
print("ok")
