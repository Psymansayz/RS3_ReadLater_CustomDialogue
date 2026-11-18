local LABEL = 4
ui = { ComponentType = { LABEL = LABEL, MODEL = 5 }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
function ui.Interfaces:GetInterface(i) return interfaces[i] and {} or nil end
-- A box's outer component (0) sits in the game's chat area (interface 1477), as boxes on screen do.
function ui.Interfaces:GetComponent(i, s)
    local control = interfaces[i] and interfaces[i][s] or nil
    if control == nil and s == 0 and interfaces[i] then control = { interfaceID = i, parent = { interfaceID = 1477 } } end
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local got = {}
C.onLine = function(line) got[#got + 1] = line.text end
assert(C.pollFast() == false, "nothing asked: no fast reads")
C.requestPoll()
-- The box shows placeholders for a few frames, then its text.
interfaces[1184] = { [4] = label("Name", 0), [10] = label("", 20) }
for _ = 1, 3 do assert(C.pollFast() == true) end
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Hello!", 20) }
assert(C.pollFast() == true)
assert(got[1] == "Hello!", "captured between server ticks")
local frames = 4
while C.pollFast() do frames = frames + 1 end
assert(frames == 30, "a 30-frame burst, then it stops: " .. frames)
-- Fast reads don't move the conversation's timing: only server ticks do.
interfaces = {}
C.requestPoll()
for _ = 1, 30 do C.pollFast() end
assert(C.inConversation() == true, "fast reads don't end the conversation")
C.poll() C.poll()
assert(C.inConversation() == false, "two quiet server ticks do")
print("ok")
