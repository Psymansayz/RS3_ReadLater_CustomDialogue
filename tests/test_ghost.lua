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
  "topBorder", "topLeft", "topRight", "closeButton", "root", "viewport", "content", "titleDrag" }) do win[name] = c() end
win.background.alpha = 1
local enabled = true
win.resize = { handles = {}, enabled = true, SetEnabled = function(self, on) self.enabled = on enabled = on end,
  Refresh = function() end }
win._scroll = { root = c(), track = c(), thumbDrag = c() }
local heads = c({ hidden = false, clickthrough = true }) -- a head inside the content: left alone
W.attach(win)
W.setGhost(win, true)
assert(win.background.hidden and win.closeButton.hidden and win.titleText.hidden and win.topRight.hidden, "frame hidden")
assert(win.root.clickthrough and win.content.clickthrough and win._scroll.root.clickthrough, "click-through")
assert(win.titleDrag.hidden == true and enabled == false, "can't be moved or resized")
assert(heads.hidden == false, "the heads show")
W.setGhost(win, false)
assert(not win.background.hidden and not win.closeButton.hidden and not win.root.clickthrough and not win.content.clickthrough, "back as it was")
assert(win.titleDrag.hidden == false and enabled == true, "movable and resizable again")
print("ok")
-- The game's "click-through chatbox": bit 16 of TOPLEVEL_V2_SKINS_VARP (seen: 25 on, 9 off).
var = { VarPlayer = { TOPLEVEL_V2_SKINS_VARP = { value = 25 } } }
assert(W.chatboxClickThrough() == true, "25: on")
var.VarPlayer.TOPLEVEL_V2_SKINS_VARP.value = 9
assert(W.chatboxClickThrough() == false, "9: off")
var.VarPlayer.TOPLEVEL_V2_SKINS_VARP.value = 27 -- (locked too: bit 2)
assert(W.chatboxClickThrough() == true, "27: on, with the lock")
-- Its change reported, even with no window to restyle.
local told = 0
W.onSkinsChanged = function() told = told + 1 end
W.onVarTransmit({ var = { id = id.VarPlayer.TOPLEVEL_V2_SKINS_VARP } }) -- (compared by id, not name)
assert(told == 1, "told when it changes")
W.onVarTransmit({ var = { id = id.VarPlayer.TOPLEVEL_V2_TRANSPARENCY } })
assert(told == 1, "another variable: not told")
-- A window letting clicks through: its frame, background and scroll area (and the extras), not its
-- controls; then back as it was.
local extra = c()
win.extraPart = extra
W.setClickThrough(win, true, { "extraPart" })
assert(win.root.clickthrough and win.background.clickthrough and win.titleCentre.clickthrough and win._scroll.root.clickthrough
  and extra.clickthrough, "lets clicks through")
assert(win.closeButton.clickthrough == false and win.titleDrag.clickthrough == false and win._scroll.track.clickthrough == false,
  "its controls still take them")
W.setClickThrough(win, false)
assert(not win.root.clickthrough and not win.background.clickthrough and not extra.clickthrough, "back as it was")
print("ok click-through")
