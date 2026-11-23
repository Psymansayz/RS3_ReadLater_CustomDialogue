local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y) return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, IterateDynamicComponents = function() end } end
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
    -- (no dynamic children unless a test gives some, as the game's components have the method)
    if control ~= nil and control.IterateDynamicComponents == nil then
        control.IterateDynamicComponents = function() end
    end
    return control
end
id = { Interface = setmetatable({}, { __index = function() return nil end, __pairs = function() return next, {}, nil end }) }
Player = { GetEntity = function() return { displayName = "Hero" } end }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
-- The box on screen as main.lua looks for it: not with the boxes not read.
local function look() return C.enabled and C.boxOnScreen() or nil end
local got = {}
C.onLine = function(line, startNew) got[#got + 1] = (startNew and "NEW " or "") .. line.text end
local function close() interfaces = {}; for _ = 1, 10 do C.pollFast(look()) C.poll() end end
interfaces[1189] = { [3] = label("You find a coin.", 0) }; C.pollFast(look()) C.poll(); close()          -- alone: its own
interfaces[1184] = { [4] = label("Xenia", 0), [10] = label("Take this.", 20) }; C.pollFast(look()) C.poll(); interfaces[1184] = nil
interfaces[1189] = { [3] = label("Xenia gives you a lamp.", 0) }; C.pollFast(look()) C.poll(); close()   -- in a conversation: kept
print(table.concat(got, " | "))
assert(#got == 3 and got[1] == "NEW You find a coin." and got[2] == "NEW Take this."
    and got[3] == "Xenia gives you a lamp.", "always captured (the Dialogue tab filters what it shows)")

-- The dialogue boxes not read ("Dialogue boxes" off): turned off mid-conversation, what was read is let go of and
-- the conversation ends as if the box had gone; nothing is read from then on.
interfaces[1184] = { [4] = label("Xenia", 0), [10] = label("Hello again.", 20) }; C.pollFast(look()) C.poll()
assert(#got == 4 and C.inConversation(), "read")
C.enabled = false
local reads = 0
local get = ui.Interfaces.GetComponent
ui.Interfaces.GetComponent = function(self, i, s) reads = reads + 1 return get(self, i, s) end
for _ = 1, 10 do C.pollFast(look()) C.poll() end
assert(not C.inConversation() and not C.dialogueShowing, "the conversation over")
assert(#got == 4 and reads == 0, "nothing read: " .. reads)
assert(C.pollFast(look()) == false, "no reads per frame either")
interfaces[1184][10] = label("Something new.", 20); C.pollFast(look()) C.poll()
assert(#got == 4 and reads == 0, "still nothing read")
ui.Interfaces.GetComponent = get
C.enabled = true
C.pollFast(look()) C.poll()
assert(#got == 5 and got[5] == "NEW Something new.", "read again once turned back on")
print("ok")
