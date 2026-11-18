PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
id = { Component = { TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = "top" }, Font = {} } config = { Font = {} }
local models = {}
ui = { Interfaces = { GetComponent = function(_, c) return { name = c, width = 1000, height = 800 } end } }
ui.Model = { new = function()
  local m = { set = nil }
  function m:SetPos() end function m:SetSize() end
  function m:SetModel(t, a, b) self.set = { t, a, b } end
  function m:SetTransform(pos, rot, scale, ms) self.turned = rot end
  function m:Destroy() self.destroyed = true end
  models[#models + 1] = m
  return m end }
local windows = {}
-- The window's other parts (borders, title pieces, scroll parts) made on first use, as PrettyUI has them all.
local PART = {}
for name in ("background leftBorder rightBorder bottomBorder bottomLeft bottomRight titleLeft titleCentreLeft titleCentre "
    .. "titleCentreRight titleRight titleText closeButton root viewport content track upArrow downArrow thumbDrag"):gmatch("%S+") do
  PART[name] = true
end
local function withParts(t)
  return setmetatable(t, { __index = function(self, k) if PART[k] then local c = {} rawset(self, k, c) return c end end })
end
local PrettyUI = { Window = { new = function(_, o)
  local w = { options = o, root = { hidden = false, x = o.x, y = o.y, width = o.width, height = o.height, MoveToFront = function() end },
    titleDrag = { hidden = false, MoveToFront = function() end }, content = { width = 160, height = 180 }, background = {} }
  w._scroll = withParts({ content = w.content })
  function w:SetRespectInterfaceLock(on) self.respectLock = on end
  w.resize = { SetEnabled = function() end }
  withParts(w)
  function w:Show() self.root.hidden = false end
  function w:Hide() if self._stopDrag then self._stopDrag() end self.root.hidden = true end
  function w:SetUseNativeTransparency(on) self.nativeTransparency = on end
  function w:SetTitle(t) self.title = t end
  function w:_SyncOverlays() end
  function w:Destroy() self.destroyed = true end
  w._stopDrag = function() w.dragStopped = (w.dragStopped or 0) + 1 end
  windows[#windows + 1] = w
  return w end } }
Vector3 = { new = function(x, y, z) return { x = x, y = y, z = z } end }
local Settings = require("src/data/settings")
-- Every head drawn in a model group, its camera going round it.
Vector4 = { new = function(...) return { ... } end }
local groups = {}
ui.ModelCameraTransition = { NONE = 0 }
ui.ModelCameraInfo = { new = function()
  local c = {}
  function c:SetFOV(f) self.fov = f end
  function c:SetLookAt(v) self.look = v end
  function c:SetPosition(v) self.pos = v end
  return c end }
ui.ModelGroup = { new = function(parent)
  local g = { parent = parent }
  function g:AddCamera(c) self.camera = c return 1 end
  function g:SwitchCamera() end
  function g:UpdateCamera() self.updated = (self.updated or 0) + 1 end
  function g:SetPos() end function g:SetSize() end
  function g:Destroy() self.destroyed = true end
  groups[#groups + 1] = g
  return g end }
local oldNew = ui.Model.new
ui.Model.new = function(parent) local m = oldNew(parent) m.parent = parent return m end
local Settings = require("src/data/settings")
Settings.load()
local H = require("src/ui/chat_heads")
H.init(PrettyUI)
local function away(c)
  local dx, dy, dz = c.pos.x - c.look.x, c.pos.y - c.look.y, c.pos.z - c.look.z
  return math.sqrt(dx * dx + dy * dy + dz * dz), dx, dz
end
local function seenFrom(c) local _, dx, dz = away(c) return math.deg(math.atan(dx, -dz)) end
local function nodded(yaw, pitch) return math.deg(math.atan(math.tan(math.rad(yaw)) / math.cos(math.rad(pitch)))) end
H.update({ npc = { { component = { modelType = 2, modelID1 = 77, animID = 9, viewDistance = 2000 }, speaker = "X" } } }) H.tick(0, true)
local cam = groups[1].camera
local win = windows[1]
assert(math.abs(seenFrom(cam) + nodded(30, 10)) < 0.01, "off: the game's angle")
H.followScreen = true
-- Screen 1000 x 800, panel 160 x 180: its middle at the screen's faces the screen (and keeps its tilt).
win.root.x, win.root.width, win.root.y, win.root.height = 420, 160, 310, 180 H.tick(0, true)
assert(math.abs(seenFrom(cam)) < 0.01 and math.abs(cam.look.x) < 0.01, "middle: facing, no shift " .. seenFrom(cam))
local function pitchOf(c) local d = away(c) return math.deg(math.asin((c.pos.y - c.look.y) / d)) end
assert(math.abs(pitchOf(cam) - 10) < 0.01, "middle: its own tilt " .. pitchOf(cam))
-- A quarter of the way from the left edge: 1.25 x half the turn, looking right.
win.root.x = 170 H.tick(0, true)
assert(math.abs(seenFrom(cam) + nodded(30 * 0.625, 10)) < 0.3, "quarter " .. seenFrom(cam))
-- At the left edge: 1.25 x the NPC's own angle.
win.root.x = -80 H.tick(0, true)
assert(math.abs(seenFrom(cam) + nodded(37.5, 10)) < 0.01, "left edge " .. seenFrom(cam))
-- Right of the middle: looks left.
win.root.x = 670 H.tick(0, true)
assert(math.abs(seenFrom(cam) - nodded(30 * 0.625, 10)) < 0.3, "right " .. seenFrom(cam))
-- Back to the middle across, then a quarter of the way down from the top: looks down more.
win.root.x, win.root.y = 420, 110 H.tick(0, true)
assert(math.abs(pitchOf(cam) - (10 + 30 * 0.625 * 0.7)) < 0.3, "higher: looks down " .. pitchOf(cam))
win.root.y = 510 H.tick(0, true)
assert(math.abs(pitchOf(cam) - (10 - 30 * 0.625)) < 0.3, "lower: looks up " .. pitchOf(cam))
local updates = groups[1].updated
H.tick(0, true)
assert(groups[1].updated == updates, "not moved again while the panel stays put")
H.followScreen = false H.tick(0, true)
assert(math.abs(seenFrom(cam) + nodded(30, 10)) < 0.01, "off again: the game's angle")
print("ok")
-- Your head: 30% more up and down.
H.followScreen = true
H.update({ player = { { component = { modelType = 3, modelID1 = 8, animID = 5, viewDistance = 2150 }, speaker = "Me" } } }) H.tick(0, true)
local me, mw = groups[#groups].camera, windows[#windows]
mw.root.x, mw.root.width, mw.root.y, mw.root.height = 420, 160, 510, 180 H.tick(0, true)
assert(math.abs(pitchOf(me) - (5 - 23 * 0.625 * 1.3)) < 0.3, "you, lower: looks up 30% more " .. pitchOf(me))
mw.root.y = 110 H.tick(0, true)
assert(math.abs(pitchOf(me) - (5 + 23 * 0.625 * 0.7 * 1.3)) < 0.3, "you, higher: down 30% more of the capped " .. pitchOf(me))
print("ok2")
