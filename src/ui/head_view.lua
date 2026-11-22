-- A chat head drawn in a box of its own: the dialogue box's head copied into a model (Capture.heads gives each as
-- plain values: modelType, id, anim, ortho, view), with a camera round it that sees it from the game's angle. Shared
-- by the chat head panels (src/ui/chat_heads.lua) and the Native + dialogue box (src/ui/native_plus.lua).
--
-- Workaround: a model's rotation can't be read or set by plugins, so each head is drawn in a model group whose camera
-- goes round the head to see it from the game's angle (CAMERAS, matched by eye).
-- Workaround: copying the game's engine objects onto these models crashed the game, so only plain numbers are kept.

local HeadView = {}

-- The camera round a head. The game's dialogue box shows heads turned towards the text: the NPC's to the right, the
-- player's to the left. SIDE is the way each side's heads turn (a second NPC on the player's side, from a box of two
-- NPCs, turns the same way as the player). The rest is by the kind of head, matched to the game's heads by eye:
--   yaw: how far the camera goes round (degrees); pitch: how far it looks down (degrees);
--   size: how big (the camera moves closer);
--   shift, height: the camera and its aim moved sideways and up together, to centre the head.
local SIDE = { npc = -1, player = 1 }
HeadView.CAMERAS = {
    npc = { yaw = 30, pitch = 10, size = 0.5, shift = -200, height = 100 },
    player = { yaw = 23, pitch = 5, size = 0.65, shift = 250, height = 200 },
}
local CAMERAS = HeadView.CAMERAS
local FOV = 30
-- The camera's clip planes, by its distance from the head: near at CLIP_NEAR of it, far at CLIP_FAR of it and
-- CLIP_MARGIN more (a head is a few hundred units across).
local CLIP_NEAR, CLIP_FAR, CLIP_MARGIN = 0.1, 3, 2000
local PLAYER_TILT = 1.3 -- the player's head looks up and down this much more following the screen

-- Places a slot's camera: slot.side ("npc" or "player"), slot.modelType, slot.view (the game's view distance for this
-- head) and slot.fit (how much further back for the head to fit its box: the field of view spans the box's height, so
-- a box narrower than it is tall is fitted to its width instead). slot.scale, if set, draws the head that much bigger
-- (less than 1: smaller). slot.lift (HeadView.place) moves the head that many interface units up its box. slot.yaw,
-- if set, is how far it turns (degrees) instead of its kind's yaw, without moving it sideways.
-- slot.turn, if set, is how far the head turns instead of its side's way, as a multiple of its yaw: -1 right (as the
-- NPC's), 0 facing the screen, 1 left (as the player's). slot.tilt, likewise, how far it looks down (up if less than
-- 0) beyond its pitch.
function HeadView.placeCamera(slot)
    if slot.side == nil then return end -- (no head yet: placed when it gets one, HeadView.show)
    local isPlayer = slot.modelType == ui.ModelType.PLAYER_HEAD
    local camera = isPlayer and CAMERAS.player or CAMERAS.npc
    local side = SIDE[slot.side]
    local turn = slot.turn or side
    local tilt = (slot.tilt or 0) * (isPlayer and PLAYER_TILT or 1)
    local yaw, pitch = math.rad((slot.yaw or camera.yaw) * turn), math.rad(camera.pitch + camera.yaw * tilt)
    local distance = slot.view / camera.size * slot.fit / (slot.scale or 1)
    slot.distance = distance
    -- Sideways, across the camera's view: (cos yaw, 0, sin yaw). The shift centres the head turned the way its kind's
    -- heads turn (an NPC's to the right, the player's to the left: the side its camera was tuned on), so it goes with
    -- the turn: none facing the screen, mirrored turned the other way (an NPC on the player's side).
    local tunedSide = isPlayer and SIDE.player or SIDE.npc
    local shift = camera.shift * turn / tunedSide
    local x, z = shift * math.cos(yaw), shift * math.sin(yaw)
    -- The lift, in the scene's units at the head (the field of view spans the box's height at that distance): the
    -- camera and its aim moved down by it, so the head shows higher.
    local height = camera.height
    if (slot.lift or 0) ~= 0 then
        height = height - slot.lift * 2 * distance * math.tan(math.rad(FOV) / 2) / math.max(1, slot.boxHeight)
    end
    local view = slot.camera
    view:SetLookAt(Vector3.new(x, height, z), 0)
    -- As if the head had nodded by pitch (round its own ear-to-ear axis) and then turned by yaw, as the game's heads
    -- are: the camera goes round by the reverse, the yaw first, then the pitch round the head's ear-to-ear axis (x).
    -- Rising straight up instead (a tilt round the screen's axis) would look different on a turned head.
    view:SetPosition(Vector3.new(x + distance * math.sin(yaw),
        height + distance * math.cos(yaw) * math.sin(pitch),
        z - distance * math.cos(yaw) * math.cos(pitch)), 0)
    -- Workaround: a head in a box much taller than it is wide (Native + cuts it off only at the window's edges) has
    -- its camera far back, and vanished past the camera's default far limit; so the limits are set round the head
    -- wherever the camera is. (Guarded: an older client's camera has no clip planes, and is placed all the same.)
    pcall(function() view:SetClipPlanes(distance * CLIP_NEAR, distance * CLIP_FAR + CLIP_MARGIN) end)
    slot.group:UpdateCamera(slot.cameraID, view) -- the group keeps its own copy
end

-- A model in a model group of its own on parent, with a camera round it: { group, camera, cameraID, model }. Its
-- group's Destroy takes its model.
-- Workaround: the camera type is documented as ui.ModelCamera, but this client calls it ui.ModelCameraInfo.
function HeadView.newSlot(prettyui, parent)
    local group = prettyui.NewComponent(ui.ModelGroup, parent)
    group.clickthrough = true
    local camera = ui.ModelCameraInfo.new()
    camera.clearColour = Vector4.new(0.0, 0.0, 0.0, 0.0)
    camera.useLookAt = true
    camera:SetFOV(FOV, 0) -- (the same for every head: set once, kept by the camera)
    local cameraID = group:AddCamera(camera)
    group:SwitchCamera(cameraID, ui.ModelCameraTransition.NONE, -1, 0.0)
    local model = prettyui.NewComponent(ui.Model, group)
    model.clickthrough = true
    return { group = group, camera = camera, cameraID = cameraID, model = model, fit = 1 }
end

-- The slot placed at x, y on its parent, width x height, its head fitted to that box (its camera placed, unless
-- leaveCamera: the caller places it). lift (or none): the head moved
-- that many interface units up the box: a box made taller below its head (to cut it off further down) keeps the head
-- where it was with a lift of half the height added (its size follows the box's width: the field of view spans its
-- height, and the camera moves back with it).
function HeadView.place(slot, x, y, width, height, lift, leaveCamera)
    -- Workaround: at some sizes a head's box showed a dotted line along its top and right edges (seen in game, at some
    -- box sizes only); likely its picture made a size bigger when odd, the extra row and column never cleared, so the
    -- box is kept to even sizes.
    width, height = width - width % 2, height - height % 2
    slot.group:SetPos(x, y)
    slot.group:SetSize(width, height)
    slot.model:SetPos(0, 0)
    slot.model:SetSize(width, height)
    slot.fit = height / math.max(1, math.min(width, height))
    slot.boxHeight, slot.lift = height, lift
    if not leaveCamera then HeadView.placeCamera(slot) end
end

-- A head (Capture.heads' values) shown in the slot, turned as side's heads are ("npc" or "player"); only what changed
-- is written. Its camera is placed again when it needs it (a new kind of head, side or view distance), unless
-- leaveCamera (the caller places it, once, after laying the slot out). Returns whether it needed it.
function HeadView.show(slot, values, side, leaveCamera)
    local model = slot.model
    local newType = values.modelType ~= slot.modelType
    if newType or values.id ~= slot.id then
        -- No secondary id: it only means something for PLAYER_HEAD_NOWORN.
        model:SetModel(values.modelType, values.id)
        slot.modelType, slot.id, slot.animationID = values.modelType, values.id, nil
    end
    if values.anim ~= slot.animationID then
        model.animID = values.anim
        slot.animationID = values.anim
    end
    if values.ortho ~= slot.ortho then
        model.orthographic = values.ortho
        slot.ortho = values.ortho
    end
    if newType or slot.side ~= side or slot.view ~= values.view then
        slot.side, slot.view = side, values.view
        if not leaveCamera then HeadView.placeCamera(slot) end
        return true
    end
    return false
end

return HeadView
