local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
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
local changes, starts = 0, {}
C.onLine = function(line, startNew) starts[#starts + 1] = startNew end
C.onConversationChanged = function() changes = changes + 1 end
assert(C.inConversation() == false)
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Hi.", 20) }; C.pollFast(true) C.poll()
assert(C.inConversation() == true and changes == 1, "started")
interfaces = {}
C.pollFast(true) C.poll()
assert(C.inConversation() == true, "one quiet tick: still going")
C.pollFast(true) C.poll()
assert(C.inConversation() == false and changes == 2, "finished after 2 quiet ticks (~1.2 s)")
-- dialogue resumes within ~5 s (e.g. after a cutscene pause): same conversation, in progress again
C.onMiniMenuEntrySelected({ actionEntryType = 1, componentData = { component = { interfaceID = 1184 } } })
interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Where was I?", 20) }; C.pollFast(true) C.poll()
assert(C.inConversation() == true and changes == 3 and starts[2] == false, "resumed in the same panel")
print("ok")
