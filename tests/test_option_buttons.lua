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

local screen = comp({ interfaceID = 1477, x = 0, y = 0, width = 1600, height = 900 }, nil)
local chatArea = comp({ interfaceID = 137, staticID = 3, x = 100, y = 700, width = 500, height = 200 }, screen)
local box = comp({ staticID = 0, type = 0, x = 0, y = 0, width = 500, height = 200 }, chatArea)
local container = comp({ staticID = 2, type = 0, x = 10, y = 20, width = 480, height = 160 }, box)
local statics = { [0] = box, [2] = container }
local options = { "Who was Dragith Nurn?", "What's a blood pact?", "Bye" }
local labelIDs = { 6, 33, 35 }
for i, text in ipairs(options) do
  local b = 8 + (i - 1) * 5
  local y = (i - 1) * 20
  statics[b] = comp({ staticID = b, type = 20, x = 0, y = y, width = 300, height = 18 }, container)
  for k = 1, 4 do statics[b + k] = comp({ staticID = b + k, type = 20, x = 0, y = 0, width = 300, height = 18 }, statics[b]) end
  statics[labelIDs[i]] = comp({ staticID = labelIDs[i], type = LABEL, content = text, x = 10, y = y + 2, width = 280, height = 14 }, container)
end
id = { VarPlayer = {}, Component = { TOPLEVEL_V2__GAME_AREA = "game area" } }
ui.Hook = { ONMOUSEOVER = "over", ONMOUSELEAVE = "leave", ONSCROLLWHEEL = "wheel", ONCLICK = "click", ONRELEASE = "release" }
function ui.Interfaces:GetInterface(i) return { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } end -- (every box still loaded when put back)
function ui.Interfaces:GetComponent(i, s)
  if i == "game area" then return screen end
  if i == 137 and s == 3 then return chatArea end
  return i == 1188 and statics[s] or nil
end

require("tests/interface_names") -- (the game's interface ids by name)
-- (the box names its option buttons 8, 13, 18, ..., as CHOICE_V2 does in game)
local BUTTON_IDS = { 8, 13, 18, 23, 28 }
local TEXT_IDS = { 6, 33, 35 }
local B = require("src/game/option_buttons")
require("tests/callback_stubs")()
require("src/data/settings").values.dialogueMode = "reader"
local line = { options = options }
require("src/game/dialogue_boxes").byInterface[1188].optionIDs, require("src/game/dialogue_boxes").byInterface[1188].buttonIDs = TEXT_IDS, BUTTON_IDS B.begin(1188, line)
require("src/game/box_state").setRead(1188, false, "options")
assert(B.isOpenAndReplacing(line) and B.isPickable(line), "live at once: no fixed wait")
-- (as the reader does: the chat area laid under the window first, then the buttons in it)
local function place(r, w) B.cover(w) return B.placeAll(r, w) end

-- The reader window, and option text rects inside it (2nd option wraps: two lines tall).
local window = { x = 1200, y = 300, width = 280, height = 500 }
local rects = {
  [1] = { x = 1224, y = 400, width = 150, height = 24 },
  [2] = { x = 1224, y = 424, width = 230, height = 48 },
  [3] = { x = 1224, y = 472, width = 60, height = 24 },
}
assert(place(rects, window), "placed")
local function rectOf(c) local g = c.xyGlobal return g.x, g.y, c.width, c.height end
-- (the option a button tells the reader the mouse is over, or nil if it isn't hooked)
local function optionOf(c)
  local over, told, was = c.hooks["overread_later_option_hover"], nil, B.onHover
  if over == nil then return nil end
  B.onHover = function(i) told = i end
  over()
  B.onHover = was
  return told
end
-- Chat area: exactly the window. Box: offset 0,0 in it. Container: offset 10,20 (the header above it), to the far edges.
local x, y, w, h = rectOf(chatArea)
assert(x == 1200 and y == 300 and w == 280 and h == 500, "chat area is the reader window")
x, y, w, h = rectOf(box)
assert(x == 1200 and y == 300 and w == 280 and h == 500, "box fills it")
x, y, w, h = rectOf(container)
assert(x == 1210 and y == 320 and w == 270 and h == 480, "container keeps its offset (header above), stretches to the edges")
assert(chatArea.alpha == 0, "hidden")
for i, r in pairs(rects) do
  local b = statics[8 + (i - 1) * 5]
  local bx, by, bw, bh = rectOf(b)
  assert(bx == r.x and by == r.y and bw == r.width and bh == r.height, "button " .. i .. " on its text")
  assert(optionOf(b) == i)
end
assert(optionOf(statics[14]) == nil, "its artwork isn't an option")
assert(statics[9].xyGlobal.y == 400, "artwork moves with its button")
-- Hovering a laid-out button tells the reader.
local hovered = {}
B.onHover = function(i, over) hovered[i] = over end
statics[13].hooks["overread_later_option_hover"]()
assert(hovered[2] == true, "mouse over option 2")
statics[13].hooks["leaveread_later_option_hover"]()
assert(hovered[2] == false, "mouse left option 2")

-- The game lays the box out again and moves a placed button: put back on its line.
statics[13].position = { x = 0, y = 20 }
assert(place(rects, window) and statics[13].xyGlobal.y == 424, "button put back on its line")

-- Option 3's line scrolls out of view: its button shrunk to nothing (in the box, now under the reader,
-- it could be under another option's line and take its click).
assert(place({ [1] = rects[1], [2] = rects[2] }, window))
assert(statics[18].width == 0 and statics[18].height == 0 and optionOf(statics[18]) == nil, "shrunk to nothing")
assert(statics[18].hooks["overread_later_option_hover"] == nil, "its hover hook is gone")
-- The game moves the chat area back after a server tick: laid over the window again.
local Ticks = require("src/game/box_state")
chatArea.position = { x = 100, y = 700 }
Ticks.onServerTick()
assert(place({ [1] = rects[1], [2] = rects[2] }, window) and chatArea.xyGlobal.x == 1200, "moved again")
while Ticks.nearTick() do Ticks.newFrame() end
assert(place({ [1] = rects[1], [2] = rects[2] }, window), "the one look after the tick's frames")
-- The reader window moves and grows: the chat area follows.
local moved = { x = 900, y = 200, width = 400, height = 600 }
assert(place(rects, moved))
x, y, w, h = rectOf(chatArea)
assert(x == 900 and y == 200 and w == 400 and h == 600, "follows the window")

-- Talking to the NPC again rebuilds the box, still open: new buttons in the game's own layout, while the old ones
-- keep reading where they were put (seen in game). The new ones are found and laid on the lines.
local oldButton = statics[13]
for i = 1, 3 do
  local b = 8 + (i - 1) * 5
  statics[b] = comp({ staticID = b, type = 20, x = 0, y = (i - 1) * 20, width = 300, height = 18 }, container)
end
assert(oldButton.xyGlobal.y == 424, "the old handle still reads where it was put")
assert(B.rebuilt(), "told as rebuilt (capture reads its labels as a new box's)")
-- The game rebuilds a box only on a server tick: between ticks, the old buttons aren't looked at again.
assert(place(rects, moved) and B.rebuilt(), "between server ticks: not looked at")
require("src/game/box_state").onServerTick()
require("src/game/box_state").newFrame()
assert(place(rects, moved), "laid out again")
assert(not B.rebuilt(), "laid out: no longer")
assert(statics[13].xyGlobal.y == 424 and statics[13].width == 230 and optionOf(statics[13]) == 2,
  "the new button on its line")

B.releaseButtons() B.cover(nil)
assert(chatArea.position.x == 100 and chatArea.position.y == 700 and chatArea.alpha == 1 and chatArea.width == 500, "chat area restored")
assert(container.position.x == 10 and container.position.y == 20 and container.width == 480 and box.height == 200, "containers restored")
assert(statics[8].position.x == 0 and statics[8].position.y == 0 and statics[8].width == 300, "button restored")
assert(statics[9].width == 300 and statics[9].height == 18, "artwork left as it was")

assert(place(rects, window))
statics[8] = comp({ staticID = 8, type = 20, x = 0, y = 0, width = 300, height = 18 }, container) -- replaced by the game
local replaced = statics[8]
replaced.position = { x = 5, y = 5 }
B.finish(true) -- (no box any more: the chat area back too)
assert(replaced.position.x == 5, "never restores onto a replacement")
assert(chatArea.position.x == 100 and chatArea.alpha == 1, "chat area restored on finish")

-- Lines out of view from the start (never laid out): their buttons shrunk to nothing too, and put
-- back after.
local line3 = { options = options }
require("src/game/dialogue_boxes").byInterface[1188].optionIDs, require("src/game/dialogue_boxes").byInterface[1188].buttonIDs = TEXT_IDS, BUTTON_IDS B.begin(1188, line3)
require("src/game/box_state").setRead(1188, false, "options")
assert(place({ [1] = rects[1] }, window))
assert(statics[13].width == 0 and statics[18].width == 0, "options 2 and 3 can't be clicked")
assert(statics[8].width == 150, "option 1 on its line")
-- Scrolled: option 2 in view now, option 1 off.
assert(place({ [2] = rects[2] }, window))
assert(statics[8].width == 0 and statics[13].width == 230 and statics[18].width == 0, "only option 2 clickable")
B.releaseButtons()
assert(statics[13].width == 300 and statics[18].width == 300 and statics[18].position.y == 40, "all put back")
B.finish()

-- After a pick: everything inside the chat area goes back to the game's layout at once, and the box is left
-- alone (the chat area itself stays under the reader, the cover's, for the box that comes next).
local line2 = { options = options }
require("src/game/dialogue_boxes").byInterface[1188].optionIDs, require("src/game/dialogue_boxes").byInterface[1188].buttonIDs = TEXT_IDS, BUTTON_IDS B.begin(1188, line2)
require("src/game/box_state").setRead(1188, false, "options")
assert(place(rects, window))
-- Pressing a laid-out button tells the reader (Native + shows it pressed); the pick that follows unhooks it, but
-- doesn't tell it let go: the press keeps showing until the box changes, as the game's does.
local pressed = {}
B.onPress = function(i, down) pressed[i] = down end
statics[13].hooks["clickread_later_option_hover"]()
assert(pressed[2] == true, "option 2 pressed")
B.optionPicked(line2)
assert(pressed[2] == true, "still shown pressed after the pick")
B.onPress = function() end
assert(chatArea.xyGlobal.x == 1200 and chatArea.alpha == 0, "the chat area stays under the reader")
assert(container.position.x == 10 and statics[13].position.y == 20 and statics[13].width == 300, "inside back")
assert(not B.isPickable(line2), "no longer live: nothing will move it again")
assert(optionOf(statics[13]) == nil)
B.finish()

-- Each option takes the button numbered like the text label reading it.
for n = 1, 5 do
  statics[40 + n] = comp({ staticID = 40 + n, type = 20, x = 0, y = 0, width = 1, height = 1 }, container)
end
local named = { options = options }
require("src/game/dialogue_boxes").byInterface[1188].optionIDs, require("src/game/dialogue_boxes").byInterface[1188].buttonIDs = { 6, 33, 35, 40, 5 }, { 42, 43, 44, 45, 41 } B.begin(1188, named)
require("src/game/box_state").setRead(1188, false, "options")
assert(place(rects, window))
for i, r in pairs(rects) do
  local bx, by = rectOf(statics[41 + i])
  assert(bx == r.x and by == r.y and optionOf(statics[41 + i]) == i, "named button " .. i .. " on its text")
end
B.finish(true)
print("ok")
