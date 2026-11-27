-- A dialogue box the game has closed but left loaded, detached from its chat area (its parents end inside
-- it), still reporting itself visible: it neither counts as on screen nor keeps the conversation going.
local LABEL = 4
local attached = true
local function label(text, y)
    return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y },
        IterateDynamicComponents = function() end }
end
local chatArea = { interfaceID = 1477 }
local root = { interfaceID = 1184 }
local outer = { interfaceID = 1184, visibleGlobal = true, width = 506, height = 130 }
local interfaces = {}
-- (a box's outer part: in the chat area while attached)
require("tests/box_fixture")({ boxes = function() return interfaces end, noDynamic = true, outer = function()
    root.parent = attached and chatArea or nil
    outer.parent = root
    return outer
end })
local C = require("src/game/capture")
require("tests/callback_stubs")()

interfaces[1184] = { [4] = label("Bob", 0), [10] = label("Hi.", 20) }
C.readBox(C.boxOnScreen()) C.onServerTick()
assert(C.boxOnScreen() == 1184, "attached: on screen")
assert(C.dialogueShowing == true, "attached: read")

attached = false -- closed, left loaded and detached
C.readBox(C.boxOnScreen()) C.onServerTick()
assert(C.boxOnScreen() == nil, "detached: not on screen")
assert(C.dialogueShowing == false, "detached: not read")
C.readBox(C.boxOnScreen()) C.onServerTick()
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
