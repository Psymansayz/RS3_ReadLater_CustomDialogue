-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local F = require("tests/reader_fixture")({ sampleLines = true })
local windows, pages, PrettyUI, Settings, History = F.windows, F.pages, F.PrettyUI, F.Settings, F.History
local Reader = F.Reader
Settings.values.dialogueMode = "reader" -- (written when this defaulted to off)
F.init()
local OptionButtons = package.loaded["src/game/option_buttons"]
Settings.values.dialogueMode = "native" -- (the box not replaced)
History.appendTo(History.conversations[2], { role = "npc", speaker = "Hans", text = "Bye now." })
History.appendTo(History.conversations[3], { role = "npc", speaker = "Bob", text = "Red axes here",
    markup = "<col=ff0000>Red axes</col> here" })
History.setBookPage("Fishing", 1, { { text = "Trout swim upstream." } })
History.setBookPage("Mining", 1, { { text = "Copper and tin make bronze." } })
local inProgress = false
require("src/game/capture").inConversation = function() return inProgress end
local BoxStateStub = require("src/game/box_state")
local boxRecentlyUp = BoxStateStub.recentlyUp
BoxStateStub.recentlyUp = function() return inProgress or boxRecentlyUp() end -- (its box up while it goes)
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end

local function shownText(content)
    local t = {}
    for _, c in ipairs(content.children) do
        if not c.destroyed and type(c.content) == "string" then t[#t + 1] = c.content end
    end
    return table.concat(t, " | ")
end
local function refresh() for _ = 1, 3 do Reader.tick(0.5) end end
local dialoguePage, booksPage = pages[1], pages[2]

-- A magnifying glass for the Dialogue and Books tabs, in the tab row (not Settings), the box closed.
assert(#fields == 2 and #buttons == 2, "two searches: " .. #fields)
assert(buttons[1].name == "SEARCH", "a magnifying glass")
-- The Books search has the scan toggle at its right: the inactive magic book while off, the magic book while on.
local scanToggle
for _, c in ipairs(buttons[2].root.parent.children) do
  if F.spriteNames[c.spriteID] and F.spriteNames[c.spriteID]:find("^ABILITY_ICON_MAGIC_BOOK") then scanToggle = c end
end
assert(scanToggle and F.spriteNames[scanToggle.spriteID] == "ABILITY_ICON_MAGIC_BOOK_24PX_INACTIVE",
  "the scan toggle beside the books glass, off")
scanToggle.hooks[ui.Hook.ONCLICK]()
assert(F.spriteNames[scanToggle.spriteID] == "ABILITY_ICON_MAGIC_BOOK_24PX", "clicked: on")
Reader.scanEnded()
assert(F.spriteNames[scanToggle.spriteID] == "ABILITY_ICON_MAGIC_BOOK_24PX_INACTIVE", "ended by itself: off")
local dialogueBar = fields[1].root.parent
assert(dialogueBar.parent == tabsRoot and buttons[2].root.parent.parent == tabsRoot, "in the tab row")
assert(dialogueBar.x < 0 and dialogueBar.y == 0, "at its right: " .. dialogueBar.x)
-- (its tooltip made in the tab row: PrettyUI won't make one in the bar, which has an ID of its own)
assert(buttons[1].o.tooltip.text == "Search" and buttons[1].o.tooltip.parent == tabsRoot, "its tooltip's parent")
assert(dialoguePage._scroll.root.y == 0, "the page not moved down")
assert(dialogueBar.hidden ~= true and buttons[2].root.parent.hidden == true, "only the shown tab's")
assert(fields[1].root.hidden == true, "the box closed")
-- The glass opens it, in front of the tabs (raised as it opens, and as a tab is chosen: PrettyUI raises its
-- tab buttons over it then), not every frame.
local raisedBefore = dialogueBar.raised or 0
buttons[1].action()
assert(fields[1].root.hidden == false, "opened")
assert((dialogueBar.raised or 0) > raisedBefore, "raised as it opens")
local raisedOpen = dialogueBar.raised
Reader.tick(0.01)
assert(dialogueBar.raised == raisedOpen, "not raised every frame")
tabsMade[#tabsMade].onChange(nil, 1) -- (the Dialogue tab chosen again)
assert(dialogueBar.raised > raisedOpen, "raised as a tab is chosen")
local text = shownText(dialoguePage.content)
assert(text:find("friend", 1, true) and text:find("Axes", 1, true), "both conversations to start: " .. text)
-- A kind hidden under "Shown on the Dialogue tab" (game messages): not shown, but still found by searching.
assert(text:find("coin", 1, true), "the game message shown to start: " .. text)
Settings.values.showMessages = false
Reader.dialogueChanged()
refresh()
assert(not shownText(dialoguePage.content):find("coin", 1, true), "game messages hidden: " .. shownText(dialoguePage.content))
-- ...but not the game message standing in for the game's box ("replace native dialogue UI": it's the box, so
-- hidden the player couldn't see or continue it), until its dialogue is over.
local coin
for _, c in ipairs(History.conversations) do if c.lines[1].text == "You find a coin." then coin = c end end
local currentWas = History.currentConversation
History.currentConversation = function() return coin end
OptionButtons.enabled, inProgress = true, true Settings.values.dialogueMode = "reader"
Reader.dialogueChanged()
refresh()
assert(shownText(dialoguePage.content):find("coin", 1, true), "shown while it stands in for the box")
inProgress = false
Reader.dialogueChanged()
refresh()
assert(not shownText(dialoguePage.content):find("coin", 1, true), "hidden again once it's over")
History.currentConversation = currentWas Settings.values.dialogueMode = "native"
-- An NPC named "Narration" is an NPC: not hidden with narration (kinds aren't told apart by their titles).
local bob
for _, c in ipairs(History.conversations) do if c.lines[1].text == "Axes!" then bob = c end end
local bobTitle = bob.title
bob.title, Settings.values.showNarration = "Narration", false
Reader.dialogueChanged()
refresh()
assert(shownText(dialoguePage.content):find("Axes", 1, true), "an NPC named Narration still shown")
bob.title, Settings.values.showNarration = bobTitle, true
Reader.dialogueChanged()
refresh()
fields[1]:type("coin")
buttons[1].action()
refresh()
assert(shownText(dialoguePage.content):find("coin", 1, true), "found by searching: " .. shownText(dialoguePage.content))
fields[1]:type("")
refresh()
Settings.values.showMessages = true
Reader.dialogueChanged()
refresh()
-- Typing alone doesn't filter; the button does.
local field = fields[1]
field:type("AXE")
refresh()
assert(shownText(dialoguePage.content):find("friend", 1, true), "not filtered while typing")
buttons[1].action()
refresh()
text = shownText(dialoguePage.content)
assert(text:find("<col=ff3333>Axe</col>s!", 1, true) and not text:find("friend", 1, true), "only Bob's (ignoring case), highlighted: " .. text)
assert(text:find("<col=ff0000>Red <col=ff3333>axe</col><col=ff0000>s</col> here", 1, true), "the game's colour kept after a match: " .. text)
-- A match in a collapsed conversation: not expanded, highlighted where it shows (the preview).
field:type("bye")
buttons[1].action()
refresh()
text = shownText(dialoguePage.content)
assert(text:find("Hello there, friend.", 1, true) and not text:find("now.", 1, true), "Hans's left collapsed: " .. text)
field:type("there")
buttons[1].action()
refresh()
text = shownText(dialoguePage.content)
assert(text:find("Hello <col=ff3333>there</col>, friend.", 1, true), "highlighted in the preview: " .. text)
-- Enter too.
field:type("hello")
field:enter()
refresh()
text = shownText(dialoguePage.content)
assert(text:find("friend", 1, true) and not text:find("Axes", 1, true), "only Hans's: " .. text)
-- Names and headers match too, highlighted: a speaker (expanded, the latest dialogue)...
field:type("bob")
buttons[1].action()
refresh()
text = shownText(dialoguePage.content)
assert(text:find("<col=ff3333>Bob</col>", 1, true) and not text:find("friend", 1, true), "Bob by name: " .. text)
-- ... a collapsed panel's header (who it was with) ...
field:type("hans")
buttons[1].action()
refresh()
text = shownText(dialoguePage.content)
assert(text:find("<col=ff3333>Hans</col>", 1, true) and text:find("friend", 1, true) and not text:find("Axe", 1, true),
    "Hans by the header: " .. text)
-- ... and a header with nobody's name.
field:type("game message")
buttons[1].action()
refresh()
text = shownText(dialoguePage.content)
assert(text:find("<col=ff3333>Game message</col>", 1, true) and not text:find("friend", 1, true), "the game message: " .. text)
-- Nothing matching.
field:type("dragon")
buttons[1].action()
refresh()
text = shownText(dialoguePage.content)
assert(text:find('No conversations with "dragon"', 1, true) and not text:find("Axes", 1, true), "none: " .. text)
-- The dialogue in progress, picked here, stays: Bob's is the current one.
Settings.values.dialogueMode = "reader"
inProgress = true
Reader.dialogueChanged()
refresh()
text = shownText(dialoguePage.content)
assert(text:find("Axes", 1, true) and not text:find("friend", 1, true), "the current one kept: " .. text)
-- ...but not with the current dialogue's own window on (picked there).
Settings.values.dialogueMode = "window"
Reader.dialogueChanged()
refresh()
assert(not shownText(dialoguePage.content):find("Axes", 1, true), "filtered with its own window on")
Settings.values.dialogueMode = "reader"
Settings.values.dialogueMode = "native" -- (the box not replaced)
inProgress = false
-- Emptied: everything again, straight away; the box closes a moment after it's clicked away from.
field:type("")
field.o.onChange(field, "SUBMIT_ON_FOCUS_LOSS", "")
Reader.tick(0.5)
Reader.tick(0.5)
text = shownText(dialoguePage.content)
assert(text:find("friend", 1, true) and text:find("Axes", 1, true), "unfiltered: " .. text)
assert(fields[1].root.hidden == false, "still open just after")
Reader.tick(0.6)
assert(fields[1].root.hidden == true, "closed after the delay")
-- Typing again before then keeps it open.
buttons[1].action()
field:type("")
field.o.onChange(field, "SUBMIT_ON_FOCUS_LOSS", "")
Reader.tick(1.0)
field:type("a")
Reader.tick(1.0)
assert(fields[1].root.hidden == false, "kept open while there's text")
-- Still focused (clicked into) when the delay's up: left open until it loses focus, then closed a
-- moment later.
field.root.hooks.ONCLICK()
field:type("")
Reader.tick(2)
assert(fields[1].root.hidden == false, "open while focused")
field.o.onChange(field, "SUBMIT_ON_FOCUS_LOSS", "")
Reader.tick(1.0)
assert(fields[1].root.hidden == false, "not straight away")
Reader.tick(0.6)
assert(fields[1].root.hidden == true, "closed after losing focus")
buttons[1].action()
-- The glass with it empty closes it.
field:type("")
buttons[1].action()
assert(fields[1].root.hidden == true, "closed by the glass")
-- Left blank and the tab switched: closed. With text in it: still open on coming back.
local tabs = tabsMade[#tabsMade]
buttons[1].action()
assert(fields[1].root.hidden == false, "opened again")
tabs.onChange(nil, 2)
assert(fields[1].root.hidden == true, "blank: closed when the tab is switched")
tabs.onChange(nil, 1)
buttons[1].action()
field:type("axe")
tabs.onChange(nil, 2)
tabs.onChange(nil, 1)
assert(fields[1].root.hidden == false, "with text: still open")
field:type("")
buttons[1].action()
assert(fields[1].root.hidden == true, "closed again")

-- Books: the list filtered, the book shown one that matches.
tabsMade[#tabsMade].onChange(nil, 2) -- (the Books tab opened: a tab not shown is drawn once it's opened)
Reader.tick(0.5)
-- (the books dropdown in use: it's made again to show another book, BooksTab.render)
local combo = setmetatable({}, { __index = function(_, key) return F.booksCombo()[key] end,
    __newindex = function(_, key, value) F.booksCombo()[key] = value end })
-- (the first entry always the blank page)
assert(#combo.entries == 3 and combo.entries[1].label == "(Blank page)", "the blank page, and two books")
buttons[2].action()
fields[2]:type("bronze")
buttons[2].action()
refresh()
assert(#combo.entries == 2 and combo.entries[2].label == "Mining", "only Mining listed")
assert(shownText(booksPage.content):find("Copper and tin make <col=ff3333>bronze</col>.", 1, true), "shown, highlighted: " .. shownText(booksPage.content))
fields[2]:type("nothing")
buttons[2].action()
refresh()
assert(#combo.entries == 1 and shownText(booksPage.content):find('No books with "nothing"', 1, true), "no books (the blank page still there)")
fields[2]:type("")
refresh()
assert(#combo.entries == 3, "both again")
-- The blank page chosen: no book text on the page; it stays chosen as the page is drawn again.
combo.options.onChange(combo, combo.entries[1].id, nil, ui.SelectionChangeEvent.SELECTED)
refresh()
assert(not shownText(booksPage.content):find("bronze", 1, true) and not shownText(booksPage.content):find("Mining", 1, true),
    "nothing of a book shown: " .. shownText(booksPage.content))
assert(combo.selected == combo.entries[1].id, "the blank page still chosen")
-- A book chosen again: shown.
combo.options.onChange(combo, combo.entries[2].id, nil, ui.SelectionChangeEvent.SELECTED)
refresh()
assert(shownText(booksPage.content) ~= "", "a book shown again")
-- Book text is stored plain, so a "<" in it is just a character: not read as the start of a tag.
History.setBookPage("Sums", 1, { { text = "Is 2 < 3 > 1 true?" } })
fields[2]:type("3")
buttons[2].action()
refresh()
assert(#combo.entries == 2 and combo.entries[2].label == "Sums", "found between < and >")
fields[2]:type("")
refresh()

-- Kept when the windows are made again (and the box open).
buttons[1].action()
fields[1]:type("axes")
buttons[1].action()
Reader.rebuild()
refresh()
assert(fields[#fields - 1].o.text == "axes", "the search kept: " .. tostring(fields[#fields - 1].o.text))
assert(fields[#fields - 1].root.hidden == false and fields[#fields].root.hidden == true, "open as it was")
-- A separate panel, still searching: the box and glass take a row of their own above the conversations, as
-- wide as they are (its header is only a thin strip, shown unlocked).
Settings.values.separateDialogue = true
Reader.rebuild()
refresh()
local own
for i = #windows, 1, -1 do if windows[i].title == "Dialogue" and not windows[i].destroyed then own = windows[i] break end end
assert(own ~= nil, "its window")
local bar = fields[#fields].root.parent
local dialogueFlow = package.loaded["src/ui/reader_state"].flows.dialogue
local right = 12 + dialogueFlow:Width()
assert(bar.parent == own.content and bar.x == 12 and bar.y == 12 and bar.width == right - 12,
    "a row of its own: " .. bar.x .. "," .. bar.y .. " " .. bar.width)
assert(dialogueFlow.top == 12 + 24 + 12, "the conversations below it: " .. dialogueFlow.top)
-- Opened again from a scrolled page: the scroll position kept (the row shows), not the conversations' place.
fields[#fields]:type("")
buttons[#buttons].action()
refresh()
local scroll = dialogueFlow.page._scroll
local setScroll = own.SetScrollPosition
own.SetScrollPosition = function(_, y) scroll.scrollY = y end
dialogueFlow.pendingScroll = nil -- (the last render settled)
scroll.scrollY, scroll.scrollHeight = 5, 1000 -- (scrolled, not at either end)
buttons[#buttons].action()
refresh()
assert(dialogueFlow.top == 48 and scroll.scrollY == 5, "the scroll position kept: " .. scroll.scrollY)
own.SetScrollPosition, scroll.scrollY, scroll.scrollHeight = setScroll, 0, 0
fields[#fields]:type("axes")
buttons[#buttons].action()
refresh()
-- Closed: the glass level with the first conversation's icons, at the conversations' right edge, and the
-- first conversation ending left of it.
fields[#fields]:type("")
buttons[#buttons].action()
refresh()
assert(fields[#fields].root.hidden, "closed")
assert(bar.x == right - 178 and bar.y == 18, "beside the first conversation: " .. bar.x .. "," .. bar.y)
assert(dialogueFlow.top == 12, "no row kept for it: " .. dialogueFlow.top)
local firstPanel = dialogueFlow.components[1]
assert(firstPanel.width == right - 24 - 6 - 12, "the first conversation narrowed: " .. firstPanel.width)
-- The right margin is the scrollbar's room (18: the bar and PrettyUI's gap), which it takes when it shows.
local pageWidth = dialogueFlow.page._scroll.root.width -- (the page is the panel itself: its scroll area's width)
assert(right == pageWidth - 18, "the scrollbar's room on the right: " .. right .. " of " .. pageWidth)
buttons[#buttons].action()
fields[#fields]:type("axes")
buttons[#buttons].action()
refresh()
-- Its page let go (the panel hidden): the box and glass destroyed with it; shown again, made again, still
-- searching.
local made = #fields
own:Hide()
assert(fields[made].destroyed, "the box destroyed with the page")
own:Show()
assert(#fields == made + 1 and fields[#fields].o.text == "axes", "made again, still searching")
print("ok")
