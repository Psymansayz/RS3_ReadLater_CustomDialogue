-- A dialogue box the game has closed but left loaded, detached from its chat area (its parents end inside
-- it), still reporting itself visible: it neither counts as on screen nor keeps the conversation going.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local attached = true
local function label(text, y)
    return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y },
        IterateDynamicComponents = function() end }
end
local chatArea = { interfaceID = 1477 }
local root = { interfaceID = 1184 }
local outer = { interfaceID = 1184, visibleGlobal = true, width = 506, height = 130 }
function ui.Interfaces:GetInterface(i)
    return interfaces[i] and { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } or nil
end
function ui.Interfaces:GetComponent(i, s)
    if s == nil then return { width = 1920, height = 1080 } end -- the game area (by its combined id)
    if interfaces[i] == nil then return nil end
    if s == 0 then
        root.parent = attached and chatArea or nil
        outer.parent = root
        return outer
    end
    return interfaces[i][s]
end
id = { Component = {}, Interface = setmetatable({}, { __index = function() return nil end,
    __pairs = function() return next, {}, nil end }) }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")

interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Hi.", 20) }
C.pollFast(C.boxOnScreen()) C.poll()
assert(C.boxOnScreen() == 1184, "attached: on screen")
assert(C.dialogueShowing == true, "attached: read")

attached = false -- closed, left loaded and detached
C.pollFast(C.boxOnScreen()) C.poll()
assert(C.boxOnScreen() == nil, "detached: not on screen")
assert(C.dialogueShowing == false, "detached: not read")
C.pollFast(C.boxOnScreen()) C.poll()
assert(C.inConversation() == false, "detached: the conversation ends")

-- As big as the screen: a box the game opened without showing doesn't count, but a full-screen box (CHAT_V3) does.
attached = true
outer.width, outer.height = 1920, 1080
assert(C.boxOnScreen() == nil, "a legacy box as big as the screen: not on screen")
interfaces[1184] = nil
interfaces[327] = { [4] = label("Bob", 0), [10] = label("Full screen.", 20) }
assert(C.boxOnScreen() == 327, "a full-screen box: on screen")
outer.visibleGlobal = false
assert(C.boxOnScreen() == nil, "a full-screen box hidden: not on screen")
print("ok")
