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
    Text = { new = function(p) local t = comp(p) ui.madeTexts[#ui.madeTexts + 1] = t return t end }, Rectangle = { new = comp }, Sprite = { new = comp }, Layer = { new = comp } }
ui.madeTexts = {}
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
tooltips = {}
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
      return b end },
    SpriteButton = { new = function(parent, name, action, o)
        local b = { root = comp(parent), name = name, action = action, o = o }
        buttons[#buttons + 1] = b
        return b
    end }, Tooltip = { attach = function(target, parent, o) tooltips[#tooltips + 1] = { target = target, text = o.text } return { Destroy = function() end } end },
    Tabs = { new = function(_, values, o)
      o.values = values
      tabsMade[#tabsMade + 1] = o
      tabsRoot = comp(nil)
      return { GetPage = function(_, i) return pages[i] end, Destroy = function(self) self.destroyed = true end, root = tabsRoot }
    end } }
local Settings = require("src/data/settings")
Settings.load()
local History = require("src/data/history")
local splitPart = require("tests/locals")(History, "splitPart")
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

-- Books with pages not read yet: "(incomplete)" after their title in the dropdown (and the title laid
-- over it), and an arrow at the end whose hover says to flip through all the pages.
History.setBookPage("Note", 0, { { text = "A single note." } })
History.setBookPage("Late", 3, { { text = "Page three." } })
History.setBookPage("Late", 4, { { text = "Page four." } })
History.setBookPage("Gappy", 1, { { text = "One." } })
History.setBookPage("Gappy", 2, { { text = "Two." } }, true) -- (its arrow showing, page 3 then skipped)
History.setBookPage("Gappy", 5, { { text = "Five." } })
History.setBookPage("Gappy", 6, { { text = "Six." } })
History.setBookPage("Short", 1, { { text = "Begin." } }, true) -- (its next page arrow showing)
History.setBookPage("Short", 2, { { text = "Middle." } }, true)
History.setBookPage("Full", 1, { { text = "Start." } })
History.setBookPage("Full", 2, { { text = "End." } })
Reader.show()
local function frames(n) for _ = 1, n do Reader.tick(0.5) end end
frames(2)
tabsMade[#tabsMade].onChange(nil, 2) -- (the Books tab opened: a tab not shown is drawn once it's opened)
frames(1)
local combo
for _, c in ipairs(combos) do
    for _, e in ipairs(c.entries or {}) do if e.label:find("Note", 1, true) then combo = c end end
end
assert(combo ~= nil, "the books dropdown")
combo.root.entryText = { rgba = 0xF2E2BCFF, font = 77, isShadowed = true, alpha = 1 }
combo.root.x, combo.root.y, combo.root.width, combo.root.height = 12, 10, 300, 30
local labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Full"] and labels["Note"], "complete books as they are")
assert(labels["Gappy (incomplete)"], "a page read with its arrow showing, the next one not read: incomplete")
assert(labels["Late"], "starting past page 1 isn't counted (books always open at page 1)")
assert(labels["Short (incomplete)"], "more pages after the last read (the arrow was showing): incomplete")
local page = pages[2]
local function arrows()
    local found = {}
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and c.spriteID ~= nil and spriteNames[c.spriteID] == "RS3_ICON_DIRECTION_DOWN_32PX_2" then
            found[#found + 1] = c
        end
    end
    return found
end
local function tipOn(target)
    for _, t in ipairs(tooltips) do if t.target == target then return t.text end end
end
-- Full is shown (the last read): no arrow.
assert(#arrows() == 0, "no arrow for a complete book")
-- Gappy: an arrow after its text, with the tip.
Reader.bookChanged("Gappy")
frames(2)
local found = arrows()
assert(#found == 1, "an arrow: " .. #found)
local tip = tipOn(found[1])
assert(tip and tip:find("flip through all", 1, true), "its tip: " .. tostring(tip))
local function textY(s)
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and c.content == s then return c.y end
    end
end
assert(found[1].y > textY("Two.") and found[1].y < textY("Five."), "just after the page it's for (page 2)")
-- The title laid over the dropdown says so too.
local cover
for i = #ui.madeTexts, 1, -1 do
    local t = ui.madeTexts[i]
    if t.maxLines == 1 and t.alignVertical == "CENTRE" and t.hidden == false then cover = t break end
end
assert(cover and cover.content == "Gappy (incomplete)", "the title over the dropdown: " .. tostring(cover and cover.content))
-- Every page read now: no longer marked.
History.setBookPage("Gappy", 3, { { text = "Three." } })
History.setBookPage("Gappy", 4, { { text = "Four." } })
Reader.bookChanged("Gappy")
frames(2)
assert(#arrows() == 0, "no arrow once complete")
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Gappy"] and not labels["Gappy (incomplete)"], "no longer marked")
-- Short's last pages read (no arrow): complete; and re-reading an early page (arrow showing) doesn't
-- undo that.
History.setBookPage("Short", 3, { { text = "Close." } }, false)
History.setBookPage("Short", 4, { { text = "Fin." } }, false)
Reader.bookChanged("Short")
frames(2)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Short"] and #arrows() == 0, "complete once its last pages are read")
History.setBookPage("Short", 1, { { text = "Begin." } }, true)
Reader.bookChanged("Short")
frames(2)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Short"], "re-reading an early page doesn't make it incomplete again")
-- A title naming a part ("... page 2", "... (Part 3)", any case): split into the book's title, the part, and the
-- title any part has.
local base, part, format = splitPart("Behemoth Notes (Part 3)")
assert(base == "Behemoth Notes" and part == 3 and format == "Behemoth Notes (Part %d)", "(Part 3): " .. tostring(format))
base, part, format = splitPart("Custodian's log page 12")
assert(base == "Custodian's log" and part == 12 and format == "Custodian's log page %d", "page 12: " .. tostring(format))
assert(splitPart("A journal page") == nil and splitPart("Page 2") == nil, "not parts")
-- A book in parts: one book under the title without the part (whatever item each part was read from), each
-- part's title over its pages, and the parts not read yet noted where they're missing (parts start at 1).
local _, key = History.setBookPage("Custodian's log page 2", 1, { { text = "Prison log." } }, false, "obj:1")
History.setBookPage("Custodian's log page 4", 1, { { text = "Page four, one." } }, false, "obj:2")
History.setBookPage("Custodian's log page 4", 2, { { text = "Page four, two." } }, false, "obj:2")
assert(key == "Custodian's log", "one book, by the title without the part: " .. tostring(key))
local count = 0
for _, book in ipairs(History.books) do if book.title == "Custodian's log" then count = count + 1 end end
assert(count == 1, "the parts in one book: " .. count)
Reader.bookChanged(key)
frames(2)
local function shownInOrder()
    local texts = {}
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and type(c.content) == "string" and c.content ~= "" then texts[#texts + 1] = c.content end
    end
    return table.concat(texts, " | ")
end
local text = shownInOrder()
local function at(s) return text:find(s, 1, true) or math.huge end
assert(at("Custodian's log page 1 not read yet") < at("Custodian's log page 2 |") and at("Custodian's log page 2 |") < at("Prison log.")
    and at("Prison log.") < at("Custodian's log page 3 not read yet") and at("Custodian's log page 3 not read yet")
    < at("Custodian's log page 4 |") and at("Custodian's log page 4 |") < at("Page four, two."), "parts in order: " .. text)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Custodian's log"] and not labels["Custodian's log (incomplete)"],
    "parts not read yet: not incomplete (they may not be the player's yet)")
-- A part read with its arrow showing, its next page not read: incomplete.
History.setBookPage("Custodian's log page 2", 2, { { text = "More of two." } }, true, "obj:1")
Reader.bookChanged(key)
frames(2)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Custodian's log (incomplete)"], "a part's arrow showing: incomplete")
-- Its arrow just after that part's page, not at the end of the book; another part's too: an arrow each.
local function yOf(s)
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and c.content == s then return c.y end
    end
end
local partArrows = arrows()
assert(#partArrows == 1 and partArrows[1].y > yOf("More of two.") and partArrows[1].y < yOf("Custodian's log page 4"),
    "after the page it's for: " .. #partArrows)
History.setBookPage("Custodian's log page 4", 2, { { text = "Page four, two." } }, true, "obj:2")
Reader.bookChanged(key)
frames(2)
partArrows = arrows()
assert(#partArrows == 2 and partArrows[2].y > yOf("Page four, two."), "two parts not finished: two arrows: " .. #partArrows)
History.setBookPage("Custodian's log page 4", 3, { { text = "Page four, three." } }, false, "obj:2")
History.setBookPage("Custodian's log page 2", 3, { { text = "The rest of two." } }, false, "obj:1")
History.setBookPage("Custodian's log page 1", 1, { { text = "The first." } }, false, "obj:3")
History.setBookPage("Custodian's log page 3", 1, { { text = "The third." } }, false, "obj:4")
Reader.bookChanged(key)
frames(2)
labels = {}
for _, e in ipairs(combo.entries) do labels[e.label] = true end
assert(labels["Custodian's log"] and not shownInOrder():find("not read yet", 1, true), "every part read: none noted")
-- The game's colours shown (with "keep the game's colours" on), and each line the game broke a paragraph into a
-- label of its own.
History.setBookPage("Coloured", 1, { { text = "A red word.\nThe next line.", markup = "A <col=ff0000>red</col> word.\nThe next line." } })
Reader.bookChanged("Coloured")
frames(2)
text = shownInOrder()
assert(text:find("A <col=ff0000>red</col> word. | The next line.", 1, true), "colours and line breaks: " .. text)
Settings.values.gameColours = false
Reader.bookChanged("Coloured")
frames(2)
assert(shownInOrder():find("A red word. | The next line.", 1, true), "the setting off: plain: " .. shownInOrder())
Settings.values.gameColours = true
print("ok")
