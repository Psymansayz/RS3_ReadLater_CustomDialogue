-- The local player, as the game reports them.

local TextClean = require("src/data/text_clean")

local GamePlayer = {}

-- The player's display name as plain text, read once at load because it can't change while the plugin runs.
GamePlayer.name = TextClean.plain(Player.GetEntity().displayName)

return GamePlayer
