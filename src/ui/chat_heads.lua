-- Chat head panels: two small floating windows, "NPC chat head" and "Your chat head", each shown only
-- while that side is talking. Each copies the dialogue box's own chat heads (Capture.heads): the same
-- heads (a box can show several, side by side), their animations as they change, and the box's
-- camera distance.
--
-- Workaround: a model's rotation can't be read or set by plugins, so each head is drawn in a model
-- group whose camera goes round the head to see it from the game's angle (CAMERAS, matched by eye).
-- Workaround: nothing from the game is kept or passed across (copying the game's engine objects onto
-- these models crashed the game): on the server tick the heads are read into plain numbers
-- (src/game/heads.lua), and on the next frame the panels are built and updated from those.

local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local Heads = require("src/game/heads")

local ChatHeads = {}

ChatHeads.enabled = true
ChatHeads.alwaysVisible = { npc = false, player = false } -- kind -> shown even when nobody is talking
ChatHeads.onClosed = nil -- function(kind): a panel closed with its X
ChatHeads.headsOnly = false -- the panels themselves invisible and click-through: only the heads show
ChatHeads.followScreen = false -- the heads turned by where their panel is on screen, not by the game's angle
-- Set by main.lua: function() -> true while one of the game's dialogue boxes is on screen (checked every
-- frame, so the heads go as soon as the box does, not on the next server tick).
ChatHeads.boxOnScreen = nil
-- Debug hooks (set only in debug builds by src/debug/debug.lua): log(message).
ChatHeads.debug = nil

local KINDS = {
    npc = { title = "NPC chat head", setting = "npcHeadWindow" },
    player = { title = "Your chat head", setting = "playerHeadWindow" },
}
-- The heads go this long after the dialogue box does (as the current dialogue's window), or at once if
-- the dialogue carries on in a box without them.
local HIDE_DELAY = WindowStyle.HIDE_DELAY
local PLAYER_HEAD = Heads.PLAYER_HEAD
-- A head is drawn at the game's own size when its share of the panel is this big; it grows and
-- shrinks with the panel by moving the camera (Workaround: the game ignores a model's own scale).
local BASE_SIZE = 160

local PrettyUI = nil
local panels = {} -- kind -> { window, models = { model... }, orbits, shown, dismissed, keys, anims, title, layout }

local function log(message)
    if ChatHeads.debug then ChatHeads.debug.log(message) end
end

-- Hidden when that side stops talking.
-- Workaround: it may be in the middle of being moved or resized: the drag is ended first (as PrettyUI's
-- own Close does), or its outlines would stay on screen.
local function hide(panel)
    if not panel.shown then return end
    panel.shown = false
    local window = panel.window
    pcall(function() if window._stopDrag then window._stopDrag() end end)
    pcall(function() if window.resize then window.resize:Cancel() end end)
    pcall(function()
        window.root.hidden = true
        if window.titleDrag then window.titleDrag.hidden = true end
        window:_SyncOverlays(true)
    end)
    WindowStyle.refresh(window) -- ending a drag turns resizing back on, even while locked
end

local function show(panel)
    if panel.shown then return end
    panel.shown = true
    pcall(function() panel.window:Show() end)
    WindowStyle.shown(panel.window) -- the interface lock applies again
end

local function create(kind)
    local parent = WindowStyle.parentLayer()
    if parent == nil or PrettyUI == nil then return nil end
    local info = KINDS[kind]
    -- Where it was left, or beside the reader (Settings.headRect).
    local x, y, width, height = Settings.headRect(info.setting, parent.width, parent.height)
    -- "Hide title bars": none (its close button small in the corner instead); moved by its top edge
    -- instead (WindowStyle.addMoveGrip).
    local noTitle = Settings.values.hideTitleBars == true
    local panel = { shown = true, models = {}, keys = {}, anims = {}, noTitle = noTitle }
    local ok, err = pcall(function()
        panel.window = PrettyUI.Window.new(parent, {
            title = not noTitle and info.title or nil,
            x = x, y = y, width = width, height = height,
            minWidth = WindowStyle.MIN_WIDTH, minHeight = WindowStyle.MIN_HEIGHT,
            resizable = true,
            scrollable = false,
            -- Closed: hidden until this side stops talking and starts again (and no longer always shown).
            onClose = function()
                panel.dismissed, panel.shown = true, false
                if ChatHeads.onClosed then pcall(ChatHeads.onClosed, kind) end
            end,
        })
    end)
    if not ok then
        print("[read_later] could not open the " .. info.title .. " panel: " .. tostring(err))
        return nil
    end
    -- With no title bar, its close button small in the top right corner instead, below the move grip on
    -- its top edge (which reaches 8 down).
    if noTitle then
        pcall(function()
            local CLOSE, RIGHT, DOWN = 14, 6, 8
            panel.window.closeButton:SetPos(-CLOSE - RIGHT, DOWN, 1.0)
            panel.window.closeButton:SetSize(CLOSE, CLOSE)
        end)
    end
    -- Moves, resizes, fades and locks like the reader (with no title bar, moved by its top edge).
    WindowStyle.attach(panel.window)
    -- Clicks always go through it to the game (the dialogue's buttons under it among them); its title bar,
    -- close button and resize edges still take them. (Before setGhost, which keeps what this sets.)
    local inside = {}
    for _, name in ipairs({ "viewport", "content" }) do inside[#inside + 1] = panel.window[name] end
    WindowStyle.setClickThrough(panel.window, true, inside)
    if noTitle then WindowStyle.addMoveGrip(panel.window, info.title) end
    WindowStyle.setGhost(panel.window, ChatHeads.headsOnly)
    panel.headsOnly = ChatHeads.headsOnly
    return panel
end

local function contentSize(panel)
    local ok, width, height = pcall(function() return panel.window.content.width, panel.window.content.height end)
    if ok and type(width) == "number" and type(height) == "number" then return width, height end
    return nil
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
local DEFAULT_DISTANCE = 2150 -- the game's usual view distance for a chat head

-- Places a slot's camera: slot.side (the panel), slot.headType, slot.view (the game's view distance
-- for this head) and slot.fit (how much further back for the head to fit its box: the field of
-- view spans the box's height, so a box narrower than it is tall is fitted to its width instead).
-- slot.turn, if set, is how far the head turns instead of its panel's way, as a multiple of its yaw:
-- -1 right (as the NPC's), 0 facing the screen, 1 left (as the player's). slot.tilt, likewise, how
-- far it looks down (up if less than 0) beyond its pitch.
local function placeCamera(slot)
    local c = slot.headType == PLAYER_HEAD and CAMERAS.player or CAMERAS.npc
    local side = SIDE[slot.side] or 0
    local turn = slot.turn or side
    local tilt = (slot.tilt or 0) * (slot.headType == PLAYER_HEAD and PLAYER_TILT or 1)
    local yaw, pitch = math.rad(c.yaw * turn), math.rad(c.pitch + c.yaw * tilt)
    local distance = (slot.view or DEFAULT_DISTANCE) / math.max(0.01, c.size) * (slot.fit or 1)
    slot.distance = distance
    -- Sideways, across the camera's view: (cos yaw, 0, sin yaw). The shift centres the head turned
    -- its panel's way, so it goes with the turn: none facing the screen, the other way turned back.
    local shift = side ~= 0 and c.shift * turn / side or c.shift
    local x, z = shift * math.cos(yaw), shift * math.sin(yaw)
    local camera = slot.camera
    camera:SetFOV(FOV, 0)
    camera:SetLookAt(Vector3.new(x, c.height, z), 0)
    -- As if the head had nodded by pitch (round its own ear-to-ear axis) and then turned by yaw, as
    -- the game's heads are: the camera goes round by the reverse, the yaw first, then the pitch round
    -- the head's ear-to-ear axis (x). Rising straight up instead (a tilt round the screen's axis)
    -- would look different on a turned head.
    camera:SetPosition(Vector3.new(x + distance * math.sin(yaw), c.height + distance * math.cos(yaw) * math.sin(pitch),
        z - distance * math.cos(yaw) * math.cos(pitch)), 0)
    slot.group:UpdateCamera(slot.cameraID, camera) -- the group keeps its own copy
end

-- Workaround: the camera type is documented as ui.ModelCamera, but this client calls it
-- ui.ModelCameraInfo.
local function newCamera()
    local maker = ui.ModelCameraInfo or ui.ModelCamera
    return maker.new()
end

-- A model in a model group of its own, with a camera round it: { group, camera, model }.
local function orbitSlot(parent)
    local group = ui.ModelGroup.new(parent)
    local ok, slot = pcall(function()
        group.clickthrough = true
        local camera = newCamera()
        camera.clearColour = Vector4.new(0.0, 0.0, 0.0, 0.0)
        camera.useLookAt = true
        local none = 0 -- ui.ModelCameraTransition.NONE, if this client has the enum
        pcall(function() none = ui.ModelCameraTransition.NONE end)
        local cameraID = group:AddCamera(camera)
        group:SwitchCamera(cameraID, none, -1, 0.0)
        local model = ui.Model.new(group)
        model.clickthrough = true
        return { group = group, camera = camera, cameraID = cameraID, model = model }
    end)
    if not ok then
        pcall(function() group:Destroy() end) -- nothing half-made left in the panel
        error(slot, 0)
    end
    return slot
end

local function destroySlot(panel, index)
    local model, slot = panel.models[index], panel.orbits[index]
    pcall(function() model:Destroy() end)
    if slot then pcall(function() slot.group:Destroy() end) end
    panel.orbits[index] = nil
end

local function plainSlot(parent)
    local model = ui.Model.new(parent)
    model.clickthrough = true
    return { model = model }
end

-- Makes slot `index` a plain model or one with an orbiting camera; true if it was rebuilt. The new
-- one is made before the old one goes: if the camera can't be made, the head stays drawn plainly
-- (and it isn't tried again until the plugin reloads).
local orbitFailed = false

local function useOrbit(panel, index, wanted)
    wanted = wanted and not orbitFailed
    if (panel.orbits[index] ~= nil) == wanted then return false end
    local ok, made = pcall(wanted and orbitSlot or plainSlot, panel.window.content)
    if not ok then
        log("couldn't make " .. (wanted and "the camera round the head" or "the head's model") .. ": " .. tostring(made))
        if wanted then orbitFailed = true end
        return false
    end
    destroySlot(panel, index)
    panel.models[index] = made.model
    panel.orbits[index] = made.group and made or nil
    panel.keys[index], panel.anims[index], panel.layout = nil, nil, nil
    return true
end

-- Makes the panel hold `count` models, side by side across its content.
local function layoutModels(panel, count)
    panel.orbits = panel.orbits or {}
    while #panel.models < count do
        local ok, model = pcall(function()
            local model = ui.Model.new(panel.window.content)
            model.clickthrough = true
            return model
        end)
        if not ok then return end
        panel.models[#panel.models + 1] = model
    end
    while #panel.models > count do
        local index = #panel.models
        destroySlot(panel, index)
        panel.models[index] = nil
        panel.keys[index], panel.anims[index] = nil, nil
    end
    local width, height = contentSize(panel)
    if width == nil then return end
    local layout = count .. ":" .. width .. "x" .. height
    if layout == panel.layout then return end
    panel.layout = layout
    local share = width / math.max(1, count)
    for index, model in ipairs(panel.models) do
        pcall(function()
            local slot = panel.orbits[index]
            local box = slot and slot.group or model
            box:SetPos(math.floor((index - 1) * share), 0)
            box:SetSize(math.floor(share), height)
            if slot then
                model:SetPos(0, 0)
                model:SetSize(math.floor(share), height)
                slot.fit = height / math.max(1, math.min(share, height))
                if slot.side ~= nil then placeCamera(slot) end
            end
        end)
    end
end

-- Applies the heads to the panel's models.
local function mirror(panel, heads, kind)
    layoutModels(panel, #heads)
    local rebuilt = false
    for index in ipairs(heads) do
        if panel.models[index] ~= nil then rebuilt = useOrbit(panel, index, true) or rebuilt end
    end
    if rebuilt then layoutModels(panel, #heads) end
    local width, height = contentSize(panel)
    local share = width and math.min(width / math.max(1, #heads), height) or BASE_SIZE
    for index, values in ipairs(heads) do
        local model = panel.models[index]
        if model ~= nil then
            pcall(function()
                local key = tostring(values.modelType) .. ":" .. tostring(values.id)
                if key ~= panel.keys[index] then
                    -- No secondary id: it only means something for PLAYER_HEAD_NOWORN.
                    model:SetModel(values.modelType, values.id)
                    panel.keys[index], panel.anims[index] = key, nil
                end
                if values.anim ~= panel.anims[index] then
                    model.animID = values.anim
                    panel.anims[index] = values.anim
                end
                model.orthographic = values.ortho
                local slot = panel.orbits[index]
                if slot ~= nil then
                    -- Its camera, for this kind of head in this panel.
                    local view = type(values.view) == "number" and values.view or nil
                    local headType = tonumber(values.modelType)
                    if slot.side ~= kind or slot.headType ~= headType or slot.view ~= view or slot.id ~= values.id then
                        slot.side, slot.headType, slot.view, slot.id = kind, headType, view, values.id
                        placeCamera(slot)
                        log(("camera for %s (%s %s): the game's view distance %s, ours %d"):format(
                            tostring(values.speaker), headType == PLAYER_HEAD and "player" or "NPC", tostring(values.id),
                            tostring(view), math.floor(slot.distance or 0)))
                    end
                elseif type(values.view) == "number" then
                    -- Drawn plainly (no camera of its own): closer as the panel grows, so the head
                    -- grows with it, facing the screen.
                    model.viewDistance = math.floor(values.view * BASE_SIZE / math.max(1, share))
                end
            end)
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

local function screenTurn(panel)
    local ok, turn, tilt = pcall(function()
        local root, screen = panel.window.root, WindowStyle.parentLayer()
        local function towards(start, size, whole)
            local half = whole / 2
            return math.max(-1, math.min(1, (start + size / 2 - half) / math.max(1, half))) * FOLLOW_RATE
        end
        local function stepped(t) return math.floor(t * 100 + 0.5) / 100 end
        local tilt = -towards(root.y, root.height, screen.height)
        if tilt > 0 then tilt = tilt * DOWN_SHARE end
        return stepped(towards(root.x, root.width, screen.width)), stepped(tilt)
    end)
    if ok and type(turn) == "number" and type(tilt) == "number" then return turn, tilt end
    return nil
end

-- Turns a panel's heads by where it is (or back to their panel's way when not following).
local function followScreen(panel)
    local turn, tilt
    if ChatHeads.followScreen then turn, tilt = screenTurn(panel) end
    for _, slot in pairs(panel.orbits or {}) do
        if slot.turn ~= turn or slot.tilt ~= tilt then
            slot.turn, slot.tilt = turn, tilt
            if slot.side ~= nil then pcall(placeCamera, slot) end
        end
    end
end

-- Remembers where a panel was moved or resized to.
local function trackGeometry(panel, kind)
    pcall(function()
        local root = panel.window.root
        local g = Settings.values[KINDS[kind].setting]
        if root.x ~= g.x or root.y ~= g.y or root.width ~= g.width or root.height ~= g.height then
            Settings.set(KINDS[kind].setting, { x = root.x, y = root.y, width = root.width, height = root.height })
        end
    end)
end

function ChatHeads.init(prettyui)
    PrettyUI = prettyui
end

local pending = nil  -- kind -> { values... } or false, from the last server tick, for the next frame
local current = {}   -- kind -> the heads last applied (applied again as the panel is resized)
local boxGoneFor = 0 -- seconds since a dialogue box was last on screen (ChatHeads.boxOnScreen)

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

local function titleOf(heads, fallback)
    local names = {}
    for _, values in ipairs(heads) do
        if values.speaker ~= nil and values.speaker ~= "" then names[#names + 1] = values.speaker end
    end
    return #names > 0 and table.concat(names, ", ") or fallback
end

-- Empties a panel kept up with nobody talking: no heads, the default title.
local function clearHeads(panel, kind)
    layoutModels(panel, 0)
    panel.keys, panel.anims, panel.layout = {}, {}, nil
    current[kind] = nil
    local title = KINDS[kind].title
    if panel.title ~= title and not panel.noTitle then
        pcall(function() panel.window:SetTitle(title) end)
        panel.title = title
    end
end

-- Called every frame: opens, shows, hides and updates the panels from the last tick's reading, and
-- keeps the heads fitted to their panels as they are resized.
function ChatHeads.tick(dt)
    -- The dialogue box gone for HIDE_DELAY: nobody talking from now, without waiting for the server tick.
    if ChatHeads.boxOnScreen ~= nil then
        local ok, shown = pcall(ChatHeads.boxOnScreen)
        boxGoneFor = (ok and shown) and 0 or boxGoneFor + (dt or 0)
        if boxGoneFor >= HIDE_DELAY and pending == nil and next(current) ~= nil then
            pending = { dialogueShowing = false, npc = false, player = false }
        end
    end
    -- "Only the heads" switched: the panels made invisible, or visible again.
    for _, panel in pairs(panels) do
        if panel.headsOnly ~= ChatHeads.headsOnly then
            panel.headsOnly = ChatHeads.headsOnly
            WindowStyle.setGhost(panel.window, ChatHeads.headsOnly)
        end
    end
    -- Kept up with nobody talking: the last heads go after HIDE_DELAY.
    for kind, panel in pairs(panels) do
        if panel.idleFor ~= nil then
            panel.idleFor = panel.idleFor + (dt or 0)
            if panel.idleFor >= HIDE_DELAY then
                panel.idleFor = nil
                clearHeads(panel, kind)
            end
        end
    end
    if pending ~= nil then
        local now = pending
        pending = nil
        for kind, info in pairs(KINDS) do
            local always = ChatHeads.enabled and ChatHeads.alwaysVisible[kind] == true
            local heads = now[kind]
            local panel = panels[kind]
            if not heads and always then
                -- Nobody talking, but kept up (to arrange): the last heads go after HIDE_DELAY.
                if panel == nil then
                    panel = create(kind)
                    panels[kind] = panel
                end
                if panel ~= nil then
                    if now.dialogueShowing and current[kind] ~= nil then
                        -- The dialogue goes on in a box without this side's heads: cleared at once.
                        panel.idleFor = nil
                        clearHeads(panel, kind)
                    elseif panel.talking and boxGoneFor >= HIDE_DELAY then
                        panel.idleFor = nil -- the box already gone for HIDE_DELAY: cleared now
                        clearHeads(panel, kind)
                    elseif panel.talking then
                        panel.idleFor = 0 -- the dialogue ended: cleared in a moment
                    end
                    panel.talking = false
                    if not panel.dismissed then show(panel) end
                end
            elseif not heads then
                current[kind] = nil
                if panel ~= nil then
                    hide(panel)
                    panel.dismissed, panel.talking, panel.idleFor = false, false, nil
                    -- Emptied, so the last heads aren't there when it's next shown with nobody talking
                    -- ("always show" turned on): a fresh start.
                    clearHeads(panel, kind)
                end
            else
                current[kind] = heads
                if panel == nil then
                    panel = create(kind)
                    panels[kind] = panel
                end
                -- Closed with its X: back when this side next starts talking.
                if panel ~= nil and not panel.talking then panel.dismissed = false end
                if panel ~= nil then panel.talking, panel.idleFor = true, nil end
                if panel ~= nil and not panel.dismissed then
                    show(panel)
                    local title = titleOf(heads, info.title)
                    if title ~= panel.title and not panel.noTitle then
                        pcall(function() panel.window:SetTitle(title) end)
                        panel.title = title
                    end
                    mirror(panel, heads, kind)
                end
            end
        end
    else
        -- Between ticks only a resize changes anything.
        for kind, panel in pairs(panels) do
            local heads = current[kind]
            if panel.shown and heads ~= nil then
                local width, height = contentSize(panel)
                if width ~= nil and panel.layout ~= (#heads .. ":" .. width .. "x" .. height) then mirror(panel, heads, kind) end
            end
        end
    end
    for kind, panel in pairs(panels) do
        if panel.shown then
            trackGeometry(panel, kind)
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

-- Logout or shutdown.
function ChatHeads.destroy()
    pending, current = nil, {}
    for kind, panel in pairs(panels) do
        WindowStyle.detach(panel.window)
        pcall(function() panel.window:Destroy() end)
        panels[kind] = nil
    end
end

-- Debug support (used only by src/debug/reader_debug.lua's camera sliders)

-- The camera settings, tuned by eye against the game's own heads.
ChatHeads.cameras = CAMERAS

-- The cameras were changed: placed again on screen at once.
function ChatHeads.refreshCameras()
    for _, panel in pairs(panels) do
        for _, slot in pairs(panel.orbits or {}) do
            if slot.side ~= nil then pcall(placeCamera, slot) end
        end
    end
end

return ChatHeads
