-- The option buttons' debug hooks, used only in debug builds. They log how the game's dialogue box and its buttons
-- are found and laid under the reader to the console (ALT + `).

local Dev = require("src/dev")

local OptionButtonsDebug = {}

-- Leaves the moved chat area visible under the reader, to see where the game draws it.
OptionButtonsDebug.showMoved = false

-- TEMPORARY (BUTTONIDS): logs once per options box the buttons found by the game's names beside those the layout
-- match picks, to confirm the names give the same buttons.
local function staticsOf(buttons)
    if buttons == nil then return "none" end
    local statics = {}
    for index, button in ipairs(buttons) do statics[index] = tostring(button.staticID) end
    return table.concat(statics, ",")
end
function OptionButtonsDebug.buttonIDs(interfaceID, named, layout)
    local byName, byLayout = staticsOf(named), staticsOf(layout)
    Dev.log(("BUTTONIDS|%d named %s layout %s%s"):format(interfaceID, byName, byLayout,
        (named ~= nil and byName ~= byLayout) and " DIFFERENT" or ""))
end

return OptionButtonsDebug
