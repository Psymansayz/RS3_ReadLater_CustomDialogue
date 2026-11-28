local F = require("tests/reader_fixture")()
local windows, pages, page, PrettyUI, Settings, History = F.windows, F.pages, F.page, F.PrettyUI, F.Settings, F.History
local Reader = F.Reader
History.addLine({ role = "npc", speaker = "Hans", text = "Hello there, friend." }, true)
History.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
F.init()
F.Settings.values.optionButtons = false -- (plain options, as these checks were written for)
-- The window the dialogue is picked in, by the key its layer is chosen by: the current dialogue's own
-- window, else the separate dialogue window, else the reader.
Settings.values.dialogueMode, Settings.values.separateDialogue = "custom", true
assert(require("src/ui/reader_state").targetKey() == "customBox", "the custom dialogue box")
Settings.values.dialogueMode = "reader"
assert(require("src/ui/reader_state").targetKey() == "separate:dialogue", "the separate dialogue window")
Settings.values.separateDialogue = false
assert(require("src/ui/reader_state").targetKey() == "reader", "the reader")
-- Its smallest height: tall enough for the game's dialogue box laid under it (113, and its bottom border;
-- in the reader, its tab row as well: 4 + 42), with "replace native dialogue UI" on; the others (and with
-- it off) as they were.
assert(require("src/ui/window_sizes").minHeightFor("reader", 70) == 121 + 46, "the reader the box is under: room for it below its tabs")
Settings.values.separateDialogue = true
assert(require("src/ui/window_sizes").minHeightFor("separate:dialogue", 70) == 121, "the separate dialogue window: no tab row")
Settings.values.separateDialogue = false
assert(require("src/ui/window_sizes").minHeightFor("reader", 200) == 200, "never less than it was")
assert(require("src/ui/window_sizes").minHeightFor("separate:books", 70) == 70 and require("src/ui/window_sizes").minHeightFor("customBox", 70) == 70, "the others as they were")
local OB = package.loaded["src/game/option_buttons"]
Settings.values.dialogueMode = "native" -- (the box not replaced)
assert(require("src/ui/window_sizes").minHeightFor("reader", 70) == 70, "replace off: as it was")
Settings.values.dialogueMode = "reader"
require("src/game/chatbox").lastSceneConversation = function() return nil end

-- The dialogue in progress, picked in the reader (no window of its own), on a page with a scrollbar:
-- the clicks let through to the game's continue button under its panel stay let through, frame
-- after frame (the page's "a scrollbar takes the mouse" mustn't take them back).
local OptionButtons = package.loaded["src/game/option_buttons"]
require("src/data/settings").values.dialogueMode = "reader"
Settings.values.dialogueMode = "reader"
CONTINUE_PLACED = true
require("src/game/capture").inConversation = function() return true end
Reader.show()
Reader.onFrame(0.2)
local page = pages[1]
local scroll = page._scroll
-- As in game: the content in the viewport, in the scroll area, on the page, in the tabs, in the window.
local reader
for i = #windows, 1, -1 do if not windows[i].destroyed then reader = windows[i] break end end
page.content.parent, scroll.viewport.parent, scroll.root.parent = scroll.viewport, scroll.root, page.root
page.root.parent, tabsRoot.parent = tabsRoot, reader.content
reader.content.parent = reader.root
scroll.scrollbarVisible = true
-- (taking clicks, as PrettyUI makes them)
scroll.root.clickthrough, scroll.viewport.clickthrough, scroll.content.clickthrough = false, false, false
Reader.dialogueChanged()
for _ = 1, 5 do Reader.onFrame(0.2) end
assert(scroll.content.clickthrough == true and scroll.viewport.clickthrough == true and scroll.root.clickthrough == true,
    ("let through to the game's button: %s %s %s"):format(tostring(scroll.root.clickthrough),
    tostring(scroll.viewport.clickthrough), tostring(scroll.content.clickthrough)))
-- Once it's gone (the dialogue over), the page takes the mouse again (it has a scrollbar).
CONTINUE_PLACED = false
require("src/game/capture").inConversation = function() return false end
OptionButtons.isOpenAndEnabled = function() return false end
Reader.dialogueChanged()
for _ = 1, 5 do Reader.onFrame(0.2) end
assert(scroll.root.clickthrough == false and scroll.content.clickthrough == false, "taken back after")
-- Open options in the options' colour only in the window where they're picked: in the reader when it is
-- that window, dimmed there with the custom dialogue box on.
local function optionLabel()
    local found
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and c.content == "1. Hi." then found = c end
    end
    return found
end
OptionButtons.isOpenAndEnabled = function() return true end
require("src/game/capture").inConversation = function() return true end
History.addLine({ role = "options", speaker = "", text = "Choose an option:", options = { "Hi.", "Bye." } }, false)
Settings.values.dialogueMode = "reader"
Reader.dialogueChanged()
for _ = 1, 5 do Reader.onFrame(0.2) end
assert(optionLabel() and optionLabel().rgba == Settings.values.optionColour, "picked in the reader: the options' colour")
Settings.values.dialogueMode = "custom"
Reader.dialogueChanged()
for _ = 1, 5 do Reader.onFrame(0.2) end
assert(optionLabel() and optionLabel().rgba ~= Settings.values.optionColour, "picked in its own window: dimmed in the reader")
Settings.values.dialogueMode = "reader"
-- With "replace native dialogue UI" on and the custom dialogue box off, the reader (where the
-- dialogue is picked) kept as big as the box and the dialogue need, made so if it was smaller; back to its
-- own smallest with the setting off.
require("src/data/settings").values.dialogueMode = "reader"
Settings.values.dialogueMode = "reader"
reader.root.width, reader.root.height = 60, 90
Reader.settingsChanged() -- (as Settings.set tells it, through main.lua: applied at once)
Reader.onFrame(0.05)
assert(reader.minHeight == 167 and reader.root.height == 167, "as tall as the box needs below its tabs: " .. tostring(reader.root.height))
assert(reader.minWidth == require("src/ui/window_sizes").dialogueMinWidth() and reader.root.width == reader.minWidth,
    "as wide as a character, the continue arrow and a scrollbar: " .. tostring(reader.root.width))
Settings.values.dialogueMode = "native" -- (the box not replaced)
Reader.settingsChanged()
Reader.onFrame(0.05)
assert(reader.minHeight < 167 and reader.minWidth < require("src/ui/window_sizes").dialogueMinWidth() + 1, "the setting off: its own smallest")
Settings.values.dialogueMode = "reader"
-- While the dialogue picked in the Dialogue tab waits on the game's box out of sight, what leads to it
-- flashes: the tab with another tab chosen; the scrollbar's arrow towards it with its panel scrolled away.
-- Nothing while it can be seen, nor with no box up.
local dialogueTab = lastTabs.tabs[1]
local function choose(index)
    lastTabs.activeIndex = index
    tabsMade[#tabsMade].onChange(nil, index)
    for _, tab in ipairs(lastTabs.tabs) do lastTabs:_UpdateTab(tab) end
end
local box = nil
Reader.boxOnScreen = function() return box end
require("src/game/capture").inConversation = function() return true end
History.addLine({ role = "npc", speaker = "Hans", text = "Are you listening?" }, true)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.onFrame(0.2) end
choose(2) -- (Books)
for _ = 1, 3 do Reader.onFrame(0.05) end
assert(dialogueTab.label.rgba == 0xE9E5DDFF, "no box up: no flash")
box = 1184
Reader.onFrame(0.05)
assert(dialogueTab.label.rgba == 0xFAD794FF and dialogueTab.left.spriteID ~= "unselected", "another tab chosen: flashes")
Reader.onFrame(0.5)
assert(dialogueTab.label.rgba == 0xE9E5DDFF and dialogueTab.left.spriteID == "unselected", "and back, in turn")
Reader.onFrame(0.5)
assert(dialogueTab.label.rgba == 0xFAD794FF, "and on again")
-- Chosen while it flashes: shown at the end where the waiting dialogue is (the bottom, newest last).
scroll.scrollY, scroll.scrollHeight, scroll.height = 0, 10000, 100 -- (left at the top of a long page)
local scrolledTo = nil
page.SetScrollPosition = function(_, position) scrolledTo = position end
choose(1)
for _ = 1, 3 do Reader.onFrame(0.2) end
assert(scrolledTo == math.maxinteger, "scrolled to the bottom: " .. tostring(scrolledTo))
page.SetScrollPosition = function() end
scroll.scrollHeight = 0
Reader.dialogueChanged()
for _ = 1, 3 do Reader.onFrame(0.2) end
scroll.scrollY, scroll.height = 0, 5000
Reader.onFrame(0.05)
assert(dialogueTab.label.rgba == 0xE9E5DDFF and dialogueTab.left.spriteID == "current", "its panel in view: no flash")
scroll.scrollY, scroll.height = 100000, 50 -- (scrolled far below it)
Reader.onFrame(0.05)
assert(scroll.upArrow.rgba == 0xFAD794FF and scroll.downArrow.rgba == 0xFFFFFFFF, "scrolled below it: the up arrow flashes")
assert(dialogueTab.label.rgba == 0xE9E5DDFF, "not the tab (it's chosen)")
Reader.onFrame(0.5)
assert(scroll.upArrow.rgba == 0xFFFFFFFF, "and back, in turn")
-- The flashing arrow clicked (a layer of ours over it takes the click): scrolled straight up to the
-- waiting dialogue's panel (its top in view).
local catcher
for _, c in ipairs(scroll.root.children) do
    if not c.destroyed and c.clickthrough == false and c.hooks and c.hooks.ONCLICK then catcher = c end
end
assert(catcher ~= nil and catcher.x == 380 and catcher.y == 0 and catcher.width == 16, "a layer over the up arrow")
local currentPanel
for _, c in ipairs(page.content.children) do
    if not c.destroyed and c.fill == true and (currentPanel == nil or c.y > currentPanel.y) then currentPanel = c end
end
local jumpedTo = nil
page.SetScrollPosition = function(_, position) jumpedTo = position end
catcher.hooks.ONCLICK(catcher)
Reader.onFrame(0.05)
assert(currentPanel ~= nil and jumpedTo == math.floor(currentPanel.y), ("to the panel's top: %s vs %s"):format(tostring(jumpedTo),
    tostring(currentPanel and currentPanel.y)))
page.SetScrollPosition = function() end
scroll.scrollY, scroll.height = 0, 5000
Reader.onFrame(0.05)
assert(scroll.upArrow.rgba == 0xFFFFFFFF and dialogueTab.left.spriteID == "current", "back in view: nothing flashing")
assert(catcher.destroyed == true, "the layer over it gone with the flash")
scroll.scrollY, scroll.height = 0, 1 -- (only the page's very top in view: the conversation in progress below)
Reader.onFrame(0.05)
assert(scroll.downArrow.rgba == 0xFAD794FF and scroll.upArrow.rgba == 0xFFFFFFFF, "scrolled above it: the down arrow flashes")
scroll.scrollY, scroll.height = 0, 5000
Reader.onFrame(0.05)
assert(scroll.downArrow.rgba == 0xFFFFFFFF, "back in view: back to its own colour")
box = nil
-- The Dialogue tab in a window of its own: its scrollbar's arrow towards the waiting dialogue flashes too,
-- and a click there scrolls straight to it.
Settings.values.separateDialogue = true
Settings.values.dialogueMode = "reader"
Reader.rebuild()
for _ = 1, 5 do Reader.onFrame(0.2) end
local separateDialogueWindow
for i = #windows, 1, -1 do if not windows[i].destroyed and windows[i].title == "Dialogue" then separateDialogueWindow = windows[i] break end end
assert(separateDialogueWindow ~= nil, "the separate dialogue window")
local own = separateDialogueWindow._scroll
-- (every frame and header part, as PrettyUI 1.4.0 always makes them)
for _, name in ipairs({ "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft", "bottomRight" }) do
    separateDialogueWindow.surface[name] = { rgba = 0xFFFFFFFF }
end
for _, name in ipairs({ "headerLeft", "headerRight", "headerTop", "headerFill" }) do
    separateDialogueWindow[name] = { rgba = 0xFFFFFFFF }
end
own.height = 5000 -- (all of it in view to start with)
box = 1184
History.addLine({ role = "npc", speaker = "Hans", text = "Still there?" }, true)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.onFrame(0.2) end
own.scrollY, own.height = 100000, 50 -- (scrolled far below it)
Reader.onFrame(0.05)
assert(own.upArrow.rgba == 0xFAD794FF, "its up arrow flashes")
-- ... and the panel's frame and header, until the mouse goes over the panel.
assert(separateDialogueWindow.surface.left.rgba == 0xFAD794FF and separateDialogueWindow.headerLeft.rgba == 0xFAD794FF, "its frame flashes")
Reader.onFrame(0.5)
assert(separateDialogueWindow.surface.left.rgba == 0xFFFFFFFF, "in turn")
local overlay
for _, c in ipairs(separateDialogueWindow.root.children) do
    if not c.destroyed and c.clickthrough == true and c.hooks and c.hooks.ONMOUSEOVER then overlay = c end
end
assert(overlay ~= nil, "a see-through layer over the window notices the mouse")
Reader.onFrame(0.5)
assert(separateDialogueWindow.surface.left.rgba == 0xFAD794FF, "flashing again")
overlay.hooks.ONMOUSEOVER(overlay)
Reader.onFrame(0.05)
assert(separateDialogueWindow.surface.left.rgba == 0xFFFFFFFF and separateDialogueWindow.headerLeft.rgba == 0xFFFFFFFF, "noticed: its own colours")
assert(overlay.destroyed == true, "the layer gone")
Reader.onFrame(0.5)
Reader.onFrame(0.5)
assert(separateDialogueWindow.surface.left.rgba == 0xFFFFFFFF, "not again while still scrolled away")
-- Seen, then scrolled away again: flashes again.
own.scrollY, own.height = 0, 5000
Reader.onFrame(0.05)
own.scrollY, own.height = 100000, 50
Reader.onFrame(0.05)
assert(separateDialogueWindow.surface.left.rgba == 0xFAD794FF, "scrolled away again: flashes again")
local ownCatcher
for _, c in ipairs(own.root.children) do
    if not c.destroyed and c.clickthrough == false and c.hooks and c.hooks.ONCLICK then ownCatcher = c end
end
local ownJump = nil
separateDialogueWindow.SetScrollPosition = function(_, position) ownJump = position end
ownCatcher.hooks.ONCLICK(ownCatcher)
Reader.onFrame(0.05)
assert(type(ownJump) == "number" and ownJump < 100000, "a click there scrolls to it: " .. tostring(ownJump))
own.scrollY, own.height = 0, 5000
box = nil
Reader.onFrame(0.05)
assert(own.upArrow.rgba == 0xFFFFFFFF, "back to its own colour")
Settings.values.separateDialogue = false
-- The reader's X with more than one tab: only the tab shown closed (the reader made again without it);
-- the last one closes the reader; opened again, all its tabs back.
Settings.values.separateDialogue, Settings.values.separateBooks = false, false
Reader.rebuild()
for _ = 1, 5 do Reader.onFrame(0.2) end
local function readerWindow()
    for i = #windows, 1, -1 do if not windows[i].destroyed and windows[i].title == "Read Later" then return windows[i] end end
end
-- (the reader made and wanted open)
local function readerOpen()
    local State = require("src/ui/reader_state")
    return State.windowOf("reader") ~= nil and State.wantOpen
end
local function tabLabels()
    local labels = {}
    for _, value in ipairs(tabsMade[#tabsMade].values) do labels[#labels + 1] = value.text end
    return table.concat(labels, ",")
end
assert(tabLabels() == "Dialogue,Books,Settings", "all three tabs: " .. tabLabels())
tabsMade[#tabsMade].onChange(nil, 1) -- (the Dialogue tab shown)
readerWindow().options.onClose()
for _ = 1, 5 do Reader.onFrame(0.2) end
assert(readerOpen() and tabLabels() == "Books,Settings", "the Dialogue tab closed, the reader open: " .. tabLabels())
readerWindow().options.onClose()
for _ = 1, 5 do Reader.onFrame(0.2) end
assert(readerOpen() and tabLabels() == "Settings", "the Books tab closed: " .. tabLabels())
readerWindow().options.onClose()
assert(not readerOpen(), "the last tab: the reader closed")
Reader.show()
for _ = 1, 5 do Reader.onFrame(0.2) end
assert(readerOpen() and tabLabels() == "Dialogue,Books,Settings", "opened again: all its tabs back: " .. tabLabels())
-- Logging out while the Dialogue tab flashes: the flash goes with the windows (nothing left to put back).
tabsMade[#tabsMade].onChange(nil, 2) -- (Books shown)
lastTabs.activeIndex = 2
box = 1184
Reader.onFrame(0.05)
assert(lastTabs.tabs[1].label.rgba == 0xFAD794FF, "the Dialogue tab flashes")
Reader.destroy()
Reader.onFrame(0.05)
Reader.onFrame(0.5)
box = nil
print("ok")
