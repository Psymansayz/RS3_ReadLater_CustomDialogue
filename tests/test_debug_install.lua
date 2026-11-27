-- Debug builds: src/debug/debug.lua fills the debug hooks (src/dev.lua), with no per-frame handler; release
-- builds (no install) leave src/dev.lua's table empty, and the plugin runs without the folder.
local subscribed, unsubscribed = {}, {}
local function event() return {
    Subscribe = function(name) subscribed[name] = true end,
    Unsubscribe = function(name) unsubscribed[name] = true end,
} end
Event = setmetatable({}, { __index = function(t, k) local e = event() rawset(t, k, e) return e end })
PersistentDB = { Delete = function() end, GetStructuredData = function() return nil end, SetStructuredData = function() end }
-- The interface names' scans counted: one at install, for document windows missing from the list (DOCSCAN); the
-- probe's when it's first used.
local scans = 0
id = { Interface = setmetatable({}, { __pairs = function(t) scans = scans + 1 return next, t, nil end }), Font = setmetatable({}, { __index = function() return -1 end }),
    Component = {}, Sprite = {} }
config = { Font = { FromID = function() return nil end } }
ui = { Interfaces = { GetComponent = function() return nil end, GetInterface = function() return nil end },
    ComponentType = { LABEL = 4 } }

local printed = {}
local realPrint = print
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

package.loaded["src/data/document_windows"] = { common = { "BOOK_BIG" }, scanned = { "GONE_SCROLL" } }
id.Interface.BOOK_BIG = 960 -- (GONE_SCROLL unknown to the game: left out)
package.loaded["src/ui/chat_heads"] = { rebuild = function() end }
local Dev = require("src/dev")
assert(next(Dev) == nil, "no hooks before the install (as in a release build)")
local Debug = require("src/debug/debug")
Debug.install()
print = realPrint

-- Every hook set.
assert(type(Dev.log) == "function", "the log")
assert(type(Dev.capture.layout) == "function"
    and type(Dev.capture.documentParts) == "function", "capture's hooks")
assert(Dev.optionButtons.showMoved == false, "the option buttons' settings")
assert(type(Dev.reader.settings) == "function", "the reader's hooks")
assert(next(subscribed) == nil, "no events subscribed until the probe watches")
assert(scans == 1, "the interface names scanned once at install, for unlisted documents")
assert(printed[1] and printed[1]:find("watching for documents in: BOOK_BIG (960)", 1, true), "the documents watched, logged")

-- The debug settings: the probe's buttons, and the camera sliders changing the chat heads' cameras.
local added, sliders = {}, {}
local page = {
    AddTitle = function(_, text) added[#added + 1] = text end,
    AddText = function(_, text) added[#added + 1] = text return { content = text } end,
    AddSimpleButton = function(_, label) added[#added + 1] = label end,
    AddSlider = function(_, o) sliders[#sliders + 1] = o end,
}
Dev.reader.settings(page)
local all = table.concat(added, "|")
assert(all:find("Debug|", 1, true) and all:find("|Watch|Probe|", 1, true), "the probe's buttons: " .. all)
assert(#sliders == 10, "five sliders a side: " .. #sliders)
printed = {}
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
sliders[1].onChange(nil, 40)
print = realPrint
assert(require("src/ui/head_view").CAMERAS.npc.yaw == 40, "a slider changes its camera")
assert(printed[1] and printed[1]:find("chat head cameras: npc = { yaw = 40", 1, true), "and the numbers are logged")

-- The probe's Watch: its events subscribed only while it is on.
Debug.shutdown()
assert(next(unsubscribed) == nil, "nothing to unsubscribe when it never watched")
local Probe = require("src/debug/probe")
print = function() end
Probe.watch(true)
assert(subscribed["read_later_probe"], "watching: subscribed")
assert(scans == 2, "the interface names scanned when the probe first watches")
Probe.watch(true)
assert(scans == 2, "and only once")
Probe.watch(false)
assert(unsubscribed["read_later_probe"], "stopped: unsubscribed")
print = realPrint
print("ok")
