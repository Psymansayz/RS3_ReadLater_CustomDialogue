-- Windows without title bars: moved by a grip on their top border (no top resize handle there),
-- off while hidden, locked or ghosted, gone when detached. And the tabs have no hover cursor.
local CompMT = {}
CompMT.__index = {
    SetPos = function(s, x, y) s.x, s.y = x, y; s.xyGlobal = { x = x, y = y } end,
    SetSize = function(s, w, h, wa, ha)
        s.width = (wa and wa > 0) and 1920 or w
        s.height = (ha and ha > 0) and 1080 or h
    end,
    Subscribe = function(s, hook, fn) s.hooks = s.hooks or {} s.hooks[hook] = fn end,
    Destroy = function(s) s.destroyed = true end,
    MoveToFront = function(s) s.raised = (s.raised or 0) + 1 end,
}
local function comp(parent)
    return setmetatable({ x = 0, y = 0, width = 100, height = 100, hidden = false, parent = parent,
        xyGlobal = { x = 0, y = 0 },
        opConfig = { ClearOpCursors = function() end, SetOpCursor = function(s, i, c) s.cursor = c end },
        cursorConfig = {} }, CompMT)
end
local names = setmetatable({}, { __index = function(_, k) return k end })
ui = { Hook = names, Layer = { new = comp }, Interfaces = { GetInterface = function() return {} end } }
id = { Component = {} }
config = { Cursor = { TOPLEVEL_V2_MOVE = { id = 77 } } }
local locked = false
var = { VarPlayer = setmetatable({}, { __index = function(_, k)
    if k == "TOPLEVEL_V2_CUSTOMIZATION_LOCK" then return { value = locked and 1 or 0 } end
    return { value = 0 }
end }) }
local mouse = { x = 0, y = 0 }
Mouse = { GetPosition = function() return { x = mouse.x, y = mouse.y } end }

ROOT = package.path:match("^(.-)/%?%.lua")
local WindowStyle = require("src/ui/window_style")

local fails = 0
local function check(cond, msg)
    if not cond then fails = fails + 1 print("FAIL: " .. msg) else print("ok: " .. msg) end
end

local parent = comp(nil)
parent.width, parent.height = 1920, 1080
local refreshed = 0
local window = { parent = parent, root = comp(parent), background = comp(parent),
    resize = { Refresh = function() refreshed = refreshed + 1 end },
    _SyncOverlays = function(self) self.synced = true end,
    dragBounds = { RememberPosition = function(self) self.remembered = true end } }
window.root:SetPos(200, 300)
window.root.width, window.root.height = 400, 500
WindowStyle.attach(window)

local grip = WindowStyle.addMoveGrip(window)
check(grip ~= nil and window.moveGrip == grip, "grip made")
check(WindowStyle.addMoveGrip(window) == grip, "made once")
check(window.resize.moveByTop == true and refreshed > 0, "top resize handle dropped (moveByTop, handles refreshed)")
local layer = grip.layer
check(layer.x == 216 and layer.y == 295, "over the top border, between the corners: " .. layer.x .. "," .. layer.y)
check(layer.width == 368 and layer.height == 13, "size " .. layer.width .. "x" .. layer.height)
check(layer.cursorConfig.mouseOverCursor == 77, "move cursor")
check(layer.hidden == false, "shown")

-- Drag: press at interface (250, 298), at 1.5x screen scale.
layer.xyGlobal = { x = 216, y = 295 }
mouse.x, mouse.y = 250 * 1.5, 298 * 1.5
layer.hooks.ONCLICK(layer, 34, 3)
mouse.x, mouse.y = 300 * 1.5, 258 * 1.5
layer.hooks.ONHOLD(layer)
check(layer.width == 1920 and layer.height == 1080, "covers the screen while dragging")
check(window.root.x == 250 and window.root.y == 260, "window moved: " .. window.root.x .. "," .. window.root.y)
check(window.synced == true, "overlays synced")
mouse.x, mouse.y = -500, -500
layer.hooks.ONHOLD(layer)
check(window.root.x == 0 and window.root.y == 0, "kept on the screen")
layer.hooks.ONRELEASE(layer)
check(window.dragBounds.remembered == true, "position remembered")
check(layer.x == 16 and layer.y == -5 and layer.width == 368, "back on the border")

-- Off while hidden or locked.
window.root.hidden = true
WindowStyle.tick()
check(layer.hidden == true, "hidden with the window")
window.root.hidden = false
WindowStyle.tick()
check(layer.hidden == false, "shown again")
window.root:SetPos(100, 100)
WindowStyle.tick()
check(layer.x == 116 and layer.y == 95, "follows the window")
-- Raised every frame (something in the layer covered it, while PrettyUI's handles, raised every tick, worked).
local raised = layer.raised or 0
WindowStyle.tick()
check((layer.raised or 0) > raised, "raised every frame")
window.root.hidden = true
WindowStyle.tick()
raised = layer.raised or 0
WindowStyle.tick()
check((layer.raised or 0) == raised, "not while hidden")
window.root.hidden = false
WindowStyle.tick()

-- Detached: gone, and the top handle back.
WindowStyle.detach(window)
check(layer.destroyed == true and window.moveGrip == nil and window.resize.moveByTop == nil, "removed on detach")

-- The reader's tabs: no hover cursor (PrettyUI's green arrow).
local src = io.open(ROOT .. "/src/ui/reader.lua"):read("a")
check(src:find("{ text = tab.label, hoverCursor = -1 }", 1, true) ~= nil, "tabs without hover cursor")
check(select(2, src:gsub("WindowStyle.addMoveGrip", "")) == 2, "reader and separate windows get grips")
local heads = io.open(ROOT .. "/src/ui/chat_heads.lua"):read("a")
check(heads:find("if noTitle then WindowStyle.addMoveGrip(panel.window, info.title) end", 1, true) ~= nil, "chat heads get grips")
assert(fails == 0, fails .. " checks failed")
print("ALL OK")
