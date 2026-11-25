-- The behaviour shared by all of the plugin's PrettyUI windows: the reader, the current dialogue's window, the
-- separate Dialogue and Books panels, and the chat head panels. It decides which layer each window sits in, how its
-- background follows or overrides the game's transparency setting, and how a chat head panel can become see-through
-- or let clicks through. It also makes the reader-style windows and tells callers when a window moves or resizes.
-- PrettyUI 1.4.0 handles the rest, such as the interface lock and showing and hiding windows. The plugin is written
-- against that version, so it uses PrettyUI's internal window parts directly.

local Settings = require("src/data/settings")

local WindowStyle = {}

local windowStates = setmetatable({}, { __mode = "k" }) -- The extra state kept for each attached window.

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

-- Set by main.lua at load to say whether the window with a given key should sit above the game's interfaces.
WindowStyle.isKeptOnTop = nil

-- Whether the window with this key goes in the top plugin layer.
function WindowStyle.onTopLayer(key)
    return key ~= nil and WindowStyle.isKeptOnTop(key)
end

-- The layer a window is made in, which is above the game's interfaces for the window kept on top and below otherwise.
function WindowStyle.parentLayer(key)
    local layer = WindowStyle.onTopLayer(key) and id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP
        or id.Component.TOPLEVEL_V2__GAME_AREA
    return ui.Interfaces:GetComponent(layer)
end

-- The frame parts of a plain panel, which are hidden when the panel is fully transparent.
local PLAIN_FRAME = { "background", "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft",
    "bottomRight" }

-- Hides or shows a plain panel's frame and locks it while hidden, since there is nothing left to take hold of.
local function setPlainFrameHidden(panel, state, on)
    if state.frameHidden == on then return end
    state.frameHidden = on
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

-- Saves a window's place and calls back when it is laid out or resized, returning the function that does so. This
-- runs whenever PrettyUI lays a visible window out, so its place and size needn't be read every frame. PrettyUI also
-- lays a window out while destroying it, so options.isCurrent must say no for a window no longer in use.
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
    local sync = window._SyncOverlays
    window._SyncOverlays = function(self, hidden, ...)
        sync(self, hidden, ...)
        if not hidden then laidOut() end
    end
    return laidOut
end

-- Makes a titled, resizable window on screen in the right layer.
function WindowStyle.newWindow(prettyui, key, rectFor, options)
    local parent = WindowStyle.parentLayer(key)
    local x, y, width, height = rectFor(parent.width, parent.height)
    x, y, width, height = Settings.fitToScreen(x, y, width, height, parent.width, parent.height,
        WindowStyle.TITLED_EDGES)
    local windowOptions = {
        categoryID = "auto",
        x = x, y = y, width = width, height = height,
        minWidth = WindowStyle.MIN_WIDTH, minHeight = WindowStyle.MIN_HEIGHT,
        resizable = true,
        useNativeTransparency = true,
    }
    for name, value in pairs(options) do windowOptions[name] = value end
    local window = prettyui.Window.new(parent, windowOptions)
    WindowStyle.attach(window)
    return window
end

-- Makes a window fully opaque, or lets it follow the game's transparency setting again.
function WindowStyle.setOpaque(window, on)
    local state = windowStates[window]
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
    local state = windowStates[panel]
    if state.transparency ~= amount then
        state.transparency = amount
        panel.backgroundAlpha = 1 - amount
        panel:_SetBackgroundTransparency(0) -- Makes PrettyUI apply the new backgroundAlpha.
    end
    local invisible = amount >= 1 and not keepFrame
    setPlainFrameHidden(panel, state, invisible)
    return invisible
end

-- Starts keeping the shared state for a newly made window.
function WindowStyle.attach(window)
    windowStates[window] = { opaque = false, closeHidden = false }
end

-- Starts keeping the shared state for a newly made NIS panel. PrettyUI resets a panel's frame whenever it lays it
-- out, so the panel's methods are wrapped to apply the hidden close button and opacity again afterwards.
function WindowStyle.attachPanel(panel)
    local state = { nis = true, opaque = false, closeHidden = false, transparency = 1 - panel.transparencyScale }
    windowStates[panel] = state
    local syncChrome = panel._SyncChrome
    panel._SyncChrome = function(self, ...)
        syncChrome(self, ...)
        if self.root ~= nil and state.closeHidden then -- A destroyed panel has no root.
            local button = self.closeButton
            if not button.hidden then button.hidden = true end
            if button.enabled then button.enabled = false end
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
    windowStates[panel] = { plain = true, opaque = false, frameHidden = false }
end

local TITLE_LEFT, TITLE_INNER = WindowStyle.TITLE_LEFT, WindowStyle.TITLE_INNER
local TITLE_RIGHT, TITLE_CLOSED_INNER = WindowStyle.TITLE_RIGHT, WindowStyle.TITLE_CLOSED_INNER

-- Swaps the title bar's right end between the close button's frame and the plain end PrettyUI uses without one.
local function setTitleEnd(window, state, closeHidden)
    local right, beside = window.titleRight, window.titleCentreRight
    local height = right.height
    if closeHidden then
        state.titleRightSprite = right.spriteID
        right.spriteID = window.titleLeft.spriteID
        right.isFlippedHorizontally = true
        right:SetPos(-TITLE_LEFT, 0, 1.0)
        right:SetSize(TITLE_LEFT, height)
        beside:SetPos(-TITLE_LEFT - TITLE_CLOSED_INNER, 0, 1.0)
        beside:SetSize(TITLE_CLOSED_INNER, height)
        beside.isTiling = true
    else
        right.spriteID = state.titleRightSprite
        right.isFlippedHorizontally = false
        right:SetPos(-TITLE_RIGHT, 0, 1.0)
        right:SetSize(TITLE_RIGHT, height)
        beside:SetPos(-(TITLE_INNER + TITLE_RIGHT), 0, 1.0)
        beside:SetSize(TITLE_INNER, height)
        beside.isTiling = false
    end
end

-- Hides or shows a window's close button and its frame.
function WindowStyle.setCloseHidden(window, on)
    local state = windowStates[window]
    if state == nil or window.closeButton == nil or state.closeHidden == on then return end
    state.closeHidden = on
    -- A NIS panel's close button has no frame to swap, so its wrapped layout hides it.
    if state.nis then return window:_SyncChrome() end
    window.closeButton.hidden = on
    setTitleEnd(window, state, on)
end

-- Forgets a window and destroys it along with everything inside it.
function WindowStyle.destroy(window)
    windowStates[window] = nil
    window:Destroy()
end

-- The parts of a plain panel that let clicks through to the game, leaving its controls and contents clickable.
local PLAIN_CLICK_THROUGH = { "root", "background", "container" }

-- Lets clicks on a plain panel pass through to the game, or makes it take them.
function WindowStyle.setClickThrough(panel, on)
    local state = windowStates[panel]
    if state.clickThrough == on then return end
    state.clickThrough = on
    panel.dock.scroll:SetClickthrough(on)
    for _, name in ipairs(PLAIN_CLICK_THROUGH) do panel.dock[name].clickthrough = on end
end

-- Shows a sprite's hover image while the mouse is over it.
function WindowStyle.hoverSprite(sprite, normal, hover)
    sprite:Subscribe(ui.Hook.ONMOUSEOVER, "read_later_hover", function() sprite.spriteID = hover end)
    sprite:Subscribe(ui.Hook.ONMOUSELEAVE, "read_later_hover", function() sprite.spriteID = normal end)
end

return WindowStyle
