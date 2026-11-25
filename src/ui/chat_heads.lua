-- Chat head panels: two small floating panels, one for the NPC and one for the player, each shown while that side is
-- talking. Each copies the chat heads from the dialogue box, including their animations and camera distance, and a
-- box can show several heads side by side. The panels are thin PrettyUI frames that move with Alt held down, resize
-- by their edges and have a small close button of ours.
--
-- Capture reads the heads into plain values as it reads the box, and on the next frame the panels are built and
-- updated from them. The heads themselves are drawn by src/ui/head_view.lua.

local BoxState = require("src/game/box_state")
local Cutscene = require("src/game/cutscene")
local Dev = require("src/dev")
local Settings = require("src/data/settings")
local HeadView = require("src/ui/head_view")
local WindowStyle = require("src/ui/window_style")

local ChatHeads = {}

ChatHeads.onClosed = nil -- called with the panel's kind when the player closes it

-- Each panel's name, its placeholder text, the setting that remembers its place and the setting that keeps it shown.
local KINDS = {
    npc = { title = "NPC chat head", label = "NPC Chathead", placeSetting = "npcHeadWindow",
        alwaysSetting = "chatHeadsAlwaysNpc" },
    player = { title = "Your chat head", label = "Your Chathead", placeSetting = "playerHeadWindow",
        alwaysSetting = "chatHeadsAlwaysPlayer" },
}
local PLAYER_HEAD = ui.ModelType.PLAYER_HEAD
-- PrettyUI's panel border, and the smallest size a panel can be.
local PANEL_BORDER = 4
local PANEL_MIN = PANEL_BORDER * 2 + WindowStyle.MIN_CONTENT
-- The close button's size and its distance from the panel's top right corner.
local CLOSE_SIZE, CLOSE_INSET = 14, 4
-- The empty panel's hint on how to move it.
local LABEL_HINT = "<br>Alt + drag to move"
local LABEL_COLOUR = 0xFFFFFFFF

local PrettyUI = nil
-- Each kind's panel, with its window, placeholder text, head slots and the state last applied to it.
local panels = {}


-- Shows or hides a panel to match whether it is wanted, hiding panels whose side isn't talking during a cutscene.
local function refreshVisible(panel)
    local visible = panel.shown and not (Cutscene.playing and not panel.talking)
    if visible == panel.visible then return end
    panel.visible = visible
    if visible then panel.window:Show() else panel.window:Hide() end
end

-- Records whether a panel is wanted, then applies it.
local function setShown(panel, shown)
    panel.shown = shown
    refreshVisible(panel)
end

-- PrettyUI's panels have no close button, so this adds a small one in the top right corner.
local function addClose(window)
    local button = PrettyUI.NewComponent(ui.Sprite, window.root)
    button:SetPos(-CLOSE_SIZE - CLOSE_INSET, CLOSE_INSET, 1.0)
    button:SetSize(CLOSE_SIZE, CLOSE_SIZE)
    button.spriteID = PrettyUI.Sprites.CLOSE
    button.clickthrough = false
    WindowStyle.hoverSprite(button, PrettyUI.Sprites.CLOSE, PrettyUI.Sprites.CLOSE_ACTIVE)
    button:Subscribe(ui.Hook.ONCLICK, function()
        window:Close()
        return false
    end)
    button:MoveToFront()
    window.closeButton = button
end

-- The panel's name and a hint on moving it, centred over its contents.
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

-- Shows the placeholder text only while the panel is empty and not fully transparent.
local function refreshLabel(panel)
    local hidden = #panel.slots > 0 or panel.fullyTransparent
    if panel.label.hidden ~= hidden then panel.label.hidden = hidden end
end

-- Applies the panels' own transparency setting, keeping the frame visible on always-shown panels so they can be found.
-- A fully opaque panel takes clicks, while any see-through one lets them through to the game.
local function applyTransparency(panel)
    local transparency = Settings.values.chatHeadTransparency / 100
    local keepFrame = Settings.values[KINDS[panel.kind].alwaysSetting]
    if transparency == panel.transparency and keepFrame == panel.keepFrame then return end
    panel.transparency, panel.keepFrame = transparency, keepFrame
    panel.fullyTransparent = WindowStyle.setPanelTransparency(panel.window, transparency, keepFrame)
    WindowStyle.setClickThrough(panel.window, transparency > 0)
    refreshLabel(panel)
end

-- The panel's content size, read from PrettyUI's own numbers because the content lags behind a resize.
local function contentSize(panel)
    local window = panel.window
    return window.contentWidth, window.height - PANEL_BORDER * 2
end

-- Gives the panel the right number of head slots, side by side across its content.
-- Returns whether a slot's head needs refitting, so the caller places the cameras again.
local function layoutModels(panel, count)
    local slots = panel.slots
    while #slots < count do slots[#slots + 1] = HeadView.newSlot(PrettyUI, panel.window.content) end
    while #slots > count do
        slots[#slots].group:Destroy() -- destroying the group also destroys its model
        slots[#slots] = nil
    end
    refreshLabel(panel)
    local width, height = contentSize(panel)
    if count == panel.layoutCount and width == panel.layoutWidth and height == panel.layoutHeight then return false end
    panel.layoutCount, panel.layoutWidth, panel.layoutHeight = count, width, height
    local slotWidth = width / count
    local refit = false
    for index, slot in ipairs(slots) do
        refit = HeadView.place(slot, math.floor((index - 1) * slotWidth), 0, math.floor(slotWidth), height) or refit
    end
    return refit
end

-- How strongly a panel's heads turn towards the middle of the screen, with looking down toned down.
local FOLLOW_RATE = 1.25
local DOWN_SHARE = 0.7

-- How far from the middle of the screen a panel is, as a turn amount.
local function towards(start, size, whole)
    local half = whole / 2
    return math.max(-1, math.min(1, (start + size / 2 - half) / math.max(1, half))) * FOLLOW_RATE
end

-- Rounds a turn to a hundredth so the cameras move only when it really changes.
local function stepped(turn) return math.floor(turn * 100 + 0.5) / 100 end

-- How far a panel's heads should turn and tilt for where it is on screen, or nil for straight ahead when that
-- setting is off.
local function screenTurn(panel)
    if not Settings.values.chatHeadsFollow then return nil, nil end
    local root, screen = panel.window.root, panel.parent
    local tilt = -towards(root.y, root.height, screen.height)
    if tilt > 0 then tilt = tilt * DOWN_SHARE end
    return stepped(towards(root.x, root.width, screen.width)), stepped(tilt)
end

-- Sets a slot's turn and returns whether it changed.
local function turnSlot(slot, turn, tilt)
    if slot.turn == turn and slot.tilt == tilt then return false end
    slot.turn, slot.tilt = turn, tilt
    return true
end

-- Shows the given heads in the panel, turned to suit its place on screen, placing each camera once if needed.
local function showHeads(panel, heads)
    local refit = layoutModels(panel, #heads)
    local turn, tilt = screenTurn(panel)
    for index, head in ipairs(heads) do
        local slot = panel.slots[index]
        local newHead = HeadView.show(slot, head, panel.kind)
        if turnSlot(slot, turn, tilt) or refit or newHead then HeadView.placeCamera(slot) end
        if newHead and Dev.log then
            Dev.log(("chat heads: camera for %s %s: the game's view distance %s, ours %d"):format(
                head.modelType == PLAYER_HEAD and "player" or "NPC",
                tostring(head.modelID), tostring(head.viewDistance), math.floor(slot.distance)))
        end
    end
end

-- Turns a panel's heads to suit its place on screen.
local function followScreen(panel)
    local turn, tilt = screenTurn(panel)
    for _, slot in ipairs(panel.slots) do
        if turnSlot(slot, turn, tilt) then HeadView.placeCamera(slot) end
    end
end

local shownHeads = {} -- the heads last shown in each kind's panel

-- Saves a panel's new place and refits or turns its heads after it is moved or resized.
local function placeChanged(panel)
    local kind = panel.kind
    if panels[kind] ~= panel then return end -- the panel is being destroyed
    Settings.trackWindow(KINDS[kind].placeSetting, panel.window.root)
    local heads = shownHeads[kind]
    local width, height = contentSize(panel)
    if heads ~= nil and (width ~= panel.layoutWidth or height ~= panel.layoutHeight) then
        showHeads(panel, heads)
    else
        followScreen(panel)
    end
end

-- Hooks into PrettyUI's drag and resize callbacks so a panel's place is followed without checking every frame.
local function watchPlace(panel)
    local bounds = panel.window.dockBounds
    local remember, onResize = bounds.RememberPosition, bounds.onResize
    bounds.RememberPosition = function(...)
        remember(...)
        placeChanged(panel)
    end
    bounds.onResize = function(...)
        onResize(...)
        placeChanged(panel)
    end
end

local function createPanel(kind)
    -- The panels always go in the game area, never above the game's own interfaces.
    local parent = WindowStyle.parentLayer()
    local kindInfo = KINDS[kind]
    -- Use where it was left last time, or a spot beside the reader.
    local x, y, width, height = Settings.headRect(kindInfo.placeSetting, parent.width, parent.height)
    local panel = { kind = kind, shown = true, visible = true, parent = parent, slots = {} }
    local ok, err = pcall(function()
        panel.window = PrettyUI.Panel.new(parent, {
            categoryID = "auto",
            x = x, y = y, width = width, height = height,
            minWidth = PANEL_MIN, minHeight = PANEL_MIN,
            resizable = true,
            scrollable = false,
            -- A closed panel stays hidden until this side starts talking again.
            onClose = function()
                panel.dismissed, panel.shown, panel.visible = true, false, false
                if ChatHeads.onClosed then ChatHeads.onClosed(kind) end
            end,
        })
        addClose(panel.window)
        panel.label = addLabel(panel.window, kindInfo.label)
    end)
    if not ok then
        print("[read_later] could not open the " .. kindInfo.title .. " panel: " .. tostring(err))
        return nil
    end
    WindowStyle.attachPlainPanel(panel.window)
    applyTransparency(panel)
    watchPlace(panel)
    return panel
end

function ChatHeads.init(prettyui)
    PrettyUI = prettyui
end

local pending = nil  -- the heads waiting to be applied on the next frame

-- Stores new heads, and whether any dialogue box is up, to be applied on the next frame.
local lastHeads, lastShowing = {}, false
function ChatHeads.headsChanged(heads, dialogueShowing)
    lastHeads, lastShowing = heads, dialogueShowing
    local enabled = Settings.chatHeadsOn()
    if not enabled and next(panels) == nil then
        pending = nil
        return
    end
    pending = { dialogueShowing = dialogueShowing }
    for kind in pairs(KINDS) do
        pending[kind] = enabled and heads[kind] or false
    end
end

-- Applies changed settings to the panels and reapplies the heads.
function ChatHeads.settingsChanged()
    for _, panel in pairs(panels) do
        applyTransparency(panel)
        followScreen(panel)
    end
    ChatHeads.headsChanged(lastHeads, lastShowing)
end

-- Empties a panel that stays up while nobody is talking.
local function clearHeads(panel)
    layoutModels(panel, 0)
    shownHeads[panel.kind] = nil
end

-- The kind's panel, made if needed, or nil if it can't be made.
local function panelFor(kind)
    panels[kind] = panels[kind] or createPanel(kind)
    return panels[kind]
end

-- Hides the panels whose side isn't talking when a cutscene starts, and shows them again when it ends.
function ChatHeads.cutsceneChanged()
    for _, panel in pairs(panels) do refreshVisible(panel) end
end

-- Runs every frame to open, show, hide and update the panels from the latest reading.
-- It also clears the heads soon after the dialogue box goes.
function ChatHeads.tick()
    local boxGone = not BoxState.recentlyUp()
    -- Once the box has been gone a moment nobody is talking, and no read will say so.
    if boxGone and pending == nil and next(shownHeads) ~= nil then
        pending = { dialogueShowing = false, npc = false, player = false }
    end
    if pending == nil then return end
    local reading = pending
    pending = nil
    local enabled = Settings.chatHeadsOn()
    for kind in pairs(KINDS) do
        local always = enabled and Settings.values[KINDS[kind].alwaysSetting]
        local heads = reading[kind]
        local panel = panels[kind]
        if not heads and always then
            -- The panel is kept up while nobody talks, so its last heads stay until the dialogue moves on.
            panel = panelFor(kind)
            if panel ~= nil then
                if shownHeads[kind] ~= nil and (reading.dialogueShowing or boxGone) then clearHeads(panel) end
                panel.talking = false
                setShown(panel, not panel.dismissed)
            end
        elseif not heads then
            -- This side stopped talking, so its panel is hidden and emptied.
            shownHeads[kind] = nil
            -- Only act once, so an empty hidden panel is left alone on later ticks.
            local inUse = panel ~= nil
                and (panel.shown or panel.talking or panel.dismissed or (panel.layoutCount or 0) > 0)
            if inUse then
                panel.dismissed, panel.talking = false, false
                setShown(panel, false)
                -- Empty it so old heads don't reappear if it is later shown with nobody talking.
                clearHeads(panel)
            end
        else
            -- This side is talking, so its panel is made if needed and shows the new heads.
            panel = panelFor(kind)
            -- A panel that couldn't be made is retried only when the heads next change.
            shownHeads[kind] = panel ~= nil and heads or nil
            if panel ~= nil then
                -- A panel closed with its button comes back when this side next starts talking.
                if not panel.talking then panel.dismissed = false end
                panel.talking = true
                setShown(panel, not panel.dismissed)
                if not panel.dismissed then showHeads(panel, heads) end
            end
        end
    end
end

-- Remakes the panels in the current parent layer, keeping the heads they had.
function ChatHeads.rebuild()
    local heads = shownHeads
    ChatHeads.destroy()
    pending = { dialogueShowing = true }
    for kind in pairs(KINDS) do pending[kind] = heads[kind] or false end
end

-- Destroys the panels on logout or shutdown.
function ChatHeads.destroy()
    -- Forget the panels first so a failed Destroy can't leave a dead panel in use.
    local old = panels
    pending, shownHeads, panels = nil, {}, {}
    for _, panel in pairs(old) do WindowStyle.destroy(panel.window) end
end

return ChatHeads
