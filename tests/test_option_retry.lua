-- Matching waits until every option has a button (the box is still being laid out), then places.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {}, Hook = { ONMOUSEOVER = "over", ONMOUSELEAVE = "leave" },
  Pos = { new = function(p) return { x = p.x, y = p.y } end }, Size = { new = function(s) return { w = s.w, h = s.h } end } }
local function comp(t, parent)
  local c = { staticID = t.staticID or 0, type = t.type, content = t.content, interfaceID = t.interfaceID or 1188,
    categoryID = -1, dynamicID = -1, visibleGlobal = true, alpha = 1, clickthrough = true, parent = parent,
    position = { x = t.x, y = t.y }, size = { w = t.width, h = t.height }, hooks = {} }
  c.SetPos = function(self, x, y) self.position = { x = x, y = y } end
  c.SetSize = function(self, w, h) self.size = { w = w, h = h } end
  c.IterateDynamicComponents = function() end
  c.Subscribe = function() end
  c.Unsubscribe = function() end
  -- (as in game, == on two components can't be trusted: here it says any two are equal)
  return setmetatable(c, { __eq = function() return true end, __index = function(self, k)
    if k == "xyGlobal" then local p = self.parent and self.parent.xyGlobal or { x = 0, y = 0 }
      return { x = p.x + self.position.x, y = p.y + self.position.y } end
    if k == "x" then return self.position.x end
    if k == "y" then return self.position.y end
    if k == "height" then return self.size.h end
    if k == "width" then return self.size.w end
  end })
end
local screen = comp({ interfaceID = 1477, x = 0, y = 0, width = 1600, height = 900 }, nil)
local box = comp({ staticID = 0, type = 0, x = 300, y = 700, width = 500, height = 120 }, screen)
local statics = { [0] = box }
statics[8] = comp({ staticID = 8, type = 20, x = 0, y = 0, width = 300, height = 18 }, box)
statics[6] = comp({ staticID = 6, type = LABEL, content = "Yes", x = 10, y = 2, width = 280, height = 14 }, box)
-- "No" isn't laid out yet: its label sits below every button, and its button isn't shown. (A box's parts all exist
-- once it's loaded: only their layout comes later.)
statics[33] = comp({ staticID = 33, type = LABEL, content = "No", x = 10, y = 90, width = 280, height = 14 }, box)
statics[13] = comp({ staticID = 13, type = 20, x = 0, y = 20, width = 300, height = 18 }, box)
statics[13].visibleGlobal = false
id = { Component = { TOPLEVEL_V2__GAME_AREA = "game area" } }
function ui.Interfaces:GetComponent(i, s) if i == "game area" then return screen end return i == 1188 and statics[s] or nil end
require("tests/interface_names") -- (the game's interface ids by name)
-- (the interface's parts read through it, as the game's are)
function ui.Interfaces:GetInterface(i)
    return { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end }
end
local B = require("src/game/option_buttons")
B.enabled = true
local line = { options = { "Yes", "No" } }
B.begin(1188, line)
local window = { x = 1000, y = 200, width = 300, height = 400 }
local rects = { [1] = { x = 1020, y = 300, width = 40, height = 20 }, [2] = { x = 1020, y = 320, width = 40, height = 20 } }
B.showing(1188, false, "options")
B.cover(window) -- (as the reader does: the chat area under the window first)
assert(not B.placeAll(rects, window), "not yet: option 2 has no button")
assert(statics[8].position.y == 0, "no button moved")
-- The box finishes its layout.
statics[13].visibleGlobal = true
statics[33].position = { x = 10, y = 22 }
-- Looked for again the next frame.
assert(B.placeAll(rects, window), "placed once complete")
assert(statics[13].xyGlobal.y == 320 and statics[8].xyGlobal.y == 300)
B.finish()
print("ok")
