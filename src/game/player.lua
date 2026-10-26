-- The local player, as the game reports them.

local TextClean = require("src/data/text_clean")

local GamePlayer = {}

-- The player's display name as plain text, or "" while there's no player (the lobby, the login screen).
function GamePlayer.name()
    local ok, name = pcall(function() return Player.GetEntity().displayName end)
    return ok and TextClean.plain(name) or ""
end

return GamePlayer
