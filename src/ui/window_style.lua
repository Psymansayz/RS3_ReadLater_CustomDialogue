-- The behaviour shared by all of the plugin's PrettyUI windows: the reader, the custom dialogue box, the Dialogue
-- and Books tabs' separate windows, and the chat head panels. It decides which layer each window sits in, how its
-- background follows or overrides the game's transparency setting, and how a chat head panel can become see-through
-- or let clicks through. It also makes the reader-style windows and tells callers when a window moves or resizes.
-- PrettyUI 1.4.0 handles the rest, such as the interface lock and showing and hiding windows. The plugin is written
-- against that version, so it uses PrettyUI's internal window parts directly.

local Settings = require("src/data/settings")

local WindowStyle = {}

-- A titled window (the reader, the custom dialogue box) has opaque, closeHidden and titleRightSprite. A separate
-- window (a PrettyUI NIS panel) has nis, opaque, closeHidden and transparency (the game's setting). A chat head panel
-- (a PrettyUI plain panel) has frameHidden, transparency (its own setting) and clickThrough.
local windowStates = setmetatable({}, { __mode = "k" }) -- The extra state kept for each attached window.

-- The sizes of PrettyUI's window frame and title bar pieces, kept here for every module that lays things out by them.
-- TITLE_BAR is the title bar's height, BORDER the frame's thickness and CORNER the size of a corner piece.
WindowStyle.TITLE_BAR, WindowStyle.BORDER, WindowStyle.CORNER = 32, 8, 16
-- The widths of the title bar's pieces. TITLE_LEFT is the left end, TITLE_INNER each of the two pieces either side
-- of the stretching centre, and TITLE_RIGHT the right end that frames the close button. With the close button hidden
-- the right end is a mirrored left end (TITLE_LEFT wide) and the piece beside it is TITLE_CLOSED_INNER wide.
WindowStyle.TITLE_LEFT, WindowStyle.TITLE_INNER, WindowStyle.TITLE_RIGHT = 28, 64, 64
WindowStyle.TITLE_CLOSED_INNER = 100

-- The smallest a window can be made, which keeps some content room because the game keeps rebuilding a dialogue box
-- squeezed into almost nothing.
WindowStyle.MIN_CONTENT = 30
WindowStyle.MIN_WIDTH = WindowStyle.CORNER * 2
WindowStyle.MIN_HEIGHT = WindowStyle.TITLE_BAR + WindowStyle.BORDER + WindowStyle.MIN_CONTENT

-- How far a titled window may go past the screen's edges, since its border sprites have a transparent strip outside.
WindowStyle.TITLED_EDGES = { left = 2, top = 0, right = 2, bottom = 2 }

-- Set by main.lua. It takes a window's key and says whether that window is the one the game's dialogue box is laid
-- under, which goes in the top plugin layer. It says no for a nil key.
WindowStyle.onTopLayer = nil

-- The layer a window is made in, which is above the game's interfaces for the window kept on top and below otherwise.
function WindowStyle.parentLayer(key)
    local layer = WindowStyle.onTopLayer(key) and id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP
        or id.Component.TOPLEVEL_V2__GAME_AREA
    return ui.Interfaces:GetComponent(layer)
end

-- Saves a window's place and calls back when it is laid out or resized, returning the function that does so. It
-- wraps PrettyUI's _SyncOverlays, which PrettyUI calls whenever it lays a window out, so the window's place and size
-- needn't be read every frame; only a visible window's layout is followed. PrettyUI also lays a window out while
-- destroying it, so options.isCurrent must say no for a window no longer in use.
-- The options: isCurrent() (required, whether the window is still in use), resized(widthChanged, heightChanged)
-- (required, called when the size differs from the last layout's, and at the first), save (optional, the setting
-- the window's place is saved to) and laidOut() (optional, called at every layout).
function WindowStyle.follow(window, options)
    local lastWidth, lastHeight = nil, nil
    local function onLayout()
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
        if not hidden then onLayout() end
    end
    return onLayout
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
    -- Start keeping the shared state for the window.
    windowStates[window] = { opaque = false, closeHidden = false }
    return window
end

-- Makes a window fully opaque, or lets it follow the game's transparency setting again.
function WindowStyle.setOpaque(window, on)
    local state = windowStates[window]
    if state.opaque == on then return end
    state.opaque = on
    if state.nis then
        -- attachNisPanel's wrapper applies no transparency while opaque, so setting the remembered value again
        -- applies the change.
        window:_SetBackgroundTransparency(state.transparency)
    else
        window:SetUseNativeTransparency(not on)
    end
end

-- The frame parts of a plain panel, which are hidden when the panel is fully transparent.
local PLAIN_FRAME = { "background", "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft",
    "bottomRight" }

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
    -- Hide or show the frame, locking the panel while hidden since there is nothing left to take hold of.
    if state.frameHidden ~= invisible then
        state.frameHidden = invisible
        for _, name in ipairs(PLAIN_FRAME) do panel.dock[name].hidden = invisible end
        panel.closeButton.hidden = invisible
        if invisible then
            panel:SetRespectInterfaceLock(false)
            panel:_SetLocked(true)
        else
            -- If PrettyUI never reports the game's lock setting, unlocking first keeps the panel from staying locked.
            panel:_SetLocked(false)
            panel:SetRespectInterfaceLock(true)
        end
    end
    return invisible
end

-- Starts keeping the shared state for a newly made separate window (a PrettyUI NIS panel). PrettyUI resets the
-- separate window's frame whenever it lays it out, so its methods are wrapped to apply the hidden close button and
-- opacity again afterwards.
function WindowStyle.attachNisPanel(separateWindow)
    local state = { nis = true, opaque = false, closeHidden = false,
        transparency = 1 - separateWindow.transparencyScale }
    windowStates[separateWindow] = state
    local syncChrome = separateWindow._SyncChrome
    separateWindow._SyncChrome = function(self, ...)
        syncChrome(self, ...)
        if self.root ~= nil and state.closeHidden then -- A destroyed separate window has no root.
            local button = self.closeButton
            if not button.hidden then button.hidden = true end
            if button.enabled then button.enabled = false end
        end
    end
    -- The game's transparency is remembered while the separate window is kept opaque.
    local setTransparency = separateWindow._SetBackgroundTransparency
    separateWindow._SetBackgroundTransparency = function(self, transparency)
        state.transparency = transparency
        setTransparency(self, state.opaque and 0 or transparency)
    end
end

-- Starts keeping the shared state for a newly made plain panel, which uses its own transparency.
function WindowStyle.attachPlainPanel(panel)
    windowStates[panel] = { frameHidden = false }
end

-- Hides a window's close button (on = true) or shows it again, along with the piece of the title bar that frames the
-- button.
function WindowStyle.setCloseHidden(window, on)
    local state = windowStates[window]
    -- Skips destroyed windows and ones without a close button.
    if state == nil or window.closeButton == nil or state.closeHidden == on then return end
    state.closeHidden = on
    -- A separate window's close button has no frame to swap, so its wrapped layout hides it.
    if state.nis then
        window:_SyncChrome()
        return
    end
    window.closeButton.hidden = on
    -- Swap the title bar's right end between the close button's frame and the plain end PrettyUI uses without one.
    local right, beside = window.titleRight, window.titleCentreRight
    local height = right.height
    local rightWidth = on and WindowStyle.TITLE_LEFT or WindowStyle.TITLE_RIGHT
    local besideWidth = on and WindowStyle.TITLE_CLOSED_INNER or WindowStyle.TITLE_INNER
    if on then state.titleRightSprite = right.spriteID end
    right.spriteID = on and window.titleLeft.spriteID or state.titleRightSprite
    right.isFlippedHorizontally = on
    right:SetPos(-rightWidth, 0, 1.0)
    right:SetSize(rightWidth, height)
    beside:SetPos(-rightWidth - besideWidth, 0, 1.0)
    beside:SetSize(besideWidth, height)
    beside.isTiling = on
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
