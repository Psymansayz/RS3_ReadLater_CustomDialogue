-- Draws a chat head in a box of its own by copying the dialogue box's head into a model, with a camera that sees it
-- from the same angle the game uses. It is shared by the chat head panels (src/ui/chat_heads.lua) and the Native +
-- dialogue box (src/ui/native_plus.lua).
--
-- Plugins can't read or set a model's rotation, so each head sits in a model group whose camera moves around it.
-- Copying the game's engine objects onto these models crashed the game, so only plain numbers are kept.

local HeadView = {}

-- The camera settings, matched to the game's by eye. The table is keyed two ways. A head's own settings are picked
-- by its model type (a player's head or an NPC's): yaw and pitch are the camera's usual angles round and above the
-- head in degrees, size is how big the head is drawn (a bigger size brings the camera closer), shift moves the camera
-- and its aim sideways to centre the head, and height is how high the camera aims, both in the model's units. sign is
-- the way a head turns (1 or -1, multiplying the yaw). It is picked by the slot's side for the turn itself, and by
-- the head's type as the turn its shift was matched for.
HeadView.CAMERAS = {
    npc = { yaw = 30, pitch = 10, size = 0.5, shift = -200, height = 100, sign = -1 },
    player = { yaw = 23, pitch = 5, size = 0.65, shift = 250, height = 200, sign = 1 },
}
local CAMERAS = HeadView.CAMERAS
local FOV = 30
-- The camera's clip planes, set relative to its distance from the head.
local CLIP_NEAR, CLIP_FAR, CLIP_MARGIN = 0.1, 3, 2000
local PLAYER_TILT = 1.3 -- The player's head tilts this much more to follow the screen.

-- Places a slot's camera so its head is seen from the game's angle, sized to fit its box.
-- Optional fields on the slot can scale, lift, turn or tilt the head away from its usual view.
function HeadView.placeCamera(slot)
    local isPlayer = slot.modelType == ui.ModelType.PLAYER_HEAD
    local tuning = isPlayer and CAMERAS.player or CAMERAS.npc
    -- The turn multiplies the usual yaw. It is the side's own way of turning unless the slot gives one.
    local turn = slot.turn or CAMERAS[slot.side].sign
    local tilt = (slot.tilt or 0) * (isPlayer and PLAYER_TILT or 1)
    local yaw = math.rad((slot.yaw or tuning.yaw) * turn)
    -- The tilt is counted in multiples of the usual yaw, not of the pitch, and that many degrees are added to the
    -- pitch.
    local pitch = math.rad(tuning.pitch + tuning.yaw * tilt)
    -- The camera stands further back for a smaller size or scale, and for a box taller than it is wide (fit).
    local distance = slot.viewDistance / tuning.size * slot.fit / (slot.scale or 1)
    slot.distance = distance
    -- The sideways shift that centres the head follows the turn, so it mirrors for a head turned the other way.
    -- The shift was matched for a head turned its own type's way, so the turn is divided by that sign. That gives the
    -- whole shift for that turn, the opposite shift for the mirrored turn, and a share of it for a part turn.
    local shift = tuning.shift * turn / tuning.sign
    local x, z = shift * math.cos(yaw), shift * math.sin(yaw)
    -- Lower the camera and its aim to lift the head higher in its box.
    local height = tuning.height
        - (slot.lift or 0) * 2 * distance * math.tan(math.rad(FOV) / 2) / math.max(1, slot.boxHeight)
    local camera = slot.camera
    camera:SetLookAt(Vector3.new(x, height, z), 0)
    -- Orbit the camera as if the head had nodded and then turned, which is how the game's heads are posed.
    camera:SetPosition(Vector3.new(x + distance * math.sin(yaw),
        height + distance * math.cos(yaw) * math.sin(pitch),
        z - distance * math.cos(yaw) * math.cos(pitch)), 0)
    -- A camera placed far back lost the head past its default far limit, so the clip planes are set around the head.
    camera:SetClipPlanes(distance * CLIP_NEAR, distance * CLIP_FAR + CLIP_MARGIN)
    slot.group:UpdateCamera(slot.cameraID, camera) -- The group keeps a copy.
end

-- Makes a model in its own model group with a camera around it.
-- The camera type is documented as ui.ModelCamera, but this client calls it ui.ModelCameraInfo.
-- A slot's fields: group, model, camera and cameraID; fit, boxHeight and lift (set by place; lift in pixels);
-- modelType, modelID, animationID, orthographic, viewDistance and side (set by show); distance (set by
-- placeCamera). Callers may set scale and yaw (Native +, yaw in degrees) and turn and tilt (the chat head panels, as
-- multiples of the usual yaw).
function HeadView.newSlot(prettyui, parent)
    local group = prettyui.NewComponent(ui.ModelGroup, parent)
    group.clickthrough = true
    local camera = ui.ModelCameraInfo.new()
    camera.clearColour = Vector4.new(0.0, 0.0, 0.0, 0.0)
    camera.useLookAt = true
    camera:SetFOV(FOV, 0) -- Every head shares it, so it is set once.
    local cameraID = group:AddCamera(camera)
    group:SwitchCamera(cameraID, ui.ModelCameraTransition.NONE, -1, 0.0)
    local model = prettyui.NewComponent(ui.Model, group)
    model.clickthrough = true
    model:SetPos(0, 0)
    return { group = group, camera = camera, cameraID = cameraID, model = model, fit = 1 }
end

-- Places the slot's box on its parent and fits its head to it, optionally lifting the head up the box.
-- Returns whether the camera needs placing again.
function HeadView.place(slot, x, y, width, height, lift)
    -- Odd sizes left a dotted line along the box's edges, so the box is kept to even sizes.
    width, height = width - width % 2, height - height % 2
    slot.group:SetPos(x, y)
    slot.group:SetSize(width, height)
    slot.model:SetSize(width, height)
    -- How many times taller than wide the box is, or 1 for a square or wide box. placeCamera moves the camera back by
    -- it, so a head in a tall box isn't drawn bigger for the box's height.
    local fit = height / math.max(1, math.min(width, height))
    if fit == slot.fit and height == slot.boxHeight and lift == slot.lift then return false end
    slot.fit, slot.boxHeight, slot.lift = fit, height, lift
    return true
end

-- Shows a head in the slot, writing only what changed, and returns whether its camera needs placing again.
function HeadView.show(slot, head, side)
    local model = slot.model
    local newType = head.modelType ~= slot.modelType
    if newType or head.modelID ~= slot.modelID then
        -- The secondary id only matters for PLAYER_HEAD_NOWORN, so it is left out.
        model:SetModel(head.modelType, head.modelID)
        slot.modelType, slot.modelID, slot.animationID = head.modelType, head.modelID, nil
    end
    if head.animationID ~= slot.animationID then
        model.animID = head.animationID
        slot.animationID = head.animationID
    end
    if head.orthographic ~= slot.orthographic then
        model.orthographic = head.orthographic
        slot.orthographic = head.orthographic
    end
    if newType or slot.side ~= side or slot.viewDistance ~= head.viewDistance then
        slot.side, slot.viewDistance = side, head.viewDistance
        return true
    end
    return false
end

return HeadView
