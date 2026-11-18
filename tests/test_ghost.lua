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
W.setGhost(win, true)
assert(win.background.hidden and win.closeButton.hidden and win.titleText.hidden, "frame hidden")
assert(win.root.clickthrough and win.content.clickthrough and win._scroll.root.clickthrough, "click-through")
assert(win.titleDrag.hidden == true and enabled == false, "can't be moved or resized")
assert(win.respectLock == false, "unlocking the interface doesn't turn resizing back on")
assert(heads.hidden == false, "the heads show")
W.show(win)
assert(win.titleDrag.hidden == true, "shown again, still not movable while invisible")
W.setGhost(win, false)
assert(not win.background.hidden and not win.closeButton.hidden and not win.root.clickthrough and not win.content.clickthrough, "back as it was")
assert(win.titleDrag.hidden == false and enabled == true, "movable and resizable again")
assert(win.respectLock == true, "following the lock again")
assert(win.viewport.clickthrough == false and win.content.clickthrough == false, "put back")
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
