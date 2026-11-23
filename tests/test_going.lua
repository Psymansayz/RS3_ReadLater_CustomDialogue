local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y, s)
  return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, height = 20, interfaceID = 1188, staticID = s,
    IterateDynamicComponents = function() end }
end
function ui.Interfaces:GetInterface(i)
    return interfaces[i] and { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } or nil
end
-- A box's outer component (0) sits in the game's chat area (interface 1477), as boxes on screen do.
-- (a box shows while any of its parts does)
local function anyShown(parts)
    for _, part in pairs(parts) do
        if part.visibleGlobal == true then return true end
    end
    return false
end
function ui.Interfaces:GetComponent(i, s)
    if s == nil then return { width = 1920, height = 1080 } end -- the game area (by its combined id)
    local control = interfaces[i] and interfaces[i][s] or nil
    if control == nil and s == 0 and interfaces[i] then
        control = { interfaceID = i, parent = { interfaceID = 1477 }, visibleGlobal = anyShown(interfaces[i]),
            width = 506, height = 130 }
    end
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
Player = { GetEntity = function() return { displayName = "Mage Lady" } end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local lines, made = {}, 0
C.onLine = function(line) lines[#lines + 1] = line end
C.onLineChanged = function() made = made + 1 end
local function choice(opts)
  local t = { [3] = label("Select an Option", 0, 3) }
  for i, o in ipairs(opts) do t[4 + i * 2] = label(o, 20 * i, 4 + i * 2); t[5 + i * 2] = label(i .. ".", 20 * i, 5 + i * 2) end
  interfaces[1188] = t; C.pollFast(C.boxOnScreen()) C.poll()
end
local function close() interfaces[1188] = nil; C.pollFast(C.boxOnScreen()) C.poll() end
interfaces[1184] = { [4] = label("Bob", 0, 4), [10] = label("Hello.", 20, 10) }; C.pollFast(C.boxOnScreen()) C.poll()
assert(C.conversationGoing(), "talking")
interfaces[1184] = nil; C.pollFast(C.boxOnScreen()) C.poll()
assert(C.conversationGoing() and not C.inConversation() or C.conversationGoing(), "closed: still going for a while")
C.pollFast(C.boxOnScreen()) C.poll() C.pollFast(C.boxOnScreen()) C.poll()
assert(C.conversationGoing(), "a few ticks on: still going")
-- The player walks off: over at once.
C.onMiniMenuEntrySelected({ actionEntryType = 0, actionType = 0, fullText = "Walk here" })
assert(not C.conversationGoing(), "walked off: over")
-- A new conversation; a click while the box is still up doesn't end it until the box goes.
interfaces[1184] = { [4] = label("Ann", 0, 4), [10] = label("Hi.", 20, 10) }; C.pollFast(C.boxOnScreen()) C.poll()
C.onMiniMenuEntrySelected({ actionEntryType = 0, actionType = 0, fullText = "Walk here" })
assert(C.conversationGoing(), "box still up")
interfaces[1184] = nil; C.pollFast(C.boxOnScreen()) C.poll()
assert(not C.conversationGoing(), "box gone after walking: over")
-- Quiet for long enough: over.
interfaces[1184] = { [4] = label("Cy", 0, 4), [10] = label("Yo.", 20, 10) }; C.pollFast(C.boxOnScreen()) C.poll()
interfaces[1184] = nil; C.pollFast(C.boxOnScreen()) C.poll() for i = 1, 10 do C.pollFast(C.boxOnScreen()) C.poll() end
assert(not C.conversationGoing(), "over after the wait")
print("ok")
