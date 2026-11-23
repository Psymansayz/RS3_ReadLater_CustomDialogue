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
    -- (no dynamic children unless a test gives some, as the game's components have the method)
    if control ~= nil and control.IterateDynamicComponents == nil then
        control.IterateDynamicComponents = function() end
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

-- 1. number key: the pick once the box goes (the game answering it), not at the key
choice({ "Bank", "PIN", "Collect" }); C.onKeyDown(17)
assert(lines[1].chosen == nil, "not picked yet: the game may not have taken the key")
close()
assert(lines[1].chosen == 2 and lines[1].speaker == "Mage Lady", "key")
-- A number typed into the chatbox (the game ignoring it): the options stay, and nothing is picked.
choice({ "Fish", "Chips" }); C.onKeyDown(16)
for _ = 1, 5 do C.pollFast(C.boxOnScreen()) C.poll() end
assert(lines[2].chosen == nil, "the box still up: not picked")
-- ... the box left long after: not that key's doing.
close()
assert(lines[2].chosen == nil, "gone long after the key: not picked")
table.remove(lines, 2)
-- 2. click on the option's label
choice({ "Yes", "No" }); C.onMiniMenuEntrySelected({ actionEntryType = 1, componentData = { component = interfaces[1188][8] } }); close()
assert(lines[2].chosen == 2, "click label")
-- 3. click on a container spanning both options: undecided, then the next player line decides
choice({ "Collect my items", "History" })
C.onMiniMenuEntrySelected({ actionEntryType = 1, componentData = { component = { interfaceID = 1188, xyGlobal = { x = 0, y = 0 }, height = 80, type = 99 } } })
assert(lines[3].chosen == nil, "container must not guess")
close()
interfaces[1191] = { [4] = label("Mage Lady", 0), [10] = label("Collect my items", 20) }; C.pollFast(C.boxOnScreen()) C.poll(); interfaces[1191] = nil
assert(lines[3].chosen == 1 and lines[4].role == "player", "next line")
-- a key after the choice closed does nothing
C.onKeyDown(16)
assert(made == 3)
print("ok")
-- 4. menu entry text names the option (longest wins)
choice({ "No", "Not now", "Yes" })
C.onMiniMenuEntrySelected({ actionEntryType = 1, fullText = "Select Not now", componentData = { component = { interfaceID = 1188, xyGlobal = { x = 0, y = 0 }, height = 80, type = 99 } } })
close()
assert(lines[#lines].chosen == 2, "entry text")
print("ok 2")
-- 5. the list is laid out again after capture: the click uses the positions at click time
choice({ "Who was Dragith Nurn?", "What's a blood pact?", "Bye" })
for _, c in pairs(interfaces[1188]) do c.xyGlobal = { x = 0, y = c.xyGlobal.y + 700 } end
C.onMiniMenuEntrySelected({ actionEntryType = 1, fullText = "Continue", componentData = { component = { interfaceID = 1188, staticID = 13, xyGlobal = { x = 0, y = 740 }, height = 18, type = 99 } } })
close()
assert(lines[#lines].chosen == 2, "stale positions: " .. tostring(lines[#lines].chosen))
print("ok 3")
