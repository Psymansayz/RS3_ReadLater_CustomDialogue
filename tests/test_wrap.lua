-- Flow.wrappedWidth with a fixed-width font (10 units per character).
ui = { AlignMode = {} }
id = { Font = setmetatable({}, { __index = function() return -1 end }) } config = { Font = {} }
PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
local font = { size = 10, config = { GetStringWidth = function(_, text) return #text * 10 end } }
package.loaded["src/data/settings"] = { values = {}, textFont = function() return font end }
local src = io.open("src/ui/flow.lua"):read("a")
local a = src:find("local Flow = {}", 1, true)
local b = src:find("function Flow:add", 1, true)
local chunk = load(src:sub(a, b - 1) .. " return Flow", "flow", "t", setmetatable({ PAD = 12, SCROLLBAR_RESERVE = 22 }, { __index = _G }))
local Flow = chunk()
assert(Flow.wrappedWidth("short", font, 200) == 50, "fits: its own width")
-- "aaaa bbbbbbbb cc" at width 100: "aaaa" (40) | "bbbbbbbb cc" is 110 > 100 -> "bbbbbbbb" (80) | "cc" (20): longest 80
assert(Flow.wrappedWidth("aaaa bbbbbbbb cc", font, 100) == 80, "longest wrapped line: " .. Flow.wrappedWidth("aaaa bbbbbbbb cc", font, 100))
assert(Flow.wrappedWidth("aaaaaaaaaaaaaaa", font, 100) == 100, "a long word is cut at the width")
print("ok")
