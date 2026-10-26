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
    Destroy = function(s) s.destroyed = true end, MoveToFront = function() end,
    IterateDynamicComponents = function() end,
}
local function comp(parent)
    local c = setmetatable({ x = 0, y = 0, width = 100, height = 100, hidden = false, visibleGlobal = true,
        parent = parent, xyGlobal = { x = 0, y = 0 }, children = {} }, CompMT)
    if parent and parent.children then parent.children[#parent.children + 1] = c end
    return c
end
local names = setmetatable({}, { __index = function(_, k) return k end })
ui = { InputFieldActionResult = names, AlignMode = names, Hook = names, SelectionChangeEvent = names,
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
package.loaded["src/option_buttons"] = {
    enabled = true,
    isOpen = function() return true end, isLive = function() return true end,
    placeAll = function() placed = placed + 1 return true end,
    placeContinue = function() return false end,
    cover = function(bounds) covered = bounds end,
    clear = function() end,
}
package.loaded["src/number_field"] = { tick = function() end, wrap = function() end }
local screen = comp(nil)
screen.width, screen.height = 1920, 1080
package.loaded["src/window_style"] = {
    parentLayer = function() return screen end,
    bringToFront = function() end, attach = function() end, detach = function() end,
    shown = function() end, refresh = function() end, setGhost = function() end,
    chatboxClickThrough = function() return CHATBOX_CLICK_THROUGH end,
    setClickThrough = function(w, on) w.clickThroughOn = on end,
    MIN_WIDTH = 32, MIN_HEIGHT = 70, MIN_CONTENT = 30, setOpaque = function(w, on) w.opaqueOn = on end, addMoveGrip = function() end,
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
    w.root.width, w.root.height = o.width, o.height
    w.content = comp(w.root)
    w.closeButton = comp(w.root)
    w._scroll = { root = comp(w.root), viewport = comp(w.root), content = w.content, scrollY = 0, scrollHeight = 0, height = 100,
        Refresh = function() end, SetSize = function(self, w, h, wa, ha) self.sized = { w, h, wa, ha } end }
    w._scroll.root:SetPos(8, 32)
    w._scroll.root.width, w._scroll.root.height = o.width - 16, o.height - 16
    w.Show = function(self) self.root.hidden = false end
    w.SetContentHeight = function() end
    w.SetScrollPosition = function() end
    w._SyncOverlays = function() end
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
    p._scroll = { root = comp(p.root), viewport = comp(nil), content = p.content, scrollY = 0, scrollHeight = 0, height = 100, Refresh = function() end,
        SetSize = function(self, w, h, wa, ha) self.sized = { w, h, wa, ha } end }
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
        if o and not o.expanded and o.onToggle then o.onToggle(c, true) end
        return c
    end
    p.AddCheckboxButton = function(_, items, o)
        local c = control()
        c.items, c.options, c.disabled = items, o or {}, (o or {}).disabled == true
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
MAKE_PAGE = page
tabsMade = {}
fields, buttons = {}, {}
local PrettyUI = { Window = { new = window },
    TextField = { new = function(parent, o)
        local f = { root = comp(parent), o = o, text = o.text or "" }
        f.GetText = function(self) return self.text end
        f.type = function(self, text) self.text = text o.onChange(self, "CHANGE", text) end
        f.enter = function(self) o.onSubmit(self, self.text) end
        fields[#fields + 1] = f
        return f
    end },
    SpriteButton = { new = function(parent, name, action, o)
        local b = { root = comp(parent), name = name, action = action, o = o }
        buttons[#buttons + 1] = b
        return b
    end }, Tooltip = { attach = function() return nil end },
    Tabs = { new = function(_, values, o)
      o.values = values
      tabsMade[#tabsMade + 1] = o
      tabsRoot = comp(nil)
      return { GetPage = function(_, i) return pages[i] end, root = tabsRoot,
        SetActive = function(self, i) o.shown = i o.onChange(self, i) return true end }
    end } }
local Settings = require("src/settings")
Settings.load()
CHATBOX_CLICK_THROUGH = true -- the game's "click-through chatbox" on
local History = require("src/history")
History.load("x")
History.addLine({ role = "narration", speaker = "", text = "You find a coin." }, true)
History.addLine({ role = "npc", speaker = "Hans", text = "Hello there, friend." }, true)
History.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
local Reader = require("src/reader")
Reader.init(PrettyUI)
Reader.conversationInProgress = function() return false end
Reader.chatConversation = function() return nil end
Reader.lastChatConversation = function() return nil end

-- "Replace native dialogue UI" on, no window of its own for the current dialogue: the reader, where it's
-- picked (the game's box under it), is fully opaque; and a dialogue beginning brings up its tab.
local OptionButtons = package.loaded["src/option_buttons"]
OptionButtons.enabled = true
Settings.values.activeDialogueWindow = false
local inProgress = false
Reader.conversationInProgress = function() return inProgress end
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
local reader
for i = #windows, 1, -1 do if not windows[i].destroyed and windows[i].title == "Read Later" then reader = windows[i] break end end
assert(reader.opaqueOn == true, "opaque")
-- On the Books tab when a dialogue begins: the Dialogue tab comes up.
local tabsOptions = tabsMade[#tabsMade]
tabsOptions.onChange(nil, 2)
Reader.tick(0.1)
inProgress = true
Reader.tick(0.1)
assert(tabsOptions.shown == 1, "the Dialogue tab brought up: " .. tostring(tabsOptions.shown))
-- Only as it begins: the player can go to another tab during it.
tabsOptions.shown = nil
tabsOptions.onChange(nil, 2)
for _ = 1, 3 do Reader.tick(0.1) end
assert(tabsOptions.shown == nil, "left on the tab picked during it")
inProgress = false
Reader.tick(0.1)
-- The setting off: the game's transparency again, and tabs left alone.
OptionButtons.enabled = false
Reader.tick(0.1)
assert(reader.opaqueOn == false, "following the game's transparency")
inProgress = true
Reader.tick(0.1)
assert(tabsOptions.shown == nil, "no tab change with it off")
inProgress = false
Reader.tick(0.1)
-- With the current dialogue's own window: that window has the box, the reader doesn't change.
OptionButtons.enabled = true
Settings.values.activeDialogueWindow = true
Reader.tick(0.1)
assert(reader.opaqueOn == false, "not the reader with the dialogue's own window")
inProgress = true
Reader.tick(0.1)
assert(tabsOptions.shown == nil, "no tab change with the dialogue's own window")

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
Settings.values.activeDialogueWindow = false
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
-- With the dialogue's own window on: as usual (that window stands in for the box).
inProgress = true
Settings.values.activeDialogueWindow = true
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(count(fills(), backdrop) == 0, "as usual with its own window")
print("ok")
