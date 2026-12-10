-- Mock: screen layer > chat area (interface 137) > options box 1188: container 1188/2 > per option a
-- button (8, 13, 18) holding four artwork components, plus the labels (6, 33, 35) in the container.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL, MODEL = 6 }, Interfaces = {},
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
-- The box's chat head model, and one the game hides itself.
local head = comp({ staticID = 40, type = 6, x = 400, y = 20, width = 32, height = 32 }, box)
head.hidden = false
local spareHead = comp({ staticID = 41, type = 6, x = 400, y = 60, width = 32, height = 32 }, box)
spareHead.hidden = true
statics[40], statics[41] = head, spareHead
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
require("src/game/dialogue_boxes").byInterface[1188].headIDs = { 40, 41 } -- (its chat head parts, made-up ids)
require("src/data/settings").values.dialogueMode = "reader"
local line = { options = options }
require("src/game/dialogue_boxes").byInterface[1188].optionIDs, require("src/game/dialogue_boxes").byInterface[1188].buttonIDs = TEXT_IDS, BUTTON_IDS B.begin(1188, line)
assert(B.isOpenAndReplacing(line) and B.isPickable(line), "live at once: no fixed wait")

-- The reader window, and option text rects inside it (2nd option wraps: two lines tall).
local function rectOf(c) local g = c.xyGlobal return g.x, g.y, c.width, c.height end
local window = { x = 1200, y = 300, width = 280, height = 500 }
-- A speech box (interface 1188 here too) shows: laid under the reader, hidden.
require("src/game/box_state").setRead(1188)
B.cover(window)
local x, y, w, h = rectOf(chatArea)
assert(x == 1200 and y == 300 and w == 280 and h == 500 and chatArea.alpha == 0, "under the reader")
-- Its head model hidden (the chat head panels show it), still read by capture as shown.
assert(head.hidden == true and B.hidesHead(1188, 40), "native head hidden under the reader")
assert(spareHead.hidden == true and not B.hidesHead(1188, 41), "a head the game hid is left alone")
head.hidden = false
B.cover(window)
assert(head.hidden == true, "hidden again when the game shows it")
-- The game moves it back, which it does only after a server tick: between ticks it isn't looked at, then laid there
-- again after the tick. The reader moves: it follows.
local Ticks = require("src/game/box_state")
chatArea.position = { x = 100, y = 700 }
B.cover(window)
assert(chatArea.xyGlobal.x == 100, "not checked between ticks")
Ticks.onServerTick()
B.cover(window)
assert(chatArea.xyGlobal.x == 1200, "moved again")
while Ticks.nearTick() do Ticks.newFrame() end
B.cover({ x = 900, y = 200, width = 400, height = 600 })
x, y, w, h = rectOf(chatArea)
assert(x == 900 and y == 200 and w == 400 and h == 600, "follows the reader")
B.cover(window)
-- An options box opens: its buttons go under the lines as before; the chat area stays covered.
local line = { options = options }
require("src/game/dialogue_boxes").byInterface[1188].optionIDs, require("src/game/dialogue_boxes").byInterface[1188].buttonIDs = TEXT_IDS, BUTTON_IDS B.begin(1188, line)
local rects = { [1] = { x = 1224, y = 400, width = 150, height = 24 }, [2] = { x = 1224, y = 424, width = 230, height = 48 },
  [3] = { x = 1224, y = 472, width = 60, height = 24 } }
B.cover(window)
assert(B.placeAll(rects, window), "placed")
assert(statics[8].xyGlobal.y == 400 and statics[8].hooks["overread_later_option_hover"] ~= nil, "button on its line")
-- Picked: the buttons go back into the box, but the box stays under the reader.
B.optionPicked(line)
assert(statics[8].position.y == 0 and container.position.x == 10, "buttons and containers back")
x, y, w, h = rectOf(chatArea)
assert(x == 1200 and y == 300 and w == 280 and chatArea.alpha == 0, "still under the reader after the pick")
B.finish()
B.cover(window)
assert(chatArea.xyGlobal.x == 1200, "still covered while dialogue shows")
-- The dialogue ends: back in its own place.
require("src/game/box_state").setRead(nil, false)
B.cover(window)
assert(chatArea.position.x == 100 and chatArea.position.y == 700 and chatArea.width == 500 and chatArea.alpha == 1, "restored")
assert(head.hidden == false and not B.hidesHead(1188, 40) and spareHead.hidden == true, "head shown again")
-- Setting off mid-options: everything back.
require("src/game/box_state").setRead(1188)
B.cover(window)
local line2 = { options = options }
require("src/game/dialogue_boxes").byInterface[1188].optionIDs, require("src/game/dialogue_boxes").byInterface[1188].buttonIDs = TEXT_IDS, BUTTON_IDS B.begin(1188, line2)
assert(B.placeAll(rects, window))
require("src/data/settings").values.dialogueMode = "native"
B.cover(window)
B.releaseButtons()
assert(chatArea.position.x == 100 and chatArea.alpha == 1 and chatArea.width == 500, "off: chat area back")
assert(statics[8].position.y == 0 and container.width == 480, "off: inside back")
-- Reader hidden: back too.
require("src/data/settings").values.dialogueMode = "reader"
B.cover(window)
assert(chatArea.xyGlobal.x == 1200)
B.cover(nil)
assert(chatArea.position.x == 100 and chatArea.alpha == 1, "reader hidden: back")
B.cover(window)
B.finish(true)
assert(chatArea.position.x == 100 and chatArea.alpha == 1, "shutdown: back")
print("ok")
-- A box on screen before capture reads it: covered at once; for a while only.
-- (a frame as the plugin runs it: the look, BoxState, then capture's read, require("src/game/box_state").setRead: the box it read, or
-- nil if it found nothing readable, then the reader's cover)
local BoxState = require("src/game/box_state")
local function frame(onScreen, read, key)
  BoxState.setOnScreen(onScreen, 0.016)
  require("src/game/box_state").setRead(read, false, key)
  B.cover(window)
end
require("src/data/settings").values.dialogueMode = "reader"
frame(1188, nil)
assert(chatArea.xyGlobal.x == 1200 and chatArea.alpha == 0, "covered before its text")
for _ = 1, 400 do frame(1188, nil) end
assert(chatArea.position.x == 100, "not for ever without capture")
frame(1188, 1188, "k")
assert(chatArea.xyGlobal.x == 1200, "capture confirms")
frame(1188, nil)
assert(chatArea.xyGlobal.x == 1200, "read, then briefly unread as it changes: still covered")
frame(nil, nil)
assert(chatArea.position.x == 100, "gone")
print("ok2")
-- The game shows the box again (alpha back to 1) without moving it: hidden again.
frame(1188, 1188, "a")
chatArea.alpha = 1
B.cover(window)
assert(chatArea.alpha == 0, "hidden again")
frame(nil, nil)
print("ok3")
-- A phantom box (its own top has no parent) appears while a real one is covered: the real one stays covered.
local phantom = comp({ interfaceID = 1186, staticID = 2, x = 0, y = 0, width = 0, height = 0 }, nil)
local phantomChild = comp({ interfaceID = 1186, staticID = 3, x = 0, y = 0, width = 10, height = 10 }, phantom)
local get0 = ui.Interfaces.GetComponent
function ui.Interfaces:GetComponent(i, s)
  if i == 1186 then return ({ [2] = phantom, [3] = phantomChild })[s] end
  return get0(self, i, s)
end
frame(1188, 1188, "real")
assert(chatArea.xyGlobal.x == 1200)
frame(1186, nil)
assert(chatArea.xyGlobal.x == 1200 and chatArea.alpha == 0, "still covered under a phantom")
frame(1188, 1188, "next")
assert(chatArea.xyGlobal.x == 1200, "and the next real box")
frame(nil, nil)
assert(chatArea.position.x == 100, "released at the end")
print("ok4")
