-- Chat head panels: two small floating panels, one for the NPC and one for the player, each shown while that side is
-- talking. Each copies its side's chat head from the dialogue box, including its animation and camera distance. A
-- box shows at most two heads, which src/game/dialogue_heads.lua splits one per side. The panels are thin PrettyUI
-- frames that move with Alt held down, resize by their edges and have a small close button of ours.
--
-- Capture reads the heads into plain values as it reads the box and reports them when they change. The panels are
-- built and updated from those on the next frame, and a frame with nothing waiting does nothing. The heads themselves
-- are drawn by src/ui/head_view.lua.

local BoxState = require("src/game/box_state")
local Cutscene = require("src/game/cutscene")
local Dev = require("src/dev")
local Settings = require("src/data/settings")
local HeadView = require("src/ui/head_view")
local State = require("src/ui/reader_state")
local WindowStyle = require("src/ui/window_style")

local ChatHeads = {}

-- Each panel's name (used only in the error printed when it can't be made), the text an empty panel shows, the
-- setting that remembers its place and the setting that keeps it shown.
local SIDES = {
    npc = { title = "NPC chat head", placeholder = "NPC Chathead", placeSetting = "npcHeadPanel",
        alwaysSetting = "chatHeadsAlwaysNpc" },
    player = { title = "Your chat head", placeholder = "Your Chathead", placeSetting = "playerHeadPanel",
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

-- Each side's panel, with its window, placeholder text, head slot and the state last applied to it.
-- A panel's fields: side, parent (the layer it is in), window, label (the text component showing the placeholder)
-- and slot (nil while it shows no head); wanted (should be up, cutscenes aside), visible (what PrettyUI was last
-- told), dismissed (closed with its X until its side next talks) and talking (its side has a head in the box now);
-- transparency, keepFrame and fullyTransparent; layoutWidth and layoutHeight (the size the slot was placed at).
local panels = {}

-- Shows or hides a panel to match whether it is wanted, hiding panels whose side isn't talking during a cutscene.
local function refreshVisible(panel)
    local visible = panel.wanted and not (Cutscene.playing and not panel.talking)
    if visible == panel.visible then return end
    panel.visible = visible
    if visible then panel.window:Show() else panel.window:Hide() end
end

-- Records whether a panel is wanted, then applies it.
local function setWanted(panel, wanted)
    panel.wanted = wanted
    refreshVisible(panel)
end

-- Shows the placeholder text only while the panel is empty and not fully transparent.
local function refreshLabel(panel)
    local hidden = panel.slot ~= nil or panel.fullyTransparent
    if panel.label.hidden ~= hidden then panel.label.hidden = hidden end
end

-- Applies the panels' own transparency setting, keeping the frame visible on always-shown panels so they can be found.
-- A fully opaque panel takes clicks, while any see-through one lets them through to the game.
local function applyTransparency(panel)
    local transparency = Settings.values.chatHeadTransparency / 100
    local keepFrame = Settings.values[SIDES[panel.side].alwaysSetting]
    if transparency == panel.transparency and keepFrame == panel.keepFrame then return end
    panel.transparency, panel.keepFrame = transparency, keepFrame
    panel.fullyTransparent = WindowStyle.setPanelTransparency(panel.window, transparency, keepFrame)
    WindowStyle.setClickThrough(panel.window, transparency > 0)
    refreshLabel(panel)
end

-- Gives the panel a head slot filling its content, or takes the slot and its model away when it shows no head.
-- Returns whether the head needs refitting, so the caller places the camera again.
local function layoutSlot(panel, hasHead)
    local window = panel.window
    if hasHead and panel.slot == nil then
        panel.slot = HeadView.newSlot(State.PrettyUI, window.content)
        panel.layoutWidth, panel.layoutHeight = nil, nil -- A new slot is always placed.
    elseif not hasHead and panel.slot ~= nil then
        panel.slot.group:Destroy() -- This also destroys the group's model.
        panel.slot = nil
    end
    refreshLabel(panel)
    if not hasHead then return false end
    -- The content size comes from PrettyUI's own numbers because the content lags behind a resize.
    local width, height = window.contentWidth, window.height - PANEL_BORDER * 2
    if width == panel.layoutWidth and height == panel.layoutHeight then return false end
    panel.layoutWidth, panel.layoutHeight = width, height
    return HeadView.place(panel.slot, 0, 0, math.floor(width), height)
end

-- How strongly a panel's heads turn towards the middle of the screen, with looking down toned down.
local FOLLOW_RATE = 1.25
local DOWN_SHARE = 0.7

-- How far from the middle of the screen a panel is along one axis, as a signed turn amount. It is negative for a
-- panel left of or above the middle and positive for one right of or below it, up to FOLLOW_RATE either way.
local function offCentre(start, size, whole)
    local half = whole / 2
    return math.max(-1, math.min(1, (start + size / 2 - half) / math.max(1, half))) * FOLLOW_RATE
end

-- How far a panel's heads should turn and tilt for where it is on screen.
local function screenTurn(panel)
    if not Settings.values.chatHeadsFollow then return nil, nil end
    local root, layer = panel.window.root, panel.parent
    local turn = offCentre(root.x, root.width, layer.width)
    -- The sign is flipped so that a positive tilt looks down, which is what a panel above the middle needs.
    local tilt = -offCentre(root.y, root.height, layer.height)
    if tilt > 0 then tilt = tilt * DOWN_SHARE end
    -- Rounded to a hundredth so the cameras move only when the turn really changes.
    local roundedTurn = math.floor(turn * 100 + 0.5) / 100
    local roundedTilt = math.floor(tilt * 100 + 0.5) / 100
    return roundedTurn, roundedTilt
end

-- Shows a side's head in the panel, turned to suit its place on screen, placing the camera again if needed. heads is
-- the side's list as capture reports it, which holds one head.
local function showHead(panel, heads)
    local head = heads[1]
    local refit = layoutSlot(panel, true)
    local turn, tilt = screenTurn(panel)
    local slot = panel.slot
    local newHead = HeadView.show(slot, head, panel.side)
    local turned = slot.turn ~= turn or slot.tilt ~= tilt
    slot.turn, slot.tilt = turn, tilt
    if turned or refit or newHead then HeadView.placeCamera(slot) end
    if newHead and Dev.log then
        Dev.log(("chat heads: camera for %s %s: the game's view distance %s, ours %d"):format(
            head.modelType == PLAYER_HEAD and "player" or "NPC",
            tostring(head.modelID), tostring(head.viewDistance), math.floor(slot.distance)))
    end
end

-- The heads capture last reported, by side, or an empty table once the box has gone.
local lastHeads = {}
-- Whether lastHeads is a report from a box (ChatHeads.headsChanged) and not the emptying after the box went.
local headsFromBox = false
-- The heads each panel displays, by side, kept so placeChanged can refit them and rebuild can show them again.
local shownHeads = {}
local pending = false -- Whether the last heads await the next frame.

-- Saves a panel's new place and refits and turns its heads after it is moved or resized.
local function placeChanged(panel)
    local side = panel.side
    if panels[side] ~= panel then return end -- The panel is going away.
    Settings.trackWindow(SIDES[side].placeSetting, panel.window.root)
    if shownHeads[side] ~= nil then showHead(panel, shownHeads[side]) end
end

local function createPanel(side)
    -- The panels always go in the game area, never above the game's own interfaces. That relies on parentLayer
    -- being called with no key here, for which main.lua's onTopLayer always says no.
    local parent = WindowStyle.parentLayer()
    local sideInfo, PrettyUI = SIDES[side], State.PrettyUI
    -- Use where it was left last time, or a spot beside the reader.
    local x, y, width, height = Settings.headRect(sideInfo.placeSetting, parent.width, parent.height)
    local panel = { side = side, wanted = true, visible = true, parent = parent }
    local made = State.makeWindow(sideInfo.title .. " panel", function()
        panel.window = PrettyUI.Panel.new(parent, {
            categoryID = "auto",
            x = x, y = y, width = width, height = height,
            minWidth = PANEL_MIN, minHeight = PANEL_MIN,
            resizable = true,
            scrollable = false,
            -- A closed panel stays hidden until this side starts talking again, and stops being always shown.
            onClose = function()
                -- PrettyUI hides the panel itself straight after this, so the state is only recorded here and
                -- setWanted, which would hide it as well, isn't used.
                panel.dismissed, panel.wanted, panel.visible = true, false, false
                local always = sideInfo.alwaysSetting
                if Settings.values[always] then Settings.set(always, false) end
            end,
        })
        local window = panel.window
        -- PrettyUI's panels have no close button, so this adds a small one in the top right corner.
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
        -- The panel's name and a hint on moving it, centred over its contents.
        local label = PrettyUI.NewComponent(ui.Text, window.root)
        label:SetPos(PANEL_BORDER, PANEL_BORDER)
        label:SetSize(-PANEL_BORDER * 2, -PANEL_BORDER * 2, 1.0, 1.0)
        label.font = id.Font.MUSEO_SANS_11PT_REGULAR
        label.rgba = LABEL_COLOUR
        label.isShadowed = true
        label.maxLines = 0
        label.alignHorizontal = ui.AlignMode.CENTRE
        label.alignVertical = ui.AlignMode.CENTRE
        label.content = sideInfo.placeholder .. LABEL_HINT
        label.clickthrough = true
        panel.label = label
    end)
    -- If PrettyUI fails to make the panel, destroy what was made of it and return nil.
    if not made then
        if panel.window ~= nil then panel.window:Destroy() end
        return nil
    end
    WindowStyle.attachPlainPanel(panel.window)
    applyTransparency(panel)
    -- Hooks into PrettyUI's drag and resize callbacks so the panel's place is followed without checking every frame.
    local bounds = panel.window.dockBounds
    for _, name in ipairs({ "RememberPosition", "onResize" }) do
        local original = bounds[name]
        bounds[name] = function(...)
            original(...)
            placeChanged(panel)
        end
    end
    return panel
end

-- Stores the heads of the dialogue box on screen for the next frame to apply.
function ChatHeads.headsChanged(heads)
    lastHeads, headsFromBox, pending = heads, true, true
end

-- Applies changed settings to the panels and reapplies the heads.
function ChatHeads.settingsChanged()
    for _, panel in pairs(panels) do applyTransparency(panel) end
    pending = true
end

-- Empties a panel of its head.
local function clearHeads(panel)
    layoutSlot(panel, false)
    shownHeads[panel.side] = nil
end

-- Hides the panels whose side isn't talking when a cutscene starts, and shows them again when it ends.
function ChatHeads.cutsceneChanged()
    for _, panel in pairs(panels) do refreshVisible(panel) end
end

-- Runs every frame to open, show, hide and update the panels from the latest reading.
function ChatHeads.onFrame()
    local boxGone = not BoxState.recentlyUp()
    -- Nobody is talking once the box has been gone a moment, which is when the windows shown with a box hide too, so
    -- the heads are emptied then.
    if boxGone and not pending and (headsFromBox or next(shownHeads) ~= nil) then
        lastHeads, headsFromBox, pending = {}, false, true
    end
    if not pending then return end
    pending = false
    local enabled = Settings.chatHeadsOn()
    for side, sideInfo in pairs(SIDES) do
        local always = enabled and Settings.values[sideInfo.alwaysSetting]
        local heads = enabled and lastHeads[side]
        local panel = panels[side]
        if heads or always then
            -- Makes the panel if needed; if PrettyUI fails, try again at the next update.
            panel = panel or createPanel(side)
            panels[side] = panel
            if panel ~= nil then
                if heads then
                    shownHeads[side] = heads
                    -- A panel closed with its button comes back when this side next starts talking.
                    if not panel.talking then panel.dismissed = false end
                elseif shownHeads[side] ~= nil and (headsFromBox or boxGone) then
                    -- An always-shown panel is emptied once the dialogue moves on: either the box reported heads
                    -- with none on this side, or the box has gone. The bracket leaves the heads alone in the one
                    -- other case, an update for another reason (such as a changed setting) while a box is up that
                    -- capture hasn't reported heads for yet.
                    clearHeads(panel)
                end
                panel.talking = heads and true or false
                setWanted(panel, not panel.dismissed)
                if heads and not panel.dismissed then showHead(panel, heads) end
            end
        elseif panel ~= nil then
            -- This side stopped talking: hide and empty its panel so old heads don't reappear later.
            panel.dismissed, panel.talking = false, false
            setWanted(panel, false)
            clearHeads(panel)
        end
    end
end

-- Remakes the panels from the current settings, keeping the heads they had.
function ChatHeads.rebuild()
    local heads = shownHeads
    ChatHeads.destroy()
    ChatHeads.headsChanged(heads)
end

-- Destroys the panels.
function ChatHeads.destroy()
    -- Forgets the panels first, so if a Destroy fails no dead panel stays in use.
    local old = panels
    pending, shownHeads, panels = false, {}, {}
    for _, panel in pairs(old) do WindowStyle.destroy(panel.window) end
end

return ChatHeads
