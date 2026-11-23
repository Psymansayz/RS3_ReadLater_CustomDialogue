-- An options box whose option texts the game names (CHOICE_V2's OPTION_TEXT_1 to _5, seen in game: labels holding
-- the text, the unused rows hidden): only those parts and its prompt are read, not every part of the box.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL }, Interfaces = {} }
local interfaces = {}
local reads = {} -- static id -> times read
local function label(text, y, shown)
    return { type = LABEL, visibleGlobal = shown ~= false, content = text, xyGlobal = { x = 0, y = y }, height = 20,
        interfaceID = 1188, IterateDynamicComponents = function() end }
end
function ui.Interfaces:GetInterface(i)
    return interfaces[i] and { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } or nil
end
function ui.Interfaces:GetComponent(i, s)
    if s == nil then return { width = 1920, height = 1080 } end -- the game area (by its combined id)
    if i == 1188 then reads[s] = (reads[s] or 0) + 1 end
    local control = interfaces[i] and interfaces[i][s] or nil
    if control == nil and s == 0 and interfaces[i] then
        control = { interfaceID = i, parent = { interfaceID = 1477 }, visibleGlobal = true, width = 506, height = 130,
            IterateDynamicComponents = function() end }
    end
    return control
end
-- (the option texts at statics 6, 11, 16, 21, 26, by the game's names)
local TEXT = { 6, 11, 16, 21, 26 }
id = { Interface = setmetatable({}, { __index = function() return nil end,
    __pairs = function() return next, {}, nil end }) }
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
for index, staticID in ipairs(TEXT) do
    id.Component["CHOICE_V2__OPTION_TEXT_" .. index] = (1188 << 16) | staticID
end
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
Player = { GetEntity = function() return { displayName = "Mage Lady" } end }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local lines = {}
C.onLine = function(line) lines[#lines + 1] = line end

-- Three options; rows 4 and 5 hidden, still holding old text. Another label in the box (not an option part) isn't read.
interfaces[1188] = {
    [3] = label("Select an Option", 0), -- (BORDER: the prompt)
    [TEXT[1]] = label("Bank", 20), [TEXT[2]] = label("PIN", 40), [TEXT[3]] = label("Collect", 60),
    [TEXT[4]] = label("Old option", 80, false), [TEXT[5]] = label("Older option", 100, false),
    [50] = label("Not an option", 120),
}
C.pollFast(C.boxOnScreen())
assert(#lines == 1 and lines[1].role == "choice", "the options read")
local options = lines[1].options
assert(#options == 3 and options[1] == "Bank" and options[2] == "PIN" and options[3] == "Collect",
    "its shown option texts, in order: " .. table.concat(options, ", "))
assert(reads[50] == nil, "the box's other parts aren't read")
-- Its options read again (the same box): still only its named parts.
C.pollFast(C.boxOnScreen())
assert(#lines == 1 and reads[50] == nil, "the same box, its named parts only")
print("ok")
