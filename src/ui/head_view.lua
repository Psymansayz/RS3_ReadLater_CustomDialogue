-- Draws a chat head in a box of its own by copying the dialogue box's head into a model, with a camera that sees it
-- from the same angle the game uses. It is shared by the chat head panels (src/ui/chat_heads.lua) and the Native +
-- dialogue box (src/ui/native_plus.lua).
--
-- Plugins can't read or set a model's rotation, so each head sits in a model group whose camera moves around it.
-- Copying the game's engine objects onto these models crashed the game, so only plain numbers are kept.

local HeadView = {}

-- The camera settings for each kind of head, matched to the game's by eye, and the way each kind's heads turn.
local TURN_SIGN = { npc = -1, player = 1 }
HeadView.CAMERAS = {
    npc = { yaw = 30, pitch = 10, size = 0.5, shift = -200, height = 100 },
    player = { yaw = 23, pitch = 5, size = 0.65, shift = 250, height = 200 },
}
local CAMERAS = HeadView.CAMERAS
local FOV = 30
-- The camera's clip planes, set relative to its distance from the head.
local CLIP_NEAR, CLIP_FAR, CLIP_MARGIN = 0.1, 3, 2000
local PLAYER_TILT = 1.3 -- the player's head tilts this much more when following the screen

-- Places a slot's camera so its head is seen from the game's angle, sized to fit its box.
-- Optional fields on the slot can scale, lift, turn or tilt the head away from its usual view.
function HeadView.placeCamera(slot)
    if slot.kind == nil then return end -- there is no head yet
    local isPlayer = slot.modelType == ui.ModelType.PLAYER_HEAD
    local tuning = isPlayer and CAMERAS.player or CAMERAS.npc
    local turnSign = TURN_SIGN[slot.kind]
    local turn = slot.turn or turnSign
    local tilt = (slot.tilt or 0) * (isPlayer and PLAYER_TILT or 1)
    local yaw, pitch = math.rad((slot.yaw or tuning.yaw) * turn), math.rad(tuning.pitch + tuning.yaw * tilt)
    local distance = slot.viewDistance / tuning.size * slot.fit / (slot.scale or 1)
    slot.distance = distance
    -- The sideways shift that centres the head follows the turn, so it mirrors for a head turned the other way.
    local tunedSign = isPlayer and TURN_SIGN.player or TURN_SIGN.npc
    local shift = tuning.shift * turn / tunedSign
    local x, z = shift * math.cos(yaw), shift * math.sin(yaw)
    -- Lower the camera and its aim to lift the head higher in its box.
    local height = tuning.height
    if (slot.lift or 0) ~= 0 then
        height = height - slot.lift * 2 * distance * math.tan(math.rad(FOV) / 2) / math.max(1, slot.boxHeight)
    end
    local camera = slot.camera
    camera:SetLookAt(Vector3.new(x, height, z), 0)
    -- Orbit the camera as if the head had nodded and then turned, which is how the game's heads are posed.
    camera:SetPosition(Vector3.new(x + distance * math.sin(yaw),
        height + distance * math.cos(yaw) * math.sin(pitch),
        z - distance * math.cos(yaw) * math.cos(pitch)), 0)
    -- A camera placed far back lost the head past its default far limit, so the clip planes are set around the head.
    camera:SetClipPlanes(distance * CLIP_NEAR, distance * CLIP_FAR + CLIP_MARGIN)
    slot.group:UpdateCamera(slot.cameraID, camera) -- the group keeps its own copy
end

-- Makes a model in its own model group with a camera around it.
-- The camera type is documented as ui.ModelCamera, but this client calls it ui.ModelCameraInfo.
function HeadView.newSlot(prettyui, parent)
    local group = prettyui.NewComponent(ui.ModelGroup, parent)
    group.clickthrough = true
    local camera = ui.ModelCameraInfo.new()
    camera.clearColour = Vector4.new(0.0, 0.0, 0.0, 0.0)
    camera.useLookAt = true
    camera:SetFOV(FOV, 0) -- the same for every head, so it is set once
    local cameraID = group:AddCamera(camera)
    group:SwitchCamera(cameraID, ui.ModelCameraTransition.NONE, -1, 0.0)
    local model = prettyui.NewComponent(ui.Model, group)
    model.clickthrough = true
    return { group = group, camera = camera, cameraID = cameraID, model = model, fit = 1 }
end

-- Places the slot's box on its parent and fits its head to it, optionally lifting the head up the box.
-- Returns whether the camera needs placing again; the caller places it once after all its changes.
function HeadView.place(slot, x, y, width, height, lift)
    -- Odd sizes left a dotted line along the box's edges, so the box is kept to even sizes.
    width, height = width - width % 2, height - height % 2
    slot.group:SetPos(x, y)
    slot.group:SetSize(width, height)
    slot.model:SetPos(0, 0)
    slot.model:SetSize(width, height)
    local fit = height / math.max(1, math.min(width, height))
    if fit == slot.fit and height == slot.boxHeight and lift == slot.lift then return false end
    slot.fit, slot.boxHeight, slot.lift = fit, height, lift
    return true
end

-- Shows a head in the slot, writing only what changed, and returns whether its camera needs placing again.
function HeadView.show(slot, head, kind)
    local model = slot.model
    local newType = head.modelType ~= slot.modelType
    if newType or head.modelID ~= slot.id then
        -- The secondary id only matters for PLAYER_HEAD_NOWORN, so it is left out.
        model:SetModel(head.modelType, head.modelID)
        slot.modelType, slot.id, slot.animationID = head.modelType, head.modelID, nil
    end
    if head.animationID ~= slot.animationID then
        model.animID = head.animationID
        slot.animationID = head.animationID
    end
    if head.orthographic ~= slot.orthographic then
        model.orthographic = head.orthographic
        slot.orthographic = head.orthographic
    end
    if newType or slot.kind ~= kind or slot.viewDistance ~= head.viewDistance then
        slot.kind, slot.viewDistance = kind, head.viewDistance
        return true
    end
    return false
end

return HeadView
