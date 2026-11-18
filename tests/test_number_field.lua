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
require("src/ui/reader_state").PrettyUI = { NewComponent = function(kind, parent) return kind.new(parent) end }
local N = require("src/ui/number_field")
-- The page's text field, as PrettyUI's: its content hook calls onChange, except for SetText.
local input = obj() input.x, input.y, input.text, input.parent = 10, 20, {}, obj()
local field, fieldOptions = nil, nil
local page = { AddTextField = function(_, o)
  fieldOptions = o
  field = { root = input, onChange = o.onChange }
  input.content = o.text
  function field:SetText(text) self.suppress = true input.content = text self.suppress = false end
  return field
end }
local got = {}
local f = N.wrap(page, { width = 64, height = 26, value = 200, min = 0, max = 200, maxLength = 3,
  onChange = function(n) got[#got + 1] = n end })
assert(input.content == "200" and fieldOptions.maxLength == 3 and fieldOptions.width == 64, "starts at 200")
assert(#got == 0, "the starting value isn't reported")
local function typed(t)
  input.content = t
  if not field.suppress then field.onChange(field, 0, t) end
end
f.up.root.hooks[3]()
assert(input.content == "200" and #got == 0, "up at 200: stops")
f.down.root.hooks[3]()
assert(input.content == "199" and got[#got] == 199, "down: 199")
typed("5")
assert(got[#got] == 5, "typed 5")
typed("350")
assert(input.content == "200" and got[#got] == 200, "typed past 200: 200")
typed("x7")
assert(input.content == "7" and got[#got] == 7, "letters dropped")
local reported = #got
typed("")
assert(#got == reported, "emptied: unchanged")
typed("0") f.down.root.hooks[3]()
assert(input.content == "0" and got[#got] == 0, "not below 0")
-- held: repeats
f.up.root.hooks[3]() N.tick(0.6) N.tick(0.1)
assert(tonumber(input.content) >= 2, "repeat while held " .. input.content)
f.up.root.hooks[4]() local v = input.content N.tick(1)
assert(input.content == v, "released: stops")
-- Held when the windows are destroyed: let go (no repeats on a box that's gone).
f.up.root.hooks[3]() N.stopAll() local w = input.content N.tick(2)
assert(input.content == w, "let go with the windows")
print("ok")
