PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
id = { Component = { TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1 << 16, TOPLEVEL_V2__GAME_AREA = 2 << 16 }, Font = setmetatable({ NOTOSANS_16 = 116 }, { __index = function() return -1 end }), Interface = {}, VarPlayer = {}, Sprite = {} }
config = { Font = { FromID = function() return { baseline = 0 } end } }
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
local PrettyUI = {}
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
  function c:SetClipPlanes() end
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
Settings.load("x")
Settings.onChanged = function() end -- (main.lua's reactions)
Settings.values.dialogueMode = "reader" -- (the chat head panels are off with Native +, the default)
-- (the chat head panels shown only while someone talks, turned by the game's angle, until a test says otherwise)
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false
Settings.values.chatHeadsFollow = false
assert(Settings.values.chatHeadTransparency == 100, "fully transparent by default")
Settings.values.chatHeadTransparency = 0 -- (opaque panels, with their frames and texts, until tested below)
require("tests/interface_names") -- (the game's constants by name)
Player = { GetEntity = function() return { displayName = "" } end } -- (read as the reader state loads)
local H = require("src/ui/chat_heads")
require("src/ui/window_style").onTopLayer = function() return false end -- (as main.lua sets it)
-- (the box on screen each frame, as main.lua keeps it: BoxState)
local BoxState = require("src/game/box_state")
local function tick(dt, boxShown)
    BoxState.setOnScreen(boxShown and 1 or nil, dt)
    H.onFrame()
end
-- A box head as capture passes it on: plain values (the player's own head as -1).
local function head(c, speaker)
  return { modelType = c.modelType, modelID = c.modelType == 3 and -1 or c.modelID1, animationID = c.animID,
    viewDistance = c.viewDistance, orthographic = c.orthographic == true, speaker = speaker }
end
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
PrettyUI.Panel = require("tests/panel_stub")(PrettyUI, windows) -- (the chat head panels)
require("src/ui/reader_state").PrettyUI = PrettyUI -- (as Reader.init sets it)
-- Reading on the tick creates nothing; the frame after does.
H.headsChanged({ npc = { head({ modelType = 2, modelID1 = 1, animID = 1, viewDistance = 2150 }, "X") } })
assert(#windows == 0, "nothing built on the server tick")
tick(0, true)
assert(#windows == 1)
assert(#groups == 1 and #models == 1 and models[1].parent == groups[1], "one model, made straight in its group")
H.destroy() for i = #windows, 1, -1 do windows[i] = nil end models = {} groups = {}
-- The game's rotation is a list of three numbers (a sol container: get, size), not x, y and z.
local rot = setmetatable({}, { __index = { get = function(_, i) return ({ 0.1, 0.2, 0 })[i] end } })
local elen = { modelType = 2, modelID1 = 19785, modelID2 = -1, animID = 9848, rotation = rot, viewDistance = 2150, orthographic = false }
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
assert(#windows == 1 and windows[1].plain and windows[1].closeButton ~= nil,
    "NPC panel opens: a PrettyUI panel, with an X")
-- Its text (its name and how to move it) only while it holds no heads.
local npcLabel = windows[1].root.texts[1]
assert(npcLabel.content:find("NPC Chathead", 1, true) and npcLabel.content:find("Alt + drag to move", 1, true)
    and npcLabel.hidden == true, "a head shown: its text hidden")
local m = models[1]
assert(m.set[1] == 2 and m.set[2] == 19785 and m.set[3] == nil and m.animID == 9848 and m.orthographic == false, "copies the head and animation")
local cam = groups[1].camera
-- 160 x 180: narrower than tall, so fitted to its width (180/160 further back than the game's distance by size).
assert(math.abs(away(cam) - 2150 / 0.5 * 180 / 160) < 0.01, "the game's distance, fitted: " .. away(cam))
windows[1].content.width, windows[1].content.height = 320, 400
windows[1].dockBounds:RememberPosition() -- (PrettyUI's resize): the head follows it
assert(math.abs(away(cam) - 2150 / 0.5 * 400 / 320) < 0.01, "refitted as the panel grows: " .. away(cam))
windows[1].content.width = 80
windows[1].dockBounds:RememberPosition()
assert(math.abs(away(cam) - 2150 / 0.5 * 400 / 80) < 0.01, "further as it narrows: " .. away(cam))
windows[1].content.width, windows[1].content.height = 160, 180
assert(windows[1].nativeTransparency ~= true, "its own transparency, not the game's setting")
-- Opaque, it takes clicks (a see-through one lets them through to the game: tested below).
assert(windows[1].root.clickthrough == false and windows[1].dock.background.clickthrough == false
    and windows[1].dock.container.clickthrough == false, "opaque: clicks taken")
assert(windows[1].closeButton.clickthrough == false, "its X still takes them")
elen.animID = 9847
local made = #models
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
assert(m.animID == 9847, "follows the animation")
assert(#models == made and live(m), "the same model kept (no rebuild for an animation)")
local me = { modelType = 3, modelID1 = 8, modelID2 = 0, animID = 37930, orthographic = true, viewDistance = 2150 }
H.headsChanged({ player = { head(me, "Mage Lady") } }) tick(0, true)
assert(windows[1].root.hidden == true, "NPC panel hides when the NPC stops talking")
assert(#windows == 2 and models[2].set[2] == -1 and models[2].orthographic == true, "your panel: the local player's head, orthographic")
H.headsChanged({}) tick(0, true)
assert(windows[2].root.hidden == true, "nobody talking: both hidden")
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
assert(windows[1].root.hidden == false and #windows == 2, "reused when the NPC talks again")
-- Two NPC heads at once (CHAT_V2_PAIR), which capture splits one per side: one in each panel.
local other = { modelType = 2, modelID1 = 200, animID = 5, viewDistance = 2150 }
H.headsChanged({ npc = { head(elen, "Snotgut") }, player = { head(other, "Scrambles") } }) tick(0, true)
local npcModels = 0
for _, mm in ipairs(models) do if live(mm) and mm.set and mm.set[1] == 2 then npcModels = npcModels + 1 end end
assert(npcModels == 2, "both heads")
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
-- Always visible: up with nobody talking, keeping the last heads; closed panels back when that side talks.
-- A second NPC in the player's panel keeps its own id (only a player head becomes the local player).
H.headsChanged({ player = { head(other, "Scrambles") } }) tick(0, true)
local found = false
for _, mm in ipairs(models) do if live(mm) and mm.set and mm.set[1] == 2 and mm.set[2] == 200 then found = true end end
assert(found, "Scrambles' head in the player's panel, not replaced by yours")
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = true, true
H.headsChanged({}) tick(0, true)
assert(windows[1].root.hidden == false and windows[2].root.hidden == false, "both up with nobody talking")
windows[1].closeButton.hooks.ONCLICK() -- closed with its X
Settings.values.chatHeadsAlwaysNpc = true -- (the X turned it off: back on, to see the panel stay closed)
H.headsChanged({}) tick(0, true)
assert(windows[1].root.hidden == true, "stays closed while nobody talks")
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
assert(windows[1].root.hidden == false, "back when the NPC talks again")
-- After the talking stops the heads stay while the box does and a moment more (as the current dialogue's
-- window), then go (the panels stay up).
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0.1, true)
local function liveNPCModels() local n = 0 for _, mm in ipairs(models) do if live(mm) and mm.set and mm.set[2] == 19785 then n = n + 1 end end return n end
assert(liveNPCModels() >= 1, "still there just after")
tick(0.5, true)
assert(liveNPCModels() >= 1, "still there while the box is up")
tick(0.1, false)
assert(liveNPCModels() >= 1, "still there 0.1 s after the box went")
tick(0.1, false)
assert(liveNPCModels() == 0 and windows[1].root.hidden == false, "gone 0.15 s after the box went, panel still up")
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0.1, true)
assert(liveNPCModels() == 1, "back when the NPC talks again")
-- The dialogue goes on in a box without the NPC (your line): the NPC's head goes at once.
H.headsChanged({ player = { head(me, "Mage Lady") } }) tick(0.01, true)
assert(liveNPCModels() == 0, "cleared at once when another box shows")
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false
H.headsChanged({}) tick(0, true)
assert(windows[1].root.hidden == true and windows[2].root.hidden == true, "off again: hidden")
-- The dialogue box gone (checked every frame): hidden after 0.15 s, without waiting for the server tick.
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0.01, true)
assert(windows[1].root.hidden == false, "shown while the box is up")
tick(0.1, false)
assert(windows[1].root.hidden == false, "still shown 0.1 s after the box went")
tick(0.1, false)
assert(windows[1].root.hidden == true, "hidden 0.15 s after the box went, before the next server tick")
-- Turned on again with nobody talking: the panels come up empty, not with the last heads (the bug:
-- they stayed until the next dialogue).
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = true, true
H.headsChanged({}) tick(0, true)
assert(windows[1].root.hidden == false and liveNPCModels() == 0, "up again, empty")
assert(npcLabel.hidden == false and windows[2].root.texts[1].content:find("Your Chathead", 1, true)
    and windows[2].root.texts[1].hidden == false, "empty: each shows its text")
-- Closed with its X: that panel's "always show" setting goes off, the other's is left alone.
windows[1].closeButton.hooks.ONCLICK() -- (its X)
assert(Settings.values.chatHeadsAlwaysNpc == false and Settings.values.chatHeadsAlwaysPlayer == true,
    "the NPC panel's setting off")
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false
H.headsChanged({}) tick(0, true)
Settings.values.chatHeadPanels = false
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
assert(windows[1].root.hidden == true, "setting off: hidden")
H.destroy()
assert(windows[1].destroyed and windows[2].destroyed)
-- The transparency slider (not the game's setting): followed on the next frame. Part way, its background fades
-- (its frame and X stay); at 100%, its frame and X are hidden, only the heads show, and it can't be moved or
-- resized meanwhile (locked, not following the game's lock setting), unless it's always shown. Back at 0.
Settings.values.chatHeadPanels = true
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false H.settingsChanged()
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
local plain = windows[#windows]
assert(plain.nativeTransparency ~= true and plain.dock.background.alpha == 1, "not the game's transparency")
assert(not plain.dock.background.clickthrough and not plain.root.clickthrough, "opaque: takes clicks")
Settings.values.chatHeadTransparency = 40 H.settingsChanged() -- (as main.lua's syncModules does on a setting change)
tick(0, true)
assert(math.abs(plain.dock.background.alpha - 0.6) < 1e-9 and not plain.dock.background.hidden
    and not plain.closeButton.hidden and not plain.locked, "40%: the background fades, the frame and X stay")
assert(plain.dock.background.clickthrough and plain.root.clickthrough, "see-through: clicks pass to the game")
Settings.values.chatHeadTransparency = 100 H.settingsChanged() -- (as main.lua's syncModules does on a setting change)
tick(0, true)
assert(plain.dock.background.hidden and plain.dock.topLeft.hidden and plain.closeButton.hidden
    and plain.locked and not plain.respectLock, "transparent: frame and X hidden, locked")
assert(plain.root.texts[1].hidden == true, "transparent: no text either")
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = true, false H.settingsChanged()
tick(0, true)
assert(not plain.dock.top.hidden and not plain.closeButton.hidden and not plain.locked
    and plain.dock.background.alpha == 0, "always shown: frame and X kept at 100%, no background")
H.headsChanged({}) tick(0, true) tick(0.2, false) tick(0, false) -- (the box gone: the heads go)
assert(plain.root.hidden == false and plain.root.texts[1].hidden == false, "always shown, empty: its text shows")
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false H.settingsChanged()
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
assert(not plain.destroyed and plain.content.clickthrough == true, "the same panel, still click-through")
Settings.values.chatHeadTransparency = 0 H.settingsChanged() -- (as main.lua's syncModules does on a setting change)
tick(0, true)
assert(not plain.dock.background.hidden and not plain.closeButton.hidden and not plain.locked
    and plain.respectLock and plain.dock.background.alpha == 1, "0%: back, following the game's lock again")
assert(not plain.dock.background.clickthrough, "0%: takes clicks again")
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false H.settingsChanged()
H.destroy()
-- A cutscene: a panel stays only while its side talks in a dialogue box; one kept up with nobody talking ("always
-- show") is hidden till it ends, then shown again.
Settings.values.chatHeadPanels = true
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false H.settingsChanged()
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
local npcPanel = windows[#windows]
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, true -- (made one at a time, so each is known)
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0, true)
local playerPanel = windows[#windows]
assert(playerPanel ~= npcPanel, "the player's panel made")
assert(npcPanel.root.hidden == false and playerPanel.root.hidden == false, "both up before the cutscene")
require("src/game/cutscene").playing = true H.cutsceneChanged() -- (as main.lua passes Cutscene.onChanged on)
tick(0, true)
assert(npcPanel.root.hidden == false, "the NPC talking in a dialogue box: stays")
assert(playerPanel.root.hidden == true, "kept up with nobody talking: hidden for the cutscene")
H.headsChanged({}) tick(0, false) tick(0.2, false) tick(0, false) -- (the box gone)
assert(npcPanel.root.hidden == true, "nobody talking any more: hidden too")
require("src/game/cutscene").playing = false H.cutsceneChanged()
tick(0, false)
assert(playerPanel.root.hidden == false, "the cutscene over: the one kept up back")
assert(npcPanel.root.hidden == true, "the other stays down: nobody talking, and not kept up")
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = false, false H.settingsChanged()
H.destroy()
-- A panel that can't be made (always shown, the box then gone): tried only when the heads change (as they come
-- and as the box goes), not every frame.
Settings.values.chatHeadPanels = true
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsAlwaysPlayer = true, false H.settingsChanged()
local makePanel = PrettyUI.Panel.new
PrettyUI.Panel.new = function() error("no panel") end
local printedLines = 0
local realPrint = print
print = function() printedLines = printedLines + 1 end
H.headsChanged({ npc = { head(elen, "Elen") } }) tick(0.01, true)
for _ = 1, 10 do tick(0.1, false) end
print = realPrint
PrettyUI.Panel.new = makePanel
assert(printedLines == 2, "reported twice: " .. printedLines)
print("ok")
