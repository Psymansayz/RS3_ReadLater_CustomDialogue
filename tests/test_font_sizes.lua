-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local CompMT = {}
CompMT.__index = {
    SetPos = function(s, x, y) s.x, s.y = x, y; s.xyGlobal = { x = x, y = y } end,
    SetSize = function(s, w, h, wa, ha)
        if not wa or wa == 0 then s.width = w end
        if not ha or ha == 0 then s.height = h end
    end,
    Subscribe = function() end, Destroy = function(s) s.destroyed = true end, SetHeight = function(s, h) s.height = h end, MoveToFront = function() end,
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
id = { Font = {}, Sprite = {} }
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
local sliders, combos, texts = {}, {}, {}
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
    p.AddText = function(_, t) local c = control() c.width = 400 c.content = type(t) == "table" and t.text or t texts[#texts + 1] = c return c end
    p.AddCheckboxButton = function(_, items)
        local c = control()
        c.items = items
        c.SetDisabled = function(self, d) self.disabled = d end
        c.SetSelected = function(self, value, selected)
            for _, item in ipairs(self.items) do if item.value == value then item.selected = selected end end
        end
        for _, item in ipairs(items) do item.row, item.label = comp(c.root), comp(c.root) end -- (each row's parts)
        return c
    end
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
        c.left, c.middle, c.right, c.label = comp(c.root), comp(c.root), comp(c.root), comp(c.root) -- (its parts)
        c._Resize = function() end
        if o and not o.expanded and o.onToggle then o.onToggle(c, true) end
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
        s.min, s.max, s.value, s.options, s.disabled = o.min, o.max, o.value, o, o.disabled == true
        s.SetValue = function(self, value) self.value = math.max(self.min, math.min(self.max, value)) end
        s.SetDisabled = function(self, d) self.disabled = d end
        assert(o.max > o.min, "a slider needs max > min")
        sliders[#sliders + 1] = s
        return s
    end
    return p
end
local pages = { page(), page(), page() }
local PrettyUI = { Window = { new = window }, CheckboxButton = { getSize = function() return 200 end }, Tooltip = { attach = function() return { Destroy = function() end } end },
    -- (the search bar: a text field and the glass)
    TextField = { new = function(parent, o)
        local f = { root = comp(parent), o = o, text = o.text or "" }
        f.GetText = function(self) return self.text end
        return f
    end },
    SimpleButton = { new = function(parent, text, action)
      local b = { root = comp(parent), text = text, action = action }
      b.root.width, b.root.height = 120, 24
      function b:Destroy() self.destroyed = true end
      return b end },
    SpriteButton = { new = function(parent, name) return { root = comp(parent), name = name } end },
    Tabs = { new = function() return { GetPage = function(_, i) return pages[i] end, Destroy = function(self) self.destroyed = true end } end } }
local Settings = require("src/data/settings")
Settings.load()
Settings.values.size, Settings.values.nameSize = 16, 16 -- (written when both defaulted to 16)
assert(Settings.values.nameFamily == 7, "names default to Cinzel (the game's dialogue box)")
Settings.values.nameFamily = 3 -- (Noto Sans Bold, as saved: what follows starts from it)
local History = require("src/data/history")
History.load("x")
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
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end

-- combos[1]: books; [2] text font; [3] names font. sliders[1] text size, [2] names size.
local textCombo, nameCombo = combos[2], combos[3]
local textSlider, nameSlider = sliders[1], sliders[2]
-- A font changed: its slider given the new font's range in place (the page not made again).
local function changeFont(combo, entryID)
    local slidersBefore, combosBefore = #sliders, #combos
    combo.options.onChange(combo, entryID, nil, ui.SelectionChangeEvent.SELECTED)
    Reader.tick(0.05)
    assert(#sliders == slidersBefore and #combos == combosBefore, "the page not made again")
end
assert(textSlider.min == 9 and textSlider.max == 50, "Noto Sans: 9 to 50 (" .. textSlider.min .. "-" .. textSlider.max .. ")")
assert(nameSlider.min == 10 and nameSlider.max == 50, "names: Noto Sans Bold, 10 to 50 (" .. nameSlider.min .. "-" .. nameSlider.max .. ")")
assert(textCombo.selected == 1 and nameCombo.selected == 3, "the saved fonts selected: Noto Sans, Noto Sans Bold")
assert(Settings.values.nameFamily == 3, "the saved names font")
-- Menu entries: the name, then the sizes.
local function entryFor(combo, entryID)
    for _, e in ipairs(combo.entries) do if e.id == entryID then return e.label end end
end
local noto = entryFor(textCombo, 1)
assert(noto == "Noto Sans (9-50)", "entry: " .. noto)
assert(entryFor(textCombo, 8):match(" %(15%)$"), "one size: " .. entryFor(textCombo, 8))
for _, e in ipairs(nameCombo.entries) do assert(not e.label:find("Same as text", 1, true), "no \"same as text\" any more") end
assert(#nameCombo.entries == #textCombo.entries, "the names menu: the same fonts as the text's")
for _, e in ipairs(textCombo.entries) do assert(not e.label:find("<", 1, true), "no tags: " .. e.label) end

-- The two sizes are separate.
textSlider.options.onChange(textSlider, 20)
assert(Settings.values.size == 20 and Settings.values.nameSize == 16, "text size alone")
nameSlider.options.onChange(nameSlider, 30)
assert(Settings.values.nameSize == 30 and Settings.values.size == 20, "names size alone")
assert(Settings.nameFont().size == 30 and Settings.font(false).size == 20, "fonts follow")

-- A text font with a smaller range: the slider and the size come within it.
changeFont(textCombo, 5) -- Verdana: 11-15
assert(Settings.values.family == 5 and textSlider.min == 11 and textSlider.max == 15, "Verdana's range")
assert(Settings.values.size == 15 and textSlider.value == 15, "20 pulled in to 15")
-- The names' font is its own: the text's change leaves it (and its size) as it was.
assert(Settings.values.nameFamily == 3 and nameSlider.min == 10 and nameSlider.max == 50 and Settings.values.nameSize == 30,
    "names left alone")
-- A one-size font: its slider can't move.
changeFont(nameCombo, 8) -- Museo Sans Heavy Italic: 15
assert(nameSlider.disabled == true and Settings.values.nameSize == 15, "one size: slider off")
for i = #texts, 1, -1 do -- (the newest: the Settings page may have been made again)
    local t = texts[i]
    if t.content and t.content:find("^Names and headings size") then
        assert(t.content:find("comes in one size"), "note: " .. t.content)
        break
    end
end
changeFont(nameCombo, 7) -- Cinzel 12-90
assert(nameSlider.disabled == false and nameSlider.min == 12 and nameSlider.max == 90, "Cinzel 12-90")
assert(Settings.values.nameSize == 15, "15: a Cinzel size, kept")
-- + and -: the next size Cinzel has (12 13 15 18 35 48 72 90), as PrettyUI's buttons do it (value + 1).
local function press(slider, direction)
    slider.value = slider.value + direction
    slider.options.onChange(slider, slider.value)
end
nameSlider.value = 15
press(nameSlider, 1)
assert(Settings.values.nameSize == 18 and nameSlider.value == 18, "+ from 15: 18, got " .. Settings.values.nameSize)
press(nameSlider, 1)
assert(Settings.values.nameSize == 35 and nameSlider.value == 35, "+ from 18: 35")
press(nameSlider, -1)
assert(Settings.values.nameSize == 18, "- from 35: 18")
press(nameSlider, -1) press(nameSlider, -1) press(nameSlider, -1) press(nameSlider, -1)
assert(Settings.values.nameSize == 12, "down to the smallest, and no further: " .. Settings.values.nameSize)
-- A click on the track: the nearest size.
nameSlider.value = 40 nameSlider.options.onChange(nameSlider, 40)
assert(Settings.values.nameSize == 35 and nameSlider.value == 35, "clicked at 40: 35")
nameSlider.value = 60 nameSlider.options.onChange(nameSlider, 60)
assert(Settings.values.nameSize == 72, "clicked at 60: 72 (nearer than 48)")
-- A drag: the nearest as it goes, even one step at a time (no jumping ahead).
nameSlider.dragStart = { value = 72, mouseX = 0 }
nameSlider.value = 71 nameSlider.options.onChange(nameSlider, 71)
assert(Settings.values.nameSize == 72 and nameSlider.value == 72, "dragged to 71: stays at 72")
nameSlider.value = 50 nameSlider.options.onChange(nameSlider, 50)
assert(Settings.values.nameSize == 48, "dragged to 50: 48")
nameSlider.dragStart = nil
-- A font without the size: moved to its nearest.
changeFont(textCombo, 6) -- Palatino: 14, 18
assert(Settings.values.size == 14 and textSlider.value == 14, "15 in Palatino: 14, got " .. Settings.values.size)
press(textSlider, 1)
assert(Settings.values.size == 18, "+ from 14: 18")
press(textSlider, -1)
assert(Settings.values.size == 14, "- from 18: 14")
print("ok")
