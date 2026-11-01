-- How the plugin's PrettyUI windows (the reader and the chat head panels) behave, shared:
--   * in the game area, under the game's own interfaces (its dialogue box takes its own clicks), but
--     for the one the dialogue is picked in (WindowStyle.onTop), in the top plugin layer above them;
--   * background opacity follows the game's interface transparency setting;
--   * the game's "lock interface" setting stops moving and resizing;
--   * resize cursors on the edges and bigger corner resize areas;
--   * optionally invisible and click-through, all but their contents (the chat head panels);
--   * shown and hidden as they come and go (WindowStyle.show, WindowStyle.hide).
-- Windows are attached once created; Event.VarTransmit (wired in main.lua) updates them all.
-- PrettyUI's version is pinned (plugin.json), so its windows' parts (root, titleDrag, resize, _scroll...)
-- are used as they are, without guards.

local GameSettings = require("src/game/game_settings")

local WindowStyle = {}

local windows = setmetatable({}, { __mode = "k" }) -- window -> { lock, alpha, ghost, saved }: applied states

-- Debug hooks (set only in debug builds by src/debug/debug.lua): log(message).
WindowStyle.debug = nil

local function log(message)
    if WindowStyle.debug then WindowStyle.debug.log(message) end
end

-- The smallest a window can be made: its frame (PrettyUI 1.2.0's): its two 16-wide corners across, its
-- 32-high title bar and 8-high bottom border down, and at least 30 of contents (MIN_CONTENT). (Left out,
-- PrettyUI would use 220 by 140.)
-- Workaround: the game's dialogue box laid under a window shrunk to none (or nearly) would be too small,
-- and the game keeps making it again; so the contents never go below MIN_CONTENT.
WindowStyle.MIN_CONTENT = 30
WindowStyle.MIN_WIDTH = 16 * 2
WindowStyle.MIN_HEIGHT = 32 + 8 + WindowStyle.MIN_CONTENT

-- How long a window shown with the game's dialogue box stays after the box goes (the current dialogue's
-- window, the chat head panels), so it doesn't blink between one box and the next.
WindowStyle.HIDE_DELAY = 0.15

-- Set while the game uses its full-screen dialogue boxes: windows are made in the game area, below the
-- game's own interfaces (so behind those boxes), not in the top plugin layer above them all.
WindowStyle.behindGame = false

-- function(key) -> true for the window kept above the game's interfaces (main.lua: the one the dialogue
-- is picked in, "replace native dialogue UI", the game's box laid under it), by the key it's made with.
WindowStyle.onTop = nil

-- The layer a window is made in: the top plugin layer, above the game's own interfaces (the chatbox and
-- its dialogue included), for the window kept on top (WindowStyle.onTop, by key), unless
-- WindowStyle.behindGame; else the game area, below them (also the fallback).
function WindowStyle.parentLayer(key)
    if not WindowStyle.behindGame and key ~= nil and WindowStyle.onTop ~= nil and WindowStyle.onTop(key) then
        local ok, layer = pcall(function()
            return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
        end)
        if ok and layer ~= nil then return layer end
    end
    return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
end

-- Raises a window above its siblings.
-- Workaround: PrettyUI's title drag area and resize handles are the window's siblings, above it; they are
-- raised again after it, or the window would cover them and could no longer be dragged or resized.
function WindowStyle.bringToFront(window)
    window.root:MoveToFront()
    if window.titleDrag ~= nil then window.titleDrag:MoveToFront() end
    if window.resize ~= nil then window.resize:Refresh() end -- raises the handles
    if window.moveGrip ~= nil then window.moveGrip.layer:MoveToFront() end
end

-- Native resize cursors for PrettyUI's eight edge handles (window.resize.handles). Which diagonal
-- is which is unverified.
local RESIZE_CURSORS = {
    n = "TOPLEVEL_V2_SCALE_VERT", s = "TOPLEVEL_V2_SCALE_VERT",
    e = "TOPLEVEL_V2_SCALE_HORZ", w = "TOPLEVEL_V2_SCALE_HORZ",
    nw = "TOPLEVEL_V2_SCALE_DIAG_1", se = "TOPLEVEL_V2_SCALE_DIAG_1",
    ne = "TOPLEVEL_V2_SCALE_DIAG_2", sw = "TOPLEVEL_V2_SCALE_DIAG_2",
}

-- Bigger corner resize areas: CORNER_SIZE corners, edges shortened to match.
-- Workaround: PrettyUI's handles straddle the window edge by RESIZE_BORDER with 10x10 corners, and it
-- re-places them every client logic tick, so the window's _Refresh is replaced by a copy of PrettyUI
-- 1.2.0's (src/core/resize.lua, unchanged in 1.2.1). Handles are only moved when the layout changes.
-- Limitation: tied to PrettyUI's internals; on any error it falls back to PrettyUI's own layout.
local RESIZE_BORDER = 5
local CORNER_SIZE = 16
local HANDLE_ORDER = { "n", "s", "e", "w", "nw", "ne", "sw", "se" }
local EDGES = {
    n = { north = true }, s = { south = true }, e = { east = true }, w = { west = true },
    nw = { north = true, west = true }, ne = { north = true, east = true },
    sw = { south = true, west = true }, se = { south = true, east = true },
}

local function placeHandle(resize, key, x, y, width, height, visible, raise)
    local handle = resize.handles[key]
    local enabled = visible and width > 0 and height > 0
    if handle.hidden ~= not enabled then handle.hidden = not enabled end
    if handle.enabled ~= enabled then
        handle.enabled = enabled
        handle.clickthrough = not enabled
    end
    if resize.restoreHandle == handle or handle.x ~= x or handle.y ~= y then handle:SetPos(x, y) end
    if resize.restoreHandle == handle or handle.width ~= width or handle.height ~= height then
        handle:SetSize(width, height)
    end
    if enabled and raise then handle:MoveToFront() end
end

local function refreshResize(self, raise)
    if self.applying or self.root == nil then return end
    if ui.Interfaces:GetInterface(self.interfaceID) == nil then
        self:Destroy()
        return
    end
    local visible = self.enabled and not self.root.hidden and self.root.visibleGlobal ~= false and self.isVisible()
    if not visible then self:_Clear() end
    local root = self.root
    local x, y, width, height = root.x, root.y, root.width, root.height
    local drag = self.dragState
    local expanded = drag and drag.captureExpanded
    local localVisible = visible and not expanded
    local border = RESIZE_BORDER
    -- Corners never take more than half of a side, so tiny windows keep some edge.
    local corner = math.max(border * 2,
        math.min(CORNER_SIZE, (width + border * 2) // 2, (height + border * 2) // 2))
    local left, top = x - border, y - border
    local right, bottom = x + width + border - corner, y + height + border - corner
    local horizontal = math.max(0, width + border * 2 - corner * 2)
    local vertical = math.max(0, height + border * 2 - corner * 2)
    for _, key in ipairs(HANDLE_ORDER) do
        if not expanded or key ~= drag.edge then
            local edge = EDGES[key]
            local hx, hy, hw, hh
            if (edge.north or edge.south) and (edge.east or edge.west) then
                hx, hy, hw, hh = edge.west and left or right, edge.north and top or bottom, corner, corner
            elseif edge.north or edge.south then
                hx, hy, hw, hh = left + corner, edge.north and top or y + height - border, horizontal, border * 2
            else
                hx, hy, hw, hh = edge.west and left or x + width - border, top + corner, border * 2, vertical
            end
            -- A window moved by its top edge (a move grip) has no top resize handle there.
            placeHandle(self, key, hx, hy, hw, hh, localVisible and not (key == "n" and self.moveByTop), raise)
        end
    end
    self.restoreHandle = nil
    if expanded and raise then drag.component:MoveToFront() end
    if self.feedback then
        self.feedback:Update()
        if raise then self.feedback.active:MoveToFront() end
    end
end

local function enlargeResizeCorners(window)
    local resize = window.resize
    if resize == nil or resize.handles == nil then return end
    local original = resize._Refresh
    -- PrettyUI refreshes every window's handles in one loop; on any error go back to its own layout.
    resize._Refresh = function(self, raise)
        local ok, err = pcall(refreshResize, self, raise)
        if not ok then
            print("[read_later] resize corners disabled: " .. tostring(err))
            self._Refresh = original
            return original(self, raise)
        end
    end
    resize:Refresh()
end

-- The game's cursor by name, or nil (the game's cursor table is the boundary here).
local function cursorID(name)
    local ok, value = pcall(function() return config.Cursor[name].id end)
    return ok and type(value) == "number" and value or nil
end

local function setHandleCursor(handle, cursor)
    handle.opConfig:ClearOpCursors()
    handle.cursorConfig.mouseOverCursor = cursor or -1
    if cursor then handle.opConfig:SetOpCursor(0, cursor) end
end

-- Locked: no resizing, no moving by the title bar, no cursors. Unlocked: both back on and resize cursors
-- on the edges. Called when a window opens or is shown and when the lock var changes.
-- Workaround: PrettyUI turns resizing off during a title drag and back on after it, and Window:Show shows
-- the title drag layer again; so while locked the title drag is hidden, and resizing is only turned back
-- on when the lock is released.
local function applyLayoutLock(window, state, force)
    local resize = window.resize
    if resize == nil or resize.handles == nil then return end
    -- An invisible window can't be moved or resized either: there is nothing to take hold of.
    local locked = GameSettings.interfaceLocked() or state.ghost == true
    local titleDrag = window.titleDrag
    if locked then
        if resize.enabled then resize:SetEnabled(false) end
        if titleDrag ~= nil and titleDrag.hidden ~= true then titleDrag.hidden = true end
    end
    if not force and locked == state.lock then return end
    if not locked then
        if state.lock == true then resize:SetEnabled(true) end
        if titleDrag ~= nil then titleDrag.hidden = window.root.hidden == true end
    end
    state.lock = locked
    for key, name in pairs(RESIZE_CURSORS) do
        local handle = resize.handles[key]
        if handle ~= nil then setHandleCursor(handle, not locked and cursorID(name) or nil) end
    end
end

-- Background opacity follows the game's interface transparency setting, re-read when a window opens and
-- when the setting changes. Only the background fades; frame and contents stay solid, and the background
-- never fades below MIN_BACKGROUND_ALPHA so text stays readable.
local MIN_BACKGROUND_ALPHA = 0.2

local function backgroundAlpha()
    return 1 - GameSettings.transparency() * (1 - MIN_BACKGROUND_ALPHA)
end

local function applyOpacity(window, state, force)
    local alpha = state.opaque == true and 1 or backgroundAlpha()
    if not force and alpha == state.alpha then return end
    state.alpha = alpha
    window.background.alpha = alpha
end

-- Invisible: everything PrettyUI draws for the window itself (background, borders, title bar,
-- title, close button) hidden, and its layers click-through, so only its contents show and clicks
-- go to the game beneath. The contents' own components keep their own clickthrough (the chat heads
-- are click-through). What each component was is kept, to put back.
local GHOST_HIDDEN = {
    "background", "leftBorder", "rightBorder", "bottomBorder", "bottomLeft", "bottomRight",
    "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight", "titleText",
    "topBorder", "topLeft", "topRight", "closeButton",
}
local GHOST_CLICKTHROUGH = { "root", "viewport", "content" }
local GHOST_SCROLL = { "root", "viewport", "content", "track", "upArrow", "downArrow", "thumbDrag" }

local function ghostComponents(window)
    local hidden, through = {}, {}
    for _, name in ipairs(GHOST_HIDDEN) do
        local component = window[name]
        if component ~= nil then hidden[#hidden + 1] = component end
    end
    for _, name in ipairs(GHOST_CLICKTHROUGH) do
        local component = window[name]
        if component ~= nil then through[#through + 1] = component end
    end
    local scroll = window._scroll
    if scroll ~= nil then
        for _, name in ipairs(GHOST_SCROLL) do
            local component = scroll[name]
            if component ~= nil then through[#through + 1] = component end
        end
    end
    return hidden, through
end

local function applyGhost(window, state, on)
    if (state.ghost == true) == on then return end
    if on then
        local saved = {}
        local hidden, through = ghostComponents(window)
        for _, component in ipairs(hidden) do
            saved[component] = saved[component] or {}
            saved[component].hidden = component.hidden
            component.hidden = true
        end
        for _, component in ipairs(through) do
            saved[component] = saved[component] or {}
            saved[component].clickthrough = component.clickthrough
            component.clickthrough = true
        end
        state.saved = saved
    else
        for component, was in pairs(state.saved or {}) do
            if was.hidden ~= nil then component.hidden = was.hidden end
            if was.clickthrough ~= nil then component.clickthrough = was.clickthrough end
        end
        state.saved = nil
    end
    state.ghost = on
    applyLayoutLock(window, state, true) -- no moving or resizing while invisible
end

-- Fully opaque whatever the game's transparency setting (on), or following it again (off).
function WindowStyle.setOpaque(window, on)
    local state = windows[window]
    if state == nil or (state.opaque == true) == (on == true) then return end
    state.opaque = on == true
    applyOpacity(window, state, true)
end

-- Makes an attached window invisible and click-through (all but its contents), or normal again.
function WindowStyle.setGhost(window, on)
    local state = windows[window]
    if state ~= nil then applyGhost(window, state, on == true) end
end

-- A newly created window takes on the shared behaviour.
function WindowStyle.attach(window)
    local state = {}
    windows[window] = state
    WindowStyle.bringToFront(window)
    enlargeResizeCorners(window)
    applyLayoutLock(window, state, true)
    applyOpacity(window, state, true)
end

-- After something (like ending a drag) may have changed what the interface lock allows.
function WindowStyle.refresh(window)
    local state = windows[window]
    if state ~= nil then applyLayoutLock(window, state, true) end
end

-- Shows an attached window (PrettyUI's Show), raised, with the interface lock applied again.
-- Workaround: Window:Show shows the title drag layer even while the interface is locked.
function WindowStyle.show(window)
    window:Show()
    WindowStyle.bringToFront(window)
    WindowStyle.refresh(window)
end

-- Hides an attached window that comes and goes (the chat head panels, the current dialogue's window).
-- Workaround: hidden in the middle of a move or resize, its drag outlines stayed on screen; so the drag
-- is ended first, as PrettyUI's own Close does. Ending a drag turns resizing back on, even while locked,
-- so the lock is applied again.
function WindowStyle.hide(window)
    if window._stopDrag ~= nil then window._stopDrag() end
    if window.resize ~= nil then window.resize:Cancel() end
    window.root.hidden = true
    if window.titleDrag ~= nil then window.titleDrag.hidden = true end
    window:_SyncOverlays(true)
    WindowStyle.refresh(window)
end

-- Before the window is destroyed: the grip (ours) goes first, and the window is forgotten.
function WindowStyle.detach(window)
    if window.moveGrip ~= nil then window.moveGrip:Destroy() end
    windows[window] = nil
end

-- Workaround: a window with no title bar has nothing to drag it by (PrettyUI windows move only by their
-- title bar), so its top border is a grip instead: it moves the window, and the top resize handle there is
-- dropped (the corners, sides and bottom still resize). Over the top border only, between the corner
-- handles, from just outside the window, with the move cursor. Off while the window is hidden, the
-- interface locked, or the window invisible (ghost). While dragging it covers the whole screen, as
-- PrettyUI's title drag does, so the mouse can't slip off it. WindowStyle.tick keeps it in place.
local GRIP_HEIGHT = RESIZE_BORDER + 8 -- (PrettyUI's border is 8)
local grips = setmetatable({}, { __mode = "k" }) -- grip -> true

local Grip = {}
Grip.__index = Grip

function Grip:_Place()
    local root = self.window.root
    local x, y = root.x + CORNER_SIZE, root.y - RESIZE_BORDER
    local width = math.max(0, root.width - CORNER_SIZE * 2)
    local layer = self.layer
    if layer.x ~= x or layer.y ~= y then layer:SetPos(x, y) end
    if layer.width ~= width or layer.height ~= GRIP_HEIGHT then layer:SetSize(width, GRIP_HEIGHT) end
end

function Grip:Update()
    if self.drag ~= nil then return end
    local state = windows[self.window]
    local off = self.window.root.hidden == true or (state ~= nil and (state.lock == true or state.ghost == true))
    if self.layer.hidden ~= off then self.layer.hidden = off end
    if not off then
        self:_Place()
        -- Workaround: something in the window's layer covered the grip (Your chat head panel's) while its
        -- corners still worked; so it is raised every frame, as PrettyUI raises its resize handles every
        -- tick.
        self.layer:MoveToFront()
    end
    if WindowStyle.debug and off ~= self.loggedOff then
        self.loggedOff = off
        local layer = self.layer
        log(("move grip of %s %s (window hidden %s, locked %s, invisible %s); at %d,%d %dx%d"):format(
            self.name, off and "off" or "on", tostring(self.window.root.hidden == true),
            tostring(state ~= nil and state.lock == true), tostring(state ~= nil and state.ghost == true),
            layer.x, layer.y, layer.width, layer.height))
    end
end

function Grip:Stop()
    if self.drag == nil then return false end
    log(("move grip of %s let go after %d holds; window at %d,%d"):format(self.name, self.drag.holds or 0,
        self.window.root.x, self.window.root.y))
    self.drag = nil
    if self.window.dragBounds ~= nil then self.window.dragBounds:RememberPosition() end
    self:_Place()
    return false
end

function Grip:Destroy()
    self.drag = nil
    grips[self] = nil
    self.layer:Destroy()
    self.window.moveGrip = nil
    if self.window.resize ~= nil then
        self.window.resize.moveByTop = nil
        self.window.resize:Refresh()
    end
end

-- name: what the window is, for the debug log.
function WindowStyle.addMoveGrip(window, name)
    if window.moveGrip ~= nil then return window.moveGrip end
    local parent = window.parent
    local layer = ui.Layer.new(parent)
    layer.clickthrough = false
    setHandleCursor(layer, cursorID("TOPLEVEL_V2_MOVE"))
    local grip = setmetatable({ window = window, layer = layer, name = name or "a window" }, Grip)
    if WindowStyle.debug then
        layer:Subscribe(ui.Hook.ONMOUSEOVER, function()
            log("mouse over the move grip of " .. grip.name)
            return false
        end)
    end
    window.moveGrip = grip
    grips[grip] = true
    if window.resize ~= nil then
        window.resize.moveByTop = true
        window.resize:Refresh()
    end
    layer:Subscribe(ui.Hook.ONCLICK, function(component, x, y)
        local raw = Mouse.GetPosition()
        log("move grip of " .. grip.name .. " pressed" .. (raw == nil and " (no mouse position)" or ""))
        if raw == nil then return false end
        -- Screen pixels per interface unit, from where the press was (interface scale, display scaling).
        local at = component.xyGlobal
        local px, py = at.x + (x or 0), at.y + (y or 0)
        local scale = (px >= 32 and raw.x / px) or (py >= 32 and raw.y / py) or 1
        if scale <= 0 then scale = 1 end
        grip.drag = { scale = scale, expanded = false, startX = raw.x / scale, startY = raw.y / scale,
            windowX = window.root.x, windowY = window.root.y }
        WindowStyle.bringToFront(window)
        return false
    end)
    layer:Subscribe(ui.Hook.ONHOLD, function()
        local drag = grip.drag
        if drag == nil then
            log("move grip of " .. grip.name .. " held, but no drag started")
            return false
        end
        local raw = Mouse.GetPosition()
        if raw == nil then return false end
        drag.holds = (drag.holds or 0) + 1
        if drag.holds <= 3 then
            log(("move grip of %s held (%d): mouse %d,%d, window at %d,%d"):format(grip.name, drag.holds, raw.x, raw.y,
                window.root.x, window.root.y))
        end
        if not drag.expanded then
            drag.expanded = true
            layer:SetPos(0, 0)
            layer:SetSize(0, 0, 1.0, 1.0)
            layer:MoveToFront()
        end
        local root = window.root
        local mx, my = raw.x / drag.scale, raw.y / drag.scale
        local nextX = math.floor(math.max(0, math.min(drag.windowX + mx - drag.startX, parent.width - root.width)))
        local nextY = math.floor(math.max(0, math.min(drag.windowY + my - drag.startY, parent.height - root.height)))
        if root.x ~= nextX or root.y ~= nextY then
            if drag.holds <= 3 then log(("move grip of %s: window moved to %d,%d"):format(grip.name, nextX, nextY)) end
            root:SetPos(nextX, nextY)
            window:_SyncOverlays(false) -- (the resize handles follow)
        end
        return false
    end)
    layer:Subscribe(ui.Hook.ONRELEASE, function() return grip:Stop() end)
    layer:Subscribe(ui.Hook.ONDRAGCOMPLETE, function() return grip:Stop() end)
    grip:Update()
    return grip
end

-- Every frame: the move grips kept on their windows' top borders (none: nothing runs).
function WindowStyle.tick()
    for grip in pairs(grips) do grip:Update() end
end

-- The game's "click-through chatbox" setting, or nil if it can't be read. WindowStyle.onSkinsChanged, if
-- set, is called when it may have changed.
WindowStyle.onSkinsChanged = nil

function WindowStyle.chatboxClickThrough()
    return GameSettings.chatboxClickThrough()
end

-- A window's own parts letting clicks through to the game (or taking them again): its frame and
-- background, its scroll area, and `extraNames` (more of the window's parts by name, e.g. "viewport"
-- and "content"). Its controls (title drag, close button, scroll bar) and whatever is in it keep their
-- own. What each part was is kept, to put back.
local CLICK_THROUGH_PARTS = {
    "root", "background", "leftBorder", "rightBorder", "bottomBorder", "bottomLeft", "bottomRight",
    "topBorder", "topLeft", "topRight", "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight",
    "titleRight", "titleText",
}

function WindowStyle.setClickThrough(window, on, extraNames)
    local state = windows[window]
    if state == nil or (state.clickThrough == true) == (on == true) then return end
    if on then
        local parts = {}
        local function add(component)
            if component ~= nil then parts[#parts + 1] = component end
        end
        for _, name in ipairs(CLICK_THROUGH_PARTS) do add(window[name]) end
        for _, name in ipairs(extraNames or {}) do add(window[name]) end
        local scroll = window._scroll
        if scroll ~= nil then
            add(scroll.root)
            add(scroll.viewport)
            add(scroll.content)
        end
        local saved = {}
        for _, component in ipairs(parts) do
            if saved[component] == nil then saved[component] = component.clickthrough == true end
            component.clickthrough = true
        end
        state.clickSaved = saved
    else
        for component, was in pairs(state.clickSaved or {}) do component.clickthrough = was end
        state.clickSaved = nil
    end
    state.clickThrough = on == true
end

-- Event.VarTransmit: the lock and transparency settings, for every attached window.
function WindowStyle.onVarTransmit(event)
    local changed = GameSettings.changed(event.var.id)
    if changed.chatbox and WindowStyle.onSkinsChanged then WindowStyle.onSkinsChanged() end
    if next(windows) == nil then return end
    if changed.lock then
        for window, state in pairs(windows) do applyLayoutLock(window, state, false) end
    elseif changed.transparency then
        for window, state in pairs(windows) do applyOpacity(window, state, false) end
    end
end

return WindowStyle
