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
    Destroy = function(s) s.destroyed = true end, SetHeight = function(s, h) s.height = h end, MoveToFront = function() end,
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
    p.SetScrollPosition = function(self, y) self.scrolledTo = y end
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
        c.root.entryText = { rgba = 0xF2E2BCFF, font = 77, isShadowed = true, alpha = 1 } -- (the title cover reads it)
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
        local f = { root = comp(parent), o = o, text = o.text or "" }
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
      SIMPLE_BUTTONS = SIMPLE_BUTTONS or {}
      SIMPLE_BUTTONS[#SIMPLE_BUTTONS + 1] = b
      return b end },
    SpriteButton = { new = function(parent, name, action, o)
        local b = { root = comp(parent), name = name, action = action, o = o }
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
Reader.init(PrettyUI)
require("src/data/settings").onChanged = Reader.settingsChanged -- (as main.lua passes changes on: syncModules)
Reader.conversationInProgress = function() return false end
Reader.chatConversation = function() return nil end
Reader.lastChatConversation = function() return nil end

-- Two documents of the same title from different items: kept apart (by what they came from), and told
-- apart in the dropdown by their first few words.
-- An old book of that title, saved before its source was known.
History.setBookPage("Notes", 0, { { text = "Remember to feed the cat." } })
-- The same item read again: that book, now knowing its source (not split in two).
local changed, key = History.setBookPage("Notes", 0, { { text = "Remember to feed the cat today please." } }, nil, "obj:101")
assert(changed and #History.books == 1, "the old one took the source, not a new book")
assert(History.books[1].source == "obj:101" and key == History.bookKey(History.books[1]), "its key")
-- Another item named Notes: a book of its own.
local _, other = History.setBookPage("Notes", 0, { { text = "The treasure lies under the old oak tree." } }, nil, "obj:202")
assert(#History.books == 2 and other ~= key, "a second Notes, kept apart")
-- Reading the first one again updates it, not the second.
History.setBookPage("Notes", 0, { { text = "Remember to feed the cat today please now." } }, nil, "obj:101")
local first, second
for _, book in ipairs(History.books) do
    if book.source == "obj:101" then first = book else second = book end
end
assert(first.pages[1].paragraphs[1].text:find("now", 1, true), "the first updated")
assert(second.pages[1].paragraphs[1].text:find("treasure", 1, true), "the second untouched")
-- A book alone under its title: no words added.
History.setBookPage("Atlas", 1, { { text = "Maps of the world." } })

Reader.show()
require("src/ui/reader_state").openTabKey = "books" -- (the Books tab shown: only a page on screen is drawn)
Reader.bookChanged(other)
for _ = 1, 3 do Reader.tick(0.5) end
local combo
for _, c in ipairs(combos) do
    for _, e in ipairs(c.entries or {}) do if e.label:find("Atlas", 1, true) then combo = c end end
end
assert(combo ~= nil, "the books dropdown")
local labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = e.id end
assert(labels["Notes (Remember to feed the...)"], "the first Notes, by its first words")
assert(labels["Notes (The treasure lies under...)"], "the second Notes, by its first words")
assert(labels["Atlas"], "a title of its own: as it is")
local function shown()
    local t = {}
    for _, c in ipairs(pages[2].content.children) do
        if not c.destroyed and type(c.content) == "string" then t[#t + 1] = c.content end
    end
    return table.concat(t, " | ")
end
assert(shown():find("treasure", 1, true), "the one just read is shown: " .. shown())
-- Picking the other Notes in the dropdown: that one shown, also after the history was loaded again (as on
-- entering the game: the dropdown's ids still found).
Reader.historyReloaded()
for _ = 1, 3 do Reader.tick(0.5) end
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = e.id end
local id = labels["Notes (Remember to feed the...)"]
combo.selected = id
combo.options.onChange(combo, id, nil, "SELECTED")
for _ = 1, 3 do Reader.tick(0.5) end
assert(shown():find("feed the cat", 1, true) and not shown():find("treasure", 1, true), "the other shown: " .. shown())
-- The dropdown: the blank page first, then the books A to Z (not by when they were read).
local order = {}
for i, e in ipairs(combo.entries) do order[i] = e.label end
assert(order[1] == "(Blank page)" and order[2] == "Atlas" and order[3] == "Notes (Remember to feed the...)"
    and order[4] == "Notes (The treasure lies under...)", "A to Z: " .. table.concat(order, ", "))
-- Each book opens where it was left: scrolled down this one, another picked, then this one again.
local page = pages[2]
page._scroll.scrollY = 240
id = labels["Atlas"]
combo.selected = id
combo.options.onChange(combo, id, nil, "SELECTED")
for _ = 1, 3 do Reader.tick(0.5) end
assert(page.scrolledTo == 0, "a book not read here yet: at its top: " .. tostring(page.scrolledTo))
page._scroll.scrollY = 0
id = labels["Notes (Remember to feed the...)"]
combo.selected = id
combo.options.onChange(combo, id, nil, "SELECTED")
for _ = 1, 3 do Reader.tick(0.5) end
assert(page.scrolledTo == 240, "back where it was left: " .. tostring(page.scrolledTo))
-- At the end of the book, a button deleting it: gone from the saved books and the dropdown.
local delete
for _, b in ipairs(SIMPLE_BUTTONS) do if not b.destroyed and b.text == "Delete this book" then delete = b end end
assert(delete ~= nil, "the delete button")
local before = #History.books
delete.action()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#History.books == before - 1 and first.source == "obj:101", "one book deleted")
for _, book in ipairs(History.books) do assert(book ~= first, "the one shown deleted") end
for _, e in ipairs(combo.entries) do assert(e.label ~= "Notes (Remember to feed the...)", "gone from the dropdown") end
assert(not shown():find("feed the cat", 1, true), "no longer shown: " .. shown())
-- Another tab shown: a book page saved meanwhile isn't drawn, only noted, and is drawn once the Books tab shows.
local ReaderState = require("src/ui/reader_state")
local BooksTab = require("src/ui/books_tab")
local renders, renderBooks = 0, BooksTab.renderBooks
BooksTab.renderBooks = function(...) renders = renders + 1 return renderBooks(...) end
ReaderState.openTabKey = "dialogue"
History.setBookPage("Atlas", 2, { { text = "More maps." } })
Reader.bookChanged("Atlas")
for _ = 1, 3 do Reader.tick(0.5) end
assert(renders == 0 and ReaderState.drawWhenShown.books == true, "not on screen: not drawn")
ReaderState.openTabKey = "books"
ReaderState.drawWhenShown.books, ReaderState.pending.books = nil, true -- (as choosing the tab does)
for _ = 1, 2 do Reader.tick(0.5) end
assert(renders == 1, "drawn once shown")
BooksTab.renderBooks = renderBooks
print("ok")
