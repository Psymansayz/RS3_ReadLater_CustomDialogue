PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
id = { Component = { TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1 << 16, TOPLEVEL_V2__GAME_AREA = 2 << 16 }, Font = setmetatable({ NOTOSANS_16 = 116 }, { __index = function() return -1 end }), Interface = {}, VarPlayer = {}, Sprite = {} }
config = { Font = { FromID = function() return { baseline = 0 } end } }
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
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false -- (shown while someone talks)
Settings.values.chatHeadsFollow = false -- (turned by the game's angle, until a test says otherwise)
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
-- An NPC: its own chat head (animation and all), seen 30 degrees round to the right.
H.headsChanged({ npc = { head({ modelType = 2, modelID1 = 77, animID = 9, viewDistance = 2000 }, "X") } }) H.onFrame()
local npc = models[#models]
assert(#groups == 1 and npc.parent == groups[1] and npc.set[1] == 2 and npc.set[2] == 77 and npc.animID == 9, "the NPC's own head, in a group")
local cam = groups[1].camera
-- 160 x 180 panel: narrower than tall, so further back by 180/160; the game's distance, by size.
assert(math.abs(away(cam) - 2000 / 0.5 * 180 / 160) < 0.01, "distance: " .. away(cam))
assert(math.abs(seenFrom(cam) + math.deg(math.atan(math.tan(math.rad(30)) / math.cos(math.rad(10))))) < 0.01, "NPC: 30 round the other way, nodded 10")
-- Your head: 23 degrees round, nodded 5 (seen from above, a little more than 23).
H.headsChanged({ player = { head({ modelType = 3, modelID1 = 8, animID = 5, viewDistance = 2150 }, "Me") } }) H.onFrame()
local mine = models[#models]
local mineCam = groups[#groups].camera
assert(mine.parent == groups[#groups] and mine.set[1] == 3 and mine.set[2] == -1, "your head inside a model group")
assert(math.abs(seenFrom(mineCam) - math.deg(math.atan(math.tan(math.rad(23)) / math.cos(math.rad(5))))) < 0.01, "you: 23 round, nodded 5")
local win = windows[#windows]
local d = away(mineCam)
win.content.width, win.content.height = 80, 180 win.dockBounds:RememberPosition()
assert(math.abs(away(mineCam) - d * 2) < 0.01, "narrower panel: camera twice as far back")
win.content.width, win.content.height = 360, 180 win.dockBounds:RememberPosition()
assert(math.abs(away(mineCam) - 2150 / 0.65) < 0.01, "wide panel: fitted to its height")
-- A second NPC in your panel: an NPC's camera, turned your way.
H.headsChanged({ player = { head({ modelType = 2, modelID1 = 78, animID = 5, viewDistance = 2000 }, "Bob") } }) H.onFrame()
local bobCam = groups[#groups].camera
assert(math.abs(seenFrom(bobCam) - math.deg(math.atan(math.tan(math.rad(30)) / math.cos(math.rad(10))))) < 0.01, "a second NPC: 30 degrees, your panel's way " .. seenFrom(bobCam))
print("ok")
