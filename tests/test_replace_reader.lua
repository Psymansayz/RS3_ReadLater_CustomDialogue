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
    -- (text wrapped at 7 a character, at least 70 across, but for short text: one line)
    return { baseline = 0, GetStringHeightAndLineCount = function(_, text, width)
            local lines = (type(text) == "string" and #text > 200) and math.ceil(#text * 7 / math.max(70, width or 0)) or 1
            return (fontSize[fontID] + 4) * lines, lines
        end,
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
    cover = function(bounds) covered = bounds COVER_CALLS = (COVER_CALLS or 0) + 1 end,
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
        local f = { root = comp(parent), o = o, text = o.text or "" }
        f.GetText = function(self) return self.text end
        f.type = function(self, text) self.text = text o.onChange(self, "CHANGE", text) end
        f.enter = function(self) o.onSubmit(self, self.text) end
        function f:Destroy() self.destroyed = true end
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
        function b:Destroy() self.destroyed = true end
        buttons[#buttons + 1] = b
        return b
    end }, Tooltip = { attach = function() return { Destroy = function() end } end },
    Tabs = { new = function(_, values, o)
      o.values = values
      tabsMade[#tabsMade + 1] = o
      tabsRoot = comp(nil)
      return { GetPage = function(_, i) return pages[i] end, Destroy = function(self) self.destroyed = true end, root = tabsRoot,
        SetActive = function(self, i) o.shown = i o.onChange(self, i) return true end }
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
    -- (and the box on screen, as main.lua keeps it: BoxState, from the test's Reader.boxOnScreen)
    local BoxState = require("src/game/box_state")
    Reader.tick = function(dt, ...)
        Later.tick(dt)
        BoxState.update(Reader.boxOnScreen and Reader.boxOnScreen() or nil, dt)
        return readerTick(dt, ...)
    end
end
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
Reader.init(PrettyUI)
require("src/data/settings").onChanged = Reader.settingsChanged -- (as main.lua passes changes on: syncModules)
Reader.conversationInProgress = function() return false end
Reader.chatConversation = function() return nil end
Reader.lastChatConversation = function() return nil end

-- "Replace native dialogue UI" on, no window of its own for the current dialogue: the reader, where it's
-- picked (the game's box under it), is fully opaque; and a dialogue beginning brings up its tab.
local OptionButtons = package.loaded["src/game/option_buttons"]
OptionButtons.enabled = true
Settings.values.dialogueMode = "reader"
local inProgress = false
Reader.conversationInProgress = function() return inProgress end
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
local reader
for i = #windows, 1, -1 do if not windows[i].destroyed and windows[i].title == "Read Later" then reader = windows[i] break end end
assert(reader.opaqueOn == true, "opaque")
-- The game's box under it: no X (closing it mid-dialogue would leave the box laid out for the reader).
assert(covered ~= nil and reader.closeHidden == true, "no X while the box is under the reader")
local coveringWas = package.loaded["src/game/option_buttons"].covering
package.loaded["src/game/option_buttons"].covering = function() return false end
Reader.tick(0.1)
assert(reader.closeHidden == false, "X back once the box is gone")
package.loaded["src/game/option_buttons"].covering = coveringWas
Reader.tick(0.1)
-- On the Books tab when a dialogue begins: the Dialogue tab comes up.
local tabsOptions = tabsMade[#tabsMade]
tabsOptions.onChange(nil, 2)
Reader.tick(0.1)
assert(covered ~= nil and reader.closeHidden == false, "the Books tab can still be closed with the box under it")
inProgress = true
Reader.conversationChanged()
Reader.tick(0.1)
assert(tabsOptions.shown == 1, "the Dialogue tab brought up: " .. tostring(tabsOptions.shown))
assert(reader.closeHidden == true, "no X again on the Dialogue tab")
-- Only as it begins: the player can go to another tab during it.
tabsOptions.shown = nil
tabsOptions.onChange(nil, 2)
for _ = 1, 3 do Reader.tick(0.1) end
assert(tabsOptions.shown == nil, "left on the tab picked during it")
inProgress = false
Reader.tick(0.1)
-- The setting off: the game's transparency again, and tabs left alone.
OptionButtons.enabled = false
Reader.settingsChanged(nil) -- (the windows' opacity worked out again; not the mode's own reactions, a rebuild)
Reader.tick(0.1)
assert(reader.opaqueOn == false, "following the game's transparency")
inProgress = true
Reader.tick(0.1)
assert(tabsOptions.shown == nil, "no tab change with it off")
inProgress = false
Reader.tick(0.1)
-- With the current dialogue's own window: that window has the box, the reader doesn't change.
OptionButtons.enabled = true
Settings.values.dialogueMode = "window"
Reader.tick(0.1)
assert(reader.opaqueOn == false, "not the reader with the dialogue's own window")
inProgress = true
Reader.tick(0.1)
assert(tabsOptions.shown == nil, "no tab change with the dialogue's own window")

tabsOptions.onChange(nil, 1) -- (the Dialogue tab shown again: only a page on screen is drawn)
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
Settings.values.dialogueMode = "reader"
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
-- The game's background picture chosen: stretched over that panel (its fill in the picture's tone), on no other.
local function pictures()
  local found = {}
  for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and spriteNames[c.spriteID] == "RS3_UI_DIALOGUE_BACKGROUND" then found[#found + 1] = c end
  end
  return found
end
Settings.values.gameBackground = true
inProgress = true
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
local shown = pictures()
assert(#shown == 1 and shown[1].isTiling == false, "one picture, stretched: " .. #shown)
local tone = nil
for _, c in ipairs(pages[1].content.children) do
  if not c.destroyed and c.fill == true and c.rgba == Settings.GAME_BACKGROUND_TONE then tone = c end
end
assert(tone ~= nil and shown[1].width == tone.width and shown[1].height == tone.height and shown[1].y == tone.y,
  "over the panel, as big")
Settings.values.gameBackground = false
inProgress = false
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#pictures() == 0, "gone with the dialogue")
-- With the dialogue's own window on: as usual (that window stands in for the box).
inProgress = true
Settings.values.dialogueMode = "window"
Reader.dialogueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(count(fills(), backdrop) == 0, "as usual with its own window")

-- A box to continue on screen, continued from the reader: the full-screen dialogue box's continue arrow at
-- the end of the dialogue's panel, at its bottom right.
-- (A canvas that keeps the lines and triangles drawn on it.)
ui.Canvas = { new = function(parent)
    local c = comp(parent)
    c.lines = {}
    c.AddLine = function(self, x, y, endX, endY, thickness, colour)
        self.lines[#self.lines + 1] = { x = x, y = y, endX = endX, endY = endY, thickness = thickness, colour = colour }
    end
    c.triangles = {}
    c.AddTriangle = function(self, x0, y0, x1, y1, x2, y2, colour)
        self.triangles[#self.triangles + 1] = { x0, y0, x1, y1, x2, y2, colour = colour }
    end
    c.Clear = function(self) self.triangles = {} end
    return c
end }
local function arrows()
    local found = {}
    for _, c in ipairs(pages[1].content.children) do
        if not c.destroyed and c.lines ~= nil then found[#found + 1] = c end
    end
    return found
end
Settings.values.dialogueMode = "reader"
-- (a long conversation: the arrow goes with the line being spoken, not the whole of it)
for n = 1, 8 do History.addLine({ role = "npc", speaker = "Bob", text = "More about axes, part " .. n .. "." }, false) end
History.addLine({ role = "npc", speaker = "Bob", text = "And that's all about axes." }, false)
pages[1]._scroll.height = 5000 -- (all of the page in view)
CONTINUE_SHOWING = true
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
local found = arrows()
assert(#found == 1, "the arrow: " .. #found)
-- At the right of the dialogue's panel (its stand-in background), 8 above its bottom, 5 lines of text tall
-- (or, in a shorter panel, all of it but 8 above and below), however long the conversation or its lines.
local function findPanel()
    local found
    for _, c in ipairs(pages[1].content.children) do
        if not c.destroyed and c.fill == true and c.rgba == backdrop then found = c end
    end
    return found
end
local function lowest(content)
    local found
    for _, c in ipairs(pages[1].content.children) do
        if not c.destroyed and c.content == content and (found == nil or c.y > found.y) then found = c end
    end
    return found
end
local panel = findPanel()
assert(panel ~= nil, "the dialogue's panel")
local arrow = found[1]
assert(arrow.x + arrow.width == panel.x + panel.width - 10, ("10 in from its right edge: %d vs %d"):format(arrow.x + arrow.width, panel.x + panel.width))
local textLine = lowest("Axes!").height -- (one line of text)
local function arrowTall(p) return math.min(textLine * 5, p.height - 16) end
assert(arrow.height == arrowTall(panel), ("5 lines tall: %d vs %d"):format(arrow.height, arrowTall(panel)))
assert(arrow.y + arrow.height == panel.y + panel.height - 8, "8 above its bottom")
-- No expand arrow on it: it's always expanded while it's the dialogue in progress picked here.
local expand = id.Sprite.RS3_ICON_DIRECTION_DOWN_32PX_2
for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and c.spriteID == expand and c.y >= panel.y and c.y < panel.y + panel.height then
        error("an expand arrow on the dialogue in progress")
    end
end
-- As wide as 0.4 of its height (so it keeps its shape however tall).
assert(arrow.width == math.max(8, math.floor(arrow.height * 0.4)), ("0.4 of its height across: %d for %d"):format(arrow.width, arrow.height))
-- Drawn, not a sprite: a ">" of filled triangles (no slanted lines) across its whole height, its point
-- at the very right edge half way down; clicks go through. Shaded gold: dark at both ends, lightest just
-- left of the middle. Outlined in black: the black drawn first (behind), the gold inside it; the outline's
-- edge fading out (see-through black behind it, fainter further out, the faintest reaching the point).
assert(#arrow.lines == 0 and #arrow.triangles > 8, "filled triangles: " .. #arrow.triangles)
assert(arrow.clickthrough == true, "clicks go through it")
local mid = math.floor(arrow.height / 2)
-- (its strokes thinner below 100 tall: then one fade, not two)
local fades = math.min(1, arrow.height / 100) >= 0.6 and { 0x00000040, 0x00000080 } or { 0x00000060 }
local atPoint = 0
local leftmost, rightmost, lightest = nil, nil, nil
local function brightness(colour) return (colour >> 24) + ((colour >> 16) & 0xFF) + ((colour >> 8) & 0xFF) end
local black, gold, goldStarted, blacks = 0, 0, false, {}
for _, t in ipairs(arrow.triangles) do
    assert(math.type(t[2]) == "integer" and math.type(t[4]) == "integer" and math.type(t[6]) == "integer", "whole numbers")
    for v = 1, 5, 2 do
        assert(t[v] >= 0 and t[v] <= arrow.width and t[v + 1] >= 0 and t[v + 1] <= arrow.height, "inside it")
        if t.colour == fades[1] and t[v] == arrow.width and t[v + 1] == mid then atPoint = atPoint + 1 end
    end
    if t.colour & 0xFFFFFF00 == 0 then
        assert(not goldStarted, "the outline behind the gold")
        black = black + 1
        blacks[#blacks + 1] = t.colour
        goto continue
    end
    goldStarted, gold = true, gold + 1
    for v = 1, 5, 2 do
        assert(t[v] >= 2 and t[v] <= arrow.width - 2 and t[v + 1] >= 2 and t[v + 1] <= arrow.height - 2,
            ("the gold inside the outline: %d, %d"):format(t[v], t[v + 1]))
    end
    do
    local centre = (t[1] + t[3] + t[5]) / 3
    if leftmost == nil or centre < leftmost.at then leftmost = { at = centre, colour = t.colour } end
    if rightmost == nil or centre > rightmost.at then rightmost = { at = centre, colour = t.colour } end
    if lightest == nil or brightness(t.colour) > brightness(lightest.colour) then lightest = { at = centre, colour = t.colour } end
    end
    ::continue::
end
assert(black == #fades * 4 + 8 and gold > 8, ("an outline and the gold: %d, %d"):format(black, gold))
-- (the fade, faintest first, two triangles an arm, then the solid outline)
for index, colour in ipairs(blacks) do
    local expected = fades[(index - 1) // 4 + 1] or 0x000000FF
    assert(colour == expected, ("outline triangle %d: %08X"):format(index, colour))
end
assert(atPoint >= 2, "both arms meet at the point")
local function near(colour, target, label)
    for shift = 24, 8, -8 do
        assert(math.abs(((colour >> shift) & 0xFF) - ((target >> shift) & 0xFF)) <= 12,
            ("%s: %08X, not near %08X"):format(label, colour, target))
    end
end
near(rightmost.colour, 0x9D7736FF, "dark gold at the right")
near(leftmost.colour, 0x9D7736FF, "dark gold at the left")
near(lightest.colour, 0xFAD794FF, "light gold")
-- (across the gold, from its left end to its point)
local goldSpan = rightmost.at - leftmost.at
assert(lightest.at - leftmost.at < goldSpan * 0.6 and lightest.at - leftmost.at > goldSpan * 0.25,
    ("lightest just left of the middle: %.1f in %.1f..%.1f"):format(lightest.at, leftmost.at, rightmost.at))
local function reaches(y)
    for _, t in ipairs(arrow.triangles) do
        if t[1] == 0 and t[2] == y or t[3] == 0 and t[4] == y or t[5] == 0 and t[6] == y then return true end
    end
end
assert(reaches(0) and reaches(arrow.height), "from the top left to the bottom left")
-- The lines keep clear of it.
for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and type(c.content) == "string" and c.y >= panel.y and c.y < panel.y + panel.height then
        assert(c.x + c.width <= arrow.x, "a line clear of the arrow: " .. c.content)
    end
end
-- An option picked last: its "i" moved left of the arrow, its text clear of the "i".
History.addLine({ role = "choice", speaker = "Zezima", text = "Select an Option", options = { "Yes.", "No." } }, false)
local choice = History.currentConversation().lines[#History.currentConversation().lines]
choice.chosen = 1
History.touch(choice)
Reader.dialogueChanged()
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
arrow = arrows()[1]
local info = id.Sprite.RS3_ICON_INFO_21PX_2
local icon
for _, c in ipairs(pages[1].content.children) do
    if not c.destroyed and c.spriteID == info and (icon == nil or c.y > icon.y) then icon = c end
end
local picked = lowest("1. Yes.")
assert(icon and picked, "the picked option and its i")
assert(icon.x + icon.width <= arrow.x, ("the i left of the arrow: %d vs %d"):format(icon.x + icon.width, arrow.x))
assert(picked.x + picked.width <= icon.x, ("the option clear of the i: %d vs %d"):format(picked.x + picked.width, icon.x))
-- A line wrapped onto many lines (a narrow window): still 5 lines tall, against the panel's bottom.
History.addLine({ role = "npc", speaker = "Hans", text = string.rep("Words go on and on. ", 40) }, false)
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
arrow, panel = arrows()[1], findPanel()
local long = lowest(string.rep("Words go on and on. ", 40))
assert(long ~= nil and long.height > textLine * 5, "wrapped onto more than 5 lines: " .. tostring(long and long.height))
assert(arrow.height == textLine * 5 and arrow.y + arrow.height == panel.y + panel.height - 8, "5 lines, 8 above the bottom")
assert(arrow.width == math.max(8, math.floor(arrow.height * 0.4)), "as wide as that height calls for")
-- "Newest at the top": 8 below the panel's top.
Settings.values.newestOnTop = true
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
arrow, panel = arrows()[1], findPanel()
assert(arrow.height == textLine * 5 and arrow.y == panel.y + 8, ("8 below its top: %d vs %d"):format(arrow.y, panel.y + 8))
Settings.values.newestOnTop = false
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
-- A panel shorter than 5 lines (a new conversation's first line): as tall as it leaves, 8 above and below.
History.addLine({ role = "npc", speaker = "Hans", text = "Hi." }, true)
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
arrow, panel = arrows()[1], findPanel()
assert(arrow ~= nil and panel ~= nil and panel.height - 16 < textLine * 5, "a short panel")
assert(arrow.y == panel.y + 8 and arrow.y + arrow.height == panel.y + panel.height - 8,
    ("centred, 8 above and below: %d..%d in %d..%d"):format(arrow.y, arrow.y + arrow.height, panel.y, panel.y + panel.height))
-- Scrolled so the arrow is partly out of view: only the part in view drawn (a canvas isn't cut off where
-- the page is), drawn again as it scrolls.
History.addLine({ role = "npc", speaker = "Hans", text = "One more thing." }, false)
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
arrow = arrows()[1]
local scroll = pages[1]._scroll
local whole = #arrow.triangles
scroll.scrollY, scroll.height = arrow.y + math.floor(arrow.height / 2), 5000
Reader.tick(0.05)
local inView = arrow.height - math.floor(arrow.height / 2)
assert(#arrow.triangles > 0, "the part in view drawn")
for _, t in ipairs(arrow.triangles) do
    for v = 2, 6, 2 do
        assert(t[v] >= arrow.height - inView, ("nothing above the view: %d"):format(t[v]))
    end
end
scroll.scrollY, scroll.height = 0, arrow.y + 10 -- (only its top 10 in view)
Reader.tick(0.05)
for _, t in ipairs(arrow.triangles) do
    for v = 2, 6, 2 do assert(t[v] <= 10, ("nothing below the view: %d"):format(t[v])) end
end
scroll.scrollY, scroll.height = 0, arrow.y - 50 -- (out of view)
Reader.tick(0.05)
assert(#arrow.triangles == 0, "out of view: nothing drawn")
scroll.scrollY, scroll.height = 0, 5000
Reader.tick(0.05)
assert(#arrow.triangles == whole, "all in view again: all of it")
-- Hidden by its setting: gone, and back when it's shown again.
Settings.values.hideContinueArrow = true
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 0, "hidden by its setting")
Settings.values.hideContinueArrow = false
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 1, "shown again")
-- Options instead (no box to continue): gone.
CONTINUE_SHOWING = false
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 0, "none with options up")
-- Replace off: none.
CONTINUE_SHOWING = true
OptionButtons.enabled = false
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 0, "none with replace off")
-- The current dialogue's own window on: not in the reader (in that window instead).
OptionButtons.enabled = true
Settings.values.dialogueMode = "window"
OptionButtons.onContinueChanged()
for _ = 1, 3 do Reader.tick(0.5) end
assert(#arrows() == 0, "not in the reader with its own window")
CONTINUE_SHOWING = false
-- The game's box laid under the window every frame while a box is up (OptionButtons.cover and placeAll skip what's
-- already in place); with no box up (and nothing laid under a window), nothing is looked at.
Settings.values.dialogueMode = "reader"
local noBox = Reader.boxOnScreen
Reader.boxOnScreen = function() return 1184 end
local DialogueFlash = require("src/ui/dialogue_flash")
local flashWas = DialogueFlash.tick
DialogueFlash.tick = function() end -- (the Dialogue tab's flash, not tested here)
local calls = COVER_CALLS
for _ = 1, 10 do Reader.tick(0.02) end
assert(COVER_CALLS == calls + 10, "a box up: laid every frame: " .. (COVER_CALLS - calls))
Reader.boxOnScreen = function() return nil end
local coveringWas = OptionButtons.covering
OptionButtons.covering = function() return false end
for _ = 1, 3 do Reader.tick(0.02) end -- (the window's X shown again: closeLocked let go)
calls = COVER_CALLS
for _ = 1, 10 do Reader.tick(0.02) end
assert(COVER_CALLS == calls, "no box: nothing laid")
OptionButtons.covering = coveringWas
Reader.boxOnScreen = noBox
DialogueFlash.tick = flashWas
-- A cutscene: the reader hidden, unless it's where the dialogue is picked and a dialogue box is up; shown again
-- once it ends.
local boxWas = Reader.boxOnScreen
Reader.boxOnScreen = function() return nil end
tabsMade[#tabsMade].onChange(nil, 1) -- (on the Dialogue tab, where the dialogue is picked)
require("src/game/cutscene").playing = true Reader.cutsceneChanged()
for _ = 1, 10 do Reader.tick(0.02) end
assert(reader.root.hidden == true, "hidden for the cutscene")
Reader.boxOnScreen = function() return 1184 end
Reader.tick(0.02)
assert(reader.root.hidden == false, "a dialogue box up during it: back, as the dialogue is picked in it")
Reader.boxOnScreen = function() return nil end
Reader.tick(0.02)
assert(reader.root.hidden == false, "between one box and the next: kept up a moment (no blink)")
for _ = 1, 10 do Reader.tick(0.02) end
assert(reader.root.hidden == true, "the box gone: hidden again")
require("src/game/cutscene").playing = false Reader.cutsceneChanged()
Reader.tick(0.02)
assert(reader.root.hidden == false, "the cutscene over: shown again")
-- On another tab, the Dialogue tab still in the reader: kept up for the box, as on the Dialogue tab.
local flashing = DialogueFlash.tick
DialogueFlash.tick = function() end -- (the Dialogue tab's flash: not what's tested here)
tabsMade[#tabsMade].onChange(nil, 2)
require("src/game/cutscene").playing = true Reader.cutsceneChanged()
Reader.boxOnScreen = function() return 1188 end
Reader.tick(0.02)
assert(reader.root.hidden == false, "another tab, the Dialogue tab open: kept up")
-- The Dialogue tab closed with the reader's X (the reader's tabs without it): hidden for the cutscene, box or not.
local ReaderState = require("src/ui/reader_state")
local tabKeys = ReaderState.tabKeys
ReaderState.tabKeys = { "books", "settings" }
require("src/game/cutscene").playing = true Reader.cutsceneChanged() -- (as the reader made again without it does: the windows looked at again)
Reader.tick(0.02)
assert(reader.root.hidden == true, "the Dialogue tab closed: hidden")
require("src/game/cutscene").playing = false Reader.cutsceneChanged()
Reader.tick(0.02)
assert(reader.root.hidden == false, "shown again after")
ReaderState.tabKeys = tabKeys
-- "Open reader" during a cutscene: the reader it hides stays hidden, and comes back when the cutscene ends.
Reader.boxOnScreen = function() return nil end
for _ = 1, 10 do Reader.tick(0.02) end
require("src/game/cutscene").playing = true Reader.cutsceneChanged()
for _ = 1, 10 do Reader.tick(0.02) end
assert(reader.root.hidden == true, "hidden for the cutscene")
Reader.show()
Reader.tick(0.02)
assert(reader.root.hidden == true, "opened during it: still hidden")
require("src/game/cutscene").playing = false Reader.cutsceneChanged()
Reader.tick(0.02)
assert(reader.root.hidden == false, "shown when it ends")
DialogueFlash.tick = flashing
Reader.boxOnScreen = boxWas
print("ok")
