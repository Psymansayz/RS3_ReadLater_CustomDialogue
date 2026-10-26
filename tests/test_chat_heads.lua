PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
id = { Component = { TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = "top" }, Font = {} } config = { Font = {} }
local models = {}
ui = { Interfaces = { GetComponent = function(_, c) return { name = c } end } }
ui.Model = { new = function()
  local m = { set = nil }
  function m:SetPos() end function m:SetSize() end
  function m:SetModel(t, a, b) self.set = { t, a, b } end
  function m:SetTransform(pos, rot, scale, ms) self.turned = rot end
  function m:Destroy() self.destroyed = true end
  models[#models + 1] = m
  return m end }
local windows = {}
local PrettyUI = { Window = { new = function(_, o)
  local w = { options = o, root = { hidden = false, x = o.x, y = o.y, width = o.width, height = o.height, MoveToFront = function() end },
    titleDrag = { hidden = false, MoveToFront = function() end }, content = { width = 160, height = 180 }, background = {},
    closeButton = { hidden = false, SetPos = function(self, x, y, xa) self.pos = { x, y, xa } end,
      SetSize = function(self, width, height) self.size = { width, height } end } }
  function w:Show() self.root.hidden = false end
  function w:SetTitle(t) self.title = t end
  function w:_SyncOverlays() end
  function w:Destroy() self.destroyed = true end
  w._stopDrag = function() w.dragStopped = (w.dragStopped or 0) + 1 end
  windows[#windows + 1] = w
  return w end } }
Vector3 = { new = function(x, y, z) return { x = x, y = y, z = z } end }
local Settings = require("src/data/settings")
Settings.load()
local H = require("src/ui/chat_heads")
H.init(PrettyUI)
-- Reading on the tick creates nothing; the frame after does.
H.update({ npc = { { component = { modelType = 2, modelID1 = 1, animID = 1 }, speaker = "X" } } })
assert(#windows == 0, "nothing built on the server tick")
H.tick()
assert(#windows == 1)
H.destroy() windows = {} models = {}
-- The game's rotation is a list of three numbers (a sol container: get, size), not x, y and z.
local rot = setmetatable({}, { __index = { get = function(_, i) return ({ 0.1, 0.2, 0 })[i] end } })
local elen = { modelType = 2, modelID1 = 19785, modelID2 = -1, animID = 9848, rotation = rot, viewDistance = 2150, orthographic = false }
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick()
assert(#windows == 1 and windows[1].title == "Elen", "NPC panel opens titled with the speaker")
local m = models[1]
assert(m.set[1] == 2 and m.set[2] == 19785 and m.set[3] == nil and m.animID == 9848 and m.orthographic == false, "copies the head and animation")
assert(m.viewDistance == 2150, "the game's distance at the base size")
windows[1].content.width, windows[1].content.height = 320, 400
H.tick() -- a frame, no server tick: the head follows the resize
assert(m.viewDistance == 1075, "closer as the panel grows: " .. tostring(m.viewDistance))
windows[1].content.width = 80
H.tick()
assert(m.viewDistance == 4300, "further as it shrinks: " .. tostring(m.viewDistance))
windows[1].content.width, windows[1].content.height = 160, 180
assert(windows[1].background.alpha == 1, "takes the shared window style (opacity from the game setting)")
-- Clicks go through it to the game (a dialogue's buttons under it); it's still moved by its title bar.
assert(windows[1].root.clickthrough == true and windows[1].background.clickthrough == true
    and windows[1].content.clickthrough == true, "clicks go through the panel")
assert(windows[1].titleDrag.clickthrough ~= true, "its title bar still takes them")
elen.animID = 9847
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick()
assert(m.animID == 9847, "follows the animation")
local me = { modelType = 3, modelID1 = 8, modelID2 = 0, animID = 37930, orthographic = true }
H.update({ player = { { component = me, speaker = "Mage Lady" } } }) H.tick()
assert(windows[1].root.hidden == true, "NPC panel hides when the NPC stops talking")
assert(windows[1].dragStopped == 1, "a drag in progress is ended first (its outlines go)")
assert(#windows == 2 and models[2].set[2] == -1 and models[2].orthographic == true, "your panel: the local player's head, orthographic")
H.update({}) H.tick()
assert(windows[2].root.hidden == true, "nobody talking: both hidden")
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick()
assert(windows[1].root.hidden == false and #windows == 2, "reused when the NPC talks again")
-- Two NPC heads at once (CHAT_V2_PAIR): side by side, titled with both names.
local other = { modelType = 2, modelID1 = 200, animID = 5, viewDistance = 2150 }
H.update({ npc = { { component = elen, speaker = "Snotgut" }, { component = other, speaker = "Scrambles" } } }) H.tick()
local npcModels = 0
for _, mm in ipairs(models) do if not mm.destroyed and mm.set and mm.set[1] == 2 then npcModels = npcModels + 1 end end
assert(npcModels == 2 and windows[1].title == "Snotgut, Scrambles", "both heads, both names")
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick()
-- Always visible: up with nobody talking, keeping the last heads; closed panels back when that side talks.
-- A second NPC in the player's panel keeps its own id (only a player head becomes the local player).
H.update({ player = { { component = other, speaker = "Scrambles" } } }) H.tick()
local found = false
for _, mm in ipairs(models) do if not mm.destroyed and mm.set and mm.set[1] == 2 and mm.set[2] == 200 then found = true end end
assert(found, "Scrambles' head in the player's panel, not replaced by yours")
H.alwaysVisible = { npc = true, player = true }
H.update({}) H.tick()
assert(windows[1].root.hidden == false and windows[2].root.hidden == false, "both up with nobody talking")
local kept = 0
for _, mm in ipairs(models) do if not mm.destroyed and mm.set then kept = kept + 1 end end
assert(kept >= 1, "the last heads stay")
windows[1].options.onClose() windows[1].root.hidden = true -- closed with its X
H.update({}) H.tick()
assert(windows[1].root.hidden == true, "stays closed while nobody talks")
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick()
assert(windows[1].root.hidden == false, "back when the NPC talks again")
-- After the talking stops the heads stay a moment (as the current dialogue's window), then go (the
-- panels stay up).
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0.1)
H.update({}) H.tick(0.01)
local function liveNPCModels() local n = 0 for _, mm in ipairs(models) do if not mm.destroyed and mm.set and mm.set[2] == 19785 then n = n + 1 end end return n end
assert(liveNPCModels() >= 1 and windows[1].title == "Elen", "still there just after")
H.tick(0.1)
assert(liveNPCModels() >= 1, "still there after 0.1 s")
H.tick(0.1)
assert(liveNPCModels() == 0 and windows[1].title == "NPC chat head" and windows[1].root.hidden == false, "gone after 0.15 s, panel still up")
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0.1)
assert(liveNPCModels() == 1 and windows[1].title == "Elen", "back when the NPC talks again")
-- The dialogue goes on in a box without the NPC (your line): the NPC's head goes at once.
H.update({ player = { { component = me, speaker = "Mage Lady" } } }, true) H.tick(0.01)
assert(liveNPCModels() == 0 and windows[1].title == "NPC chat head", "cleared at once when another box shows")
H.alwaysVisible = { npc = false, player = false }
H.update({}) H.tick()
assert(windows[1].root.hidden == true and windows[2].root.hidden == true, "off again: hidden")
-- The dialogue box gone (checked every frame): hidden after 0.15 s, without waiting for the server tick.
local boxUp = true
H.boxOnScreen = function() return boxUp end
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick(0.01)
assert(windows[1].root.hidden == false, "shown while the box is up")
boxUp = false
H.tick(0.1)
assert(windows[1].root.hidden == false, "still shown 0.1 s after the box went")
H.tick(0.1)
assert(windows[1].root.hidden == true, "hidden 0.15 s after the box went, before the next server tick")
H.boxOnScreen = nil
-- Turned on again with nobody talking: the panels come up empty, not with the last heads (the bug:
-- they stayed until the next dialogue).
H.alwaysVisible = { npc = true, player = true }
H.update({}) H.tick()
assert(windows[1].root.hidden == false and liveNPCModels() == 0 and windows[1].title == "NPC chat head",
    "up again, empty")
-- Closed with its X: reported (so that panel's "always show" setting goes off), the other left alone.
local closed = {}
H.onClosed = function(kind) closed[#closed + 1] = kind end
windows[1].options.onClose() windows[1].root.hidden = true -- (its X hides it)
assert(#closed == 1 and closed[1] == "npc", "the NPC panel's X reported: " .. tostring(closed[1]))
H.alwaysVisible = { npc = false, player = false }
H.update({}) H.tick()
H.enabled = false
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick()
assert(windows[1].root.hidden == true, "setting off: hidden")
-- "Hide title bars": no title bar, but a small close button still, in the top right corner (below the move
-- grip on its top edge), as clickable as ever.
Settings.values.hideTitleBars = true
-- (the move grip on its top edge: a layer)
ui.Layer = { new = function()
    return { hidden = false, SetPos = function() end, SetSize = function() end, Subscribe = function() end,
        MoveToFront = function() end, Destroy = function() end, cursorConfig = {},
        opConfig = { ClearOpCursors = function() end, SetOpCursor = function() end } }
end }
ui.Hook = ui.Hook or setmetatable({}, { __index = function(_, k) return k end })
H.enabled = true
H.update({ npc = { { component = elen, speaker = "Elen" } } }) H.tick()
H.rebuild() -- (as the setting does: the panels made again)
H.tick()
local bare = windows[#windows]
assert(bare.options.title == nil, "no title bar")
assert(bare.closeButton.hidden ~= true and bare.closeButton.clickthrough ~= true, "its close button still there")
assert(bare.closeButton.size[1] == 14 and bare.closeButton.size[2] == 14, "small")
assert(bare.closeButton.pos[1] == -20 and bare.closeButton.pos[2] == 8 and bare.closeButton.pos[3] == 1.0, "in the top right corner")
Settings.values.hideTitleBars = false
H.destroy()
assert(windows[1].destroyed and windows[2].destroyed)
print("ok")
