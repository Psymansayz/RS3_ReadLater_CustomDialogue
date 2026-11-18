PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
id = { Component = { TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = "top" }, Font = {} } config = { Font = {} }
local models = {}
ui = { Interfaces = { GetComponent = function(_, c) return { name = c, width = 1920, height = 1080 } end } }
ui.Model = { new = function(parent)
  local m = { set = nil, parent = parent }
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
    titleDrag = { hidden = false, MoveToFront = function() end }, content = { width = 160, height = 180 }, background = {},
    closeButton = { hidden = false } }
  w.resize = { SetEnabled = function() end }
  withParts(w)
  function w:Show() self.root.hidden = false end
  function w:Hide() if self._stopDrag then self._stopDrag() end self.root.hidden = true end
  function w:SetUseNativeTransparency(on) self.nativeTransparency = on end
  function w:SetRespectInterfaceLock(on) self.respectLock = on end
  w._scroll = withParts({ content = w.content }) -- (as in PrettyUI, the content is its scroll area's)
  function w:SetTitle(t) self.title = t end
  function w:_SyncOverlays() end
  function w:Destroy() self.destroyed = true end
  w._stopDrag = function() w.dragStopped = (w.dragStopped or 0) + 1 end
  windows[#windows + 1] = w
  return w end } }
Vector3 = { new = function(x, y, z) return { x = x, y = y, z = z } end }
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
  function g:UpdateCamera() end
  function g:SetPos() end function g:SetSize() end
  function g:Destroy() self.destroyed = true end
  groups[#groups + 1] = g
  return g end }
-- A model is gone once its group is destroyed (the group's Destroy takes it).
local function live(m) return not m.destroyed and not m.parent.destroyed end
local function away(c)
  local dx, dy, dz = c.pos.x - c.look.x, c.pos.y - c.look.y, c.pos.z - c.look.z
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end
local Settings = require("src/data/settings")
Settings.load()
local H = require("src/ui/chat_heads")
H.init(PrettyUI)
-- Reading on the tick creates nothing; the frame after does.
H.update({ npc = { { component = { modelType = 2, modelID1 = 1, animID = 1, viewDistance = 2150 }, speaker = "X" } } })
assert(#windows == 0, "nothing built on the server tick")
H.tick(0, true)
assert(#windows == 1)
assert(#groups == 1 and #models == 1 and models[1].parent == groups[1], "one model, made straight in its group")
H.destroy() windows = {} models = {} groups = {}
-- The game's rotation is a list of three numbers (a sol container: get, size), not x, y and z.
local rot = setmetatable({}, { __index = { get = function(_, i) return ({ 0.1, 0.2, 0 })[i] end } })
local elen = { modelType = 2, modelID1 = 19785, modelID2 = -1, animID = 9848, rotation = rot, viewDistance = 2150, orthographic = false }
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0, true)
assert(#windows == 1 and windows[1].title == "Elen", "NPC panel opens titled with the speaker")
local m = models[1]
assert(m.set[1] == 2 and m.set[2] == 19785 and m.set[3] == nil and m.animID == 9848 and m.orthographic == false, "copies the head and animation")
local cam = groups[1].camera
-- 160 x 180: narrower than tall, so fitted to its width (180/160 further back than the game's distance by size).
assert(math.abs(away(cam) - 2150 / 0.5 * 180 / 160) < 0.01, "the game's distance, fitted: " .. away(cam))
windows[1].content.width, windows[1].content.height = 320, 400
H.tick(0, true) -- a frame, no server tick: the head follows the resize
assert(math.abs(away(cam) - 2150 / 0.5 * 400 / 320) < 0.01, "refitted as the panel grows: " .. away(cam))
windows[1].content.width = 80
H.tick(0, true)
assert(math.abs(away(cam) - 2150 / 0.5 * 400 / 80) < 0.01, "further as it narrows: " .. away(cam))
windows[1].content.width, windows[1].content.height = 160, 180
assert(windows[1].nativeTransparency == true, "takes the shared window style (opacity from the game setting)")
-- Clicks go through it to the game (a dialogue's buttons under it); it's still moved by its title bar.
assert(windows[1].root.clickthrough == true and windows[1].background.clickthrough == true
    and windows[1].content.clickthrough == true, "clicks go through the panel")
assert(windows[1].titleDrag.clickthrough ~= true, "its title bar still takes them")
elen.animID = 9847
local made = #models
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0, true)
assert(m.animID == 9847, "follows the animation")
assert(#models == made and live(m), "the same model kept (no rebuild for an animation)")
local me = { modelType = 3, modelID1 = 8, modelID2 = 0, animID = 37930, orthographic = true, viewDistance = 2150 }
H.update({ player = { { component = me, speaker = "Mage Lady" } } }) H.tick(0, true)
assert(windows[1].root.hidden == true, "NPC panel hides when the NPC stops talking")
assert(windows[1].dragStopped == 1, "a drag in progress is ended first (its outlines go)")
assert(#windows == 2 and models[2].set[2] == -1 and models[2].orthographic == true, "your panel: the local player's head, orthographic")
H.update({}) H.tick(0, true)
assert(windows[2].root.hidden == true, "nobody talking: both hidden")
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0, true)
assert(windows[1].root.hidden == false and #windows == 2, "reused when the NPC talks again")
-- Two NPC heads at once (CHAT_V2_PAIR): side by side, titled with both names.
local other = { modelType = 2, modelID1 = 200, animID = 5, viewDistance = 2150 }
H.update({ npc = { { component = elen, speaker = "Snotgut" }, { component = other, speaker = "Scrambles" } } }) H.tick(0, true)
local npcModels = 0
for _, mm in ipairs(models) do if live(mm) and mm.set and mm.set[1] == 2 then npcModels = npcModels + 1 end end
assert(npcModels == 2 and windows[1].title == "Snotgut, Scrambles", "both heads, both names")
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0, true)
-- Always visible: up with nobody talking, keeping the last heads; closed panels back when that side talks.
-- A second NPC in the player's panel keeps its own id (only a player head becomes the local player).
H.update({ player = { { component = other, speaker = "Scrambles" } } }) H.tick(0, true)
local found = false
for _, mm in ipairs(models) do if live(mm) and mm.set and mm.set[1] == 2 and mm.set[2] == 200 then found = true end end
assert(found, "Scrambles' head in the player's panel, not replaced by yours")
H.alwaysVisible = { npc = true, player = true }
H.update({}) H.tick(0, true)
assert(windows[1].root.hidden == false and windows[2].root.hidden == false, "both up with nobody talking")
local kept = 0
for _, mm in ipairs(models) do if live(mm) and mm.set then kept = kept + 1 end end
assert(kept >= 1, "the last heads stay")
windows[1].options.onClose() windows[1].root.hidden = true -- closed with its X
H.update({}) H.tick(0, true)
assert(windows[1].root.hidden == true, "stays closed while nobody talks")
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0, true)
assert(windows[1].root.hidden == false, "back when the NPC talks again")
-- After the talking stops the heads stay while the box does and a moment more (as the current dialogue's
-- window), then go (the panels stay up).
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0.1, true)
H.update({}) H.tick(0.01, true)
local function liveNPCModels() local n = 0 for _, mm in ipairs(models) do if live(mm) and mm.set and mm.set[2] == 19785 then n = n + 1 end end return n end
assert(liveNPCModels() >= 1 and windows[1].title == "Elen", "still there just after")
H.tick(0.5, true)
assert(liveNPCModels() >= 1, "still there while the box is up")
H.tick(0.1, false)
assert(liveNPCModels() >= 1, "still there 0.1 s after the box went")
H.tick(0.1, false)
assert(liveNPCModels() == 0 and windows[1].title == "NPC chat head" and windows[1].root.hidden == false, "gone 0.15 s after the box went, panel still up")
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0.1, true)
assert(liveNPCModels() == 1 and windows[1].title == "Elen", "back when the NPC talks again")
-- The dialogue goes on in a box without the NPC (your line): the NPC's head goes at once.
H.update({ player = { { component = me, speaker = "Mage Lady" } } }, true) H.tick(0.01, true)
assert(liveNPCModels() == 0 and windows[1].title == "NPC chat head", "cleared at once when another box shows")
H.alwaysVisible = { npc = false, player = false }
H.update({}) H.tick(0, true)
assert(windows[1].root.hidden == true and windows[2].root.hidden == true, "off again: hidden")
-- The dialogue box gone (checked every frame): hidden after 0.15 s, without waiting for the server tick.
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0.01, true)
assert(windows[1].root.hidden == false, "shown while the box is up")
H.tick(0.1, false)
assert(windows[1].root.hidden == false, "still shown 0.1 s after the box went")
H.tick(0.1, false)
assert(windows[1].root.hidden == true, "hidden 0.15 s after the box went, before the next server tick")
-- Turned on again with nobody talking: the panels come up empty, not with the last heads (the bug:
-- they stayed until the next dialogue).
H.alwaysVisible = { npc = true, player = true }
H.update({}) H.tick(0, true)
assert(windows[1].root.hidden == false and liveNPCModels() == 0 and windows[1].title == "NPC chat head",
    "up again, empty")
-- Closed with its X: reported (so that panel's "always show" setting goes off), the other left alone.
local closed = {}
H.onClosed = function(kind) closed[#closed + 1] = kind end
windows[1].options.onClose() windows[1].root.hidden = true -- (its X hides it)
assert(#closed == 1 and closed[1] == "npc", "the NPC panel's X reported: " .. tostring(closed[1]))
H.alwaysVisible = { npc = false, player = false }
H.update({}) H.tick(0, true)
H.enabled = false
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0, true)
assert(windows[1].root.hidden == true, "setting off: hidden")
H.destroy()
assert(windows[1].destroyed and windows[2].destroyed)
-- A panel that can't be made (always shown, the box then gone): reported once, not tried again every frame.
H.enabled = true
H.alwaysVisible = { npc = true, player = false }
local makeWindow = PrettyUI.Window.new
PrettyUI.Window.new = function() error("no window") end
local printedLines = 0
local realPrint = print
print = function() printedLines = printedLines + 1 end
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0.01, true)
for _ = 1, 10 do H.tick(0.1, false) end
print = realPrint
PrettyUI.Window.new = makeWindow
assert(printedLines == 1, "reported once: " .. printedLines)
print("ok")
