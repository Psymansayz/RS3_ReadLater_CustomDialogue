-- The game's own dialogue style, which is whether its "use full screen dialogue boxes" setting is on.

local GameIDs = require("src/game/game_ids")

local DialogueStyle = {}

-- The setting is one bit of a player variable, which main.lua watches for changes by its id.
local FULL_SCREEN_BIT = 1 << 23
DialogueStyle.VARIABLE_ID = GameIDs.variable("OPTION_TOGGLE3")

-- Whether the game's full-screen dialogue boxes are on, or nil if the game doesn't know the setting.
function DialogueStyle.fullScreen()
    local value = GameIDs.playerValue("OPTION_TOGGLE3")
    if value == nil then return nil end
    return value & FULL_SCREEN_BIT ~= 0
end

return DialogueStyle
