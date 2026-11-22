-- The local player, as the game reports them.

local TextClean = require("src/data/text_clean")

local GamePlayer = {}

local function readName()
    return Player.GetEntity().displayName
end

-- The player's display name as plain text, or "" while there's no player (the login screen). Read from the game
-- once and kept: it only changes through the lobby, which restarts the plugin.
local known = nil
function GamePlayer.name()
    if known ~= nil then return known end
    local ok, name = pcall(readName)
    name = ok and TextClean.plain(name) or ""
    if name ~= "" then known = name end
    return name
end

return GamePlayer
