-- A box still showing the line already captured is skipped before the line is built: the player's name is
-- read only for a new line, and an open book's paragraphs are worked out only for a new view.
local LABEL = 4
ui = { ComponentType = { LABEL = LABEL, MODEL = 5 }, Interfaces = {} }
local interfaces = {}
local function label(text, x, y)
    return { type = LABEL, visibleGlobal = true, content = text, xyGlobal = { x = x, y = y }, height = 20 }
end
function ui.Interfaces:GetInterface(i)
    return interfaces[i] and { GetComponent = function(_, s) return ui.Interfaces:GetComponent(i, s) end } or nil
end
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
id.Component = { TOPLEVEL_V2__GAME_AREA = 1477 << 16 | 1, TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP = 1477 << 16 | 2 }
id.VarPlayer = { CHAT_V3_UPDATE_INTERFACE = 8180, OPTION_TOGGLE3 = 1000 }
local nameReads = 0
Player = { GetEntity = function() nameReads = nameReads + 1 return { displayName = "Hero" } end }
require("tests/interface_names") -- (the game's interface ids by name)
local C = require("src/game/capture")
local Chatbox = require("src/game/chatbox")
local Documents = require("src/game/documents")
local function poll() C.pollFast(C.boxOnScreen()) C.poll() Chatbox.tick() Documents.poll() end -- (as main.lua's server tick)
local lines, pages = {}, {}
C.onLine = function(line) lines[#lines + 1] = line end
Documents.onBookPage = function(title, number, paragraphs) pages[#pages + 1] = { title = title, number = number } end

-- Speech: the name is read once, for the new line.
interfaces[1184] = { [4] = label("Bob", 0, 0), [10] = label("<col=ff0000>Hello</col> there.", 0, 20) }
poll()
assert(#lines == 1 and lines[1].markup == "<col=ff0000>Hello</col> there.", "captured with its markup")
local reads = nameReads
for _ = 1, 5 do poll() end
assert(#lines == 1, "not captured again")
assert(nameReads == reads, "the same line doesn't read the player's name: " .. nameReads - reads)

-- Options: the same.
interfaces[1184] = nil
interfaces[1188] = { [3] = label("Select an Option", 0, 0), [5] = label("Yes", 0, 20), [6] = label("No", 0, 40) }
poll()
assert(#lines == 2 and lines[2].role == "choice", "options captured")
reads = nameReads
for _ = 1, 5 do poll() end
assert(#lines == 2 and nameReads == reads, "the same options don't read the player's name")

-- A book: one report per view, with its title worked out.
interfaces[1188] = nil
interfaces[960] = { [79] = label("A Tale", 0, 0), [77] = label("1", 10, 300), [30] = label("Once upon a time.", 10, 50) }
poll()
assert(#pages == 1 and pages[1].title == "A Tale" and pages[1].number == 1, "page reported")
for _ = 1, 5 do poll() end
assert(#pages == 1, "the same view isn't reported again")
interfaces[960][30] = label("The end.", 10, 50)
poll()
assert(#pages == 2, "a new view is")
print("ok")
