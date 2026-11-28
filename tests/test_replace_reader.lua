-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")({ sampleLines = true, lineCount = function(size, text, width)
    -- (text wrapped at 7 a character, at least 70 across, but for short text: one line)
    local lines = (type(text) == "string" and #text > 200) and math.ceil(#text * 7 / math.max(70, width or 0)) or 1
    return (size + 4) * lines, lines
end })
local windows, pages, page, screen, spriteNames = F.windows, F.pages, F.page, F.screen, F.spriteNames
local Settings, History, Reader = F.Settings, F.History, F.Reader
Settings.values.dialogueMode = "reader" -- (written when this defaulted to off)
F.init()
F.Settings.values.optionButtons = false -- (plain options, as these checks were written for)

-- "Replace native dialogue UI" on, no window of its own for the current dialogue: the reader, where it's
-- picked (the game's box under it), is fully opaque; and a dialogue beginning brings up its tab.
local OptionButtons = package.loaded["src/game/option_buttons"]
require("src/data/settings").values.dialogueMode = "reader"
Settings.values.dialogueMode = "reader"
local inProgress = false
require("src/game/capture").inConversation = function() return inProgress end
local BoxStateStub = require("src/game/box_state")
local boxRecentlyUp = BoxStateStub.recentlyUp
BoxStateStub.recentlyUp = function() return inProgress or boxRecentlyUp() end -- (its box up while it goes)
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
local reader
for i = #windows, 1, -1 do if not windows[i].destroyed and windows[i].title == "Read Later" then reader = windows[i] break end end
assert(reader.opaqueOn == true, "opaque")
-- The game's box under it: no X (closing it mid-dialogue would leave the box laid out for the reader).
assert(F.covered ~= nil and reader.closeHidden == true, "no X while the box is under the reader")
local coveringWas = package.loaded["src/game/option_buttons"].covering
package.loaded["src/game/option_buttons"].covering = function() return false end
Reader.tick(0.1)
assert(reader.closeHidden == false, "X back once the box is gone")
package.loaded["src/game/option_buttons"].covering = coveringWas
Reader.tick(0.1)
-- On the Books tab when a dialogue begins: the Dialogue tab comes up.
local tabsOptions = tabsMade[#tabsMade]
tabsOptions.onChange(nil, 2)
Reader.tick(0.1)
assert(F.covered ~= nil and reader.closeHidden == false, "the Books tab can still be closed with the box under it")
inProgress = true
Reader.conversationChanged()
local dialogueView = require("src/ui/reader_state").flows.dialogue.view
assert(dialogueView ~= nil and dialogueView.stick == true, "scrolled to the newest dialogue as it comes up")
Reader.tick(0.1)
assert(tabsOptions.shown == 1, "the Dialogue tab brought up: " .. tostring(tabsOptions.shown))
assert(reader.closeHidden == true, "no X again on the Dialogue tab")
-- Only as it begins: the player can go to another tab during it.
tabsOptions.shown = nil
tabsOptions.onChange(nil, 2)
for _ = 1, 3 do Reader.tick(0.1) end
assert(tabsOptions.shown == nil, "left on the tab picked during it")
inProgress = false
Reader.tick(0.1)
-- The setting off: the game's transparency again, and tabs left alone.
Settings.values.dialogueMode = "native" -- (the box not replaced)
Reader.settingsChanged(nil) -- (the windows' opacity worked out again; not the mode's own reactions, a rebuild)
Reader.tick(0.1)
assert(reader.opaqueOn == false, "following the game's transparency")
inProgress = true
Reader.tick(0.1)
assert(tabsOptions.shown == nil, "no tab change with it off")
inProgress = false
Reader.tick(0.1)
-- With the current dialogue's own window: that window has the box, the reader doesn't change.
require("src/data/settings").values.dialogueMode = "reader"
Settings.values.dialogueMode = "window"
Reader.tick(0.1)
assert(reader.opaqueOn == false, "not the reader with the dialogue's own window")
inProgress = true
Reader.tick(0.1)
assert(tabsOptions.shown == nil, "no tab change with the dialogue's own window")

tabsOptions.onChange(nil, 1) -- (the Dialogue tab shown again: only a page on screen is drawn)
-- The dialogue in progress's panel, standing in for the game's box: in the current dialogue window's
-- background (fully opaque); the others as usual.
local function fills()
    local t = {}
    for _, c in ipairs(pages[1].content.children) do
        if not c.destroyed and c.fill == true then t[#t + 1] = c.rgba end
    end
    return t
end
local function count(list, colour) local n = 0 for _, c in ipairs(list) do if c == colour then n = n + 1 end end return n end
local backdrop = (Settings.values.activeBackground & 0xFFFFFF00) | 0xFF
Settings.values.dialogueMode = "reader"
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
local f = fills()
assert(count(f, backdrop) == 1, "one panel in the dialogue window's background: " .. count(f, backdrop))
assert(count(f, 0xFFFFFF0D) == #f - 1, "the others as usual")
-- Its X hovered and left: back to that colour, not the usual one.
for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and c.fill == true and c.rgba == backdrop then
        c.hooks.ONMOUSELEAVE(c)
        assert(c.rgba == backdrop, "kept after the mouse leaves")
    end
end
-- The dialogue over: as usual.
inProgress = false
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(count(fills(), backdrop) == 0, "as usual once it's over")
-- The game's background picture chosen: stretched over that panel (its fill in the picture's tone), on no other.
local function pictures()
  local found = {}
  for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and spriteNames[c.spriteID] == "RS3_UI_DIALOGUE_BACKGROUND" then found[#found + 1] = c end
  end
  return found
end
Settings.values.gameBackground = true
inProgress = true
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
local shown = pictures()
assert(#shown == 1 and shown[1].isTiling == false, "one picture, stretched: " .. #shown)
local tone = nil
for _, c in ipairs(pages[1].content.children) do
  if not c.destroyed and c.fill == true and c.rgba == Settings.GAME_BACKGROUND_TONE then tone = c end
end
assert(tone ~= nil and shown[1].width == tone.width and shown[1].height == tone.height and shown[1].y == tone.y,
  "over the panel, as big")
Settings.values.gameBackground = false
inProgress = false
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#pictures() == 0, "gone with the dialogue")
-- With the dialogue's own window on: as usual (that window stands in for the box).
inProgress = true
Settings.values.dialogueMode = "window"
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(count(fills(), backdrop) == 0, "as usual with its own window")

-- A box to continue on screen, continued from the reader: the full-screen dialogue box's continue arrow (the game's
-- sprite) at the end of the dialogue's panel, at its bottom right. (Kept hidden while the game's continue button is
-- away, so the button coming and going only shows or hides it.)
local arrowSprite = id.Sprite.BUTTON_ARROW_DIALOGUE_NEXT
local function arrows()
    local found = {}
    for _, c in ipairs(pages[1].content.children) do
        if not c.destroyed and not c.hidden and c.spriteID == arrowSprite then found[#found + 1] = c end
    end
    return found
end
Settings.values.dialogueMode = "reader"
-- (a long conversation: the arrow goes with the line being spoken, not the whole of it)
for n = 1, 8 do History.addLine({ role = "npc", speaker = "Bob", text = "More about axes, part " .. n .. "." }, false) end
History.addLine({ role = "npc", speaker = "Bob", text = "And that's all about axes." }, false)
Reader.dialogueChanged()
pages[1]._scroll.height = 5000 -- (all of the page in view)
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 0, "no arrow before the continue button shows")
CONTINUE_SHOWING = true
local State = require("src/ui/reader_state")
State.pending.dialogue = false
require("src/game/box_state").onContinueChanged()
assert(not State.pending.dialogue, "the continue button showing doesn't draw the Dialogue tab again")
local found = arrows()
assert(#found == 1, "the arrow: " .. #found)
for _ = 1, 3 do Reader.tick(0.5) end
-- At the right of the dialogue's panel (its stand-in background), 8 above its bottom, 3 lines of text tall and as
-- wide (or, in a shorter panel, all of it but 8 above and below), however long the conversation or its lines.
local function findPanel()
    local found
    for _, c in ipairs(pages[1].content.children) do
        if not c.destroyed and c.fill == true and c.rgba == backdrop then found = c end
    end
    return found
end
local function lowest(content)
    local found
    for _, c in ipairs(pages[1].content.children) do
        if not c.destroyed and c.content == content and (found == nil or c.y > found.y) then found = c end
    end
    return found
end
local panel = findPanel()
assert(panel ~= nil, "the dialogue's panel")
local arrow = found[1]
assert(arrow.x + arrow.width == panel.x + panel.width - 10, ("10 in from its right edge: %d vs %d"):format(arrow.x + arrow.width, panel.x + panel.width))
local textLine = lowest("Axes!").height -- (one line of text)
local function arrowTall(p) return math.min(textLine * 3, p.height - 16) end
assert(arrow.height == arrowTall(panel) and arrow.width == arrow.height,
    ("3 lines tall, square: %dx%d vs %d"):format(arrow.width, arrow.height, arrowTall(panel)))
assert(arrow.y + arrow.height == panel.y + panel.height - 8, "8 above its bottom")
-- Half see-through, clicks go through it, and drawn behind the panel's text (made before it).
assert(arrow.alpha == 0.5 and arrow.clickthrough == true, "see-through, clicks through")
local children = pages[1].content.children
local arrowAt
for index, c in ipairs(children) do if c == arrow then arrowAt = index end end
for index, c in ipairs(children) do
    if not c.destroyed and type(c.content) == "string" and c.y >= panel.y and c.y < panel.y + panel.height then
        assert(index > arrowAt, "the text drawn over the arrow: " .. c.content)
    end
end
-- No expand arrow on it: it's always expanded while it's the dialogue in progress picked here.
local expand = id.Sprite.RS3_ICON_DIRECTION_DOWN_32PX_2
for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and c.spriteID == expand and c.y >= panel.y and c.y < panel.y + panel.height then
        error("an expand arrow on the dialogue in progress")
    end
end
-- No room kept for it: the lines take the panel's whole width (8 in from its right), behind it.
local behind = lowest("And that's all about axes.")
assert(behind.x + behind.width == panel.x + panel.width - 8 and behind.x + behind.width > arrow.x,
    ("the last line behind the arrow: %d vs %d"):format(behind.x + behind.width, panel.x + panel.width))
for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and type(c.content) == "string" and c.y >= panel.y and c.y < panel.y + panel.height then
        assert(c.x + c.width <= panel.x + panel.width - 8, "a line inside the panel: " .. c.content)
    end
end
-- It keeps to the page's right edge as the window is resized (before the page is laid out again): anchored to the
-- right of the content.
assert(arrow.anchorX ~= nil and arrow.anchorX[2] == 1.0
    and arrow.anchorX[1] + pages[1]._scroll.contentWidth == arrow.x, "anchored to the content's right edge")
-- An option picked last: its "i" at the panel's right (the arrow behind it too), its text clear of the "i".
History.addLine({ role = "choice", speaker = "Zezima", text = "Select an Option", options = { "Yes.", "No." } }, false)
local choice = History.currentConversation().lines[#History.currentConversation().lines]
choice.chosen = 1
History.lineChanged(choice)
Reader.dialogueChanged()
require("src/game/box_state").onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
arrow = arrows()[1]
local info = id.Sprite.RS3_ICON_INFO_21PX_2
local icon
for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and c.spriteID == info and (icon == nil or c.y > icon.y) then icon = c end
end
local picked = lowest("1. Yes.")
assert(icon and picked, "the picked option and its i")
panel = findPanel()
assert(icon.x + icon.width == panel.x + panel.width - 8,
    ("the i at the panel's right: %d vs %d"):format(icon.x + icon.width, panel.x + panel.width))
assert(picked.x + picked.width <= icon.x, ("the option clear of the i: %d vs %d"):format(picked.x + picked.width, icon.x))
-- A line wrapped onto many lines (a narrow window): still 3 lines tall, against the panel's bottom.
History.addLine({ role = "npc", speaker = "Hans", text = string.rep("Words go on and on. ", 40) }, false)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
arrow, panel = arrows()[1], findPanel()
local long = lowest(string.rep("Words go on and on. ", 40))
assert(long ~= nil and long.height > textLine * 3, "wrapped onto more than 3 lines: " .. tostring(long and long.height))
assert(arrow.height == textLine * 3 and arrow.y + arrow.height == panel.y + panel.height - 8, "3 lines, 8 above the bottom")
-- A panel shorter than 3 lines and its space (a new conversation's first line): as tall as it leaves, 8 above and
-- below.
History.addLine({ role = "npc", speaker = "Hans", text = "Hi." }, true)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
arrow, panel = arrows()[1], findPanel()
assert(arrow ~= nil and panel ~= nil, "the arrow and the panel")
if panel.height - 16 < textLine * 3 then
    assert(arrow.y == panel.y + 8 and arrow.y + arrow.height == panel.y + panel.height - 8,
        ("8 above and below: %d..%d in %d..%d"):format(arrow.y, arrow.y + arrow.height, panel.y, panel.y + panel.height))
end
-- Hidden by its setting: gone, and back when it's shown again.
Settings.values.hideContinueArrow = true
Reader.settingsChanged("hideContinueArrow")
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 0, "hidden by its setting")
Settings.values.hideContinueArrow = false
Reader.settingsChanged("hideContinueArrow")
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 1, "shown again")
-- Options instead (no box to continue): gone, without drawing the tab again.
CONTINUE_SHOWING = false
State.pending.dialogue = false
require("src/game/box_state").onContinueChanged()
assert(#arrows() == 0 and not State.pending.dialogue, "none with options up")
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 0, "none with options up")
-- Replace off: none, and the continue button coming then draws nothing.
CONTINUE_SHOWING = true
Settings.values.dialogueMode = "native" -- (the box not replaced)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 0, "none with replace off")
require("src/game/box_state").onContinueChanged()
assert(#arrows() == 0 and not State.pending.dialogue, "nothing drawn for it with replace off")
-- The current dialogue's own window on: not in the reader (in that window instead).
require("src/data/settings").values.dialogueMode = "reader"
Settings.values.dialogueMode = "window"
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 0, "not in the reader with its own window")
CONTINUE_SHOWING = false
-- The game's box laid under the window every frame while a box is up (OptionButtons.cover and placeAll skip what's
-- already in place); with no box up (and nothing laid under a window), nothing is looked at.
Settings.values.dialogueMode = "reader"
local noBox = Reader.boxOnScreen
Reader.boxOnScreen = function() return 1184 end
local DialogueFlash = require("src/ui/dialogue_flash")
local flashWas = DialogueFlash.tick
DialogueFlash.tick = function() end -- (the Dialogue tab's flash, not tested here)
local calls = COVER_CALLS
for _ = 1, 10 do Reader.tick(0.02) end
assert(COVER_CALLS == calls + 10, "a box up: laid every frame: " .. (COVER_CALLS - calls))
Reader.boxOnScreen = function() return nil end
local coveringWas = OptionButtons.covering
OptionButtons.covering = function() return false end
for _ = 1, 3 do Reader.tick(0.02) end -- (the window's X shown again: closeHiddenWindow let go)
calls = COVER_CALLS
for _ = 1, 10 do Reader.tick(0.02) end
assert(COVER_CALLS == calls, "no box: nothing laid")
OptionButtons.covering = coveringWas
Reader.boxOnScreen = noBox
DialogueFlash.tick = flashWas
-- A cutscene: the reader hidden, unless it's where the dialogue is picked and a dialogue box is up; shown again
-- once it ends.
local boxWas = Reader.boxOnScreen
Reader.boxOnScreen = function() return nil end
inProgress = false -- (only the box decides from here)
tabsMade[#tabsMade].onChange(nil, 1) -- (on the Dialogue tab, where the dialogue is picked)
require("src/game/cutscene").playing = true require("src/ui/reader_state").Reader.cutsceneChanged()
for _ = 1, 10 do Reader.tick(0.02) end
assert(reader.root.hidden == true, "hidden for the cutscene")
Reader.boxOnScreen = function() return 1184 end
Reader.tick(0.02)
assert(reader.root.hidden == false, "a dialogue box up during it: back, as the dialogue is picked in it")
Reader.boxOnScreen = function() return nil end
Reader.tick(0.02)
assert(reader.root.hidden == false, "between one box and the next: kept up a moment (no blink)")
for _ = 1, 10 do Reader.tick(0.02) end
assert(reader.root.hidden == true, "the box gone: hidden again")
require("src/game/cutscene").playing = false require("src/ui/reader_state").Reader.cutsceneChanged()
Reader.tick(0.02)
assert(reader.root.hidden == false, "the cutscene over: shown again")
-- On another tab, the Dialogue tab still in the reader: kept up for the box, as on the Dialogue tab.
local flashing = DialogueFlash.tick
DialogueFlash.tick = function() end -- (the Dialogue tab's flash: not what's tested here)
tabsMade[#tabsMade].onChange(nil, 2)
require("src/game/cutscene").playing = true require("src/ui/reader_state").Reader.cutsceneChanged()
Reader.boxOnScreen = function() return 1188 end
Reader.tick(0.02)
assert(reader.root.hidden == false, "another tab, the Dialogue tab open: kept up")
-- The Dialogue tab closed with the reader's X (the reader's tabs without it): hidden for the cutscene, box or not.
local ReaderState = require("src/ui/reader_state")
local tabKeys = ReaderState.tabKeys
ReaderState.tabKeys = { "books", "settings" }
-- (the windows set again, as a cutscene starting does)
require("src/game/cutscene").playing = false require("src/ui/reader_state").Reader.cutsceneChanged()
Reader.tick(0.02)
require("src/game/cutscene").playing = true require("src/ui/reader_state").Reader.cutsceneChanged()
Reader.tick(0.02)
assert(reader.root.hidden == true, "the Dialogue tab closed: hidden")
require("src/game/cutscene").playing = false require("src/ui/reader_state").Reader.cutsceneChanged()
Reader.tick(0.02)
assert(reader.root.hidden == false, "shown again after")
ReaderState.tabKeys = tabKeys
-- "Open reader" during a cutscene: the reader it hides stays hidden, and comes back when the cutscene ends.
Reader.boxOnScreen = function() return nil end
for _ = 1, 10 do Reader.tick(0.02) end
require("src/game/cutscene").playing = true require("src/ui/reader_state").Reader.cutsceneChanged()
for _ = 1, 10 do Reader.tick(0.02) end
assert(reader.root.hidden == true, "hidden for the cutscene")
Reader.show()
Reader.tick(0.02)
assert(reader.root.hidden == true, "opened during it: still hidden")
require("src/game/cutscene").playing = false require("src/ui/reader_state").Reader.cutsceneChanged()
Reader.tick(0.02)
assert(reader.root.hidden == false, "shown when it ends")
DialogueFlash.tick = flashing
Reader.boxOnScreen = boxWas
print("ok")
