-- Mock: screen layer > chat area (interface 137) > options box 1188: container 1188/2 > per option a
-- button (8, 13, 18) holding four artwork components, plus the labels (6, 33, 35) in the container.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {},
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
  return setmetatable(c, { __index = function(self, k)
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
ui.Hook = { ONMOUSEOVER = "over", ONMOUSELEAVE = "leave", ONSCROLLWHEEL = "wheel" }
id = { Component = { TOPLEVEL_V2__GAME_AREA = "game area" } }
local screen = comp({ interfaceID = 1477, x = 0, y = 0, width = 1600, height = 900 }, nil)
local chatArea = comp({ interfaceID = 137, staticID = 3, x = 100, y = 700, width = 500, height = 200 }, screen)
-- Speech box 1184: root 0 > text 10, continue button 14 (holding its text 15).
local statics = {}
statics[0] = comp({ interfaceID = 1184, staticID = 0, type = 0, x = 0, y = 0, width = 500, height = 200 }, chatArea)
statics[10] = comp({ interfaceID = 1184, staticID = 10, type = LABEL, content = "Hello there.", x = 20, y = 40, width = 400, height = 40 }, statics[0])
statics[14] = comp({ interfaceID = 1184, staticID = 14, type = 20, x = 150, y = 170, width = 200, height = 20 }, statics[0])
statics[16] = comp({ interfaceID = 1184, staticID = 16, type = LABEL, content = "Click here to continue", x = 0, y = 2, width = 200, height = 16 }, statics[14])
function ui.Interfaces:GetComponent(i, s)
  if i == "game area" then return screen end
  if i == 137 and s == 3 then return chatArea end
  return i == 1184 and statics[s] or nil
end
require("tests/interface_names") -- (the game's interface ids by name)
local B = require("src/game/option_buttons")
B.enabled = true
local wheel = function() end
B.onWheel = wheel
local window = { x = 1200, y = 300, width = 280, height = 500 }
local panel = { x = 1210, y = 330, width = 260, height = 300 }
local function rectOf(c) local g = c.xyGlobal return g.x, g.y, c.width, c.height end
B.showing(1184, true, "Bob\nHello there.")
B.cover(window)
assert(B.placeContinue(panel, window), "placed")
local x, y, w, h = rectOf(statics[14])
assert(x == 1210 and y == 330 and w == 260 and h == 300, "continue button spans the panel " .. x .. "," .. y .. " " .. w .. "x" .. h)
assert(statics[16].width == 260 and statics[16].height == 300, "its text fits it")
-- The wheel handler is read when the wheel turns (the reader sets it every frame, maybe after the hook).
local wheeled = nil
B.onWheel = function(...) wheeled = select("#", ...) return false end
assert(statics[14].hooks["wheelread_later_option_wheel"]("event") == false and wheeled == 1, "wheel scrolls the reader")
B.onWheel = nil
assert(statics[14].hooks["wheelread_later_option_wheel"]("event") == true, "no reader handler: left to the game")
B.onWheel = wheel
assert(statics[14].hooks["overread_later_option_hover"] == nil, "no option hover")
assert(B.indexOf(statics[14]) == nil, "never taken for an option")
assert(chatArea.xyGlobal.x == 1200 and chatArea.alpha == 0, "box under the reader")
-- Scrolled: the panel's part in view changes; the button follows.
assert(B.placeContinue({ x = 1210, y = 300, width = 260, height = 120 }, window))
assert(statics[14].xyGlobal.y == 300 and statics[14].height == 120, "follows the panel")
-- The next line: the button looked for again, placed again.
B.showing(1184, true, "Bob\nGoodbye.")
assert(B.placeContinue(panel, window) and statics[14].height == 300)
-- No panel in view: back in the box (the box itself stays under the reader).
B.placeContinue(nil)
assert(statics[14].position.x == 150 and statics[14].width == 200 and statics[14].hooks["wheelread_later_option_wheel"] == nil, "back")
assert(chatArea.xyGlobal.x == 1200, "box still under the reader")
-- An options box: no continue button laid out.
B.showing(1184, false, "x")
assert(not B.placeContinue(panel, window) and statics[14].position.x == 150, "options: not laid out")
-- Setting off.
B.showing(1184, true, "y")
assert(B.placeContinue(panel, window))
B.enabled = false
assert(not B.placeContinue(panel, window) and statics[14].position.x == 150, "off: back")
B.cover(window)
assert(chatArea.position.x == 100 and chatArea.alpha == 1, "off: box back")
-- Found by its op when it has one.
B.enabled = true
statics[14].opConfig = nil
statics[12] = comp({ interfaceID = 1184, staticID = 12, type = 20, x = 0, y = 150, width = 500, height = 40 }, statics[0])
statics[12].opConfig = { numOpNames = 1, GetOpName = function() return "Continue" end }
B.showing(1184, true, "z")
assert(B.placeContinue(panel, window) and statics[12].xyGlobal.x == 1210 and statics[14].position.x == 150, "by its op")
B.finish(true)
assert(statics[12].position.y == 150 and chatArea.position.x == 100, "shutdown: back")
print("ok")
-- The real speech box: its continue button 1184/15 has no text or ops.
B.enabled = true
statics[12], statics[15] = nil, nil
statics[14].content = nil
statics[15] = comp({ interfaceID = 1184, staticID = 15, type = 20, x = 213, y = 110, width = 80, height = 20 }, statics[0])
B.showing(1184, true, "known")
assert(B.placeContinue(panel, window) and statics[15].xyGlobal.x == 1210 and statics[15].height == 300, "known button")
B.finish(true)
print("ok known")
-- A box laid out like the known ones (MESBOX 1186 here): group 16 holding 17-19, plain 20 beside it.
local mes = {}
mes[0] = comp({ interfaceID = 1186, staticID = 0, type = 20, x = 0, y = 0, width = 500, height = 200 }, chatArea)
mes[2] = comp({ interfaceID = 1186, staticID = 2, type = 20, x = 8, y = 8, width = 490, height = 190 }, mes[0])
mes[16] = comp({ interfaceID = 1186, staticID = 16, type = 20, x = 200, y = 160, width = 80, height = 20 }, mes[2])
for k = 17, 19 do mes[k] = comp({ interfaceID = 1186, staticID = k, type = 20, x = 0, y = 0, width = 80, height = 20 }, mes[16]) end
mes[20] = comp({ interfaceID = 1186, staticID = 20, type = 20, x = 200, y = 160, width = 80, height = 20 }, mes[2])
mes[21] = comp({ interfaceID = 1186, staticID = 21, type = 20, x = 0, y = 0, width = 300, height = 20 }, mes[2]) -- other size
local oldGet = ui.Interfaces.GetComponent
function ui.Interfaces:GetComponent(i, s)
  if i == 1186 then return mes[s] end
  return oldGet(self, i, s)
end
B.enabled = true
B.showing(1186, true, "mes")
B.cover(window)
assert(B.placeContinue(panel, window), "laid out")
assert(mes[20].xyGlobal.x == 1210 and mes[20].height == 300 and mes[16].position.x == 200, "the plain layer, not the group")
B.finish(true)
print("ok layout")
-- The same box (same text) opened again: new components; the new button is laid out, not the old one.
B.enabled = true
B.showing(1186, true, "same") B.cover(window)
assert(B.placeContinue(panel, window) and mes[20].xyGlobal.x == 1210)
B.showing(nil) B.cover(window) B.placeContinue(nil)
local old = mes[20]
mes[20] = comp({ interfaceID = 1186, staticID = 20, type = 20, x = 200, y = 160, width = 80, height = 20 }, mes[2])
B.showing(1186, true, "same") B.cover(window)
assert(B.placeContinue(panel, window) and mes[20].xyGlobal.x == 1210, "the new button")
B.finish(true)
print("ok reopen")
-- Placing fails once (everything goes back): the continue box's button is still known, and placed next time.
B.enabled = true
B.showing(1186, true, "retry") B.cover(window)
local setPos = mes[20].SetPos
mes[20].SetPos = function() mes[20].SetPos = setPos error("the game said no") end
assert(not B.placeContinue(panel, window) and mes[20].position.x == 200, "failed: back")
assert(B.placeContinue(panel, window) and mes[20].xyGlobal.x == 1210, "placed on the next try")
B.finish(true)
print("ok retry")
-- A box whose button isn't found: looked for once per capture poll, then given up on.
B.enabled = true
local reads = 0
local lookup = ui.Interfaces.GetComponent
function ui.Interfaces:GetComponent(i, s)
  if i == 1190 then reads = reads + 1 return nil end
  return lookup(self, i, s)
end
B.showing(1190, true, "none")
assert(not B.placeContinue(panel, window))
local once = reads
assert(once > 0 and not B.placeContinue(panel, window) and reads == once, "not again before capture's next poll")
for _ = 1, 40 do B.showing(1190, true, "none") B.placeContinue(panel, window) end
assert(reads == once * 33, "given up after 33 polls: " .. reads / once)
B.finish(true)
print("ok tries")
