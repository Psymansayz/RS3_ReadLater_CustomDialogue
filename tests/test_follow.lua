PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
id = { Component = { TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1 << 16, TOPLEVEL_V2__GAME_AREA = 2 << 16 }, Font = setmetatable({ NOTOSANS_16 = 116 }, { __index = function() return -1 end }), Interface = {}, VarPlayer = {}, Sprite = {} }
config = { Font = { FromID = function() return { baseline = 0 } end } }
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
local PrettyUI = {}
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
  function c:SetClipPlanes() end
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
Settings.load("x")
Settings.values.dialogueMode = "reader" -- (the chat head panels are off with Native +, the default)
-- (the chat head panels shown only while someone talks, turned by the game's angle, until a test says otherwise)
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false
Settings.values.chatHeadsFollow = false
require("tests/interface_names") -- (the game's constants by name)
Player = { GetEntity = function() return { displayName = "" } end } -- (read as the reader state loads)
local H = require("src/ui/chat_heads")
require("src/ui/window_style").onTopLayer = function() return false end -- (as main.lua sets it)
require("src/game/box_state").setOnScreen(1, 0) -- (a dialogue box up: the heads kept)
-- A box head as capture passes it on: plain values (the player's own head as -1).
local function head(c, speaker)
  return { modelType = c.modelType, modelID = c.modelType == 3 and -1 or c.modelID1, animationID = c.animID,
    viewDistance = c.viewDistance, orthographic = c.orthographic == true, speaker = speaker }
end
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
PrettyUI.Panel = require("tests/panel_stub")(PrettyUI, windows) -- (the chat head panels)
require("src/ui/reader_state").PrettyUI = PrettyUI -- (as Reader.init sets it)
local function away(c)
  local dx, dy, dz = c.pos.x - c.look.x, c.pos.y - c.look.y, c.pos.z - c.look.z
  return math.sqrt(dx * dx + dy * dy + dz * dz), dx, dz
end
local function seenFrom(c) local _, dx, dz = away(c) return math.deg(math.atan(dx, -dz)) end
local function nodded(yaw, pitch) return math.deg(math.atan(math.tan(math.rad(yaw)) / math.cos(math.rad(pitch)))) end
H.headsChanged({ npc = { head({ modelType = 2, modelID1 = 77, animID = 9, viewDistance = 2000 }, "X") } }) H.onFrame()
local cam = groups[1].camera
local win = windows[1]
assert(math.abs(seenFrom(cam) + nodded(30, 10)) < 0.01, "off: the game's angle")
Settings.values.chatHeadsFollow = true
-- Screen 1000 x 800, panel 160 x 180: its middle at the screen's faces the screen (and keeps its tilt).
win.root.x, win.root.width, win.root.y, win.root.height = 420, 160, 310, 180 win.dockBounds:RememberPosition()
assert(math.abs(seenFrom(cam)) < 0.01 and math.abs(cam.look.x) < 0.01, "middle: facing, no shift " .. seenFrom(cam))
local function pitchOf(c) local d = away(c) return math.deg(math.asin((c.pos.y - c.look.y) / d)) end
assert(math.abs(pitchOf(cam) - 10) < 0.01, "middle: its own tilt " .. pitchOf(cam))
-- A quarter of the way from the left edge: 1.25 x half the turn, looking right.
win.root.x = 170 win.dockBounds:RememberPosition()
assert(math.abs(seenFrom(cam) + nodded(30 * 0.625, 10)) < 0.3, "quarter " .. seenFrom(cam))
-- At the left edge: 1.25 x the NPC's own angle.
win.root.x = -80 win.dockBounds:RememberPosition()
assert(math.abs(seenFrom(cam) + nodded(37.5, 10)) < 0.01, "left edge " .. seenFrom(cam))
-- Right of the middle: looks left.
win.root.x = 670 win.dockBounds:RememberPosition()
assert(math.abs(seenFrom(cam) - nodded(30 * 0.625, 10)) < 0.3, "right " .. seenFrom(cam))
-- Back to the middle across, then a quarter of the way down from the top: looks down more.
win.root.x, win.root.y = 420, 110 win.dockBounds:RememberPosition()
assert(math.abs(pitchOf(cam) - (10 + 30 * 0.625 * 0.7)) < 0.3, "higher: looks down " .. pitchOf(cam))
win.root.y = 510 win.dockBounds:RememberPosition()
assert(math.abs(pitchOf(cam) - (10 - 30 * 0.625)) < 0.3, "lower: looks up " .. pitchOf(cam))
local updates = groups[1].updated
H.onFrame()
assert(groups[1].updated == updates, "not moved again while the panel stays put")
Settings.values.chatHeadsFollow = false H.settingsChanged() H.onFrame()
assert(math.abs(seenFrom(cam) + nodded(30, 10)) < 0.01, "off again: the game's angle")
print("ok")
-- Your head: 30% more up and down.
Settings.values.chatHeadsFollow = true
H.headsChanged({ player = { head({ modelType = 3, modelID1 = 8, animID = 5, viewDistance = 2150 }, "Me") } }) H.onFrame()
local me, mw = groups[#groups].camera, windows[#windows]
mw.root.x, mw.root.width, mw.root.y, mw.root.height = 420, 160, 510, 180 mw.dockBounds:RememberPosition()
assert(math.abs(pitchOf(me) - (5 - 23 * 0.625 * 1.3)) < 0.3, "you, lower: looks up 30% more " .. pitchOf(me))
mw.root.y = 110 mw.dockBounds:RememberPosition()
assert(math.abs(pitchOf(me) - (5 + 23 * 0.625 * 0.7 * 1.3)) < 0.3, "you, higher: down 30% more of the capped " .. pitchOf(me))
print("ok2")
