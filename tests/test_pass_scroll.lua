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
    placeContinue = function() return CONTINUE_PLACED end,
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
    w._scroll.upArrow, w._scroll.downArrow = comp(w._scroll.root), comp(w._scroll.root)
    w._scroll.upArrow.rgba, w._scroll.downArrow.rgba = 0xFFFFFFFF, 0xFFFFFFFF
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
    local scrollRoot = comp(p.root)
    local upArrow, downArrow = comp(scrollRoot), comp(scrollRoot)
    upArrow.rgba, downArrow.rgba = 0xFFFFFFFF, 0xFFFFFFFF
    upArrow:SetPos(380, 0)
    upArrow.width, upArrow.height = 16, 16
    downArrow:SetPos(380, 84)
    downArrow.width, downArrow.height = 16, 16
    p._scroll = { root = scrollRoot, viewport = comp(nil), content = p.content, scrollY = 0, scrollHeight = 0, height = 100, Refresh = function() end,
        upArrow = upArrow, downArrow = downArrow,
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
        local f = { root = comp(parent), o = o, text = o.text or "", Destroy = function() end }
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
      -- (each tab's label and artwork, as PrettyUI's; _UpdateTab draws it as chosen or not again)
      local made = { GetPage = function(_, i) return pages[i] end, GetTab = function(self, i) return self.tabs[i] end, Destroy = function(self) self.destroyed = true end, root = tabsRoot, tabs = {}, activeIndex = o.activeIndex }
      for i in ipairs(values) do
        made.tabs[i] = { index = i, label = { rgba = 0xE9E5DDFF, alpha = 1 }, left = {}, middle = {}, right = {} }
      end
      made._UpdateTab = function(self, tab)
        local sprite = self.activeIndex == tab.index and "current" or "unselected"
        tab.left.spriteID, tab.middle.spriteID, tab.right.spriteID = sprite, sprite, sprite
        tab.updated = (tab.updated or 0) + 1
      end
      for _, tab in ipairs(made.tabs) do made:_UpdateTab(tab) end
      lastTabs = made
      return made
    end } }
local Settings = require("src/data/settings")
Settings.load()
local History = require("src/data/history")
History.load("x")
History.addLine({ role = "npc", speaker = "Hans", text = "Hello there, friend." }, true)
History.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
local Reader = require("src/ui/reader")
do -- a frame as main.lua's Draw runs it: what was put off (Later) first
    local Later, readerTick = require("src/later"), Reader.tick
    -- (and the box on screen, as main.lua keeps it: BoxState, from the test's Reader.boxOnScreen)
    local BoxState = require("src/game/box_state")
    Reader.tick = function(dt, ...)
        Later.tick(dt)
        BoxState.update(Reader.boxOnScreen and Reader.boxOnScreen() or nil, dt)
        return readerTick(dt, ...)
    end
end
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
PrettyUI.NisPanel = require("tests/nis_stub")(PrettyUI.Window.new) -- (PrettyUI 1.4.0's panels)
Reader.init(PrettyUI)
require("src/data/settings").onChanged = Reader.settingsChanged -- (as main.lua passes changes on: syncModules)
Reader.conversationInProgress = function() return false end
Reader.chatConversation = function() return nil end
-- The window the dialogue is picked in, by the key its layer is chosen by: the current dialogue's own
-- window, else the separate dialogue window, else the reader.
Settings.values.dialogueMode, Settings.values.separateDialogue = "window", true
assert(require("src/ui/reader_state").targetKey() == "active", "the current dialogue's window")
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
assert(require("src/ui/window_sizes").minHeightFor("separate:books", 70) == 70 and require("src/ui/window_sizes").minHeightFor("active", 70) == 70, "the others as they were")
local OB = package.loaded["src/game/option_buttons"]
OB.enabled = false
assert(require("src/ui/window_sizes").minHeightFor("reader", 70) == 70, "replace off: as it was")
OB.enabled = true
Reader.lastChatConversation = function() return nil end

-- The dialogue in progress, picked in the reader (no window of its own), on a page with a scrollbar:
-- the clicks let through to the game's continue button under its panel stay let through, frame
-- after frame (the page's "a scrollbar takes the mouse" mustn't take them back).
local OptionButtons = package.loaded["src/game/option_buttons"]
OptionButtons.enabled = true
Settings.values.dialogueMode = "reader"
CONTINUE_PLACED = true
Reader.conversationInProgress = function() return true end
Reader.show()
Reader.tick(0.2)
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
for _ = 1, 5 do Reader.tick(0.2) end
assert(scroll.content.clickthrough == true and scroll.viewport.clickthrough == true and scroll.root.clickthrough == true,
    ("let through to the game's button: %s %s %s"):format(tostring(scroll.root.clickthrough),
    tostring(scroll.viewport.clickthrough), tostring(scroll.content.clickthrough)))
-- Once it's gone (the dialogue over), the page takes the mouse again (it has a scrollbar).
CONTINUE_PLACED = false
Reader.conversationInProgress = function() return false end
OptionButtons.isOpen = function() return false end
Reader.dialogueChanged()
for _ = 1, 5 do Reader.tick(0.2) end
assert(scroll.root.clickthrough == false and scroll.content.clickthrough == false, "taken back after")
-- Open options in the options' colour only in the window where they're picked: in the reader when it is
-- that window, dimmed there with the current dialogue's own window on.
local function optionLabel()
    local found
    for _, c in ipairs(page.content.children) do
        if not c.destroyed and c.content == "1. Hi." then found = c end
    end
    return found
end
OptionButtons.isOpen = function() return true end
Reader.conversationInProgress = function() return true end
History.addLine({ role = "choice", speaker = "", text = "Choose an option:", options = { "Hi.", "Bye." } }, false)
Settings.values.dialogueMode = "reader"
Reader.dialogueChanged()
for _ = 1, 5 do Reader.tick(0.2) end
assert(optionLabel() and optionLabel().rgba == Settings.values.optionColour, "picked in the reader: the options' colour")
Settings.values.dialogueMode = "window"
Reader.dialogueChanged()
for _ = 1, 5 do Reader.tick(0.2) end
assert(optionLabel() and optionLabel().rgba ~= Settings.values.optionColour, "picked in its own window: dimmed in the reader")
Settings.values.dialogueMode = "reader"
-- With "replace native dialogue UI" on and the current dialogue's own window off, the reader (where the
-- dialogue is picked) kept as big as the box and the dialogue need, made so if it was smaller; back to its
-- own smallest with the setting off.
OptionButtons.enabled = true
Settings.values.dialogueMode = "reader"
reader.root.width, reader.root.height = 60, 90
Reader.settingsChanged() -- (as Settings.set tells it, through main.lua: applied at once)
Reader.tick(0.05)
assert(reader.minHeight == 167 and reader.root.height == 167, "as tall as the box needs below its tabs: " .. tostring(reader.root.height))
assert(reader.minWidth == require("src/ui/window_sizes").dialogueMinWidth() and reader.root.width == reader.minWidth,
    "as wide as a character, the continue arrow and a scrollbar: " .. tostring(reader.root.width))
OptionButtons.enabled = false
Reader.settingsChanged()
Reader.tick(0.05)
assert(reader.minHeight < 167 and reader.minWidth < require("src/ui/window_sizes").dialogueMinWidth() + 1, "the setting off: its own smallest")
OptionButtons.enabled = true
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
Reader.conversationInProgress = function() return true end
History.addLine({ role = "npc", speaker = "Hans", text = "Are you listening?" }, true)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.2) end
choose(2) -- (Books)
for _ = 1, 3 do Reader.tick(0.05) end
assert(dialogueTab.label.rgba == 0xE9E5DDFF, "no box up: no flash")
box = 1184
Reader.tick(0.05)
assert(dialogueTab.label.rgba == 0xFAD794FF and dialogueTab.left.spriteID ~= "unselected", "another tab chosen: flashes")
Reader.tick(0.5)
assert(dialogueTab.label.rgba == 0xE9E5DDFF and dialogueTab.left.spriteID == "unselected", "and back, in turn")
Reader.tick(0.5)
assert(dialogueTab.label.rgba == 0xFAD794FF, "and on again")
-- Chosen while it flashes: shown at the end where the waiting dialogue is (the bottom, newest last).
scroll.scrollY, scroll.scrollHeight, scroll.height = 0, 10000, 100 -- (left at the top of a long page)
local scrolledTo = nil
page.SetScrollPosition = function(_, position) scrolledTo = position end
choose(1)
for _ = 1, 3 do Reader.tick(0.2) end
assert(scrolledTo == math.maxinteger, "scrolled to the bottom: " .. tostring(scrolledTo))
page.SetScrollPosition = function() end
scroll.scrollHeight = 0
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.2) end
scroll.scrollY, scroll.height = 0, 5000
Reader.tick(0.05)
assert(dialogueTab.label.rgba == 0xE9E5DDFF and dialogueTab.left.spriteID == "current", "its panel in view: no flash")
scroll.scrollY, scroll.height = 100000, 50 -- (scrolled far below it)
Reader.tick(0.05)
assert(scroll.upArrow.rgba == 0xFAD794FF and scroll.downArrow.rgba == 0xFFFFFFFF, "scrolled below it: the up arrow flashes")
assert(dialogueTab.label.rgba == 0xE9E5DDFF, "not the tab (it's chosen)")
Reader.tick(0.5)
assert(scroll.upArrow.rgba == 0xFFFFFFFF, "and back, in turn")
-- The flashing arrow clicked (a layer of ours over it takes the click): scrolled straight up to the
-- waiting dialogue's panel (its top in view).
local catcher
for _, c in ipairs(scroll.root.children) do
    if not c.destroyed and c.clickthrough == false and c.hooks and c.hooks.ONCLICK then catcher = c end
end
assert(catcher ~= nil and catcher.x == 380 and catcher.y == 0 and catcher.width == 16, "a layer over the up arrow")
local livePanel
for _, c in ipairs(page.content.children) do
    if not c.destroyed and c.fill == true and (livePanel == nil or c.y > livePanel.y) then livePanel = c end
end
local jumpedTo = nil
page.SetScrollPosition = function(_, position) jumpedTo = position end
catcher.hooks.ONCLICK(catcher)
Reader.tick(0.05)
assert(livePanel ~= nil and jumpedTo == math.floor(livePanel.y), ("to the panel's top: %s vs %s"):format(tostring(jumpedTo),
    tostring(livePanel and livePanel.y)))
page.SetScrollPosition = function() end
scroll.scrollY, scroll.height = 0, 5000
Reader.tick(0.05)
assert(scroll.upArrow.rgba == 0xFFFFFFFF and dialogueTab.left.spriteID == "current", "back in view: nothing flashing")
assert(catcher.destroyed == true, "the layer over it gone with the flash")
scroll.scrollY, scroll.height = 0, 1 -- (only the page's very top in view: the conversation in progress below)
Reader.tick(0.05)
assert(scroll.downArrow.rgba == 0xFAD794FF and scroll.upArrow.rgba == 0xFFFFFFFF, "scrolled above it: the down arrow flashes")
scroll.scrollY, scroll.height = 0, 5000
Reader.tick(0.05)
assert(scroll.downArrow.rgba == 0xFFFFFFFF, "back in view: back to its own colour")
box = nil
-- The Dialogue tab in a window of its own: its scrollbar's arrow towards the waiting dialogue flashes too,
-- and a click there scrolls straight to it.
Settings.values.separateDialogue = true
Settings.values.dialogueMode = "reader"
Reader.rebuild()
for _ = 1, 5 do Reader.tick(0.2) end
local dialogueWindow
for i = #windows, 1, -1 do if not windows[i].destroyed and windows[i].title == "Dialogue" then dialogueWindow = windows[i] break end end
assert(dialogueWindow ~= nil, "the separate dialogue window")
local own = dialogueWindow._scroll
dialogueWindow.surface.left, dialogueWindow.headerLeft = { rgba = 0xFFFFFFFF }, { rgba = 0xFFFFFFFF }
own.height = 5000 -- (all of it in view to start with)
box = 1184
History.addLine({ role = "npc", speaker = "Hans", text = "Still there?" }, true)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.2) end
own.scrollY, own.height = 100000, 50 -- (scrolled far below it)
Reader.tick(0.05)
assert(own.upArrow.rgba == 0xFAD794FF, "its up arrow flashes")
-- ... and the panel's frame and header, until the mouse goes over the panel.
assert(dialogueWindow.surface.left.rgba == 0xFAD794FF and dialogueWindow.headerLeft.rgba == 0xFAD794FF, "its frame flashes")
Reader.tick(0.5)
assert(dialogueWindow.surface.left.rgba == 0xFFFFFFFF, "in turn")
local overlay
for _, c in ipairs(dialogueWindow.root.children) do
    if not c.destroyed and c.clickthrough == true and c.hooks and c.hooks.ONMOUSEOVER then overlay = c end
end
assert(overlay ~= nil, "a see-through layer over the window notices the mouse")
Reader.tick(0.5)
assert(dialogueWindow.surface.left.rgba == 0xFAD794FF, "flashing again")
overlay.hooks.ONMOUSEOVER(overlay)
Reader.tick(0.05)
assert(dialogueWindow.surface.left.rgba == 0xFFFFFFFF and dialogueWindow.headerLeft.rgba == 0xFFFFFFFF, "noticed: its own colours")
assert(overlay.destroyed == true, "the layer gone")
Reader.tick(0.5)
Reader.tick(0.5)
assert(dialogueWindow.surface.left.rgba == 0xFFFFFFFF, "not again while still scrolled away")
-- Seen, then scrolled away again: flashes again.
own.scrollY, own.height = 0, 5000
Reader.tick(0.05)
own.scrollY, own.height = 100000, 50
Reader.tick(0.05)
assert(dialogueWindow.surface.left.rgba == 0xFAD794FF, "scrolled away again: flashes again")
local ownCatcher
for _, c in ipairs(own.root.children) do
    if not c.destroyed and c.clickthrough == false and c.hooks and c.hooks.ONCLICK then ownCatcher = c end
end
local ownJump = nil
dialogueWindow.SetScrollPosition = function(_, position) ownJump = position end
ownCatcher.hooks.ONCLICK(ownCatcher)
Reader.tick(0.05)
assert(type(ownJump) == "number" and ownJump < 100000, "a click there scrolls to it: " .. tostring(ownJump))
own.scrollY, own.height = 0, 5000
box = nil
Reader.tick(0.05)
assert(own.upArrow.rgba == 0xFFFFFFFF, "back to its own colour")
Settings.values.separateDialogue = false
-- The reader's X with more than one tab: only the tab shown closed (the reader made again without it);
-- the last one closes the reader; opened again, all its tabs back.
Settings.values.separateDialogue, Settings.values.separateBooks = false, false
Reader.rebuild()
for _ = 1, 5 do Reader.tick(0.2) end
local function readerWindow()
    for i = #windows, 1, -1 do if not windows[i].destroyed and windows[i].title == "Read Later" then return windows[i] end end
end
-- (the reader made and wanted open)
local function readerOpen()
    local State = require("src/ui/reader_state")
    return State.window ~= nil and State.wantOpen
end
local function tabLabels()
    local labels = {}
    for _, value in ipairs(tabsMade[#tabsMade].values) do labels[#labels + 1] = value.text end
    return table.concat(labels, ",")
end
assert(tabLabels() == "Dialogue,Books,Settings", "all three tabs: " .. tabLabels())
tabsMade[#tabsMade].onChange(nil, 1) -- (the Dialogue tab shown)
readerWindow().options.onClose()
for _ = 1, 5 do Reader.tick(0.2) end
assert(readerOpen() and tabLabels() == "Books,Settings", "the Dialogue tab closed, the reader open: " .. tabLabels())
readerWindow().options.onClose()
for _ = 1, 5 do Reader.tick(0.2) end
assert(readerOpen() and tabLabels() == "Settings", "the Books tab closed: " .. tabLabels())
readerWindow().options.onClose()
assert(not readerOpen(), "the last tab: the reader closed")
Reader.show()
for _ = 1, 5 do Reader.tick(0.2) end
assert(readerOpen() and tabLabels() == "Dialogue,Books,Settings", "opened again: all its tabs back: " .. tabLabels())
-- Logging out while the Dialogue tab flashes: the flash goes with the windows (nothing left to put back).
tabsMade[#tabsMade].onChange(nil, 2) -- (Books shown)
lastTabs.activeIndex = 2
box = 1184
Reader.tick(0.05)
assert(lastTabs.tabs[1].label.rgba == 0xFAD794FF, "the Dialogue tab flashes")
Reader.destroy()
Reader.tick(0.05)
Reader.tick(0.5)
box = nil
print("ok")
