var = { VarPlayer = setmetatable({}, { __index = function() return { value = 0 } end }) } -- unlocked, opaque
config = { Cursor = setmetatable({}, { __index = function() return { id = 1 } end }) }
ui = { Interfaces = { GetComponent = function() return {} end, GetInterface = function() return {} end } }
id = { Component = {}, VarPlayer = { TOPLEVEL_V2_SKINS_VARP = 3, TOPLEVEL_V2_CUSTOMIZATION_LOCK = -4,
  TOPLEVEL_V2_TRANSPARENCY = 5 } }
local W = require("src/ui/window_style")
local function c(t) return t or { hidden = false, clickthrough = false, MoveToFront = function() end } end
local win = {}
for _, name in ipairs({ "background", "leftBorder", "rightBorder", "bottomBorder", "bottomLeft", "bottomRight",
  "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight", "titleText",
  "closeButton", "root", "viewport", "content", "titleDrag" }) do win[name] = c() end
win.background.alpha = 1
local enabled = true
win.resize = { handles = {}, enabled = true, SetEnabled = function(self, on) self.enabled = on enabled = on end,
  Refresh = function() end }
-- (as in PrettyUI, the window's viewport and content are its scroll area's too)
win._scroll = { root = c(), track = c(), thumbDrag = c(), upArrow = c(), downArrow = c(), viewport = win.viewport,
  content = win.content }
function win:SetUseNativeTransparency(on) self.nativeTransparency = on end
win.respectLock = true
-- PrettyUI: not following the lock unlocks the window, turning resizing on.
function win:SetRespectInterfaceLock(on)
  self.respectLock = on
  if not on then self.locked = false self.resize:SetEnabled(true) end
end
function win:Show() self.root.hidden = false self.titleDrag.hidden = false end
local heads = c({ hidden = false, clickthrough = true }) -- a head inside the content: left alone
W.attach(win)
assert(win.nativeTransparency == true, "follows the game's transparency (PrettyUI's own)")
W.setOpaque(win, true)
assert(win.nativeTransparency == false, "kept opaque")
W.setOpaque(win, false)
assert(win.nativeTransparency == true, "following it again")
-- A plain panel (PrettyUI.Panel: the chat heads): its own transparency, not the game's setting. Part
-- transparent, its background fades; fully, invisible: its frame and X hidden, locked whatever the game's
-- lock setting (no moving or resizing), unless it keeps its frame; then back, following the game's lock.
local windows = {}
ui.Hook = setmetatable({}, { __index = function(_, key) return key end })
local plain = require("tests/panel_stub")({}, windows).new(nil, { x = 0, y = 0, width = 100, height = 100 })
plain.closeButton = c()
W.attachPlainPanel(plain)
assert(plain.nativeTransparency ~= true, "a plain panel doesn't follow the game's transparency")
assert(W.setPanelTransparency(plain, 0.5) == false and plain.dock.background.alpha == 0.5
  and not plain.dock.top.hidden, "half: the background fades, the frame stays")
assert(W.setPanelTransparency(plain, 1, true) == false and not plain.dock.top.hidden and not plain.closeButton.hidden
  and plain.dock.background.alpha == 0 and not plain.locked, "full, keeping its frame: frame and X stay")
assert(W.setPanelTransparency(plain, 1) == true, "full: invisible")
assert(plain.dock.background.hidden and plain.dock.top.hidden and plain.dock.bottomRight.hidden
  and plain.closeButton.hidden, "frame and X hidden")
assert(plain.locked and not plain.respectLock, "locked, not following the game's lock")
assert(heads.hidden == false, "the heads show")
W.setPanelTransparency(plain, 0)
assert(not plain.dock.background.hidden and not plain.closeButton.hidden and plain.dock.background.alpha == 1,
  "back, opaque")
assert(not plain.locked and plain.respectLock, "following the game's lock again")
W.setClickThrough(plain, true)
assert(plain.root.clickthrough and plain.dock.background.clickthrough and plain.dock.container.clickthrough
  and plain.dock.scroll.clickthrough, "a plain panel lets clicks through")
assert(plain.closeButton.clickthrough == false, "its X still takes them")
W.setClickThrough(plain, false)
assert(not plain.root.clickthrough and not plain.dock.scroll.clickthrough, "back as it was")
-- No X while the game's box is under the window: the button gone and the title bar's right end without
-- its frame (the left end, flipped); both back after.
local function placeable(t)
  t.SetPos = function(self, x, y, px) self.pos = { x, y, px } end
  t.SetSize = function(self, w, h) self.width, self.height = w, h end
  return t
end
placeable(win.titleRight).spriteID, win.titleRight.height = 2, 32
placeable(win.titleCentreRight)
win.titleLeft.spriteID = 1
W.setCloseHidden(win, true)
assert(win.closeButton.hidden and win.titleRight.spriteID == 1 and win.titleRight.isFlippedHorizontally
  and win.titleRight.width == 28 and win.titleCentreRight.width == 100, "no X, no frame")
W.setCloseHidden(win, false)
assert(not win.closeButton.hidden and win.titleRight.spriteID == 2 and not win.titleRight.isFlippedHorizontally
  and win.titleRight.width == 64 and win.titleCentreRight.width == 64, "X and frame back")
-- A window made without an X (the current dialogue's) is left alone.
local closeButton = win.closeButton
win.closeButton = nil
W.setCloseHidden(win, true)
win.closeButton = closeButton
assert(win.titleRight.spriteID == 2, "no X to hide: left alone")
print("ok")
-- A window letting clicks through: its frame, background and scroll area, not its controls; then back
-- as it was.
W.setClickThrough(win, true)
assert(win.root.clickthrough and win.background.clickthrough and win.titleCentre.clickthrough and win._scroll.root.clickthrough
  and win.content.clickthrough, "lets clicks through")
assert(win.closeButton.clickthrough == false and win.titleDrag.clickthrough == false and win._scroll.track.clickthrough == false,
  "its controls still take them")
W.setClickThrough(win, false)
assert(not win.root.clickthrough and not win.background.clickthrough and not win.content.clickthrough, "back as it was")
print("ok click-through")
-- A NIS panel (PrettyUI 1.4.0): what's asked is applied again each time PrettyUI lays it out.
local function stubWindow(_, o)
  local w = { root = { hidden = false, clickthrough = false }, closeButton = { hidden = false },
    content = { clickthrough = false }, options = o }
  w._scroll = { root = { clickthrough = false }, viewport = { clickthrough = false }, content = w.content }
  w.Destroy = function() end
  return w
end
local panel = require("tests/nis_stub")(stubWindow).new(nil, { id = "test:panel" })
panel.locked = false
W.attachPanel(panel)
W.setClickThrough(panel, true)
assert(panel.root.clickthrough and panel.surface.background.clickthrough and panel.content.clickthrough,
  "clicks go through")
panel.locked = true
panel:_LayoutBody() panel:_SyncChrome() -- (PrettyUI on the interface locked)
assert(panel.root.clickthrough and panel.surface.background.clickthrough, "still, after PrettyUI's own layout")
W.setClickThrough(panel, false)
assert(not panel.root.clickthrough and not panel.content.clickthrough,
  "back as PrettyUI lays it out, its content's clicks as they were")
panel:_SetBackgroundTransparency(0.4)
assert(panel.transparency == 0.4, "follows the game's transparency")
W.setOpaque(panel, true)
assert(panel.transparency == 0, "kept opaque")
panel:_SetBackgroundTransparency(0.6)
assert(panel.transparency == 0, "still opaque as the game's setting changes")
W.setOpaque(panel, false)
assert(panel.transparency == 0.6, "following it again, as it is now")
panel.locked = false
panel:_SyncChrome()
W.setCloseHidden(panel, true)
assert(panel.closeButton.hidden and panel.closeButton.enabled == false, "no X")
panel:_SyncChrome()
assert(panel.closeButton.hidden, "still none after PrettyUI shows its header again")
W.setCloseHidden(panel, false)
assert(not panel.closeButton.hidden, "X back")
W.setClickThrough(panel, true)
panel:Hide()
panel:Show() -- (its content made again: a new one)
assert(panel.content.clickthrough, "new content lets clicks through too")
print("ok nis")
