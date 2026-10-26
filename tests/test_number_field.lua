Vector4 = { new = function(x, y, z, w) return { x = x, y = y, z = z, w = w } end }
local function obj()
  local o = { hooks = {} }
  function o:SetPos(x, y) self.x, self.y = x, y end
  function o:SetSize(w, h) self.w, self.h = w, h end
  function o:Subscribe(h, f) self.hooks[h] = f end
  function o:Destroy() end
  return o
end
ui = { Rectangle = { new = obj }, Layer = { new = obj }, Text = { new = obj }, Margin = { new = function() return {} end },
  AlignMode = { CENTRE = 1 }, Hook = { ONMOUSEOVER = 1, ONMOUSELEAVE = 2, ONCLICK = 3, ONRELEASE = 4, ONDRAGCOMPLETE = 5, ONCONTENTCHANGED = 6 },
  TextContentVisibilityMode = { VISIBLE = 0 }, InputFieldFilterMode = { NUMERIC = 1, NONE = 0 } }
id = { Font = {} }
local N = require("src/ui/number_field")
local input = obj() input.x, input.y, input.text, input.parent = 10, 20, {}, obj()
function input:Setup(_, filter, len) self.filter, self.len = filter, len end
local hooks = {}
input.Subscribe = function(self, h, f) hooks[h] = f end
local got = {}
local f = N.wrap({ root = input }, { width = 64, height = 26, value = 200, min = 0, max = 200, maxLength = 3,
  onChange = function(n) got[#got + 1] = n end })
assert(input.content == "200" and input.filter == 0 and input.len == 3, "starts at 200")
local function typed(t) input.content = t hooks[6](input, 0, t) end
f.up.root.hooks[3]()
assert(f.getValue() == 200 and input.content == "200", "up at 200: stops")
f.down.root.hooks[3]()
assert(f.getValue() == 199 and input.content == "199", "down: 199")
typed("5")
assert(f.getValue() == 5 and got[#got] == 5, "typed 5")
typed("350")
assert(f.getValue() == 200 and input.content == "200", "typed past 200: 200")
typed("x7")
assert(f.getValue() == 7 and input.content == "7", "letters dropped")
typed("")
assert(f.getValue() == 7, "emptied: unchanged")
typed("0") f.down.root.hooks[3]()
assert(f.getValue() == 0, "not below 0")
-- held: repeats
f.up.root.hooks[3]() N.tick(0.6) N.tick(0.1)
assert(f.getValue() >= 2, "repeat while held " .. f.getValue())
f.up.root.hooks[4]() local v = f.getValue() N.tick(1)
assert(f.getValue() == v, "released: stops")
print("ok")
