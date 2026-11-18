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
ui = { AlignMode = names, Hook = names, SelectionChangeEvent = names,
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
    continueShowing = function() return CONTINUE_SHOWING == true end,
    enabled = true,
    isOpen = function() return true end, isLive = function() return true end,
    placeAll = function() placed = placed + 1 return true end,
    placeContinue = function() return false end,
    cover = function(bounds) covered = bounds end,
    covering = function() return covered ~= nil end,
    clear = function() end,
}
package.loaded["src/ui/number_field"] = { tick = function() end, wrap = function() end }
local screen = comp(nil)
screen.width, screen.height = 1920, 1080
package.loaded["src/ui/window_style"] = {
    onTopLayer = function() return false end, attachPanel = function() end, -- (NIS panels)
    parentLayer = function() return screen end,
    bringToFront = function() end, attach = function() end, detach = function() end,
    show = function(w) w:Show() end, hide = function(w) w.root.hidden = true end, refresh = function() end,
    setGhost = function() end,
    setCloseHidden = function(window, on) window.closeHidden = on end,
    setClickThrough = function(w, on) w.clickThroughOn = on end,
    MIN_WIDTH = 32, MIN_HEIGHT = 70, MIN_CONTENT = 30, HIDE_DELAY = 0.15, setOpaque = function(w, on) w.opaqueOn = on end, addMoveGrip = function() end,
}

local windows = {}
local function window(parent, o)
    local w = { parent = parent, title = o.title }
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
    w.Show = function(self) self.root.hidden = false end
    w.Hide = function(self) self.root.hidden = true end
    w.SetContentHeight = function() end
    w.SetScrollPosition = function() end
    w._SyncOverlays = function() end
    w.SetSize = function(self, width, height)
        self.root.width, self.root.height = math.max(width, self.minWidth), math.max(height, self.minHeight)
    end
    w.Destroy = function(self) self.destroyed = true end
    windows[#windows + 1] = w
    return w
end
-- The reader's Settings tab: font menus and size sliders.
local sliders, combos, texts, checkboxes = {}, {}, {}, {}
local function control(kind)
    local c = comp(nil)
    c.root = comp(nil)
    c.root.width = 400
    return c
end
local function page()
    local p = { root = comp(nil), content = comp(nil) }
    p._scroll = { root = p.root, viewport = comp(nil), content = p.content, scrollY = 0, scrollHeight = 0, height = 100, Refresh = function() end }
    p.SetContentHeight = function() end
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
local PrettyUI = { Window = { new = window }, CheckboxButton = { getSize = function() return 200 end }, Tooltip = { attach = function() return nil end },
    -- (the search bar: a text field and the glass)
    TextField = { new = function(parent, o)
        local f = { root = comp(parent), o = o, text = o.text or "" }
        f.GetText = function(self) return self.text end
        return f
    end },
    SpriteButton = { new = function(parent, name) return { root = comp(parent), name = name } end },
    Tabs = { new = function() return { GetPage = function(_, i) return pages[i] end, Destroy = function(self) self.destroyed = true end } end } }
local Settings = require("src/data/settings")
Settings.load()
local History = require("src/data/history")
History.load("x")
History.addLine({ role = "npc", speaker = "Hans", text = "Hello." }, true)
History.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
local Reader = require("src/ui/reader")
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
Reader.init(PrettyUI)
Reader.conversationInProgress = function() return false end
Reader.chatConversation = function() return nil end
Reader.lastChatConversation = function() return nil end
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end



local reader = windows[1]
local function checkboxFor(value)
  for _, c in ipairs(checkboxes) do
    for _, item in ipairs(c.items) do if item.value == value then return c, item end end
  end
end
-- Off to start with (the game's "click-through chatbox" isn't followed).
assert(reader.clickThroughOn ~= true, "the reader takes clicks by default")
local box, item = checkboxFor("readerClickThrough")
assert(box ~= nil and item.selected ~= true, "the checkbox shows it off")
-- Turned on here: the reader lets clicks through.
box.options.onChange(box, nil, "readerClickThrough", true)
assert(reader.clickThroughOn == true and Settings.values.readerClickThrough == true, "turned on")
for _ = 1, 3 do Reader.tick(0.5) end
-- Panels that open and close still take clicks; one that can't would let them through.
local function panels()
  local list = {}
  for _, c in ipairs(pages[1].content.children) do
    if c.fill and not c.destroyed and c.clickthrough ~= nil and c.rgba == 0xFFFFFF0D then list[#list + 1] = c end
  end
  return list
end
for _, p in ipairs(panels()) do assert(p.clickthrough == false, "a panel that opens and closes takes clicks") end
Settings.set("conversationsKept", 0) -- (one conversation, always open: nothing to click)
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
local any = false
for _, p in ipairs(panels()) do any = true assert(p.clickthrough == true, "an always-open panel lets clicks through") end
assert(any, "a panel drawn")
Settings.set("conversationsKept", 200)
-- A page with a scrollbar always takes the mouse (the wheel scrolls it, never zooming the camera);
-- one that fits lets clicks through.
pages[1]._scroll.scrollbarVisible = true
pages[2]._scroll.scrollbarVisible = false
Reader.tick(0.05)
assert(pages[1]._scroll.root.clickthrough == false and pages[1]._scroll.content.clickthrough == false,
  "a page with a scrollbar takes the mouse")
assert(pages[2]._scroll.root.clickthrough == true and pages[2]._scroll.content.clickthrough == true,
  "a page that fits lets clicks through")
Reader.tick(5)
assert(pages[1]._scroll.root.clickthrough == false, "and keeps it")
pages[1]._scroll.scrollbarVisible = false
Reader.tick(0.05)
assert(pages[1]._scroll.root.clickthrough == true, "no scrollbar any more: clicks through")
-- The settings say so (in its "i").
local said = false
for _, icon in ipairs(infoIcons or {}) do
  local tip = icon.options and icon.options.tooltip
  if icon.sprite == "INFO" and tip and tip.text:find("screens with scroll bars", 1, true) then said = true end
end
assert(said, "the setting's info explains the scrollbar rule")
-- Clicks not let through the reader: every page takes the mouse.
box.options.onChange(box, nil, "readerClickThrough", false)
Reader.tick(0.05)
assert(pages[1]._scroll.root.clickthrough == false and pages[2]._scroll.root.clickthrough == false, "off: pages take it")

-- An empty Dialogue tab: a "nothing here yet" panel, closed for good with its X.
History.clearDialogue()
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
local function welcomeText()
  for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and type(c.content) == "string" and c.content:find("Nothing here yet", 1, true) then return c end
  end
end
assert(welcomeText() ~= nil, "the panel says so")
local x
for _, c in ipairs(pages[1].content.children) do
  if not c.destroyed and c.spriteID and spriteNames[c.spriteID] == "RS3_BTN_MODAL_WINDOW_1_CLOSE_NML" then x = c end
end
assert(x ~= nil and x.hooks and x.hooks.ONCLICK, "it has an X")
x.hooks.ONCLICK()
for _ = 1, 3 do Reader.tick(0.5) end
assert(welcomeText() == nil and Settings.values.welcomeDismissed == true, "closed: gone, and remembered")
-- Still gone after more clearing and redrawing.
History.clearDialogue()
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(welcomeText() == nil, "not back")
print("ok")
