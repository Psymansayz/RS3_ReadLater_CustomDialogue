local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
function ui.Interfaces:GetInterface(i) return interfaces[i] and {} or nil end
function ui.Interfaces:GetComponent(i, s) return interfaces[i] and interfaces[i][s] or nil end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
local C = require("src/game/capture")
local got = {}
C.onLine = function(line) got[#got + 1] = line.text end
interfaces[1189] = { [3] = label("You have just been handed this item!", 0) }; C.poll()
interfaces[1189] = { [3] = label("Xenia gives you an ornamental helmet.", 0) }; C.poll()
assert(#got == 1 and got[1] == "Xenia gives you an ornamental helmet.", table.concat(got, " | "))
print("ok")
