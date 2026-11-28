-- Mock: screen layer > chat area (interface 137) > options box 1188: container 1188/2 > per option a
-- button (8, 13, 18) holding four artwork components, plus the labels (6, 33, 35) in the container.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL, LAYER = 20 }, Interfaces = {},
  Pos = { new = function(p) return { x = p.x, y = p.y } end }, Size = { new = function(s) return { w = s.w, h = s.h } end } }

local function comp(t, parent)
  local c = { staticID = t.staticID or 0, type = t.type, content = t.content, interfaceID = t.interfaceID or 1188,
    categoryID = -1, dynamicID = -1, visibleGlobal = true, alpha = 1, clickthrough = true, parent = parent,
    position = { x = t.x, y = t.y }, size = { w = t.width, h = t.height } }
  c.SetPos = function(self, x, y) self.position = { x = x, y = y } end
  c.SetSize = function(self, w, h) self.size = { w = w, h = h } end
  c.IterateDynamicComponents = function() end
  c.hooks = {}
  c.Subscribe = function(self, hook, name, fn) self.hooks[hook .. name] = fn end
  c.Unsubscribe = function(self, hook, name) self.hooks[hook .. name] = nil end
  -- (as in game, == on two components can't be trusted: here it says any two are equal)
  return setmetatable(c, { __eq = function() return true end, __index = function(self, k)
    if k == "x" then return self.position.x end
    if k == "y" then return self.position.y end
    if k == "xyGlobal" then
      local p = self.parent and self.parent.xyGlobal or { x = 0, y = 0 }
      return { x = p.x + self.position.x, y = p.y + self.position.y }
    end
    if k == "height" then return self.size.h end
    if k == "width" then return self.size.w end
  end })
end

local screen = comp({ interfaceID = 1477, x = 0, y = 0, width = 1600, height = 900 }, nil)
local chatArea = comp({ interfaceID = 137, staticID = 3, x = 100, y = 700, width = 500, height = 200 }, screen)
ui.Hook = { ONMOUSEOVER = "over", ONMOUSELEAVE = "leave", ONSCROLLWHEEL = "wheel", ONCLICK = "click",
  ONRELEASE = "release" }
id = { VarPlayer = {}, Component = { TOPLEVEL_V2__GAME_AREA = "game area" } }
local screen = comp({ interfaceID = 1477, x = 0, y = 0, width = 1600, height = 900 }, nil)
local chatArea = comp({ interfaceID = 137, staticID = 3, x = 100, y = 700, width = 500, height = 200 }, screen)
-- Speech box 1184: root 0 > text 10, its continue button 15 (CLICK_CONTINUE, holding a text 16).
local statics = {}
statics[0] = comp({ interfaceID = 1184, staticID = 0, type = 0, x = 0, y = 0, width = 500, height = 200 }, chatArea)
statics[10] = comp({ interfaceID = 1184, staticID = 10, type = LABEL, content = "Hello there.", x = 20, y = 40, width = 400, height = 40 }, statics[0])
statics[15] = comp({ interfaceID = 1184, staticID = 15, type = 20, x = 150, y = 170, width = 200, height = 20 }, statics[0])
statics[16] = comp({ interfaceID = 1184, staticID = 16, type = LABEL, content = "Click here to continue", x = 0, y = 2, width = 200, height = 16 }, statics[15])
function ui.Interfaces:GetInterface(i) return { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } end -- (every box still loaded when put back)
function ui.Interfaces:GetComponent(i, s)
  if i == "game area" then return screen end
  if i == 137 and s == 3 then return chatArea end
  return i == 1184 and statics[s] or nil
end
require("tests/interface_names") -- (the game's interface ids by name)
local B = require("src/game/option_buttons")
require("tests/callback_stubs")()
require("src/data/settings").values.dialogueMode = "reader"
local wheel = function() end
B.onWheel = wheel
local window = { x = 1200, y = 300, width = 280, height = 500 }
local panel = { x = 1210, y = 330, width = 260, height = 300 }
local function rectOf(c) local g = c.xyGlobal return g.x, g.y, c.width, c.height end
require("src/game/box_state").setRead(1184, true, "Bob\nHello there.")
B.cover(window)
assert(B.placeContinue(panel, window), "placed")
local x, y, w, h = rectOf(statics[15])
assert(x == 1210 and y == 330 and w == 260 and h == 300, "continue button spans the panel " .. x .. "," .. y .. " " .. w .. "x" .. h)
-- The wheel handler is read when the wheel turns (the reader sets it every frame, maybe after the hook).
local wheeled = nil
B.onWheel = function(...) wheeled = select("#", ...) return false end
assert(statics[15].hooks["wheelread_later_option_wheel"]("event") == false and wheeled == 1, "wheel scrolls the reader")
B.onWheel = nil
assert(statics[15].hooks["wheelread_later_option_wheel"]("event") == true, "no reader handler: left to the game")
B.onWheel = wheel
-- The mouse over it: told as the continue button's hover (lit in Native +), never as an option's.
local hoveredTarget, continueOver = nil, nil
B.onHover = function(target, over) hoveredTarget, continueOver = target, over end
statics[15].hooks["overread_later_option_hover"]()
assert(hoveredTarget == "continue" and continueOver == true, "its hover told as the continue button's")
statics[15].hooks["leaveread_later_option_hover"]()
assert(continueOver == false, "and the mouse leaving it")
B.onHover = function() end
assert(chatArea.xyGlobal.x == 1200 and chatArea.alpha == 0, "box under the reader")
-- Scrolled: the panel's part in view changes; the button follows.
assert(B.placeContinue({ x = 1210, y = 300, width = 260, height = 120 }, window))
assert(statics[15].xyGlobal.y == 300 and statics[15].height == 120, "follows the panel")
-- Pressed and held until the next line comes: its button is unhooked then, and told let go (Native + would otherwise
-- show its continue button pressed on the next box).
local continuePressed = nil
B.onPress = function(target, down) assert(target == "continue") continuePressed = down end
statics[15].hooks["clickread_later_option_hover"]()
assert(continuePressed == true, "pressed")
-- The next line: the button looked for again, placed again.
require("src/game/box_state").setRead(1184, true, "Bob\nGoodbye.")
assert(B.placeContinue(panel, window) and statics[15].height == 300)
assert(continuePressed == false, "the next line: told let go")
B.onPress = function() end
-- No panel in view: back in the box (the box itself stays under the reader).
B.placeContinue(nil)
assert(statics[15].position.x == 150 and statics[15].width == 200 and statics[15].hooks["wheelread_later_option_wheel"] == nil, "back")
assert(chatArea.xyGlobal.x == 1200, "box still under the reader")
-- An options box: no continue button laid out.
require("src/game/box_state").setRead(1184, false, "x")
assert(not B.placeContinue(panel, window) and statics[15].position.x == 150, "options: not laid out")
-- Setting off.
require("src/game/box_state").setRead(1184, true, "y")
assert(B.placeContinue(panel, window))
require("src/data/settings").values.dialogueMode = "native"
assert(not B.placeContinue(panel, window) and statics[15].position.x == 150, "off: back")
B.cover(window)
assert(chatArea.position.x == 100 and chatArea.alpha == 1, "off: box back")
B.finish(true)
assert(chatArea.position.x == 100, "shutdown: back")
print("ok")
-- A message box (MESBOX 1186): its button 8 (CLICK_CONTINUE) inside container 2.
local mes = {}
mes[0] = comp({ interfaceID = 1186, staticID = 0, type = 20, x = 0, y = 0, width = 500, height = 200 }, chatArea)
mes[2] = comp({ interfaceID = 1186, staticID = 2, type = 20, x = 8, y = 8, width = 490, height = 190 }, mes[0])
mes[8] = comp({ interfaceID = 1186, staticID = 8, type = 20, x = 200, y = 160, width = 80, height = 20 }, mes[2])
local oldGet = ui.Interfaces.GetComponent
function ui.Interfaces:GetComponent(i, s)
  if i == 1186 then return mes[s] end
  return oldGet(self, i, s)
end
require("src/data/settings").values.dialogueMode = "reader"
require("src/game/box_state").setRead(1186, true, "mes")
B.cover(window)
assert(B.placeContinue(panel, window), "laid out")
assert(mes[8].xyGlobal.x == 1210 and mes[8].height == 300, "its button spans the panel")
B.finish(true)
print("ok message box")
-- The same box (same text) opened again: new components; the new button is laid out, not the old one.
require("src/data/settings").values.dialogueMode = "reader"
require("src/game/box_state").setRead(1186, true, "same") B.cover(window)
assert(B.placeContinue(panel, window) and mes[8].xyGlobal.x == 1210)
require("src/game/box_state").setRead(nil, false) B.cover(window) B.placeContinue(nil)
local old = mes[8]
mes[8] = comp({ interfaceID = 1186, staticID = 8, type = 20, x = 200, y = 160, width = 80, height = 20 }, mes[2])
require("src/game/box_state").setRead(1186, true, "same") B.cover(window)
assert(B.placeContinue(panel, window) and mes[8].xyGlobal.x == 1210, "the new button")
B.finish(true)
print("ok reopen")
-- Placing fails once (everything goes back): the continue box's button is still known, and placed next time.
require("src/data/settings").values.dialogueMode = "reader"
require("src/game/box_state").setRead(1186, true, "retry") B.cover(window)
local setPos = mes[8].SetPos
mes[8].SetPos = function() mes[8].SetPos = setPos error("the game said no") end
assert(not B.placeContinue(panel, window) and mes[8].position.x == 200, "failed: back")
assert(B.placeContinue(panel, window) and mes[8].xyGlobal.x == 1210, "placed on the next try")
B.finish(true)
print("ok retry")
-- A box whose button isn't there yet (OBJBOX_V2 1189 here): looked for again each frame until it shows.
require("src/data/settings").values.dialogueMode = "reader"
local reads = 0
local lookup = ui.Interfaces.GetComponent
local objButton = nil
function ui.Interfaces:GetComponent(i, s)
  if i == 1189 or i == 1190 then
    reads = reads + 1
    return i == 1189 and s == 20 and objButton or nil
  end
  return lookup(self, i, s)
end
require("src/game/box_state").setRead(1189, true, "none")
for _ = 1, 5 do assert(not B.placeContinue(panel, window)) end
assert(reads == 5, "looked for each frame: " .. reads)
objButton = comp({ interfaceID = 1189, staticID = 20, type = 20, x = 200, y = 160, width = 80, height = 20 }, chatArea)
require("src/game/box_state").setRead(1189, true, "none") B.cover(window) -- (its chat area found now: the box laid under the reader)
assert(B.placeContinue(panel, window) and objButton.xyGlobal.x == 1210, "placed once it shows")
B.finish(true)
print("ok tries")
-- An overlay over a full-screen scene (OBJBOX_OVERLAY_V2 1190): no continue button to look for.
require("src/data/settings").values.dialogueMode = "reader"
reads = 0
require("src/game/box_state").setRead(1190, true, "overlay")
assert(not B.placeContinue(panel, window) and reads == 0, "an overlay isn't looked in")
B.finish(true)
print("ok overlay")
-- The box gone: still one to continue while it's kept up a moment (0.15 s, as the windows), so our continue
-- buttons hide with it.
local BoxState = require("src/game/box_state")
BoxState.setOnScreen(1184, 0.016)
require("src/game/box_state").setRead(1184, true, "last line")
BoxState.setOnScreen(nil, 0.016)
require("src/game/box_state").setRead(nil, false)
assert(require("src/game/box_state").continueShowing(), "kept just after the box went")
BoxState.setOnScreen(nil, 0.2)
assert(not require("src/game/box_state").continueShowing(), "gone with the box")
BoxState.setOnScreen(1184, 0.016)
require("src/game/box_state").setRead(1184, false, "options")
BoxState.setOnScreen(nil, 0.016)
require("src/game/box_state").setRead(nil, false)
assert(not require("src/game/box_state").continueShowing(), "a box that wasn't waiting to be continued: not kept")
print("ok gone")
