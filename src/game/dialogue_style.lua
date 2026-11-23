-- The game's own dialogue style: whether its "use full screen dialogue boxes" setting is on.

local GameIDs = require("src/game/game_ids")

local DialogueStyle = {}

-- The setting is bit 23 of the variable OPTION_TOGGLE3 (seen in game: it went 8397073 <-> 8465 as the setting was
-- toggled, set while on, and read on every login). The variable is watched through Event.VarTransmit (main.lua),
-- by its id.
local FULL_SCREEN_BIT = 1 << 23
DialogueStyle.VARIABLE = GameIDs.variable("OPTION_TOGGLE3")

-- Whether the game's full-screen dialogue boxes are on, or nil if the game doesn't know the variable by this name.
function DialogueStyle.fullScreen()
    local value = GameIDs.playerValue("OPTION_TOGGLE3")
    if value == nil then return nil end
    return value & FULL_SCREEN_BIT ~= 0
end

return DialogueStyle
