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
local got = {}
C.onLine = function(line, startNew, separate) got[#got + 1] = (startNew and "NEW " or separate and "SEP " or "") .. line.text end
local function speak(who, text) interfaces = { [1184] = { [4] = label(who, 0), [10] = label(text, 20) } }; C.pollFast(C.boxOnScreen()) C.poll() end
local function msg(text) interfaces = { [1189] = { [3] = label(text, 0) } }; C.pollFast(C.boxOnScreen()) C.poll() end
local function continue(onID) C.onMiniMenuEntrySelected({ actionEntryType = 1, actionType = 30, fullText = "Continue", componentData = { component = { interfaceID = onID or 1184 } } }) end
local function talkTo() C.onMiniMenuEntrySelected({ actionEntryType = 4, actionType = 9, fullText = "Talk to Bob" }) end
local function space() C.onKeyDown(83) end

speak("Xenia", "Take these.")
continue() msg("Xenia gives you a sword.")        -- continued: joins
msg("You have opted into PvP.")                   -- no input, unrelated: still the box on screen, joins
speak("Xenia", "And one more thing.")             -- no input, but Xenia was speaking: joins her conversation
space() msg("A strange chill.")                  -- continued with space: joins
talkTo() speak("Bob", "Hello!")                   -- clicked another NPC, no delay: new panel
continue() speak("Bob", "Lovely day.")             -- continued: joins
msg("Bob hands you a flower.")                    -- no input but names the NPC: joins
print(table.concat(got, " | "))
local expect = { "NEW Take these.", "Xenia gives you a sword.", "You have opted into PvP.", "And one more thing.",
  "A strange chill.", "NEW Hello!", "Lovely day.", "Bob hands you a flower." }
for i, e in ipairs(expect) do assert(got[i] == e, i .. ": expected '" .. e .. "' got '" .. tostring(got[i]) .. "'") end
print("ok")
