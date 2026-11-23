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
ui = { InputFieldFilterMode = names, AlignMode = names, InputFieldFilterMode = names, Hook = names, SelectionChangeEvent = names,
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
        Refresh = function() end }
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
    p._scroll = { root = p.root, viewport = comp(nil), content = p.content, scrollY = 0, scrollHeight = 0, height = 100, Refresh = function() end }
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
local PrettyUI = { Window = { new = window }, CheckboxButton = { getSize = function() return 200 end }, Tooltip = { attach = function() return { Destroy = function() end } end },
    -- (the search bar: a text field and the glass)
    TextField = { new = function(parent, o)
        local f = { root = comp(parent), o = o, text = o.text or "", Destroy = function() end }
        f.GetText = function(self) return self.text end
        return f
    end },
    SimpleButton = { new = function(parent, text, action)
      local b = { root = comp(parent), text = text, action = action }
      b.root.width, b.root.height = 120, 24
      function b:Destroy() self.destroyed = true end
      return b end },
    SpriteButton = { new = function(parent, name) return { root = comp(parent), Destroy = function() end, name = name } end },
    Tabs = { new = function(_, values, o)
      o.values = values
      tabsMade[#tabsMade + 1] = o
      o.made = { GetPage = function(_, i) return pages[i] end, Destroy = function(self) self.destroyed = true end }
      return o.made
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
    Reader.tick = function(dt, ...) Later.tick(dt) return readerTick(dt, ...) end
end
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
PrettyUI.NisPanel = require("tests/nis_stub")(PrettyUI.Window.new) -- (PrettyUI 1.4.0's panels)
Reader.init(PrettyUI)
require("src/data/settings").onChanged = Reader.settingsChanged -- (as main.lua passes changes on: syncModules)
Reader.conversationInProgress = function() return false end
Reader.chatConversation = function() return nil end
Reader.lastChatConversation = function() return nil end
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
local renderDialogue, renderBooks = DialogueTab.renderDialogue, BooksTab.renderBooks
DialogueTab.renderDialogue = function(...) drawn.dialogue = (drawn.dialogue or 0) + 1 return renderDialogue(...) end
BooksTab.renderBooks = function(...) drawn.books = (drawn.books or 0) + 1 return renderBooks(...) end
live("Books"):SetSize(live("Books").root.width + 40, live("Books").root.height)
Reader.tick(0.5)
assert(drawn.books == 1 and drawn.dialogue == nil, "only the Books window drawn again")
drawn = {}
live("Read Later"):SetSize(live("Read Later").root.width + 40, live("Read Later").root.height)
Reader.tick(0.5)
assert(drawn.books == nil and drawn.dialogue == nil, "the reader (only Settings in it): neither drawn again")
DialogueTab.renderDialogue, BooksTab.renderBooks = renderDialogue, renderBooks
-- Issue #3: the reader's last tab (Settings) closed while the Dialogue window stays open hides only the
-- reader; the dialogue is still picked in the Dialogue window, also after the windows are made again.
local State = require("src/ui/reader_state")
Settings.values.dialogueMode = "reader" -- (with it on, the dialogue is picked in that window)
local reader = live("Read Later")
reader.options.onClose()
reader.root.hidden = true
assert(Settings.values.windowOpen == true, "the reader still wanted")
local target, _, shown = State.liveTarget()
assert(target == live("Dialogue"), "picked in the Dialogue window")
assert(shown == true, "the Dialogue window counts as shown")
Reader.rebuild()
for _ = 1, 3 do Reader.tick(0.5) end
assert(live("Read Later").root.hidden == true, "the reader stays hidden when made again")
target, _, shown = State.liveTarget()
assert(target == live("Dialogue") and shown == true, "still picked in the Dialogue window")
-- A cutscene meanwhile: the panels hidden (PrettyUI turns them off to hide them), but the reader not closed for good
-- (it would be with no panel open), and the panels back after.
require("src/game/cutscene").playing = true Reader.cutsceneChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(live("Dialogue"):IsActive() == false and live("Books"):IsActive() == false, "hidden for the cutscene")
assert(Settings.values.windowOpen == true and State.wantOpen == true, "the reader not closed by it")
require("src/game/cutscene").playing = false Reader.cutsceneChanged()
Reader.tick(0.5)
assert(live("Dialogue"):IsActive() == true and live("Books"):IsActive() == true, "back after it")
target, _, shown = State.liveTarget()
assert(target == live("Dialogue") and shown == true, "still picked in the Dialogue window after it")
-- Then the last own window closed: the reader closed too.
live("Books"):Close()
assert(Settings.values.windowOpen == true, "one window still open")
live("Dialogue"):Close()
assert(Settings.values.windowOpen == false, "every window closed: the reader closed")
assert(select(3, State.liveTarget()) == false, "nothing shown")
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
assert(select(3, State.liveTarget()) == false, "nothing shown to pick the dialogue in")
Reader.show()
assert(live("Dialogue").root.hidden ~= true, "back when the reader's opened")
-- Destroyed while hidden for a cutscene (a reload or logout): turned back on first, so it isn't left off.
require("src/game/cutscene").playing = true Reader.cutsceneChanged()
for _ = 1, 3 do Reader.tick(0.5) end
local hiddenPanel = live("Dialogue")
assert(hiddenPanel:IsActive() == false, "hidden for the cutscene")
Reader.destroy()
assert(hiddenPanel.destroyed and hiddenPanel:IsActive() == true, "on again before it went")
require("src/game/cutscene").playing = false Reader.cutsceneChanged()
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
-- Another character's history loaded: the Dialogue tab's place, kept by conversation id, is dropped.
State.savedView, State.pendingView = { key = 1, offset = 0 }, { key = 1, offset = 0 }
Reader.historyReloaded()
assert(State.savedView == nil and State.pendingView == nil, "the old place forgotten")
print("ok")
