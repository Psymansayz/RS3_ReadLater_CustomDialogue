-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")({ scrollMoves = true })
local windows, pages, page, checkboxes, screen = F.windows, F.pages, F.page, F.checkboxes, F.screen
local PrettyUI, Settings, History, Reader = F.PrettyUI, F.Settings, F.History, F.Reader
History.addLine({ role = "npc", speaker = "Hans", text = "Hello there, friend." }, true)
History.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
F.init()
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end





local function labels() local o = tabsMade[#tabsMade] local t = {} for i, v in ipairs(o.values) do t[i] = v.text end return table.concat(t, ",") end
local function live(title)
  for i = #windows, 1, -1 do if windows[i].title == title and not windows[i].destroyed then return windows[i] end end
end
local function checkbox(value)
  for i = #checkboxes, 1, -1 do
    for _, item in ipairs(checkboxes[i].items) do if item.value == value then return checkboxes[i] end end
  end
end
assert(labels() == "Dialogue,Books,Settings", "three tabs to start with")
-- Separate dialogue window: on the next frame, the reader without that tab, and a window of its own.
local box = checkbox("separateDialogue")
assert(box ~= nil, "the setting")
local before = #windows
local firstTabs = tabsMade[#tabsMade].made
box.options.onChange(box, nil, "separateDialogue", true)
assert(#windows == before, "not made again inside the click")
Reader.tick(0.05)
assert(firstTabs.destroyed ~= true, "the old reader kept on screen while the new windows are drawn")
for _ = 1, 10 do Reader.tick(0.05) end
assert(firstTabs.destroyed == true, "then the old tabs destroyed with the old reader")
assert(labels() == "Books,Settings", "the reader without it: " .. labels())
local dialogue = live("Dialogue")
assert(dialogue ~= nil, "a Dialogue window")
local g = Settings.values.dialogueWindow
assert(dialogue.root.x == g.x and dialogue.root.y == g.y and dialogue.root.width == g.width, "where it's kept")
local wrote = false
for _, c in ipairs(dialogue.content.children) do
  if not c.destroyed and type(c.content) == "string" and c.content:find("friend", 1, true) then wrote = true end
end
assert(wrote, "the conversations in it")
-- And books too: only Settings left in the reader.
box = checkbox("separateBooks")
box.options.onChange(box, nil, "separateBooks", true)
Reader.tick(0.05)
assert(labels() == "Settings", "only Settings: " .. labels())
assert(live("Books") ~= nil and live("Dialogue") ~= nil, "two windows of their own")
-- Resizing one window draws only its own page again; resizing the reader, only the tabs in it.
for _ = 1, 3 do Reader.tick(0.5) end
local DialogueTab, BooksTab = require("src/ui/dialogue_tab"), require("src/ui/books_tab")
local drawn = {}
local renderDialogue, renderBooks = DialogueTab.render, BooksTab.render
DialogueTab.render = function(...) drawn.dialogue = (drawn.dialogue or 0) + 1 return renderDialogue(...) end
BooksTab.render = function(...) drawn.books = (drawn.books or 0) + 1 return renderBooks(...) end
live("Books"):SetSize(live("Books").root.width + 40, live("Books").root.height)
Reader.tick(0.5)
assert(drawn.books == 1 and drawn.dialogue == nil, "only the Books window drawn again")
drawn = {}
live("Read Later"):SetSize(live("Read Later").root.width + 40, live("Read Later").root.height)
Reader.tick(0.5)
assert(drawn.books == nil and drawn.dialogue == nil, "the reader (only Settings in it): neither drawn again")
DialogueTab.render, BooksTab.render = renderDialogue, renderBooks
-- Issue #3: the reader's last tab (Settings) closed while the Dialogue window stays open hides only the
-- reader; the dialogue is still picked in the Dialogue window, also after the windows are made again.
local State = require("src/ui/reader_state")
Settings.values.dialogueMode = "reader" -- (with it on, the dialogue is picked in that window)
local reader = live("Read Later")
reader.options.onClose()
reader.root.hidden = true
assert(Settings.values.windowOpen == true, "the reader still wanted")
local target, _, shown = State.targetWindow()
assert(target == live("Dialogue"), "picked in the Dialogue window")
assert(shown == true, "the Dialogue window counts as shown")
Reader.rebuild()
for _ = 1, 3 do Reader.tick(0.5) end
assert(live("Read Later").root.hidden == true, "the reader stays hidden when made again")
target, _, shown = State.targetWindow()
assert(target == live("Dialogue") and shown == true, "still picked in the Dialogue window")
-- A cutscene meanwhile: the panels hidden (PrettyUI turns them off to hide them), but the reader not closed for good
-- (it would be with no panel open), and the panels back after.
require("src/game/cutscene").playing = true require("src/ui/reader_state").Reader.cutsceneChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(live("Dialogue"):IsActive() == false and live("Books"):IsActive() == false, "hidden for the cutscene")
assert(Settings.values.windowOpen == true and State.wantOpen == true, "the reader not closed by it")
require("src/game/cutscene").playing = false require("src/ui/reader_state").Reader.cutsceneChanged()
Reader.tick(0.5)
assert(live("Dialogue"):IsActive() == true and live("Books"):IsActive() == true, "back after it")
target, _, shown = State.targetWindow()
assert(target == live("Dialogue") and shown == true, "still picked in the Dialogue window after it")
-- Then the last own window closed: the reader closed too.
live("Books"):Close()
assert(Settings.values.windowOpen == true, "one window still open")
live("Dialogue"):Close()
assert(Settings.values.windowOpen == false, "every window closed: the reader closed")
assert(select(3, State.targetWindow()) == false, "nothing shown")
-- The same with the panels turned off from their ribbon buttons (no onClose: PrettyUI only lets their content go).
Reader.show()
live("Read Later").options.onClose()
assert(State.readerClosed == true, "the reader closed with its X, the panels up")
live("Books"):Hide()
assert(Settings.values.windowOpen == true, "one panel still on")
live("Dialogue"):Hide()
assert(Settings.values.windowOpen == false and State.readerClosed == false, "the last one off: the reader closed")
-- Its X closes it; opening the reader brings it back.
Reader.show()
assert(live("Read Later").root.hidden ~= true, "the reader back")
dialogue = live("Dialogue")
dialogue:Close()
Reader.show()
assert(dialogue.root.hidden ~= true, "back with the reader")
-- Closed with its X, it stays closed when the windows are made again, until the reader's next opened.
live("Dialogue"):Close()
Reader.rebuild()
for _ = 1, 3 do Reader.tick(0.5) end
assert(live("Dialogue").root.hidden == true, "still closed when made again")
assert(select(3, State.targetWindow()) == false, "nothing shown to pick the dialogue in")
Reader.show()
assert(live("Dialogue").root.hidden ~= true, "back when the reader's opened")
-- Destroyed while hidden for a cutscene (a reload or logout): turned back on first, so it isn't left off.
require("src/game/cutscene").playing = true require("src/ui/reader_state").Reader.cutsceneChanged()
for _ = 1, 3 do Reader.tick(0.5) end
local hiddenPanel = live("Dialogue")
assert(hiddenPanel:IsActive() == false, "hidden for the cutscene")
Reader.destroy()
assert(hiddenPanel.destroyed and hiddenPanel:IsActive() == true, "on again before it went")
require("src/game/cutscene").playing = false require("src/ui/reader_state").Reader.cutsceneChanged()
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
-- Both off: tabs again.
box = checkbox("separateDialogue")
box.options.onChange(box, nil, "separateDialogue", false)
box = checkbox("separateBooks")
box.options.onChange(box, nil, "separateBooks", false)
for _ = 1, 10 do Reader.tick(0.05) end
assert(labels() == "Dialogue,Books,Settings", "tabs again: " .. labels())
assert(live("Dialogue") == nil and live("Books") == nil, "their windows gone")
-- Each tab's place kept through the windows made again with a tab moved to a panel of its own and back: the
-- Settings page's scroll, the Dialogue tab's view (given to a page never drawn) and the book's place.
local State = require("src/ui/reader_state")
local function tabPage(key)
    for index, tabKey in ipairs(State.tabKeys) do if tabKey == key then return pages[index] end end
end
local function openTab(key)
    for index, tabKey in ipairs(State.tabKeys) do if tabKey == key then tabsMade[#tabsMade].onChange(nil, index) end end
end
local function separate(setting, on)
    box = checkbox(setting)
    box.options.onChange(box, nil, setting, on)
    for _ = 1, 10 do Reader.tick(0.05) end
end
local bookKey = select(2, History.setBookPage("Atlas", 1, { { text = "Maps of the world." } }))
Reader.bookChanged(bookKey)
openTab("books")
for _ = 1, 3 do Reader.tick(0.5) end
tabPage("books")._scroll.scrollY = 240
openTab("settings")
for _, standIn in ipairs(pages) do standIn.scrolledTo = nil end
tabPage("settings")._scroll.scrollY = 120
State.flows.dialogue.view = { scrollY = 77 }
separate("separateDialogue", true)
assert(labels() == "Books,Settings", "the Dialogue tab in its panel: " .. labels())
assert(tabPage("settings").scrolledTo == 120, "Settings scrolled back: " .. tostring(tabPage("settings").scrolledTo))
local dialoguePanel = live("Dialogue")
assert(dialoguePanel.scrolledTo == 77, "the panel at the Dialogue tab's view: " .. tostring(dialoguePanel.scrolledTo))
assert(tabPage("books").scrolledTo == nil, "the book not drawn while its tab isn't shown")
openTab("books")
for _ = 1, 3 do Reader.tick(0.5) end
assert(tabPage("books").scrolledTo == 240, "the book where it was left: " .. tostring(tabPage("books").scrolledTo))
openTab("settings")
tabPage("settings")._scroll.scrollY = 130
for _, standIn in ipairs(pages) do standIn.scrolledTo = nil end
separate("separateBooks", true)
assert(labels() == "Settings", "the Books tab in its panel too: " .. labels())
assert(tabPage("settings").scrolledTo == 130, "Settings scrolled back again: " .. tostring(tabPage("settings").scrolledTo))
assert(live("Books").scrolledTo == 240, "the panel at the book's place: " .. tostring(live("Books").scrolledTo))
live("Books")._scroll.scrollY = 300
for _, standIn in ipairs(pages) do standIn.scrolledTo = nil end
separate("separateBooks", false)
separate("separateDialogue", false)
assert(labels() == "Dialogue,Books,Settings", "tabs again: " .. labels())
assert(tabPage("settings").scrolledTo == 130, "Settings scrolled back in its old place: "
    .. tostring(tabPage("settings").scrolledTo))
openTab("books")
for _ = 1, 3 do Reader.tick(0.5) end
assert(tabPage("books").scrolledTo == 300, "the book where the panel left it: " .. tostring(tabPage("books").scrolledTo))
-- Turned on, a panel is shown even if PrettyUI remembers it turned off (it would wait for its ribbon button);
-- made again at start-up, one the player turned off stays off.
local newPanel = PrettyUI.NisPanel.new
PrettyUI.NisPanel.new = function(parent, o)
    local remembered = {}
    for k, v in pairs(o) do remembered[k] = v end
    remembered.active = false -- (as PrettyUI restores a panel last turned off)
    return newPanel(parent, remembered)
end
separate("separateDialogue", true)
assert(live("Dialogue"):IsActive() == true and live("Dialogue").root.hidden == false, "shown as it's turned on")
live("Dialogue"):Hide()
Reader.destroy()
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
assert(live("Dialogue"):IsActive() == false, "turned off, it stays off when made again")
-- Turned on during a cutscene: kept hidden until it ends.
require("src/game/cutscene").playing = true require("src/ui/reader_state").Reader.cutsceneChanged()
for _ = 1, 3 do Reader.tick(0.5) end
separate("separateBooks", true)
assert(live("Books"):IsActive() == false, "hidden during the cutscene")
require("src/game/cutscene").playing = false require("src/ui/reader_state").Reader.cutsceneChanged()
Reader.tick(0.5)
assert(live("Books"):IsActive() == true, "shown once it ends")
assert(live("Dialogue"):IsActive() == false, "the one turned off still off")
PrettyUI.NisPanel.new = newPanel
print("ok")
