-- Chat head panels: two small floating panels (PrettyUI.Panel: a thin frame, moved with Alt held down,
-- resized by its edges, with a small X of ours), the NPC's and yours, each shown only while that side is
-- talking. Each copies the dialogue box's own chat heads (Capture.heads): the same
-- heads (a box can show several, side by side), their animations as they change, and the box's
-- camera distance.
--
-- Workaround: a model's rotation can't be read or set by plugins, so each head is drawn in a model
-- group whose camera goes round the head to see it from the game's angle (CAMERAS, matched by eye).
-- Workaround: copying the game's engine objects onto these models crashed the game, so nothing from the
-- game is kept or passed across: on the server tick the heads are read into plain numbers
-- (src/game/heads.lua), and on the next frame the panels are built and updated from those.

local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local Heads = require("src/game/heads")

local ChatHeads = {}

ChatHeads.enabled = true
ChatHeads.alwaysVisible = { npc = false, player = false } -- kind -> shown even when nobody is talking
ChatHeads.onClosed = nil -- function(kind): a panel closed with its X
ChatHeads.followScreen = false -- the heads turned by where their panel is on screen, not by the game's angle
ChatHeads.inCutscene = false -- a cutscene playing: a panel stays only while its side talks in a dialogue box
-- Debug hooks (set only in debug builds by src/debug/debug.lua): log(message).
ChatHeads.debug = nil

-- title: what the panel is, in messages; label: written in the panel while it holds no heads.
local KINDS = {
    npc = { title = "NPC chat head", label = "NPC Chathead", setting = "npcHeadWindow" },
    player = { title = "Your chat head", label = "Your Chathead", setting = "playerHeadWindow" },
}
-- The heads go this long after the dialogue box does (as the current dialogue's window), or at once if
-- the dialogue carries on in a box without them.
local HIDE_DELAY = WindowStyle.HIDE_DELAY
local PLAYER_HEAD = Heads.PLAYER_HEAD
-- PrettyUI's panel border (4 wide); the smallest a panel is made: its border round MIN_CONTENT of heads.
local PANEL_BORDER = 4
local PANEL_MIN = PANEL_BORDER * 2 + WindowStyle.MIN_CONTENT
-- The X: its size, and how far it is from the panel's top and right edges (inside the border).
local CLOSE_SIZE, CLOSE_INSET = 14, 4
-- The empty panel's text: what it is, and how to move it (PrettyUI's panels move with Alt held down).
local LABEL_HINT = "<br>Alt + drag to move"
local LABEL_COLOUR = 0xFFFFFFFF

local PrettyUI = nil
-- kind -> { window, label, parent, slots = { slot... }, shown, dismissed, talking, transparency, keepFrame,
-- invisible, layoutCount, layoutWidth, layoutHeight }. A slot is one head (orbitSlot), or false if its camera
-- couldn't be made. window is the PrettyUI panel; label, its text while it holds no heads.
local panels = {}

local function log(message)
    if ChatHeads.debug then ChatHeads.debug.log(message) end
end

-- Hidden when that side stops talking; shown again when it starts.
local function hide(panel)
    if not panel.shown then return end
    panel.shown = false
    panel.window:Hide()
end

local function show(panel)
    if panel.shown then return end
    panel.shown = true
    if not panel.suspended then panel.window:Show() end
end

-- During a cutscene a panel stays up only while its side is talking in a dialogue box (the heads it copies);
-- kept up with nobody talking ("always show"), it's hidden till the cutscene ends. panel.shown stays what the
-- panel would show, so it carries on as before after; panel.suspended: hidden for the cutscene.
local function followCutscene(panel)
    local suspended = ChatHeads.inCutscene and not panel.talking
    if suspended == (panel.suspended == true) then return end
    panel.suspended = suspended
    if panel.shown then
        if suspended then panel.window:Hide() else panel.window:Show() end
    end
end

-- PrettyUI's panels have no close button: a small X in the top right corner, inside the border, closes the
-- panel (Panel:Close, so its onClose runs). Hidden with the frame while the panel is fully transparent.
local function addClose(window)
    local button = PrettyUI.NewComponent(ui.Sprite, window.root)
    button:SetPos(-CLOSE_SIZE - CLOSE_INSET, CLOSE_INSET, 1.0)
    button:SetSize(CLOSE_SIZE, CLOSE_SIZE)
    button.spriteID = PrettyUI.Sprites.CLOSE
    button.clickthrough = false
    button:Subscribe(ui.Hook.ONMOUSEOVER, function()
        button.spriteID = PrettyUI.Sprites.CLOSE_ACTIVE
        return false
    end)
    button:Subscribe(ui.Hook.ONMOUSELEAVE, function()
        button.spriteID = PrettyUI.Sprites.CLOSE
        return false
    end)
    button:Subscribe(ui.Hook.ONCLICK, function()
        window:Close()
        return false
    end)
    button:MoveToFront()
    window.closeButton = button
end

-- The panel's name and how to move it, centred in it, over its contents (in the panel's root, inside the border).
local function addLabel(window, text)
    local label = PrettyUI.NewComponent(ui.Text, window.root)
    label:SetPos(PANEL_BORDER, PANEL_BORDER)
    label:SetSize(-PANEL_BORDER * 2, -PANEL_BORDER * 2, 1.0, 1.0)
    label.font = id.Font.MUSEO_SANS_11PT_REGULAR
    label.rgba = LABEL_COLOUR
    label.isShadowed = true
    label.maxLines = 0
    label.alignHorizontal = ui.AlignMode.CENTRE
    label.alignVertical = ui.AlignMode.CENTRE
    label.content = text .. LABEL_HINT
    label.clickthrough = true
    return label
end

-- The text shows while the panel holds no heads, unless the panel is invisible (only the heads show then,
-- and it can't be moved anyway).
local function refreshLabel(panel)
    local hidden = #panel.slots > 0 or panel.invisible
    if panel.label.hidden ~= hidden then panel.label.hidden = hidden end
end

-- The panels' own transparency (Settings.chatHeadTransparency, 0 to 100, as 0 to 1; not the game's setting).
-- Fully transparent, a panel is invisible but for its heads, unless it's always shown: then its frame, X and
-- text stay, so it can still be found and moved. Read from the settings each frame, so the panels follow the
-- slider as it's dragged; applied only when it or "always show" changes.
local function applyTransparency(panel, kind)
    local transparency = Settings.values.chatHeadTransparency / 100
    local keepFrame = ChatHeads.alwaysVisible[kind] == true
    if transparency == panel.transparency and keepFrame == panel.keepFrame then return end
    panel.transparency, panel.keepFrame = transparency, keepFrame
    panel.invisible = WindowStyle.setPanelTransparency(panel.window, transparency, keepFrame)
    refreshLabel(panel)
end

local function create(kind)
    -- Always the game area (no key): never above the game's own interfaces.
    local parent = WindowStyle.parentLayer()
    local info = KINDS[kind]
    -- Where it was left, or beside the reader (Settings.headRect).
    local x, y, width, height = Settings.headRect(info.setting, parent.width, parent.height)
    local panel = { shown = true, parent = parent, slots = {} }
    local ok, err = pcall(function()
        panel.window = PrettyUI.Panel.new(parent, {
            categoryID = "auto",
            x = x, y = y, width = width, height = height,
            minWidth = PANEL_MIN, minHeight = PANEL_MIN,
            resizable = true,
            scrollable = false,
            -- Closed: hidden until this side stops talking and starts again (and no longer always shown).
            onClose = function()
                panel.dismissed, panel.shown = true, false
                if ChatHeads.onClosed then ChatHeads.onClosed(kind) end
            end,
        })
        addClose(panel.window)
        panel.label = addLabel(panel.window, info.label)
    end)
    if not ok then
        print("[read_later] could not open the " .. info.title .. " panel: " .. tostring(err))
        return nil
    end
    WindowStyle.attachPlainPanel(panel.window)
    -- Clicks always go through it to the game (the dialogue's buttons under it among them); its X and
    -- resize edges still take them.
    WindowStyle.setClickThrough(panel.window, true)
    applyTransparency(panel, kind)
    return panel
end

local function contentSize(panel)
    local content = panel.window.content
    return content.width, content.height
end

-- The camera round a head. The game's dialogue box shows heads turned towards the text: the NPC's
-- to the right, the player's to the left. SIDE is the way each panel's heads turn (a second NPC in
-- the player's panel, from a box of two NPCs, turns the same way as the player). The rest is by the
-- kind of head, matched to the game's heads by eye:
--   yaw: how far the camera goes round (degrees); pitch: how far it looks down (degrees);
--   size: how big (the camera moves closer);
--   shift, height: the camera and its aim moved sideways and up together, to centre the head.
local SIDE = { npc = -1, player = 1 }
local CAMERAS = {
    npc = { yaw = 30, pitch = 10, size = 0.5, shift = -200, height = 100 },
    player = { yaw = 23, pitch = 5, size = 0.65, shift = 250, height = 200 },
}
local FOV = 30
local PLAYER_TILT = 1.3 -- the player's head looks up and down this much more following the screen

-- Places a slot's camera: slot.side (the panel), slot.modelType, slot.view (the game's view distance
-- for this head) and slot.fit (how much further back for the head to fit its box: the field of
-- view spans the box's height, so a box narrower than it is tall is fitted to its width instead).
-- slot.turn, if set, is how far the head turns instead of its panel's way, as a multiple of its yaw:
-- -1 right (as the NPC's), 0 facing the screen, 1 left (as the player's). slot.tilt, likewise, how
-- far it looks down (up if less than 0) beyond its pitch.
local function placeCamera(slot)
    local camera = slot.modelType == PLAYER_HEAD and CAMERAS.player or CAMERAS.npc
    local side = SIDE[slot.side]
    local turn = slot.turn or side
    local tilt = (slot.tilt or 0) * (slot.modelType == PLAYER_HEAD and PLAYER_TILT or 1)
    local yaw, pitch = math.rad(camera.yaw * turn), math.rad(camera.pitch + camera.yaw * tilt)
    local distance = slot.view / camera.size * slot.fit
    slot.distance = distance
    -- Sideways, across the camera's view: (cos yaw, 0, sin yaw). The shift centres the head turned
    -- its panel's way, so it goes with the turn: none facing the screen, the other way turned back.
    local shift = camera.shift * turn / side
    local x, z = shift * math.cos(yaw), shift * math.sin(yaw)
    local view = slot.camera
    view:SetFOV(FOV, 0)
    view:SetLookAt(Vector3.new(x, camera.height, z), 0)
    -- As if the head had nodded by pitch (round its own ear-to-ear axis) and then turned by yaw, as
    -- the game's heads are: the camera goes round by the reverse, the yaw first, then the pitch round
    -- the head's ear-to-ear axis (x). Rising straight up instead (a tilt round the screen's axis)
    -- would look different on a turned head.
    view:SetPosition(Vector3.new(x + distance * math.sin(yaw),
        camera.height + distance * math.cos(yaw) * math.sin(pitch),
        z - distance * math.cos(yaw) * math.cos(pitch)), 0)
    slot.group:UpdateCamera(slot.cameraID, view) -- the group keeps its own copy
end

-- ui.ModelCameraTransition.NONE, or 0 if this client lacks the enum (read once, on the first head). The
-- enum is undocumented here, so the read is guarded; whether it exists is logged on dev.
local transitionNone = nil
local function noTransition()
    if transitionNone == nil then
        local found = pcall(function() transitionNone = ui.ModelCameraTransition.NONE end)
        if not found then transitionNone = 0 end
        log("ui.ModelCameraTransition " .. (found and "exists" or "is missing: 0 used"))
    end
    return transitionNone
end

-- A model in a model group of its own, with a camera round it: { group, camera, cameraID, model }, or nil
-- and the error. The camera API is the one engine boundary here (its type and enum differ from the docs),
-- so making it is guarded; nothing half-made is left in the panel.
-- Workaround: the camera type is documented as ui.ModelCamera, but this client calls it ui.ModelCameraInfo.
local function orbitSlot(parent)
    local group = nil
    local ok, slot = pcall(function()
        group = PrettyUI.NewComponent(ui.ModelGroup, parent)
        group.clickthrough = true
        local camera = ui.ModelCameraInfo.new()
        camera.clearColour = Vector4.new(0.0, 0.0, 0.0, 0.0)
        camera.useLookAt = true
        local cameraID = group:AddCamera(camera)
        group:SwitchCamera(cameraID, noTransition(), -1, 0.0)
        local model = PrettyUI.NewComponent(ui.Model, group)
        model.clickthrough = true
        return { group = group, camera = camera, cameraID = cameraID, model = model }
    end)
    if not ok then
        if group ~= nil then group:Destroy() end
        return nil, slot
    end
    return slot
end

-- Printed once: a head whose camera can't be made is left empty, and every later one would fail alike.
local orbitErrorShown = false

-- Makes the panel hold `count` heads, side by side across its content.
local function layoutModels(panel, count)
    local slots = panel.slots
    while #slots < count do
        local slot, err = orbitSlot(panel.window.content)
        if slot == nil and not orbitErrorShown then
            orbitErrorShown = true
            print("[read_later] couldn't make the camera round a chat head (left empty): " .. tostring(err))
        end
        slots[#slots + 1] = slot or false
    end
    while #slots > count do
        local slot = slots[#slots]
        if slot then slot.group:Destroy() end -- (the group's Destroy takes its model)
        slots[#slots] = nil
    end
    refreshLabel(panel)
    local width, height = contentSize(panel)
    if count == panel.layoutCount and width == panel.layoutWidth and height == panel.layoutHeight then return end
    panel.layoutCount, panel.layoutWidth, panel.layoutHeight = count, width, height
    local share = width / count
    for index, slot in ipairs(slots) do
        if slot then
            slot.group:SetPos(math.floor((index - 1) * share), 0)
            slot.group:SetSize(math.floor(share), height)
            slot.model:SetPos(0, 0)
            slot.model:SetSize(math.floor(share), height)
            slot.fit = height / math.max(1, math.min(share, height))
            if slot.side ~= nil then placeCamera(slot) end
        end
    end
end

-- Applies the heads to the panel's models.
local function mirror(panel, heads, kind)
    layoutModels(panel, #heads)
    for index, values in ipairs(heads) do
        local slot = panel.slots[index]
        if slot then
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
            -- Its camera, for this kind of head in this panel.
            if newType or slot.side ~= kind or slot.view ~= values.view then
                slot.side, slot.view = kind, values.view
                placeCamera(slot)
                if ChatHeads.debug then
                    log(("camera for %s (%s %s): the game's view distance %s, ours %d"):format(
                        tostring(values.speaker), values.modelType == PLAYER_HEAD and "player" or "NPC",
                        tostring(values.id), tostring(values.view), math.floor(slot.distance)))
                end
            end
        end
    end
end

-- How far a panel's heads turn when they follow its place on screen, towards the screen's middle:
-- its middle at the screen's middle faces the screen; further left turns them more to the right,
-- further right more to the left; higher up they look down, lower down up. FOLLOW_RATE times their
-- yaw at the screen's edges, but looking down only DOWN_SHARE of that (it soon looks too much).
-- In steps of a hundredth, so the cameras move only when it changes.
local FOLLOW_RATE = 1.25
local DOWN_SHARE = 0.7

local function towards(start, size, whole)
    local half = whole / 2
    return math.max(-1, math.min(1, (start + size / 2 - half) / math.max(1, half))) * FOLLOW_RATE
end

local function stepped(t) return math.floor(t * 100 + 0.5) / 100 end

local function screenTurn(panel)
    local root, screen = panel.window.root, panel.parent
    local tilt = -towards(root.y, root.height, screen.height)
    if tilt > 0 then tilt = tilt * DOWN_SHARE end
    return stepped(towards(root.x, root.width, screen.width)), stepped(tilt)
end

-- Turns a panel's heads by where it is (or back to their panel's way when not following).
local function followScreen(panel)
    local turn, tilt
    if ChatHeads.followScreen then turn, tilt = screenTurn(panel) end
    for _, slot in ipairs(panel.slots) do
        if slot and (slot.turn ~= turn or slot.tilt ~= tilt) then
            slot.turn, slot.tilt = turn, tilt
            if slot.side ~= nil then placeCamera(slot) end
        end
    end
end

function ChatHeads.init(prettyui)
    PrettyUI = prettyui
end

local pending = nil  -- kind -> { values... } or false, from the last server tick, for the next frame
local current = {}   -- kind -> the heads last applied (applied again as the panel is resized)
local boxGoneFor = 0 -- seconds since a dialogue box was last on screen

-- Called every server tick with Capture.heads: only reads them, into plain values (src/game/heads.lua),
-- for the next frame. dialogueShowing: some dialogue box is up (the dialogue goes on, maybe without this
-- side's heads).
function ChatHeads.update(heads, dialogueShowing)
    pending = { dialogueShowing = dialogueShowing == true }
    for kind in pairs(KINDS) do
        local list = ChatHeads.enabled and Heads.read(heads[kind]) or {}
        pending[kind] = #list > 0 and list or false
    end
end

-- Empties a panel kept up with nobody talking.
local function clearHeads(panel, kind)
    layoutModels(panel, 0)
    current[kind] = nil
end

-- Called every frame: opens, shows, hides and updates the panels from the last tick's reading, and
-- keeps the heads fitted to their panels as they are resized. With no panel made, only the box check runs.
-- boxShown: one of the game's dialogue boxes is on screen this frame (so the heads go as soon as the box
-- does, not on the next server tick).
function ChatHeads.tick(dt, boxShown)
    -- The dialogue box gone for HIDE_DELAY: nobody talking from now, without waiting for the server tick.
    -- Each kind's current heads are cleared when it applies, so this fires once.
    boxGoneFor = boxShown and 0 or boxGoneFor + dt
    if boxGoneFor >= HIDE_DELAY and pending == nil and next(current) ~= nil then
        pending = { dialogueShowing = false, npc = false, player = false }
    end
    for kind, panel in pairs(panels) do applyTransparency(panel, kind) end
    if pending ~= nil then
        local now = pending
        pending = nil
        for kind in pairs(KINDS) do
            local always = ChatHeads.enabled and ChatHeads.alwaysVisible[kind] == true
            local heads = now[kind]
            local panel = panels[kind]
            if not heads and always then
                -- Nobody talking, but kept up (to arrange): the last heads stay until the box has been gone
                -- HIDE_DELAY, or go at once if the dialogue carries on in a box without this side's heads.
                if panel == nil then
                    panel = create(kind)
                    panels[kind] = panel
                end
                if panel ~= nil then
                    if current[kind] ~= nil and (now.dialogueShowing or boxGoneFor >= HIDE_DELAY) then
                        clearHeads(panel, kind)
                    end
                    panel.talking = false
                    if not panel.dismissed then show(panel) end
                end
            elseif not heads then
                current[kind] = nil
                if panel ~= nil then
                    hide(panel)
                    panel.dismissed, panel.talking = false, false
                    -- Emptied, so the last heads aren't there when it's next shown with nobody talking
                    -- ("always show" turned on): a fresh start.
                    clearHeads(panel, kind)
                end
            else
                if panel == nil then
                    panel = create(kind)
                    panels[kind] = panel
                end
                -- A panel that couldn't be made keeps no heads, so it's tried again only on the next server tick
                -- (not on every frame, through the box check above).
                current[kind] = panel ~= nil and heads or nil
                if panel ~= nil then
                    -- Closed with its X: back when this side next starts talking.
                    if not panel.talking then panel.dismissed = false end
                    panel.talking = true
                    if not panel.dismissed then
                        show(panel)
                        mirror(panel, heads, kind)
                    end
                end
            end
        end
    else
        -- Between ticks only a resize changes anything.
        for kind, panel in pairs(panels) do
            local heads = current[kind]
            if panel.shown and heads ~= nil then
                local width, height = contentSize(panel)
                if #heads ~= panel.layoutCount or width ~= panel.layoutWidth or height ~= panel.layoutHeight then
                    mirror(panel, heads, kind)
                end
            end
        end
    end
    -- (a cutscene: only the panels of a side talking in a dialogue box stay up)
    for _, panel in pairs(panels) do followCutscene(panel) end
    for kind, panel in pairs(panels) do
        if panel.shown then
            Settings.trackWindow(KINDS[kind].setting, panel.window.root)
            followScreen(panel)
        end
    end
end

-- The panels made again (in the layer WindowStyle.parentLayer gives now), with the heads they had.
function ChatHeads.rebuild()
    local heads = current
    ChatHeads.destroy()
    pending = { dialogueShowing = true }
    for kind in pairs(KINDS) do pending[kind] = heads[kind] or false end
end

-- Logout or shutdown. The panel's Destroy takes its models and its X with it.
function ChatHeads.destroy()
    -- Forgotten first, so a Destroy that fails can't leave a dead panel in use.
    local old = panels
    pending, current, panels = nil, {}, {}
    for _, panel in pairs(old) do
        WindowStyle.detach(panel.window)
        panel.window:Destroy()
    end
end

-- Debug support (used only by src/debug/reader_debug.lua's camera sliders)

-- The camera settings, tuned by eye against the game's own heads.
ChatHeads.cameras = CAMERAS

-- The cameras were changed: placed again on screen at once.
function ChatHeads.refreshCameras()
    for _, panel in pairs(panels) do
        for _, slot in ipairs(panel.slots) do
            if slot and slot.side ~= nil then placeCamera(slot) end
        end
    end
end

return ChatHeads
