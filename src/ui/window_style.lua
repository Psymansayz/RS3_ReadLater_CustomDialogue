-- The behaviour shared by all of the plugin's PrettyUI windows: the reader, the current dialogue's window, the
-- separate Dialogue and Books panels, and the chat head panels. It decides which layer each window sits in, how its
-- background follows or overrides the game's transparency setting, and how a chat head panel can become see-through
-- or let clicks through. It also makes the reader-style windows and tells callers when a window moves or resizes.
-- PrettyUI 1.4.0 handles the rest, such as the interface lock and showing and hiding windows. The plugin is written
-- against that version, so it uses PrettyUI's internal window parts directly.

local Settings = require("src/data/settings")

local WindowStyle = {}

local windows = setmetatable({}, { __mode = "k" }) -- The extra state kept for each attached window.

-- The sizes of PrettyUI's window frame and title bar pieces, kept here for every module that lays things out by them.
WindowStyle.TITLE_BAR, WindowStyle.BORDER, WindowStyle.CORNER = 32, 8, 16
WindowStyle.TITLE_LEFT, WindowStyle.TITLE_INNER, WindowStyle.TITLE_RIGHT = 28, 64, 64
WindowStyle.TITLE_CLOSED_INNER = 100

-- The smallest a window can be made, which keeps some content room because the game keeps rebuilding a dialogue box
-- squeezed into almost nothing.
WindowStyle.MIN_CONTENT = 30
WindowStyle.MIN_WIDTH = WindowStyle.CORNER * 2
WindowStyle.MIN_HEIGHT = WindowStyle.TITLE_BAR + WindowStyle.BORDER + WindowStyle.MIN_CONTENT

-- How far a titled window may go past the screen's edges, since its border sprites have a transparent strip outside.
WindowStyle.TITLED_EDGES = { left = 2, top = 0, right = 2, bottom = 2 }

-- Set by main.lua to say whether the window with a given key should sit above the game's interfaces.
WindowStyle.onTop = nil

-- Whether the window with this key goes in the top plugin layer.
function WindowStyle.onTopLayer(key)
    return key ~= nil and WindowStyle.onTop ~= nil and WindowStyle.onTop(key)
end

-- The layer a window is made in, which is above the game's interfaces for the window kept on top and below otherwise.
function WindowStyle.parentLayer(key)
    if WindowStyle.onTopLayer(key) then
        local layer = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
        if layer ~= nil then return layer end
    end
    return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
end

-- The frame parts of a plain panel, which are hidden when the panel is fully transparent.
local PLAIN_FRAME = { "background", "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft",
    "bottomRight" }

-- Hides or shows a plain panel's frame and locks it while hidden, since there is nothing left to take hold of.
local function applyPlainGhost(panel, state, on)
    if state.ghost == on then return end
    state.ghost = on
    for _, name in ipairs(PLAIN_FRAME) do panel.dock[name].hidden = on end
    if panel.closeButton ~= nil then panel.closeButton.hidden = on end
    if on then
        panel:SetRespectInterfaceLock(false)
        panel:_SetLocked(true)
    else
        panel:_SetLocked(false) -- Unlocks first in case PrettyUI never reports the game's lock setting.
        panel:SetRespectInterfaceLock(true)
    end
end

-- Runs fn whenever PrettyUI lays a visible window out, so its place and size needn't be read every frame.
-- PrettyUI also does this while destroying a window, so fn must return at once for a window no longer in use.
function WindowStyle.onLaidOut(window, fn)
    local sync = window._SyncOverlays
    window._SyncOverlays = function(self, hidden, ...)
        sync(self, hidden, ...)
        if not hidden then fn() end
    end
end

-- Saves a window's place and calls back when it is laid out or resized, returning the function that does so.
function WindowStyle.follow(window, options)
    local lastWidth, lastHeight = nil, nil
    local function laidOut()
        if not options.isCurrent() then return end
        local root = window.root
        if options.save ~= nil then Settings.trackWindow(options.save, root) end
        if options.laidOut ~= nil then options.laidOut() end
        local width, height = root.width, root.height
        if width == lastWidth and height == lastHeight then return end
        local widthChanged, heightChanged = width ~= lastWidth, height ~= lastHeight
        -- The size is noted first because the resize handler can cause another layout that comes back here.
        lastWidth, lastHeight = width, height
        options.resized(widthChanged, heightChanged)
    end
    WindowStyle.onLaidOut(window, laidOut)
    return laidOut
end

-- Makes a titled, resizable window on screen in the right layer, or returns nil while that layer doesn't exist yet.
function WindowStyle.newWindow(prettyui, key, rect, options)
    local parent = WindowStyle.parentLayer(key)
    if parent == nil then return nil end
    local x, y, width, height = rect(parent.width, parent.height)
    x, y, width, height = Settings.fitToScreen(x, y, width, height, parent.width, parent.height,
        WindowStyle.TITLED_EDGES)
    local settings = {
        categoryID = "auto",
        x = x, y = y, width = width, height = height,
        minWidth = WindowStyle.MIN_WIDTH, minHeight = WindowStyle.MIN_HEIGHT,
        resizable = true,
        useNativeTransparency = true,
    }
    for name, value in pairs(options) do settings[name] = value end
    local window = prettyui.Window.new(parent, settings)
    WindowStyle.attach(window)
    return window
end

-- Makes a window fully opaque, or lets it follow the game's transparency setting again.
function WindowStyle.setOpaque(window, on)
    local state = windows[window]
    if state.opaque == on then return end
    state.opaque = on
    if state.nis then
        window:_SetBackgroundTransparency(state.transparency)
    else
        window:SetUseNativeTransparency(not on)
    end
end

-- Sets a plain panel's own transparency, hiding everything but its contents when fully transparent, and returns
-- whether it is now invisible.
function WindowStyle.setPanelTransparency(panel, amount, keepFrame)
    local state = windows[panel]
    if state.transparency ~= amount then
        state.transparency = amount
        panel.backgroundAlpha = 1 - amount
        panel:_SetBackgroundTransparency(0) -- Makes PrettyUI apply the new backgroundAlpha.
    end
    local invisible = amount >= 1 and not keepFrame
    applyPlainGhost(panel, state, invisible)
    return invisible
end

-- Starts keeping the shared state for a newly made window.
function WindowStyle.attach(window)
    windows[window] = { opaque = false, closeHidden = false }
end

-- Starts keeping the shared state for a newly made NIS panel. PrettyUI resets a panel's frame whenever it lays it
-- out, so the panel's methods are wrapped to apply the hidden close button and opacity again afterwards.
function WindowStyle.attachPanel(panel)
    local state = { nis = true, opaque = false, closeHidden = false, transparency = 1 - panel.transparencyScale }
    windows[panel] = state
    local syncChrome = panel._SyncChrome
    panel._SyncChrome = function(self, ...)
        syncChrome(self, ...)
        if self.root ~= nil and state.closeHidden then -- A destroyed panel has no root.
            self.closeButton.hidden = true
            self.closeButton.enabled = false
        end
    end
    -- The game's transparency is remembered while the panel is kept opaque.
    local setTransparency = panel._SetBackgroundTransparency
    panel._SetBackgroundTransparency = function(self, transparency)
        state.transparency = transparency
        setTransparency(self, state.opaque and 0 or transparency)
    end
end

-- Starts keeping the shared state for a newly made plain panel, which uses its own transparency.
function WindowStyle.attachPlainPanel(panel)
    windows[panel] = { plain = true, opaque = false, ghost = false }
end

local TITLE_LEFT_WIDTH, TITLE_INNER_WIDTH = WindowStyle.TITLE_LEFT, WindowStyle.TITLE_INNER
local TITLE_RIGHT_WIDTH, TITLE_CLOSED_INNER = WindowStyle.TITLE_RIGHT, WindowStyle.TITLE_CLOSED_INNER

-- Swaps the title bar's right end between the close button's frame and the plain end PrettyUI uses without one.
local function setTitleEnd(window, state, closeHidden)
    local right, beside = window.titleRight, window.titleCentreRight
    local height = right.height
    if closeHidden then
        state.titleRightSprite = right.spriteID
        right.spriteID = window.titleLeft.spriteID
        right.isFlippedHorizontally = true
        right:SetPos(-TITLE_LEFT_WIDTH, 0, 1.0)
        right:SetSize(TITLE_LEFT_WIDTH, height)
        beside:SetPos(-TITLE_LEFT_WIDTH - TITLE_CLOSED_INNER, 0, 1.0)
        beside:SetSize(TITLE_CLOSED_INNER, height)
        beside.isTiling = true
    else
        right.spriteID = state.titleRightSprite
        right.isFlippedHorizontally = false
        right:SetPos(-TITLE_RIGHT_WIDTH, 0, 1.0)
        right:SetSize(TITLE_RIGHT_WIDTH, height)
        beside:SetPos(-(TITLE_INNER_WIDTH + TITLE_RIGHT_WIDTH), 0, 1.0)
        beside:SetSize(TITLE_INNER_WIDTH, height)
        beside.isTiling = false
    end
end

-- Hides or shows a window's close button and its frame.
function WindowStyle.setCloseHidden(window, on)
    local state = windows[window]
    if state == nil or window.closeButton == nil or state.closeHidden == on then return end
    state.closeHidden = on
    -- A NIS panel's close button has no frame to swap, so its wrapped layout hides it.
    if state.nis then return window:_SyncChrome() end
    window.closeButton.hidden = on
    setTitleEnd(window, state, on)
end

-- Forgets a window that is about to be destroyed.
function WindowStyle.detach(window)
    windows[window] = nil
end

-- Forgets a window and destroys it along with everything inside it.
function WindowStyle.destroy(window)
    windows[window] = nil
    window:Destroy()
end

-- The parts of a plain panel that let clicks through to the game, leaving its controls and contents clickable.
local PLAIN_CLICK_THROUGH = { "root", "background", "container" }

function WindowStyle.setClickThrough(panel)
    panel.dock.scroll:SetClickthrough(true)
    for _, name in ipairs(PLAIN_CLICK_THROUGH) do panel.dock[name].clickthrough = true end
end

-- Shows a sprite's hover image while the mouse is over it.
function WindowStyle.hoverSprite(sprite, normal, hover)
    sprite:Subscribe(ui.Hook.ONMOUSEOVER, "read_later_hover", function() sprite.spriteID = hover end)
    sprite:Subscribe(ui.Hook.ONMOUSELEAVE, "read_later_hover", function() sprite.spriteID = normal end)
end

return WindowStyle
