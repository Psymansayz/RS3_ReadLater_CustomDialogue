-- The dialogue box's chat heads (Capture.heads: the box's head model components and who is speaking),
-- read into plain values: model type and id, animation, view distance and projection.
--
-- Workaround: copying the game's engine objects onto the plugin's models crashed the game; so only plain
-- values are passed on, never the game's own objects. Reading the game's components is the boundary:
-- it is guarded, and what comes out is trusted from here on.

local Heads = {}

Heads.PLAYER_HEAD = 3 -- the ui.ModelType of the player's own head

-- One box head ({ component, speaker }) as plain values, or nil if it can't be read.
local function read(head)
    local native = head.component
    local values = { speaker = head.speaker }
    local ok = pcall(function()
        values.modelType, values.id, values.anim = tonumber(native.modelType), native.modelID1, native.animID
        values.view, values.ortho = native.viewDistance, native.orthographic == true
    end)
    if not ok then return nil end
    -- The player's own head: the local player (the box's id is an index into the box's players). The
    -- player's panel can also hold a second NPC (a box of two NPCs), which keeps its id.
    if values.modelType == Heads.PLAYER_HEAD then values.id = -1 end
    return values
end

-- A list of box heads as plain values (those that can't be read left out).
function Heads.read(list)
    local result = {}
    for _, head in ipairs(list or {}) do
        local values = read(head)
        if values then result[#result + 1] = values end
    end
    return result
end

return Heads
