-- How the plugin's PrettyUI windows (the reader and the chat head panels) behave, shared:
--   * in the game area, under the game's own interfaces (its dialogue box takes its own clicks), but
--     for the one the dialogue is picked in (WindowStyle.onTop), in the top plugin layer above them;
--   * background opacity follows the game's interface transparency setting (PrettyUI's own), except
--     while a window is kept opaque (WindowStyle.setOpaque);
--   * optionally invisible and click-through, all but their contents (the chat head panels).
-- PrettyUI 1.4.0 does the rest itself: the game's "lock interface" setting, showing and hiding (Window:Show,
-- Window:Hide), and raising the title drag area and resize handles with the window.
-- PrettyUI's version is pinned (plugin.json), so its windows' parts (root, titleDrag, resize, _scroll...)
-- are used as they are, without guards. Every window attached here is titled and resizable.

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
function WindowStyle.parentLayer(key)
    if not WindowStyle.behindGame and key ~= nil and WindowStyle.onTop ~= nil and WindowStyle.onTop(key) then
        local layer = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
        if layer ~= nil then return layer end
    end
    return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
end

-- Invisible: everything PrettyUI draws for the window itself (background, borders, title bar,
-- title, close button) hidden, and its layers click-through, so only its contents show and clicks
-- go to the game beneath. The contents' own components keep their own clickthrough (the chat heads
-- are click-through). What each component was is kept, to put back. (The window's viewport and content
-- are its scroll area's, so they're among GHOST_SCROLL.)
local GHOST_HIDDEN = {
    "background", "leftBorder", "rightBorder", "bottomBorder", "bottomLeft", "bottomRight",
    "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight", "titleText",
    "closeButton",
}
local GHOST_CLICKTHROUGH = { "root" }
local GHOST_SCROLL = { "root", "viewport", "content", "track", "upArrow", "downArrow", "thumbDrag" }

local function applyGhost(window, state, on)
    if state.ghost == on then return end
    if on then
        local saved = {}
        for _, name in ipairs(GHOST_HIDDEN) do
            local component = window[name]
            saved[component] = { hidden = component.hidden }
            component.hidden = true
        end
        local function letThrough(component)
            saved[component] = { clickthrough = component.clickthrough }
            component.clickthrough = true
        end
        for _, name in ipairs(GHOST_CLICKTHROUGH) do letThrough(window[name]) end
        for _, name in ipairs(GHOST_SCROLL) do letThrough(window._scroll[name]) end
        state.saved = saved
    else
        for component, was in pairs(state.saved) do
            if was.hidden ~= nil then component.hidden = was.hidden end
            if was.clickthrough ~= nil then component.clickthrough = was.clickthrough end
        end
        state.saved = nil
        if window.closeButton ~= nil then window.closeButton.hidden = state.closeHidden end -- (may have changed)
    end
    state.ghost = on
    -- No moving or resizing while invisible: there is nothing to take hold of. PrettyUI turns resizing
    -- back on when the interface is unlocked, so it doesn't follow the lock meanwhile.
    window:SetRespectInterfaceLock(not on)
    window.titleDrag.hidden = on or window.root.hidden == true
    window.resize:SetEnabled(not on and not window.locked)
end

-- Fully opaque whatever the game's transparency setting (on), or following it again (off).
function WindowStyle.setOpaque(window, on)
    local state = windows[window]
    if state.opaque == on then return end
    state.opaque = on
    window:SetUseNativeTransparency(not on)
end

-- Makes an attached window invisible and click-through (all but its contents), or normal again.
function WindowStyle.setGhost(window, on)
    applyGhost(window, windows[window], on)
end

-- A newly created window takes on the shared behaviour.
function WindowStyle.attach(window)
    windows[window] = { opaque = false, ghost = false, clickThrough = false, closeHidden = false }
    window:SetUseNativeTransparency(true)
end

-- Shows a window that comes and goes (Window:Show). Window:Show shows the title drag area again, which an
-- invisible window (WindowStyle.setGhost) keeps hidden.
function WindowStyle.show(window)
    window:Show()
    if windows[window].ghost then window.titleDrag.hidden = true end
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
    if not state.ghost then window.closeButton.hidden = on end
    setTitleEnd(window, state, on)
end

-- Before the window is destroyed: forgotten.
function WindowStyle.detach(window)
    windows[window] = nil
end

-- A window's own parts letting clicks through to the game (or taking them again): its frame and
-- background and its scroll area. Its controls (title drag, close button, scroll bar) and whatever is in
-- it keep their own. What each part was is kept, to put back.
local CLICK_THROUGH_PARTS = {
    "root", "background", "leftBorder", "rightBorder", "bottomBorder", "bottomLeft", "bottomRight",
    "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight", "titleText",
}
local CLICK_THROUGH_SCROLL = { "root", "viewport", "content" }

function WindowStyle.setClickThrough(window, on)
    local state = windows[window]
    if state.clickThrough == on then return end
    if on then
        local saved = {}
        local function letThrough(component)
            saved[component] = component.clickthrough == true
            component.clickthrough = true
        end
        for _, name in ipairs(CLICK_THROUGH_PARTS) do letThrough(window[name]) end
        for _, name in ipairs(CLICK_THROUGH_SCROLL) do letThrough(window._scroll[name]) end
        state.clickSaved = saved
    else
        for component, was in pairs(state.clickSaved) do component.clickthrough = was end
        state.clickSaved = nil
    end
    state.clickThrough = on
end

return WindowStyle
