-- The chat head camera (src/ui/head_view.lua): each kind's sideways shift centres its head turned the way its kind's
-- heads turn (tuned on its kind's side), mirrored for a head turned the other way, as an NPC on the player's side is.
ui = { ModelType = { NPC_HEAD = 1, PLAYER_HEAD = 2 } }
Vector3 = { new = function(x, y, z) return { x = x, y = y, z = z } end }
local HeadView = require("src/ui/head_view")

local function slot(modelType, side)
    local s = { modelType = modelType, side = side, view = 2150, fit = 1, cameraID = 1,
        group = { UpdateCamera = function() end } }
    s.camera = {
        SetLookAt = function(_, at) s.lookAt = at end,
        SetPosition = function(_, at) s.position = at end,
        SetClipPlanes = function(_, near, far) s.near, s.far = near, far end,
    }
    HeadView.placeCamera(s)
    return s
end

local npcLeft = slot(1, "npc")
local npcRight = slot(1, "player")
-- Mirrored: the same shift across the view, the other way, and the camera round the other side.
assert(math.abs(npcLeft.lookAt.x + npcRight.lookAt.x) < 1e-6, ("aim mirrored: %f vs %f")
    :format(npcLeft.lookAt.x, npcRight.lookAt.x))
assert(math.abs(npcLeft.position.x + npcRight.position.x) < 1e-6 and npcLeft.position.z == npcRight.position.z,
    "camera mirrored")
-- The player's head on its own side: its own camera, unchanged by the fix (its shift as tuned).
local player = slot(2, "player")
local yaw = math.rad(HeadView.CAMERAS.player.yaw)
assert(math.abs(player.lookAt.x - HeadView.CAMERAS.player.shift * math.cos(yaw)) < 1e-6, "the player's as tuned")
-- An NPC on its own side: as tuned.
local npcYaw = math.rad(-HeadView.CAMERAS.npc.yaw)
assert(math.abs(npcLeft.lookAt.x - HeadView.CAMERAS.npc.shift * math.cos(npcYaw)) < 1e-6, "the NPC's as tuned")
-- The clip planes round the head wherever the camera is, even far back (a box much taller than it is wide).
local far = { modelType = 1, side = "npc", view = 2150, fit = 6, cameraID = 1, group = { UpdateCamera = function() end } }
far.camera = { SetLookAt = function() end, SetPosition = function() end,
    SetClipPlanes = function(_, near, farPlane) far.near, far.far = near, farPlane end }
HeadView.placeCamera(far)
assert(far.near < far.distance - 500 and far.far > far.distance + 500, ("the head inside the clip planes: %s..%s, at %s")
    :format(far.near, far.far, far.distance))
-- A camera without clip planes (an older client): placed all the same.
local plain = { modelType = 1, side = "npc", view = 2150, fit = 1, cameraID = 1, group = { UpdateCamera = function() end },
    camera = { SetLookAt = function() end, SetPosition = function() end } }
HeadView.placeCamera(plain)
assert(plain.distance ~= nil, "placed")
print("ok")
