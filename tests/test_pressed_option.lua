-- An options box that shows the picked option's button pressed (CHOICE_V2's OPTION_<n>_HIT layers, seen in game):
-- that option is picked as soon as it shows, for a number key or a click alike, without waiting for the box to go;
-- a number key the game ignores (typed in the chatbox) shows nothing and picks nothing.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local function label(text, y)
    return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = 0, y = y }, height = 20,
        interfaceID = 1188 }
end
-- Each option's pressed layer: a container (shown whenever its row is) holding the button's pieces, shown only
-- while the option is pressed.
local function pressedLayer()
    local pieces = { { visibleGlobal = false, dynamicID = 0 }, { visibleGlobal = false, dynamicID = 1 } }
    return { type = 20, visibleGlobal = true, pieces = pieces,
        IterateDynamicComponents = function(self, fn)
            for _, piece in ipairs(self.pieces) do if fn(piece) then break end end
        end }
end
function ui.Interfaces:GetInterface(i)
    return interfaces[i] and { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } or nil
end
function ui.Interfaces:GetComponent(i, s)
    if s == nil then return { width = 1920, height = 1080 } end -- the game area (by its combined id)
    local control = interfaces[i] and interfaces[i][s] or nil
    if control == nil and s == 0 and interfaces[i] then
        control = { interfaceID = i, parent = { interfaceID = 1477 }, visibleGlobal = true, width = 506, height = 130 }
    end
    if control ~= nil and control.IterateDynamicComponents == nil then
        control.IterateDynamicComponents = function() end
    end
    return control
end
-- (the box's OPTION_<n>_HIT layers by the game's names: statics 11, 16, 21, 26, 31, as seen in game)
local HIT = { 11, 16, 21, 26, 31 }
id = { Interface = setmetatable({}, { __index = function() return nil end,
    __pairs = function() return next, {}, nil end }) }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
for index, staticID in ipairs(HIT) do
    id.Component["CHOICE_V2__OPTION_" .. index .. "_HIT"] = (1188 << 16) | staticID
end
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
Player = { GetEntity = function() return { displayName = "Mage Lady" } end }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local lines, changed = {}, 0
C.onLine = function(line) lines[#lines + 1] = line end
C.onLineChanged = function() changed = changed + 1 end
local function read() C.pollFast(C.boxOnScreen()) C.poll() end

local function choice(options)
    local box = { [3] = label("Select an Option", 0) }
    for index, option in ipairs(options) do
        box[100 + index] = label(option, 20 * index)
        box[HIT[index]] = pressedLayer()
    end
    interfaces[1188] = box
    read()
    return box
end
local function press(box, index) box[HIT[index]].pieces[1].visibleGlobal = true end

-- A number key the game takes: its option shows pressed, and is picked at once, while the box is still up.
local box = choice({ "Bank", "PIN", "Collect" })
assert(lines[1].role == "choice" and #lines[1].options == 3, "the options read")
C.onKeyDown(GameKey._2)
read()
assert(lines[1].chosen == nil, "nothing shows pressed yet: not picked")
press(box, 2)
read()
assert(lines[1].chosen == 2 and changed == 1, "shown pressed: picked at once")
read()
assert(changed == 1, "picked once")
interfaces[1188] = nil
read()
assert(lines[1].chosen == 2, "kept as the box goes")

-- A number typed in the chatbox (the game ignoring it, nothing pressed), the box going soon after: no pick. (A box
-- without pressed layers would take the key as its pick here: OptionPicks.takeKey.)
choice({ "Fish", "Chips" })
C.onKeyDown(GameKey._1)
read()
interfaces[1188] = nil
read()
assert(lines[2].chosen == nil, "nothing shown pressed: the key isn't the pick")

-- The game filling the same box again straight after a pick, the picked button still pressed: not this box's pick
-- until it has shown unpressed.
box = choice({ "Yes", "No" })
press(box, 2)
read()
local pickedBefore = lines[#lines]
box[100 + 1].content, box[100 + 2].content = "Left", "Right" -- (new options in the same box, button 2 still down)
read()
local refilled = lines[#lines]
assert(refilled ~= pickedBefore and refilled.options[1] == "Left", "a new options box read")
assert(refilled.chosen == nil, "the last pick's pressed button: not this box's pick")
box[HIT[2]].pieces[1].visibleGlobal = false
read()
press(box, 2)
read()
assert(refilled.chosen == 2, "pressed again: picked")
interfaces[1188] = nil
read()

-- A click: the same, from the pressed button.
box = choice({ "Yes", "No", "Maybe" })
press(box, 3)
read()
assert(lines[#lines].chosen == 3, "a click's pressed button: picked")
print("ok")
