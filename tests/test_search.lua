-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local CompMT = {}
CompMT.__index = {
    SetPos = function(s, x, y) s.x, s.y = x, y; s.xyGlobal = { x = x, y = y } end,
    SetSize = function(s, w, h, wa, ha)
        if not wa or wa == 0 then s.width = w end
        if not ha or ha == 0 then s.height = h end
    end,
    Subscribe = function(s, hook, a, b) s.hooks = s.hooks or {} s.hooks[hook] = b or a end,
    Destroy = function(s) s.destroyed = true end, SetHeight = function(s, h) s.height = h end, MoveToFront = function(s) s.raised = (s.raised or 0) + 1 end,
    IterateDynamicComponents = function() end,
}
local function comp(parent)
    local c = setmetatable({ x = 0, y = 0, width = 100, height = 100, hidden = false, visibleGlobal = true,
        parent = parent, xyGlobal = { x = 0, y = 0 }, children = {} }, CompMT)
    if parent and parent.children then parent.children[#parent.children + 1] = c end
    return c
end
local names = setmetatable({}, { __index = function(_, k) return k end })
ui = { InputFieldFilterMode = names, InputFieldActionResult = names, AlignMode = names, Hook = names, SelectionChangeEvent = names,
    Text = { new = comp }, Rectangle = { new = comp }, Sprite = { new = comp }, Layer = { new = comp } }
-- Fonts: an id per name; a font's line is its size + 4 high.
local fontSize, nextFont = {}, 1000
-- Sprites by name: each a number of its own (so the panels' icons are drawn).
local spriteNames, nextSprite = {}, 0
id = { Font = {}, Sprite = setmetatable({}, { __index = function(t, k)
  nextSprite = nextSprite + 1 rawset(t, k, nextSprite) spriteNames[nextSprite] = k return nextSprite end }) }
local function addFont(name, size) nextFont = nextFont + 1 id.Font[name] = nextFont fontSize[nextFont] = size end
for line in io.lines(TESTS_DIR .. "/fonts.txt") do
    local _, name = line:match("^(%d+) (%S+)")
    if name then addFont(name, tonumber(name:match("_(%d+)PT") or name:match("_(%d+)$") or 15)) end
end
config = { Font = { FromID = function(fontID)
    if fontSize[fontID] == nil then return nil end
    return { baseline = 0, GetStringHeightAndLineCount = function() return fontSize[fontID] + 4, 1 end,
        GetStringWidth = function(_, text) return #text * 7 end }
end } }
Player = { GetEntity = function() return { displayName = "Zezima" } end }
PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }

local covered = "unset"
local placed = 0
package.loaded["src/game/option_buttons"] = {
    -- (as if capture read the box every frame: the game's box laid under the window every frame)
    continueShowing = function() return CONTINUE_SHOWING == true end,
    enabled = true,
    isOpen = function() return true end, isLive = function() return true end,
    liveInterface = function() return nil end, -- (no game options box: Quest Helper highlights faked where tested)
    optionsOpen = function() return false end,
    placeAll = function() placed = placed + 1 return true end,
    placeContinue = function() return false end,
    cover = function(bounds) covered = bounds end,
    covering = function() return covered ~= nil end,
    clear = function() end,
}
local screen = comp(nil)
screen.width, screen.height = 1920, 1080
package.loaded["src/ui/window_style"] = { hoverSprite = function() end,
    onTopLayer = function() return false end, attachPanel = function() end, -- (NIS panels)
    -- (as WindowStyle: fn run as PrettyUI lays the window out, shown, moved or resized)
    onLaidOut = function(window, fn)
        local sync = window._SyncOverlays
        window._SyncOverlays = function(self, hidden) sync(self, hidden) if not hidden then fn() end end
    end,
    parentLayer = function() return screen end,
    bringToFront = function() end, attach = function() end, detach = function() end, destroy = function(window) window:Destroy() end,
    show = function(w) w:Show() end, hide = function(w) w.root.hidden = true end, refresh = function() end,
    setGhost = function() end,
    setCloseHidden = function(window, on) window.closeHidden = on end,
    setClickThrough = function(w, on) w.clickThroughOn = on end,
    TITLE_BAR = 32, BORDER = 8, CORNER = 16, TITLE_LEFT = 28, TITLE_INNER = 64, TITLE_RIGHT = 64, TITLE_CLOSED_INNER = 100,
    MIN_WIDTH = 32, MIN_HEIGHT = 70, MIN_CONTENT = 30, HIDE_DELAY = 0.15, setOpaque = function(w, on) w.opaqueOn = on end, addMoveGrip = function() end,
}

local windows = {}
local function window(parent, o)
    local w = { parent = parent, title = o.title, options = o }
    -- A window holds controls as a tab page does (PrettyUI's Add... methods).
    if MAKE_PAGE then
        for k, f in pairs(MAKE_PAGE()) do if type(f) == "function" and k:find("^Add") then w[k] = f end end
    end
    w.SetTitle = function(self, t) self.title = t end
    w.titleText = comp(w.root)
    w.root = comp(parent)
    w.root:SetPos(o.x, o.y)
    -- (kept within its smallest size, resizable and titled, as PrettyUI's windows are)
    w.minWidth, w.minHeight = o.minWidth or 0, o.minHeight or 0
    w.root.width, w.root.height = math.max(o.width, w.minWidth), math.max(o.height, w.minHeight)
    w.resize = { SetEnabled = function() end }
    w.titleDrag = comp(parent)
    w.content = comp(w.root)
    w.closeButton = comp(w.root)
    w._scroll = { root = comp(w.root), viewport = comp(w.root), content = w.content, scrollY = 0, scrollHeight = 0, height = 100,
        Refresh = function() end, SetSize = function(self, w, h, wa, ha) self.sized = { w, h, wa, ha } end }
    w._scroll.root:SetPos(8, 32)
    w._scroll.root.width, w._scroll.root.height = o.width - 16, o.height - 16
    w.Show = function(self) self.root.hidden = false self:_SyncOverlays(false) end
    w.Hide = function(self) self.root.hidden = true end
    w.SetContentHeight = function() end
    w.SetScrollPosition = function() end
    w._SyncOverlays = function() end
    w.SetSize = function(self, width, height)
        self.root.width, self.root.height = math.max(width, self.minWidth), math.max(height, self.minHeight)
        self:_SyncOverlays(false)
    end
    w.Destroy = function(self) self:_SyncOverlays(false) self.destroyed = true end -- (as PrettyUI: a drag stopped)
    windows[#windows + 1] = w
    return w
end
-- The reader's Settings tab: font menus and size sliders.
local sliders, combos, texts, checkboxes = {}, {}, {}, {}
local function control(kind)
    local c = comp(nil)
    c.root = comp(nil)
    c.root.width = 400
    -- (what every PrettyUI control here has; checkboxes and others replace these with their own)
    c.SetDisabled = function(self, d) self.disabled = d end
    c.SetTooltip = function(self, t) self.tooltip = t end
    c.Refresh = function() end
    return c
end
local function page()
    local p = { root = comp(nil), content = comp(nil) }
    p._scroll = { root = comp(p.root), viewport = comp(nil), content = p.content, scrollY = 0, scrollHeight = 0, height = 100, Refresh = function() end,
        SetSize = function(self, w, h, wa, ha) self.sized = { w, h, wa, ha } end }
    p.SetContentHeight = function() end
    -- (as PrettyUI configures a page when it's made: its layout, and its content width, here its root's)
    p._flowLayout = { paddingLeft = 14, paddingRight = 14, columnGap = 8, startY = 0 }
    setmetatable(p, { __index = function(self, key) if key == "contentWidth" then return self.root.width end end })
    p.SetScrollPosition = function() end
    p.AddTitle = function() return control() end
    p.AddText = function(_, t) local c = control() c.content = type(t) == "table" and t.text or t texts[#texts + 1] = c return c end
    -- A Settings category's header: opened at once, as a click would (so every setting is on the page).
    -- An info icon: recorded with its explanation (infoIcons).
    p.AddSpriteButton = function(_, name, action, o)
        local c = control()
        c.sprite, c.options = name, o
        infoIcons = infoIcons or {}
        infoIcons[#infoIcons + 1] = c
        return c
    end
    p.AddCollapseButton = function(_, title, o)
        local c = control()
        -- (a category: its settings added in it, recorded as the page's, laid out with no padding of its own)
        c.content, c.indent, c.expanded, c.contentHeight = comp(nil), 0, o and o.expanded, 0
        c._flowLayout, c._managedFlowEntries = { paddingLeft = 0, paddingRight = 0, columnGap = 8, startY = 0 }, {}
        c.RefreshLayout = function(self) self.refreshed = (self.refreshed or 0) + 1 end
        local base = getmetatable(c).__index
        setmetatable(c, { __index = function(_, key) if base[key] ~= nil then return base[key] end return p[key] end })
        c.title, c.options = title, o
        c.left, c.middle, c.right, c.label = comp(c.root), comp(c.root), comp(c.root), comp(c.root) -- (its parts)
        c._Resize = function() end
        if o and not o.expanded and o.onToggle then o.onToggle(c, true) end
        return c
    end
    p.AddCheckboxButton = function(_, items, o)
        local c = control()
        c.items, c.options, c.disabled = items, o or {}, (o or {}).disabled == true
        for _, item in ipairs(items) do item.row, item.label = comp(c.root), comp(c.root) end -- (each row's parts)
        c.SetDisabled = function(self, d) self.disabled = d end
        c.SetSelected = function(self, value, selected) for _, item in ipairs(self.items) do if item.value == value then item.selected = selected end end end
        checkboxes[#checkboxes + 1] = c
        return c
    end
    p.AddColourPicker = function() return control() end
    p.AddSimpleButton = function() return control() end
    p.AddTextField = function() return control() end
    p.AddComboBox = function(_, o)
        local c = control()
        c.options = o
        c.entries, c.selected = o.entries, o.selectedID -- (as PrettyUI makes it)
        c.SetDisabled = function(self, d) self.disabledNow = d end
        c.SetEntries = function(self, entries, selected) self.entries, self.selected = entries, selected end
        c.GetSelectedID = function(self) return self.selected end
        c.GetSelectedLabel = function(self) for _, e in ipairs(self.entries or {}) do if e.id == self.selected then return e.label end end end
        c.Select = function(self, entryID) self.selected = entryID end
        -- (nativeCombo: the game's combo field, filled and selected directly)
        c.root.Clear = function(r) c.entries = {} r.numEntries = 0 r.entries = {} end
        c.root.Add = function(r, label, entryID) c.entries[#c.entries + 1] = { label = label, id = entryID } r.entries[#r.entries + 1] = { text = label, id = entryID } r.numEntries = #r.entries end
        c.root.Select = function(r, entryID) c.selected = entryID r.selectedID = entryID for _, e in ipairs(r.entries) do if e.id == entryID then r.selectedLabel = e.text end end end
        combos[#combos + 1] = c
        return c
    end
    p.AddSlider = function(_, o)
        local s = control()
        s.min, s.max, s.value, s.options = o.min, o.max, o.value, o
        s.SetValue = function(self, value) self.value = math.max(self.min, math.min(self.max, value)) end
        s.SetDisabled = function(self, d) self.disabled = d end
        assert(o.max > o.min, "a slider needs max > min")
        sliders[#sliders + 1] = s
        return s
    end
    return p
end
local pages = { page(), page(), page() }
MAKE_PAGE = page
tabsMade = {}
fields, buttons = {}, {}
local PrettyUI = { Window = { new = window }, CheckboxButton = { getSize = function() return 200 end },
    TextField = { new = function(parent, o)
        local f = { root = comp(parent), o = o, text = o.text or "", Destroy = function(self) self.destroyed = true end }
        f.GetText = function(self) return self.text end
        f.type = function(self, text) self.text = text o.onChange(self, "CHANGE", text) end
        f.enter = function(self) o.onSubmit(self, self.text) end
        fields[#fields + 1] = f
        return f
    end },
    SimpleButton = { new = function(parent, text, action)
      local b = { root = comp(parent), text = text, action = action }
      b.root.width, b.root.height = 120, 24
      function b:Destroy() self.destroyed = true end
      return b end },
    SpriteButton = { new = function(parent, name, action, o)
        local b = { root = comp(parent), Destroy = function() end, name = name, action = action, o = o }
        buttons[#buttons + 1] = b
        return b
    end }, Tooltip = { attach = function() return { Destroy = function() end } end },
    Tabs = { new = function(_, values, o)
      o.values = values
      tabsMade[#tabsMade + 1] = o
      tabsRoot = comp(nil)
      return { GetPage = function(_, i) return pages[i] end, Destroy = function(self) self.destroyed = true end, root = tabsRoot }
    end } }
local Settings = require("src/data/settings")
Settings.load()
Settings.values.dialogueMode = "reader" -- (written when this defaulted to off)
local History = require("src/data/history")
History.load("x")
History.addLine({ role = "narration", speaker = "", text = "You find a coin." }, true)
History.addLine({ role = "npc", speaker = "Hans", text = "Hello there, friend." }, true)
History.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
local Reader = require("src/ui/reader")
do -- a frame as main.lua's Draw runs it: what was put off (Later) first
    local Later, readerTick = require("src/later"), Reader.tick
    Reader.tick = function(dt, ...) Later.tick(dt) return readerTick(dt, ...) end
end
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
PrettyUI.NisPanel = require("tests/nis_stub")(PrettyUI.Window.new) -- (PrettyUI 1.4.0's panels)
Reader.init(PrettyUI)
require("src/data/settings").onChanged = Reader.settingsChanged -- (as main.lua passes changes on: syncModules)
Reader.conversationInProgress = function() return false end
Reader.chatConversation = function() return nil end
Reader.lastChatConversation = function() return nil end
local OptionButtons = package.loaded["src/game/option_buttons"]
OptionButtons.enabled = false
History.appendTo(History.conversations[2], { role = "npc", speaker = "Hans", text = "Bye now." })
History.appendTo(History.conversations[3], { role = "npc", speaker = "Bob", text = "Red axes here",
    markup = "<col=ff0000>Red axes</col> here" })
History.setBookPage("Fishing", 1, { { text = "Trout swim upstream." } })
History.setBookPage("Mining", 1, { { text = "Copper and tin make bronze." } })
local inProgress = false
Reader.conversationInProgress = function() return inProgress end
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
OptionButtons.enabled, inProgress = true, true
Reader.dialogueChanged()
refresh()
assert(shownText(dialoguePage.content):find("coin", 1, true), "shown while it stands in for the box")
inProgress = false
Reader.dialogueChanged()
refresh()
assert(not shownText(dialoguePage.content):find("coin", 1, true), "hidden again once it's over")
History.currentConversation, OptionButtons.enabled = currentWas, false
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
OptionButtons.enabled = true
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
OptionButtons.enabled = false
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
local combo
for _, c in ipairs(combos) do
    for _, e in ipairs(c.entries or {}) do if e.label == "Mining" then combo = c end end
end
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
local dialogueFlow = package.loaded["src/ui/reader_state"].dialogueFlow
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
dialogueFlow.follow = nil -- (the last render settled)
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
local pageWidth = dialogueFlow.page.root.width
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
