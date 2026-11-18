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
ui = { InputFieldActionResult = names, AlignMode = names, Hook = names, SelectionChangeEvent = names,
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
Settings.values.readerClickThrough = true -- "let clicks through the reader" on
local History = require("src/data/history")
History.load("x")
History.addLine({ role = "narration", speaker = "", text = "You find a coin." }, true)
History.addLine({ role = "npc", speaker = "Hans", text = "Hello there, friend." }, true)
History.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
local Reader = require("src/ui/reader")
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
Reader.init(PrettyUI)
Reader.conversationInProgress = function() return false end
Reader.chatConversation = function() return nil end
Reader.lastChatConversation = function() return nil end

-- Books with pages not read yet: "(incomplete)" after their title in the dropdown (and the title laid
-- over it), and an arrow at the end whose hover says to flip through all the pages.
History.setBookPage("Note", 0, { { text = "A single note." } })
History.setBookPage("Late", 3, { { text = "Page three." } })
History.setBookPage("Late", 4, { { text = "Page four." } })
History.setBookPage("Gappy", 1, { { text = "One." } })
History.setBookPage("Gappy", 2, { { text = "Two." } })
History.setBookPage("Gappy", 5, { { text = "Five." } })
History.setBookPage("Gappy", 6, { { text = "Six." } })
History.setBookPage("Short", 1, { { text = "Begin." } }, true) -- (its next page arrow showing)
History.setBookPage("Short", 2, { { text = "Middle." } }, true)
History.setBookPage("Full", 1, { { text = "Start." } })
History.setBookPage("Full", 2, { { text = "End." } })
Reader.show()
local function frames(n) for _ = 1, n do Reader.tick(0.5) end end
frames(2)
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
assert(labels["Gappy (incomplete)"], "a gap in the pages: incomplete")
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
local lowest = 0
for _, c in ipairs(page.content.children) do
    if not c.destroyed and type(c.content) == "string" and c.y > lowest then lowest = c.y end
end
assert(found[1].y > lowest, "below the text")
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
print("ok")
