-- How the plugin's PrettyUI windows behave, shared: the reader and the current dialogue's window (Windows),
-- the separate Dialogue and Books windows (NIS panels, attachPanel) and the chat head panels (plain
-- PrettyUI panels, attachPlainPanel):
--   * in the game area, under the game's own interfaces (its dialogue box takes its own clicks), but
--     for the one the dialogue is picked in (WindowStyle.onTop), in the top plugin layer above them;
--   * background opacity follows the game's interface transparency setting (PrettyUI's own), except
--     while a window is kept opaque (WindowStyle.setOpaque), and for plain panels, which have their own
--     (WindowStyle.setPanelTransparency);
--   * a plain panel optionally click-through, all but its contents and controls, and more transparent, up
--     to invisible (the chat head panels);
--   * the reader and the current dialogue's window made the same way (newWindow), and every window's place and size
--     followed as PrettyUI lays it out (follow).
-- PrettyUI 1.4.0 does the rest itself: the game's "lock interface" setting, showing and hiding, and raising
-- the title drag area and resize handles with the window. NIS panels also keep their own places, docking
-- and whether they're enabled (by id), and have a ribbon button each.
-- The plugin is written against PrettyUI 1.4.0, so its windows' parts (root, titleDrag, resize, _scroll,
-- a NIS panel's surface and header...) are used as they are, without guards. Every Window attached here
-- is titled and resizable.

local Settings = require("src/data/settings")

local WindowStyle = {}

local windows = setmetatable({}, { __mode = "k" }) -- window -> { opaque, closeHidden, ghost... }

-- PrettyUI's window frame, in one place for every module that lays things out by it: the title bar's height,
-- the side and bottom borders' thickness, a bottom corner's size, and the title bar's pieces: its left end, the
-- pieces beside each end, its right end (which holds the close button's frame), and the stretch it puts before
-- the left end flipped on a window without an X.
WindowStyle.TITLE_BAR, WindowStyle.BORDER, WindowStyle.CORNER = 32, 8, 16
WindowStyle.TITLE_LEFT, WindowStyle.TITLE_INNER, WindowStyle.TITLE_RIGHT = 28, 64, 64
WindowStyle.TITLE_CLOSED_INNER = 100

-- The smallest a window can be made: its frame: its two corners across, its title bar and bottom border down,
-- and at least MIN_CONTENT of contents. (Left out, PrettyUI would use 220 by 140.)
-- Workaround: the game's dialogue box laid under a window shrunk to none (or nearly) would be too small,
-- and the game keeps making it again; so the contents never go below MIN_CONTENT.
WindowStyle.MIN_CONTENT = 30
WindowStyle.MIN_WIDTH = WindowStyle.CORNER * 2
WindowStyle.MIN_HEIGHT = WindowStyle.TITLE_BAR + WindowStyle.BORDER + WindowStyle.MIN_CONTENT

-- A PrettyUI window's border sprites leave a 2-unit transparent strip outside the visible border on every side but a
-- title bar's top, so PrettyUI (1.4.0) lets a titled window go that far past its parent's edges, to sit flush against
-- them. A titled window's place kept on the screen allows the same (Settings.fitToScreen); PrettyUI keeps these
-- values to itself (window.lua's TITLED_EDGE_OFFSETS).
WindowStyle.TITLED_EDGES = { left = 2, top = 0, right = 2, bottom = 2 }

-- function(key) -> true for the window kept above the game's interfaces (main.lua: the one the dialogue
-- is picked in while the game's box is replaced, the box laid under it), by the key it's made with. (None while the
-- game uses its full-screen dialogue boxes, which aren't replaced: every window then sits below them.)
WindowStyle.onTop = nil

-- Whether the window made with this key goes in the top plugin layer (parentLayer).
function WindowStyle.onTopLayer(key)
    return key ~= nil and WindowStyle.onTop ~= nil and WindowStyle.onTop(key)
end

-- The layer a window is made in: the top plugin layer, above the game's own interfaces (the chatbox and
-- its dialogue included), for the window kept on top (WindowStyle.onTop, by key); else the game area, below them
-- (also the fallback).
function WindowStyle.parentLayer(key)
    if WindowStyle.onTopLayer(key) then
        local layer = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
        if layer ~= nil then return layer end
    end
    return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
end

-- Plain panels (PrettyUI.Panel: the chat head panels): a thin frame, moved with Alt held down and resized
-- by its edges (all PrettyUI's own). Its background's transparency is its own (setPanelTransparency), not
-- the game's setting. Fully transparent, it's invisible (unless asked to keep its frame): its frame and its
-- close button (panel.closeButton, if it has one) hidden, so only its contents show, and kept from moving and
-- resizing, as there's nothing to take hold of: locked, whatever the game's lock setting, until it's visible
-- again.
local PLAIN_FRAME = { "background", "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft",
    "bottomRight" }

local function applyPlainGhost(panel, state, on)
    if state.ghost == on then return end
    state.ghost = on
    for _, name in ipairs(PLAIN_FRAME) do panel.dock[name].hidden = on end
    if panel.closeButton ~= nil then panel.closeButton.hidden = on end
    if on then
        panel:SetRespectInterfaceLock(false)
        panel:_SetLocked(true)
    else
        panel:_SetLocked(false) -- (if the game's lock setting can't be read, it isn't called back with it)
        panel:SetRespectInterfaceLock(true)
    end
end

-- PrettyUI lays a window's overlays out (Window:_SyncOverlays, NisPanel:_SyncOverlays) whenever it's shown or
-- resized, at the end of a move, and when the game window's size moves it: fn() runs then (while it shows), so
-- what follows a window's place and size runs at those moments rather than reading them every frame.
-- PrettyUI also lays a window out as it's destroyed (stopping any drag), after the plugin has let go of it: so fn
-- must return at once for a window that's no longer the current one (an error there stops the Destroy, and the
-- window's components are never deleted).
function WindowStyle.onLaidOut(window, fn)
    local sync = window._SyncOverlays
    window._SyncOverlays = function(self, hidden, ...)
        sync(self, hidden, ...)
        if not hidden then fn() end
    end
end

-- What follows a window's place and size as PrettyUI lays it out (onLaidOut). Options: isCurrent() says whether the
-- window is still the one in use (nothing is done for one being destroyed or replaced); save is the setting its place
-- is kept in (Settings.trackWindow), if any; laidOut() runs on every layout; resized(widthChanged, heightChanged) runs
-- when its size differs from the last one seen (the first layout counts as new). Returns the layout function, for a
-- caller that lays its new window out once itself.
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
        -- The new size is noted before resized runs: refreshing a page's scroll lays the window's overlays out again
        -- (PrettyUI's SetScrollPosition), which comes back here, and must find the size already handled.
        lastWidth, lastHeight = width, height
        options.resized(widthChanged, heightChanged)
    end
    WindowStyle.onLaidOut(window, laidOut)
    return laidOut
end

-- A titled, resizable PrettyUI window (the reader, the current dialogue's window), made in the layer for key
-- (parentLayer) at rect(parentWidth, parentHeight) kept on the screen, with the shared behaviour attached. options
-- are added to PrettyUI's (title, onClose...) and can replace the smallest size. Returns nil while there's no layer
-- to make it in. Making it is a boundary: the caller makes it through State.openWhenPossible, which catches errors.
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

-- Fully opaque whatever the game's transparency setting (on), or following it again (off).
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

-- An attached plain panel's transparency, from 0 (opaque) to 1: its background's, whatever the game's
-- transparency setting. At 1 the panel is invisible, all but its contents, unless keepFrame (its frame and
-- close button then stay, with no background). Returns whether it's invisible.
function WindowStyle.setPanelTransparency(panel, amount, keepFrame)
    local state = windows[panel]
    if state.transparency ~= amount then
        state.transparency = amount
        panel.backgroundAlpha = 1 - amount
        panel:_SetBackgroundTransparency(0) -- (PrettyUI sets its background's alpha from backgroundAlpha)
    end
    local invisible = amount >= 1 and not keepFrame
    applyPlainGhost(panel, state, invisible)
    return invisible
end

-- A newly created window (made with useNativeTransparency) takes on the shared behaviour.
function WindowStyle.attach(window)
    windows[window] = { opaque = false, closeHidden = false }
end

-- A newly created NIS panel likewise (it follows the game's transparency itself: the separate Dialogue and
-- Books windows). PrettyUI sets its frame's parts again whenever it lays the panel out (resized, the interface
-- locked or unlocked, the game's transparency changed), so what's asked here (the X hidden, kept opaque) is
-- applied again after each of those, by wrapping those methods on the panel. Turned off, PrettyUI lays the panel
-- out again itself.
function WindowStyle.attachPanel(panel)
    local state = { nis = true, opaque = false, closeHidden = false, transparency = 1 - panel.transparencyScale }
    windows[panel] = state
    -- (only PrettyUI's _SyncChrome touches the close button, so only it is followed)
    local syncChrome = panel._SyncChrome
    panel._SyncChrome = function(self, ...)
        syncChrome(self, ...)
        if self.root ~= nil and state.closeHidden then -- (root nil: destroyed)
            self.closeButton.hidden = true
            self.closeButton.enabled = false
        end
    end
    -- Kept opaque (setOpaque): the game's transparency remembered, but not used meanwhile.
    local setTransparency = panel._SetBackgroundTransparency
    panel._SetBackgroundTransparency = function(self, transparency)
        state.transparency = transparency
        setTransparency(self, state.opaque and 0 or transparency)
    end
end

-- A newly created plain panel likewise, but for the game's transparency setting: a plain panel doesn't follow
-- it (PrettyUI's default for panels); its own transparency decides (setPanelTransparency).
function WindowStyle.attachPlainPanel(panel)
    windows[panel] = { plain = true, opaque = false, ghost = false } -- (transparency: set first)
end

local TITLE_LEFT_WIDTH, TITLE_INNER_WIDTH = WindowStyle.TITLE_LEFT, WindowStyle.TITLE_INNER
local TITLE_RIGHT_WIDTH, TITLE_CLOSED_INNER = WindowStyle.TITLE_RIGHT, WindowStyle.TITLE_CLOSED_INNER

-- The title bar's right end with the close button's frame (closeHidden false), or without it, the left end
-- flipped as PrettyUI builds a window without a close button.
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

-- The close button and its frame hidden (on) or shown again. A window made without one (the current dialogue's)
-- or already destroyed (detached) is left alone.
function WindowStyle.setCloseHidden(window, on)
    local state = windows[window]
    if state == nil or window.closeButton == nil or state.closeHidden == on then return end
    state.closeHidden = on
    -- (a NIS panel's X sits in its header, shown only while the interface is unlocked: no frame to swap)
    if state.nis then return window:_SyncChrome() end -- (PrettyUI sets it again, and then what's asked here)
    window.closeButton.hidden = on
    setTitleEnd(window, state, on)
end

-- Before the window is destroyed: forgotten.
function WindowStyle.detach(window)
    windows[window] = nil
end

-- A window forgotten, then destroyed (its Destroy takes everything inside it).
function WindowStyle.destroy(window)
    windows[window] = nil
    window:Destroy()
end

-- A plain panel's own parts letting clicks through to the game: its background, its contents' area and its scroll
-- area (a switch of its own). Its frame lets clicks through already; its controls (resize edges, close button) and
-- whatever is in it keep their own.
local PLAIN_CLICK_THROUGH = { "root", "background", "container" }

function WindowStyle.setClickThrough(panel)
    panel.dock.scroll:SetClickthrough(true)
    for _, name in ipairs(PLAIN_CLICK_THROUGH) do panel.dock[name].clickthrough = true end
end

-- A sprite of ours showing hover while the mouse is over it.
function WindowStyle.hoverSprite(sprite, normal, hover)
    sprite:Subscribe(ui.Hook.ONMOUSEOVER, "read_later_hover", function() sprite.spriteID = hover end)
    sprite:Subscribe(ui.Hook.ONMOUSELEAVE, "read_later_hover", function() sprite.spriteID = normal end)
end

return WindowStyle
