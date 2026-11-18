-- How the plugin's PrettyUI windows behave, shared: the reader and the current dialogue's window (Windows),
-- the separate Dialogue and Books windows (NIS panels, attachPanel) and the chat head panels (plain
-- PrettyUI panels, attachPlainPanel):
--   * in the game area, under the game's own interfaces (its dialogue box takes its own clicks), but
--     for the one the dialogue is picked in (WindowStyle.onTop), in the top plugin layer above them;
--   * background opacity follows the game's interface transparency setting (PrettyUI's own), except
--     while a window is kept opaque (WindowStyle.setOpaque), and for plain panels, which have their own
--     (WindowStyle.setPanelTransparency);
--   * optionally click-through, all but their contents and controls; a plain panel optionally more
--     transparent, up to invisible (the chat head panels).
-- PrettyUI 1.4.0 does the rest itself: the game's "lock interface" setting, showing and hiding, and raising
-- the title drag area and resize handles with the window. NIS panels also keep their own places, docking
-- and whether they're enabled (by id), and have a ribbon button each.
-- PrettyUI's version is pinned (plugin.json), so its windows' parts (root, titleDrag, resize, _scroll,
-- a NIS panel's surface and header...) are used as they are, without guards. Every Window attached here
-- is titled and resizable.

local WindowStyle = {}

local windows = setmetatable({}, { __mode = "k" }) -- window -> { opaque, ghost, saved, clickThrough, clickSaved }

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
-- Whether the window made with this key goes in the top plugin layer (parentLayer).
function WindowStyle.onTopLayer(key)
    return not WindowStyle.behindGame and key ~= nil and WindowStyle.onTop ~= nil and WindowStyle.onTop(key)
end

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

-- NIS panels (PrettyUI.NisPanel: the separate Dialogue and Books windows). PrettyUI
-- sets their frame's parts again whenever it lays a panel out (resized, the interface locked or unlocked,
-- its content mounted, the game's transparency changed), so what's asked here is applied again after each
-- of those, by wrapping those methods on the panel (wrapPanel). Turned off, PrettyUI lays the panel out
-- again itself.
local NIS_SURFACE = { "background", "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft",
    "bottomRight" }
local NIS_FRAME = { "headerLeft", "headerRight", "headerTop", "headerFill", "tabBackground", "closeButton" }
local NIS_HITS = { "bottomLeftHit", "bottomRightHit", "bottomHit" }
local NIS_SCROLL = { "root", "viewport", "content" }

local function reapplyPanel(panel, state)
    if panel.root == nil then return end -- (destroyed)
    if state.closeHidden then
        panel.closeButton.hidden = true
        panel.closeButton.enabled = false
    end
    if state.clickThrough then
        panel.root.clickthrough = true
        for _, name in ipairs(NIS_SURFACE) do panel.surface[name].clickthrough = true end
        for _, name in ipairs(NIS_HITS) do panel[name].clickthrough = true end
        if panel._scroll ~= nil then
            for _, name in ipairs(NIS_SCROLL) do panel._scroll[name].clickthrough = true end
        end
    end
end

-- PrettyUI lays the panel out again, from scratch: frame, header and content as it has them, and then
-- what's asked here. (Its content's scroll parts aren't set by its layout: put back from what they were.)
local function relayPanel(panel, state)
    local scroll = panel._scroll
    if scroll ~= nil and state.scrollSaved ~= nil and state.scrollSaved.scroll == scroll
        and not state.clickThrough then
        for _, name in ipairs(NIS_SCROLL) do scroll[name].clickthrough = state.scrollSaved[name] end
    end
    panel:_LayoutBody()
    panel:_SyncChrome()
end

local function wrapPanel(panel, state)
    local layoutBody, syncChrome, syncContent = panel._LayoutBody, panel._SyncChrome, panel._SyncContent
    local setTransparency = panel._SetBackgroundTransparency
    panel._LayoutBody = function(self, ...)
        layoutBody(self, ...)
        reapplyPanel(self, state)
    end
    panel._SyncChrome = function(self, ...)
        syncChrome(self, ...)
        reapplyPanel(self, state)
    end
    panel._SyncContent = function(self, ...)
        syncContent(self, ...)
        local scroll = self._scroll
        if scroll ~= nil and (state.scrollSaved == nil or state.scrollSaved.scroll ~= scroll) then
            state.scrollSaved = { scroll = scroll }
            for _, name in ipairs(NIS_SCROLL) do state.scrollSaved[name] = scroll[name].clickthrough end
        end
        reapplyPanel(self, state)
    end
    -- Kept opaque (setOpaque): the game's transparency remembered, but not used meanwhile.
    panel._SetBackgroundTransparency = function(self, transparency)
        state.transparency = transparency
        setTransparency(self, state.opaque and 0 or transparency)
    end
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

-- A newly created window takes on the shared behaviour.
function WindowStyle.attach(window)
    windows[window] = { opaque = false, ghost = false, clickThrough = false, closeHidden = false }
    window:SetUseNativeTransparency(true)
end

-- A newly created NIS panel likewise (it follows the game's transparency itself).
function WindowStyle.attachPanel(panel)
    local state = { nis = true, opaque = false, clickThrough = false, closeHidden = false,
        transparency = 1 - panel.transparencyScale }
    windows[panel] = state
    wrapPanel(panel, state)
    if panel._scroll ~= nil then -- (its content already mounted: its scroll parts as PrettyUI made them)
        state.scrollSaved = { scroll = panel._scroll }
        for _, name in ipairs(NIS_SCROLL) do state.scrollSaved[name] = panel._scroll[name].clickthrough end
    end
end

-- A newly created plain panel likewise, but for the game's transparency setting: a plain panel doesn't follow
-- it (PrettyUI's default for panels); its own transparency decides (setPanelTransparency).
function WindowStyle.attachPlainPanel(panel)
    windows[panel] = { plain = true, opaque = false, ghost = false, clickThrough = false } -- (transparency: set first)
end

-- PrettyUI's title bar sizes: its left end, the pieces beside each end, its right end (which holds the
-- close button's frame), and the stretch it puts before the left end flipped on a window without an X.
local TITLE_LEFT_WIDTH, TITLE_INNER_WIDTH, TITLE_RIGHT_WIDTH, TITLE_CLOSED_INNER = 28, 64, 64, 100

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

-- The close button and its frame hidden (on) or shown again; an invisible window (setGhost) keeps the
-- button hidden either way. A window made without one (the current dialogue's) or already destroyed
-- (detached) is left alone.
function WindowStyle.setCloseHidden(window, on)
    local state = windows[window]
    if state == nil or window.closeButton == nil or state.closeHidden == on then return end
    state.closeHidden = on
    -- (a NIS panel's X sits in its header, shown only while the interface is unlocked: no frame to swap)
    if state.nis then return relayPanel(window, state) end
    window.closeButton.hidden = on
    setTitleEnd(window, state, on)
end

-- Before the window is destroyed: forgotten.
function WindowStyle.detach(window)
    windows[window] = nil
end

-- A window's own parts letting clicks through to the game (or taking them again): its frame and
-- background and its scroll area. Its controls (title drag, close button, scroll bar, a plain panel's
-- resize edges) and whatever is in it keep their own. What each part was is kept, to put back. (A plain
-- panel's frame lets clicks through already; its scroll area has a switch of its own.)
local CLICK_THROUGH_PARTS = {
    "root", "background", "leftBorder", "rightBorder", "bottomBorder", "bottomLeft", "bottomRight",
    "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight", "titleText",
}
local CLICK_THROUGH_SCROLL = { "root", "viewport", "content" }
local PLAIN_CLICK_THROUGH = { "root", "background", "container" }

function WindowStyle.setClickThrough(window, on)
    local state = windows[window]
    if state.clickThrough == on then return end
    if state.nis then
        state.clickThrough = on
        return relayPanel(window, state)
    end
    if state.plain then window.dock.scroll:SetClickthrough(on) end
    if on then
        local saved = {}
        local function letThrough(component)
            saved[component] = component.clickthrough == true
            component.clickthrough = true
        end
        if state.plain then
            for _, name in ipairs(PLAIN_CLICK_THROUGH) do letThrough(window.dock[name]) end
        else
            for _, name in ipairs(CLICK_THROUGH_PARTS) do letThrough(window[name]) end
            for _, name in ipairs(CLICK_THROUGH_SCROLL) do letThrough(window._scroll[name]) end
        end
        state.clickSaved = saved
    else
        for component, was in pairs(state.clickSaved) do component.clickthrough = was end
        state.clickSaved = nil
    end
    state.clickThrough = on
end

return WindowStyle
