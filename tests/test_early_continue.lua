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
-- The next box's continue button is laid out as soon as the box is on screen, before its text is read.
ui.Hook = { ONMOUSEOVER = "over", ONMOUSELEAVE = "leave", ONSCROLLWHEEL = "wheel" }
id = { Component = { TOPLEVEL_V2__GAME_AREA = "game area" } }
local screen = comp({ interfaceID = 1477, x = 0, y = 0, width = 1600, height = 900 }, nil)
local chatArea = comp({ interfaceID = 137, staticID = 3, x = 100, y = 700, width = 500, height = 200 }, screen)
-- Two speech boxes in the chat area: 1191 (the player's) then 1184 (the NPC's), each with its button 15.
local boxes = {}
for _, i in ipairs({ 1191, 1184 }) do
  local b = {}
  b[0] = comp({ interfaceID = i, staticID = 0, type = 0, x = 0, y = 0, width = 500, height = 200 }, chatArea)
  b[15] = comp({ interfaceID = i, staticID = 15, type = 20, x = 213, y = 110, width = 80, height = 20 }, b[0])
  boxes[i] = b
end
function ui.Interfaces:GetComponent(i, s)
  if i == "game area" then return screen end
  if i == 137 and s == 3 then return chatArea end
  return boxes[i] and boxes[i][s] or nil
end
require("tests/interface_names") -- (the game's interface ids by name)
-- (the interface's parts read through it, as the game's are)
function ui.Interfaces:GetInterface(i)
    return { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end }
end
local B = require("src/game/option_buttons")
B.setContinuePart(1191, 15) B.setContinuePart(1184, 15) -- (as capture tells it)
local continueBox = require("tests/locals")(B, "continueBox")
B.enabled = true
local window = { x = 1200, y = 300, width = 280, height = 500 }
local panel = { x = 1210, y = 330, width = 260, height = 300 }
-- The player's box, read.
require("src/game/box_state").update(1191, 0) B.seen()
B.showing(1191, true, "Me\nHello there.")
B.cover(window)
assert(B.placeContinue(panel, window) and boxes[1191][15].xyGlobal.x == 1210, "1191's button under the panel")
-- Continued: the NPC's box comes up; capture hasn't read it yet (still says 1191).
require("src/game/box_state").update(1184, 0) B.seen()
B.cover(window)
assert(continueBox() == 1184, "the new box, unread")
assert(B.placeContinue(panel, window), "laid out at once")
assert(boxes[1184][15].xyGlobal.x == 1210 and boxes[1184][15].height == 300, "1184's button under the panel before its text is read")
-- Read: the same box, now with its text; still under the panel.
B.showing(1184, true, "Bob\nDo you still have it?")
assert(B.placeContinue(panel, window) and boxes[1184][15].xyGlobal.x == 1210, "still there once read")
-- Seen again as the same box: nothing unread.
require("src/game/box_state").update(1184, 0) B.seen()
assert(continueBox() == 1184, "the read box")
-- A box with no continue button come up (an overlay, OBJBOX_OVERLAY_V2): waits for capture as before.
require("src/game/box_state").update(1190, 0) B.seen()
assert(continueBox() == 1184, "no button: the read one stays")
-- No box: nothing.
B.showing(nil)
require("src/game/box_state").update(nil, 0) B.seen()
assert(continueBox() == nil and not B.placeContinue(panel, window), "no box")
B.finish(true)
print("ok")
