PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
id = { Component = { TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = "top" }, Font = {} } config = { Font = {} }
local models = {}
ui = { Interfaces = { GetComponent = function(_, c) return { name = c, width = 1920, height = 1080 } end } }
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
-- An NPC: its own chat head (animation and all), seen 30 degrees round to the right.
H.update({ npc = { { component = { modelType = 2, modelID1 = 77, animID = 9, viewDistance = 2000 }, speaker = "X" } } }) H.tick(0, true)
local npc = models[#models]
assert(#groups == 1 and npc.parent == groups[1] and npc.set[1] == 2 and npc.set[2] == 77 and npc.animID == 9, "the NPC's own head, in a group")
local cam = groups[1].camera
-- 160 x 180 panel: narrower than tall, so further back by 180/160; the game's distance, by size.
assert(math.abs(away(cam) - 2000 / 0.5 * 180 / 160) < 0.01, "distance: " .. away(cam))
assert(math.abs(seenFrom(cam) + math.deg(math.atan(math.tan(math.rad(30)) / math.cos(math.rad(10))))) < 0.01, "NPC: 30 round the other way, nodded 10")
-- Your head: 23 degrees round, nodded 5 (seen from above, a little more than 23).
H.update({ player = { { component = { modelType = 3, modelID1 = 8, animID = 5, viewDistance = 2150 }, speaker = "Me" } } }) H.tick(0, true)
local mine = models[#models]
local mineCam = groups[#groups].camera
assert(mine.parent == groups[#groups] and mine.set[1] == 3 and mine.set[2] == -1, "your head inside a model group")
assert(math.abs(seenFrom(mineCam) - math.deg(math.atan(math.tan(math.rad(23)) / math.cos(math.rad(5))))) < 0.01, "you: 23 round, nodded 5")
local win = windows[#windows]
local d = away(mineCam)
win.content.width, win.content.height = 80, 180 H.tick(0, true)
assert(math.abs(away(mineCam) - d * 2) < 0.01, "narrower panel: camera twice as far back")
win.content.width, win.content.height = 360, 180 H.tick(0, true)
assert(math.abs(away(mineCam) - 2150 / 0.65) < 0.01, "wide panel: fitted to its height")
-- Tuning (debug): a bigger size brings the camera closer.
H.cameras.player.size = 1.6 H.refreshCameras()
assert(math.abs(away(mineCam) - 2150 / 1.6) < 0.01, "size slider")
-- A second NPC in your panel: an NPC's camera, turned your way.
H.update({ player = { { component = { modelType = 2, modelID1 = 78, animID = 5, viewDistance = 2000 }, speaker = "Bob" } } }) H.tick(0, true)
local bobCam = groups[#groups].camera
assert(math.abs(seenFrom(bobCam) - math.deg(math.atan(math.tan(math.rad(30)) / math.cos(math.rad(10))))) < 0.01, "a second NPC: 30 degrees, your panel's way " .. seenFrom(bobCam))
print("ok")
