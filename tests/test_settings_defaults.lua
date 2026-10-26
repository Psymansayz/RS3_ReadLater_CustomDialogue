-- Settings' defaults, and where the reader and the chat head panels start before they're moved.
local store = {}
PersistentDB = {
    GetStructuredData = function(_, k) return store[k] end,
    SetStructuredData = function(_, k, v) store[k] = v return true end,
}
id = { Font = {} }
config = { Font = { FromID = function() return nil end } }

local Settings = require("src/settings")
Settings.load()
local v = Settings.values

assert(v.paragraphGap == 3, "paragraph spacing 3")
assert(v.chatHeadsAlwaysNpc == true and v.chatHeadsAlwaysPlayer == true, "both chat head panels always shown")
assert(v.chatHeadsAlways == nil, "no single always-show setting any more")
assert(v.chatHeadsFollow == true, "heads turn where their panel is")
assert(v.npcNameColours == true, "each NPC name its own colour")
assert(v.pickOptionsInReader == true, "replace native dialogue UI")
assert(v.activeDialogueWindow == true, "the current dialogue in its own window")
assert(v.window.x == nil and v.window.y == nil, "the reader not placed yet")
assert(v.textColour == 0xFFFF00FF, "text yellow")
assert(v.playerColour == 0xCC66FFFF, "your name purple-magenta")
assert(v.optionColour == 0x0007FFFF, "options you can pick blue")
assert(v.size == 20 and v.nameSize == 18, "text 20, names 18")
assert(v.family == 1 and v.nameFamily == 3, "Noto Sans, names in Noto Sans Bold")
assert(v.shadow == nil, "no text shadow setting")
assert(v.captureChoices == nil, "no option lists setting: part of dialogue")
assert(v.searchColour == 0xFF3333FF, "search matches red")
assert(v.accentColour == 0xFF00FFFF, "NPC names and headings magenta")

-- The reader: in the middle of the screen.
local x, y, w, h = Settings.readerRect(1920, 1080)
assert(w == 440 and h == 520, "its size")
assert(x == 740 and y == 280, ("in the middle: %d,%d"):format(x, y))
-- The NPC's panel to its left, yours to its right, half way down it (8 apart).
x, y = Settings.headRect("npcHeadWindow", 1920, 1080)
assert(x == 740 - 8 - 180 and y == 280 + (520 - 200) / 2, ("NPC's on its left: %d,%d"):format(x, y))
x, y = Settings.headRect("playerHeadWindow", 1920, 1080)
assert(x == 740 + 440 + 8 and y == 440, ("yours on its right: %d,%d"):format(x, y))

-- Once the reader is moved, the panels start beside where it is (until they're moved themselves).
v.window = { x = 10, y = 20, width = 440, height = 520 }
x, y = Settings.readerRect(1920, 1080)
assert(x == 10 and y == 20, "the reader where it was left")
x = Settings.headRect("npcHeadWindow", 1920, 1080)
assert(x == 0, "kept on the screen at the left edge: " .. x)
v.npcHeadWindow = { x = 300, y = 400, width = 180, height = 200 }
x, y = Settings.headRect("npcHeadWindow", 1920, 1080)
assert(x == 300 and y == 400, "a panel where it was left")

-- No screen size known: where the reader used to start, nothing broken.
v.window = { width = 440, height = 520 }
x, y = Settings.readerRect(nil, nil)
assert(x == 80 and y == 80, "fallback place")
x, y = Settings.headRect("playerHeadWindow", nil, nil)
assert(type(x) == "number" and type(y) == "number", "a panel placed too")
-- Saved with replace native dialogue UI on but dialogue not captured: dialogue captured (it has to be).
store.settings = { pickOptionsInReader = true, captureDialogue = false }
Settings.load()
assert(Settings.values.captureDialogue == true, "dialogue captured with replace on")
store.settings = { pickOptionsInReader = false, captureDialogue = false }
Settings.load()
assert(Settings.values.captureDialogue == false, "left off with replace off")
print("ok")
