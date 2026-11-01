-- Debug builds: src/debug/debug.lua installs every module's debug hooks and its own draw handler; release
-- builds (no install) leave every module's `debug` nil, and the plugin runs without the folder.
local subscribed, unsubscribed = {}, {}
local function event() return {
    Subscribe = function(name) subscribed[name] = true end,
    Unsubscribe = function(name) unsubscribed[name] = true end,
} end
Event = setmetatable({}, { __index = function(t, k) local e = event() rawset(t, k, e) return e end })
PersistentDB = { Delete = function() end, GetStructuredData = function() return nil end, SetStructuredData = function() end }
id = { Interface = {}, Font = {}, Component = {}, Sprite = {} }
config = { Font = { FromID = function() return nil end } }
ui = { Interfaces = { GetComponent = function() return nil end, GetInterface = function() return nil end },
    ComponentType = { LABEL = 4 } }

local printed = {}
local realPrint = print
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

local modules = { Capture = { documentNames = function() return { "BOOK_BIG (960)" } end }, OptionButtons = {},
    ChatHeads = { cameras = { npc = { yaw = 30, pitch = 10, size = 0.5, shift = -200, height = 100 },
        player = { yaw = 23, pitch = 5, size = 0.65, shift = 250, height = 200 } }, refreshCameras = function() end },
    Reader = {}, PrettyUI = {}, WindowStyle = {} }
local Debug = require("src/debug/debug")
Debug.install(modules)
print = realPrint

-- Every module's hooks set.
assert(type(modules.Capture.debug.log) == "function" and type(modules.Capture.debug.layout) == "function"
    and type(modules.Capture.debug.style) == "function", "capture's hooks")
assert(type(modules.OptionButtons.debug.log) == "function" and type(modules.OptionButtons.debug.dump) == "function"
    and type(modules.OptionButtons.debug.layout) == "function" and modules.OptionButtons.debug.showMoved == false,
    "the option buttons' hooks")
assert(type(modules.ChatHeads.debug.log) == "function", "the chat heads' log")
assert(type(modules.Reader.debug.log) == "function" and type(modules.Reader.debug.settings) == "function", "the reader's hooks")
assert(subscribed["read_later_debug"], "its own draw handler")
assert(printed[1] and printed[1]:find("watching for documents in: BOOK_BIG (960)", 1, true), "the documents watched, logged")

-- The debug settings: the probe's buttons, and the camera sliders changing the chat heads' cameras.
local added, sliders = {}, {}
local page = {
    AddTitle = function(_, text) added[#added + 1] = text end,
    AddText = function(_, text) added[#added + 1] = text return { content = text } end,
    AddSimpleButton = function(_, label) added[#added + 1] = label end,
    AddSlider = function(_, o) sliders[#sliders + 1] = o end,
}
modules.Reader.debug.settings(page)
local all = table.concat(added, "|")
assert(all:find("Debug|", 1, true) and all:find("|Watch|Probe|", 1, true), "the probe's buttons: " .. all)
assert(#sliders == 10, "five sliders a side: " .. #sliders)
printed = {}
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
sliders[1].onChange(nil, 40)
print = realPrint
assert(modules.ChatHeads.cameras.npc.yaw == 40, "a slider changes its camera")
assert(printed[1] and printed[1]:find("chat head cameras: npc = { yaw = 40", 1, true), "and the numbers are logged")

-- Shut down: its draw handler gone.
Debug.shutdown()
assert(unsubscribed["read_later_debug"], "its draw handler unsubscribed")
print("ok")
