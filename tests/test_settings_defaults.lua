-- Settings' defaults, and where the reader and the chat head panels start before they're moved.
local store = {}
PersistentDB = {
    GetStructuredData = function(_, k) return store[k] end,
    SetStructuredData = function(_, k, v) store[k] = v return true end,
}
-- The game's fonts are looked up once per session, so the fonts the game has are set before anything loads.
id = { VarPlayer = {}, Font = setmetatable({ NOTOSANS_19 = 119, NOTOSANS_21 = 121, CINZEL_15PT_BOLD = 140 },
    { __index = function() return -1 end }) }
config = { Font = { FromID = function() return { baseline = 0 } end } }

local Settings = require("src/data/settings")
Settings.onChanged = function() end
-- The game's full-screen dialogue option turned on or off, as the game's variable reports it.
local function setFullScreen(on)
    var = { VarPlayer = { OPTION_TOGGLE3 = { value = on and 1 << 23 or 0 } } }
    Settings.checkFullScreen()
end
Settings.load("x")
local v = Settings.values

assert(v.paragraphGap == 3, "paragraph spacing 3")
assert(v.chatHeadsAlwaysNpc == true and v.chatHeadsAlwaysPlayer == true, "both chat head panels always shown")
assert(v.chatHeadsAlways == nil, "no single always-show setting any more")
assert(v.chatHeadsFollow == true, "heads turn where their panel is")
assert(v.npcNameColours == true, "each NPC name its own colour")
assert(v.dialogueMode == "nativePlus", "the game's box replaced by Native +")
assert(v.pickOptionsInReader == nil and v.activeDialogueWindow == nil, "no separate replace and window settings")
assert(v.readerWindow.x == nil and v.readerWindow.y == nil, "the reader not placed yet")
assert(v.textColour == 0xFFFF00FF, "text yellow")
assert(v.messageColour == 0xF0BE79FF, "game message and narration titles: the gold of the game's box titles")
assert(v.playerColour == 0xCC66FFFF, "your name purple-magenta")
assert(v.optionColour == 0xFFFFFFFF, "options you can pick white")
assert(v.gameBackground == true, "the game's dialogue background picture")
assert(v.textSize == 20 and v.nameSize == 18, "text 20, names 18")
assert(v.textFamily == 1 and v.nameFamily == 7, "the game's dialogue box fonts: Noto Sans, names in Cinzel")
assert(v.boxTextColour == 0x000000FF, "the custom dialogue box's text black, as the game's box has it")
assert(v.shadow == nil, "no text shadow setting")
assert(v.captureChoices == nil, "no option lists setting: part of dialogue")
assert(v.searchColour == 0xFF3333FF, "search matches red")
assert(v.accentColour == 0xFF00FFFF, "NPC names and headings magenta")

-- The reader: in the middle of the screen.
local x, y, w, h = Settings.readerRect(1920, 1080)
assert(w == 440 and h == 520, "its size")
assert(x == 740 and y == 280, ("in the middle: %d,%d"):format(x, y))
-- The NPC's panel to its left, yours to its right, half way down it (8 apart).
x, y = Settings.headRect("npcHeadPanel", 1920, 1080)
assert(x == 740 - 8 - 180 and y == 280 + (520 - 200) / 2, ("NPC's on its left: %d,%d"):format(x, y))
x, y = Settings.headRect("playerHeadPanel", 1920, 1080)
assert(x == 740 + 440 + 8 and y == 440, ("yours on its right: %d,%d"):format(x, y))

-- Once the reader is moved, the panels start beside where it is (until they're moved themselves).
v.readerWindow = { x = 10, y = 20, width = 440, height = 520 }
x, y = Settings.readerRect(1920, 1080)
assert(x == 10 and y == 20, "the reader where it was left")
x = Settings.headRect("npcHeadPanel", 1920, 1080)
assert(x == 0, "kept on the screen at the left edge: " .. x)
v.npcHeadPanel = { x = 300, y = 400, width = 180, height = 200 }
x, y = Settings.headRect("npcHeadPanel", 1920, 1080)
assert(x == 300 and y == 400, "a panel where it was left")

-- A titled window left flush against the screen's edges (PrettyUI lets its border's transparent strip go past them):
-- kept there, not moved in by the strip. Past that, kept on the screen as before.
local EDGES = require("src/ui/window_style").TITLED_EDGES
x, y, w, h = Settings.fitToScreen(-2, 0, 440, 520, 1920, 1080, EDGES)
assert(x == -2 and y == 0, ("flush left and top: %d,%d"):format(x, y))
x, y = Settings.fitToScreen(1920 - 440 + 2, 1080 - 520 + 2, 440, 520, 1920, 1080, EDGES)
assert(x == 1482 and y == 562, ("flush right and bottom: %d,%d"):format(x, y))
x, y = Settings.fitToScreen(-50, -50, 440, 520, 1920, 1080, EDGES)
assert(x == -2 and y == 0, ("further out: brought back to the edge: %d,%d"):format(x, y))
x, y, w, h = Settings.fitToScreen(0, 0, 1930, 1090, 1920, 1080, EDGES)
assert(w == 1924 and h == 1082, ("as wide as the screen and its strips: %dx%d"):format(w, h))
x = Settings.fitToScreen(-2, 0, 180, 200, 1920, 1080)
assert(x == 0, "a window without the strips: on the screen")

-- A panel left where a bigger screen had room: brought back onto a smaller one.
v.npcHeadPanel = { x = 1800, y = 1000, width = 180, height = 200 }
x, y = Settings.headRect("npcHeadPanel", 1280, 720)
assert(x == 1280 - 180 and y == 720 - 200, ("kept on a smaller screen: %d,%d"):format(x, y))
-- What relies on reading the dialogue boxes is off while they aren't read, and replacing and the chat heads with
-- the game's full-screen boxes; the settings themselves kept, so each comes back as it was.
store["settings:x"] = { captureDialogueBoxes = false, dialogueMode = "custom" } -- (Native +, the default, shows no panels)
Settings.load("x")
assert(not Settings.replacing() and not Settings.customBoxOn() and not Settings.chatHeadsOn(), "boxes not read")
assert(Settings.values.dialogueMode == "custom" and Settings.values.chatHeadPanels, "the settings kept")
assert(Settings.dialogueMode() == "native", "the game's own box meanwhile")
Settings.set("captureDialogueBoxes", true)
assert(Settings.replacing() and Settings.customBoxOn() and Settings.chatHeadsOn(), "back on with it")
setFullScreen(true)
assert(not Settings.replacing() and not Settings.chatHeadsOn() and not Settings.customBoxOn(), "full-screen boxes")
setFullScreen(false)
assert(Settings.customBoxOn() and Settings.values.dialogueMode == "custom", "full-screen off again: as it was")
-- Each mode: replacing in all but the game's own; the custom dialogue box in its own and in Native +; the chat
-- head panels in all but Native + (which shows the heads in its box).
for _, case in ipairs({ { "native", false, false, true }, { "reader", true, false, true },
    { "custom", true, true, true }, { "nativePlus", true, true, false } }) do
  Settings.set("dialogueMode", case[1])
  assert(Settings.replacing() == case[2] and Settings.customBoxOn() == case[3]
    and Settings.chatHeadsOn() == case[4] and Settings.nativePlus() == (case[1] == "nativePlus"), case[1])
end
Settings.set("dialogueMode", "custom")
-- Restored to the defaults: every setting (window places too), saved at once; whether the reader is
-- open, the game's dialogue style as seen and the closed welcome panel kept.
Settings.set("textColour", 0x112233FF)
Settings.set("textSize", 30)
Settings.set("readerWindow", { x = 5, y = 6, width = 700, height = 800 })
Settings.set("separateDialogue", true)
Settings.set("readerOpen", false)
Settings.set("welcomeDismissed", true)
Settings.restoreDefaults()
v = Settings.values
assert(v.textColour == 0xFFFF00FF and v.textSize == 20 and v.separateDialogue == false, "back to the defaults")
assert(v.readerWindow.x == nil and v.readerWindow.width == 440, "the reader's place and size too")
assert(v.readerOpen == false and v.welcomeDismissed == true, "the reader's open state and the welcome panel kept")
assert(store[next(store)] ~= nil, "saved")
Settings.load("x")
assert(Settings.values.textSize == 20 and Settings.values.readerOpen == false, "saved as restored")
-- With the game's full-screen dialogue boxes: not a setting, so kept, and replacing off with them.
setFullScreen(true)
Settings.restoreDefaults()
assert(Settings.fullScreenDialogue == true and not Settings.replacing(), "replacing off")
-- Restored while a dialogue box is up: the Dialogue box mode and reading the boxes can't change, so they're kept.
setFullScreen(false)
Settings.set("dialogueMode", "native")
Settings.set("captureDialogueBoxes", false)
Settings.restoreDefaults(true)
assert(Settings.values.dialogueMode == "native" and Settings.values.captureDialogueBoxes == false
  and Settings.values.textSize == 20, "the mode and reading kept, the rest restored")
Settings.restoreDefaults()
assert(Settings.values.dialogueMode == "nativePlus" and Settings.values.captureDialogueBoxes == true,
  "with no box up, back to their defaults")
-- The reader chosen while the game uses full-screen boxes: kept, but not replacing; and the game's style is never
-- saved.
store["settings:x"] = { dialogueMode = "reader" }
Settings.load("x")
setFullScreen(true)
assert(Settings.values.dialogueMode == "reader" and not Settings.replacing(), "kept, not replacing")
Settings.set("textSize", 22)
Settings.flush()
assert(store["settings:x"].gameFullScreenDialogue == nil and store["settings:x"].fullScreenDialogue == nil,
  "the game's style not saved")
setFullScreen(false)
-- Old saves checked at load: a font no longer offered is replaced by the first family the game has.
store["settings:x"] = { textFamily = 99, nameFamily = 98, textSize = 16, conversationsKept = 150, paragraphGap = 2.5 }
Settings.load("x")
v = Settings.values
assert(v.textFamily == 1 and v.nameFamily == 1, "unlisted fonts: the first family the game has")
assert(Settings.textFamily().id == 1 and Settings.nameFamily().id == 1, "their families")
assert(v.textSize == 16 and v.conversationsKept == 150, "numbers as saved")
assert(v.paragraphGap == 2.5, "a real fraction kept")
assert(v.conversationsKept == 150, "conversations kept: as saved")

-- Fonts: an unknown id.Font name reads -1 in the game, so it isn't taken for a font. Noto Sans 20 is
-- missing here: the nearest size the game has is used instead.
store["settings:x"] = { textFamily = 1, textSize = 20 }
Settings.load("x")
local font = Settings.textFont(false)
assert(font.id == 119 and font.size == 19, ("the nearest size the game has: %d at %d"):format(font.id, font.size))
local fontAt = require("tests/locals")(require("src/data/fonts"), "fontAt")
assert(fontAt("NO_SUCH_FONT", 16) == nil, "an unknown name: no font")
assert(Settings.textFont(false) == font, "looked up once (the same font)")
-- A family the game has none of is replaced by the first family it has.
store["settings:x"] = { textFamily = 6 }
Settings.load("x")
assert(Settings.values.textFamily == 1 and Settings.textFont(false).id == 119, "Palatino missing: Noto Sans")
-- Each character's settings their own.
for k in pairs(store) do store[k] = nil end
Settings.load("Alice")
Settings.set("conversationsKept", 0)
Settings.flush() -- (saved before the plugin restarts for another character)
Settings.load("Bob")
assert(store["settings:Alice"].conversationsKept == 0, "Alice's saved under her name")
assert(Settings.values.conversationsKept == Settings.KEEP_MAX, "Bob's his own: the default")
Settings.load("Alice")
assert(Settings.values.conversationsKept == 0, "Alice's back")
-- Saves wait until the delay goes by without another change; a flush saves at once, in place of the waiting save.
local Later = require("src/later")
local saves = 0
PersistentDB.SetStructuredData = function(_, k, v) store[k] = v saves = saves + 1 return true end
Settings.set("paragraphGap", 4)
Later.onFrame(2)
Settings.set("paragraphGap", 5)
Later.onFrame(2)
assert(saves == 0, "still changing")
Later.onFrame(1.5)
assert(saves == 1, "saved once quiet")
Settings.set("paragraphGap", 6)
Settings.flush()
assert(saves == 2 and store["settings:Alice"].paragraphGap == 6, "flushed")
Later.onFrame(5)
assert(saves == 2, "the waiting save dropped")
print("ok")
