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
local textFields = {}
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
    p.RefreshLayout = function(self) self.refreshed = (self.refreshed or 0) + 1 end
    -- (titles and checkboxes as added, in order: pageItems)
    p.AddTitle = function(_, text)
        pageItems = pageItems or {}
        pageItems[#pageItems + 1] = { title = text }
        return control()
    end
    p.AddText = function(_, t) -- (in PrettyUI's text colour)
        local c = control()
        c.rgba = 0xE7D7B0FF
        c.width = 400 c.SetWidth = function(self, w) self.width = w end c.options = type(t) == "table" and t or nil c.content = type(t) == "table" and t.text or t texts[#texts + 1] = c return c end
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
        -- (each control added in it listed in its layout, as PrettyUI keeps it: its own controls' Destroy takes them
        -- out, a text's (a game component) doesn't)
        setmetatable(c, { __index = function(_, key)
            if base[key] ~= nil then return base[key] end
            local method = p[key]
            if type(method) ~= "function" or key:sub(1, 3) ~= "Add" then return method end
            return function(self, ...)
                local made = method(self, ...)
                local entries = self._managedFlowEntries
                table.insert(entries, { component = made })
                if key ~= "AddText" and key ~= "AddTitle" then
                    local destroy = made.Destroy
                    made.Destroy = function(component)
                        for i = #entries, 1, -1 do if entries[i].component == component then table.remove(entries, i) end end
                        return destroy(component)
                    end
                end
                return made
            end
        end })
        c.title, c.options = title, o
        c.left, c.middle, c.right, c.label = comp(nil), comp(nil), comp(nil), comp(nil)
        c._Resize = function(self) self.laidOut = self:_ExpandedHeight() end
        headers[#headers + 1] = c
        return c
    end
    p.AddCheckboxButton = function(_, items, o)
        local c = control()
        c.items, c.options, c.disabled = items, o or {}, (o or {}).disabled == true
        for _, item in ipairs(items) do item.row, item.label = comp(nil), comp(nil) end
        c.SetDisabled = function(self, d) self.disabled = d end
        c.SetSelected = function(self, value, selected) for _, item in ipairs(self.items) do if item.value == value then item.selected = selected end end end
        checkboxes[#checkboxes + 1] = c
        pageItems = pageItems or {}
        pageItems[#pageItems + 1] = { value = items[1] and items[1].value }
        return c
    end
    p.AddColourPicker = function(_, o)
        local c = control()
        c.options = o
        colourPickers = colourPickers or {}
        colourPickers[#colourPickers + 1] = c
        return c
    end
    p.AddSimpleButton = function(_, label, action)
        local c = control()
        c.label, c.action = label, action
        simpleButtons = simpleButtons or {}
        simpleButtons[#simpleButtons + 1] = c
        return c
    end
    p.AddTextField = function(_, o)
        local c = control()
        c.options, c.SetText = o, function(self, text) self.text = text end
        textFields[#textFields + 1] = c
        return c
    end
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
headers = {}
local confirmations = {}
local PrettyUI = { Window = { new = window }, CheckboxButton = { getSize = function() return 200 end }, Confirm = { new = function(_, o) confirmations[#confirmations + 1] = o end },
    TextField = { new = function(parent, o)
        local f = { root = comp(parent), o = o, text = o.text or "" }
        f.GetText = function(self) return self.text end
        f.Destroy = function(self) self.destroyed = true end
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
        local b = { root = comp(parent), name = name, action = action, o = o, Destroy = function(self) self.destroyed = true end }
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

-- The Settings tab in categories, each opened and closed by its header (all closed to start), every setting made
-- once inside its header: opening and closing one makes nothing again.
local SettingsPage = require("src/ui/settings_page")
-- (the stand-in pages don't destroy what's on them when the reader's windows are made again: only the newest
-- page's checkboxes and texts are looked at)
local pageStart, textStart = 1, 1
do
    local build = SettingsPage.buildSettings
    SettingsPage.buildSettings = function(...)
        pageStart, textStart = #checkboxes + 1, #texts + 1
        return build(...)
    end
end
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
local ReaderStateEarly = require("src/ui/reader_state")
local function titles()
    local t = {}
    for i = 1, #headers do t[#t + 1] = headers[i].title end
    return table.concat(t, ",")
end
assert(titles() == "Text,Chat heads,Interfaces,Transcribed text,Plugin behaviour", "the categories: " .. titles())
for _, h in ipairs(headers) do assert(h.options.expanded == false and h.options.indent == 0, "closed to start: " .. h.title) end
-- As tall as the font menus (30): its artwork, label and the height laid out for it; open, its settings below that.
local h = headers[1]
assert(h.left.height == 30 and h.right.height == 30 and h.middle.height == 30 and h.label.height == 30, "30 high")
assert(h.right.width == 30 and h.middle.x == 30, "its ends 30 wide")
assert(h.laidOut == 30, "laid out 30 high: " .. tostring(h.laidOut))
assert(h.content.y == 30 + 8, "its settings start below it: " .. tostring(h.content.y))
h.expanded, h.contentHeight = true, 100
h:_Resize()
assert(h.laidOut == 30 + 8 + 100 + 12, "open: with its settings and a gap below them: " .. tostring(h.laidOut))
h.expanded, h.contentHeight = false, 0
assert(h.middle.isTiling == false, "its middle stretched, not tiled (or its bottom edge stays 20 down)")
local function has(value)
    for i = #checkboxes, pageStart, -1 do
        if not checkboxes[i].destroyed then
            for _, item in ipairs(checkboxes[i].items) do if item.value == value then return true end end
        end
    end
    return false
end
local function header(title)
    for i = #headers, 1, -1 do if headers[i].title == title then return headers[i] end end
end
for _, value in ipairs({ "separateDialogue", "chatHeadPanels", "activeWindowAlways", "readDialogueBoxes",
    "newestOnTop", "gameColours" }) do
    assert(has(value), "made with the page: " .. value)
end
-- Opened and closed: nothing made again.
local made, headersMade = #checkboxes, #headers
header("Interfaces").options.onToggle(header("Interfaces"), true)
header("Chat heads").options.onToggle(header("Chat heads"), true)
header("Interfaces").options.onToggle(header("Interfaces"), false)
Reader.tick(0.1)
assert(#checkboxes == made and #headers == headersMade, "opening and closing makes nothing again")
-- (the Dialogue box menu: the newest combo box listing the modes)
local function modeMenuIn(list)
    for i = #list, 1, -1 do
        local entries = list[i].options and list[i].options.entries
        if not list[i].destroyed and entries and #entries == #Settings.DIALOGUE_MODES then return list[i] end
    end
end
local function modeMenu() return modeMenuIn(combos) end
assert(modeMenu() ~= nil and #modeMenu().options.entries == #Settings.DIALOGUE_MODES, "the Dialogue box menu")
-- Each kind of transcribed text a checkbox of its own, with what it captures in its "i".
local kinds = { readDialogueBoxes = "game messages and narration", captureBooks = "Books, scrolls",
    captureChatbox = "in the chatbox" }
local order = {}
for i = 1, #checkboxes do
    local box = checkboxes[i]
    local value = box.items[1] and box.items[1].value
    if kinds[value] ~= nil then
        assert(#box.items == 1, "on its own: " .. value)
        order[#order + 1] = value
    end
end
assert(table.concat(order, ",") == "readDialogueBoxes,captureBooks,captureChatbox",
    "in order: " .. table.concat(order, ","))
for _, gone in ipairs({ "captureDialogue", "captureMessages", "captureNarration" }) do
    assert(not has(gone), "no longer a setting: " .. gone)
end
-- "Newest at the top" under the History subheading, first there.
local underHistory = nil
for i = #pageItems, 2, -1 do
    if pageItems[i].value == "newestOnTop" then underHistory = pageItems[i - 1].title break end
end
assert(underHistory == "History", "newest at the top under History: " .. tostring(underHistory))
for value, words in pairs(kinds) do
    local found = false
    for _, icon in ipairs(infoIcons or {}) do
        local tip = icon.options and icon.options.tooltip
        if tip and tip.text:find(words, 1, true) then found = true end
    end
    assert(found, "an i for " .. value)
end
local function latest(value)
    for i = #checkboxes, pageStart, -1 do
        if not checkboxes[i].destroyed and checkboxes[i].items[1] and checkboxes[i].items[1].value == value then
            return checkboxes[i]
        end
    end
end
latest("captureBooks").options.onChange(latest("captureBooks"), nil, "captureBooks", false)
assert(Settings.values.captureBooks == false and Settings.values.readDialogueBoxes == true, "only that one changed")
Settings.set("captureBooks", true)
-- Dialogue boxes not read: replace unticked and greyed out (the setting kept), ticked and free again with them.
local chosenMode = Settings.values.dialogueMode -- (the reader, set further up)
Settings.values.dialogueMode = "window"
SettingsPage.refresh()
Reader.tick(0.1)
local boxesBox = latest("readDialogueBoxes")
assert(boxesBox.disabled == false and boxesBox.items[1].selected == true, "free, ticked")
boxesBox.options.onChange(boxesBox, nil, "readDialogueBoxes", false)
Reader.tick(0.1)
local function modeAt(menu) return Settings.DIALOGUE_MODES[menu.options.selectedID].mode end
local replaceBox = modeMenu()
assert(replaceBox.disabledNow == true and modeAt(replaceBox) == "native", "the game's own with the boxes not read")
assert(Settings.values.dialogueMode == "window", "its setting kept")
assert(latest("activeWindowAlways").disabled == true, "always show greyed out with it")
local function noteShown()
    for i = textStart, #texts do
        if texts[i].content == "Needs Dialogue boxes (Transcribed text) enabled." and not texts[i].destroyed then return true end
    end
end
assert(noteShown(), "the note says why")
boxesBox.options.onChange(boxesBox, nil, "readDialogueBoxes", true)
Reader.tick(0.1)
replaceBox = modeMenu()
assert(replaceBox.disabledNow == false and modeAt(replaceBox) == "window", "back as it was")
assert(latest("activeWindowAlways").disabled == false, "always show free again")
assert(not noteShown(), "the note gone")
for _, h in ipairs(headers) do
    for _, entry in ipairs(h._managedFlowEntries) do
        assert(not entry.component.destroyed, "nothing destroyed left in a category's layout")
    end
end
-- Picking a mode: saved by name (always show greyed out but in its own window).
replaceBox.options.onChange(replaceBox, 2, nil, ui.SelectionChangeEvent.SELECTED)
assert(Settings.values.dialogueMode == "reader", "picked: the reader")
replaceBox.selected = 2 -- (as the player's pick shows it)
Reader.tick(0.1)
assert(latest("activeWindowAlways").disabled == true, "always show only with its own window")
modeMenu().options.onChange(modeMenu(), 3, nil, ui.SelectionChangeEvent.SELECTED)
modeMenu().selected = 3
Reader.tick(0.1)
assert(Settings.values.dialogueMode == "window" and latest("activeWindowAlways").disabled == false, "and back")
Settings.values.dialogueMode = chosenMode
SettingsPage.refresh()
Reader.tick(0.1)
-- A dialogue box up: reading the boxes and the menu greyed out where they are; free after. Only while the Settings
-- tab is shown: with another tab shown nothing's touched, and opening Settings puts them as they are.
local lockTabs = tabsMade[#tabsMade]
local function openTab(key)
    for index, tabKey in ipairs(ReaderStateEarly.tabKeys) do if tabKey == key then lockTabs.onChange(nil, index) end end
end
openTab("dialogue")
Reader.setReplaceLocked(true)
assert(latest("readDialogueBoxes").disabled == false and modeMenu().disabledNow == false,
    "the Settings tab not shown: left alone")
openTab("settings")
assert(latest("readDialogueBoxes").disabled == true and latest("readDialogueBoxes").items[1].selected == true,
    "opened: boxes greyed out during a dialogue, still ticked")
assert(modeMenu().disabledNow == true, "the menu greyed out during a dialogue")
Reader.setReplaceLocked(false)
assert(latest("readDialogueBoxes").disabled == false and modeMenu().disabledNow == false, "free after, at once")
-- Chatbox dialogue without the chat access permission (none here): greyed out and unticked (the setting kept),
-- its "i" its description, then that the permission is needed and how to grant it.
local function lastInfo(words)
    for i = #infoIcons, 1, -1 do
        local icon = infoIcons[i]
        local tip = icon.tooltip or (icon.options and icon.options.tooltip)
        if not icon.destroyed and tip and tip.text:find(words, 1, true) then return tip.text end
    end
end
local chatBox = latest("captureChatbox")
assert(chatBox.disabled == true and chatBox.items[1].selected == false, "greyed out and unticked")
assert(Settings.values.captureChatbox ~= false, "the setting itself kept")
local tip = lastInfo("NPCs talking in the chatbox")
assert(tip and tip:find("scripted lines there%.<br>Requires the optional chat access permission: to enable it"), "how to grant it: " .. tostring(tip))
-- Granted (the permission changing tells the reader): free again, as it was chosen, just its description.
Reader.hasChatAccess = function() return true end -- (granted, as main.lua reports it)
Reader.chatAccessChanged()
Reader.tick(0.1)
assert(latest("captureChatbox") == chatBox, "the same checkbox")
assert(chatBox.disabled == false and chatBox.items[1].selected == true, "free with the permission, ticked as chosen")
tip = lastInfo("NPCs talking in the chatbox")
assert(not tip:find("Requires", 1, true), "just its description: " .. tip)
-- Chosen off, then revoked and granted again: off, as chosen.
chatBox.options.onChange(chatBox, nil, "captureChatbox", false)
Reader.hasChatAccess = function() return false end -- (revoked)
Reader.chatAccessChanged()
Reader.tick(0.1)
assert(chatBox.disabled == true and chatBox.items[1].selected == false, "revoked: greyed out")
Reader.hasChatAccess = function() return true end -- (granted, as main.lua reports it)
Reader.chatAccessChanged()
Reader.tick(0.1)
assert(chatBox.disabled == false and chatBox.items[1].selected == false and Settings.values.captureChatbox == false,
    "granted again: off, as it was chosen")
Reader.hasChatAccess = function() return false end -- (revoked)
-- The game's colours setting, saying which colours it means.
local found = false
for i = #checkboxes, 1, -1 do
    for _, item in ipairs(checkboxes[i].items) do
        if item.value == "gameColours" then found = item.text break end
    end
    if found then break end
end
assert(found == "Keep the game's colours on specially coloured words", "its label: " .. tostring(found))
assert(lastInfo("displays in a unique colour") ~= nil, 'and what it means, in its "i"')
-- Unique NPC name colours: explained in an "i", not a note on the page.
assert(lastInfo("Derived from the NPC's name") ~= nil, "unique NPC colours: an i")
for _, t in ipairs(texts) do
    assert(not (type(t.content) == "string" and t.content:find("Derived from the NPC's name", 1, true)), "not a note on the page")
end
-- Each NPC's name a unique colour (on by default): the accent colour is then only for headings and
-- book titles, and says so; turned off, it's for NPC names again, the same label re-wrapped in place.
local function lastLabel(...)
    local wanted = { ... }
    for i = #texts, 1, -1 do
        for _, w in ipairs(wanted) do if texts[i].content == w then return w end end
    end
end
assert(lastLabel("Headings and book titles", "NPC names, headings, and book titles") == "Headings and book titles", "with unique colours")
local npcBox = latest("npcNameColours")
assert(npcBox.items[1].text == "Give each NPC's name a unique colour", "its name: " .. tostring(npcBox.items[1].text))
local textCount = #texts
local refreshed = header("Text").refreshed or 0
npcBox.options.onChange(npcBox, nil, "npcNameColours", false)
Reader.tick(0.1)
assert(lastLabel("Headings and book titles", "NPC names, headings, and book titles") == "NPC names, headings, and book titles", "turned off: NPC names again")
assert(#texts == textCount, "relabelled in place, the page not made again")
assert(header("Text").refreshed == refreshed + 1, "its category re-flowed once")
-- "Show chat heads during dialogue" off: the rest of the chat head settings greyed out (they'd do nothing) and shown
-- unticked, their settings kept; free again with it back on. Nothing made again, all in the same frame.
local headsBox = latest("chatHeadPanels")
assert(headsBox.items[1].text == "Show chat heads during dialogue", "its name: " .. tostring(headsBox.items[1].text))
local alwaysBox, followBox = latest("chatHeadsAlwaysNpc"), latest("chatHeadsFollow")
local function transparencyText()
    for i = #texts, textStart, -1 do
        if texts[i].content and texts[i].content:find("^Chat head panel transparency") then return texts[i] end
    end
end
local function transparencySlider()
    for i = #sliders, 1, -1 do -- (the newest page's)
        if sliders[i].options.max == 100 and sliders[i].options.step == 5 then return sliders[i] end
    end
end
Settings.values.chatHeadsAlwaysNpc, Settings.values.chatHeadsFollow = true, true
SettingsPage.refresh()
assert(alwaysBox.disabled == false and alwaysBox.items[1].selected == true and followBox.disabled == false
    and transparencySlider().disabled ~= true, "with it on: all free")
made = #checkboxes
headsBox.options.onChange(headsBox, nil, "chatHeadPanels", false)
assert(alwaysBox.disabled == true and alwaysBox.items[1].selected == false and Settings.values.chatHeadsAlwaysNpc,
    "always show greyed out, unticked, kept (at once)")
assert(followBox.disabled == true and followBox.items[1].selected == false and Settings.values.chatHeadsFollow,
    "look towards the centre greyed out, unticked, kept")
assert(transparencySlider().disabled == true and transparencyText().rgba == 0x8B8882FF, "transparency greyed out")
assert(lastInfo("Shown even with nobody talking"):find("Only available while chat heads are shown", 1, true),
    "its i says why")
headsBox.options.onChange(headsBox, nil, "chatHeadPanels", true)
assert(alwaysBox.disabled == false and alwaysBox.items[1].selected == true and followBox.items[1].selected == true
    and transparencySlider().disabled == false and transparencyText().rgba == 0xE7D7B0FF, "back on: free again")
assert(#checkboxes == made, "nothing made again")
-- Native +: it shows the heads in its box, so the chat head panels are greyed out and unticked (the setting kept, the
-- rest greyed out), their "i" saying why; and "Hide continue arrow" greyed out (it shows the game's own continue button).
-- (picked from the menu, as the player does; the arrow hidden beforehand, to see it shown unticked meanwhile)
Settings.values.hideContinueArrow = true
local menu = modeMenu()
local nativeIndex
for index, entry in ipairs(Settings.DIALOGUE_MODES) do if entry.mode == "nativePlus" then nativeIndex = index end end
menu.options.onChange(menu, nativeIndex, nil, ui.SelectionChangeEvent.SELECTED)
menu.selected = nativeIndex
assert(Settings.values.dialogueMode == "nativePlus" and not Settings.chatHeadsOn(), "picked: chat head panels off")
Reader.tick(0.1)
-- The same mode picked again: nothing changes.
made = #checkboxes
modeMenu().options.onChange(modeMenu(), nativeIndex, nil, ui.SelectionChangeEvent.SELECTED)
Reader.tick(0.1)
assert(#checkboxes == made and Settings.values.dialogueMode == "nativePlus", "picked again: nothing")
assert(headsBox.disabled == true and headsBox.items[1].selected == false and Settings.values.chatHeadPanels,
    "chat head panels greyed out, unticked, the setting kept")
assert(latest("chatHeadsAlwaysNpc").disabled == true, "the rest greyed out")
assert(lastInfo("Native + dialogue box, which shows the chat heads") ~= nil, "its i says why")
local hideArrow = latest("hideContinueArrow")
assert(hideArrow.disabled == true and hideArrow.items[1].selected == false and Settings.values.hideContinueArrow,
    "hide continue arrow greyed out, shown unticked (the setting kept)")
assert(lastInfo("Not used with Native +") ~= nil, "its i says why")
-- Back to the custom dialogue box: both free again.
Settings.values.dialogueMode = "window"
SettingsPage.refresh()
Reader.tick(0.1)
assert(headsBox.disabled == false and headsBox.items[1].selected == true, "chat head panels free again")
assert(hideArrow.disabled ~= true and hideArrow.items[1].selected == true, "hide continue arrow free again, ticked as it was")
-- The game's own box: no arrow at all, so "Hide continue arrow" greyed out too, its "i" saying why.
Settings.values.dialogueMode = "native"
SettingsPage.refresh()
Reader.tick(0.1)
assert(hideArrow.disabled == true and hideArrow.items[1].selected == false,
    "the game's own box: hide continue arrow greyed out, shown unticked")
assert(lastInfo("the arrow beside the dialogue in progress"):find("Only available while the game's dialogue box", 1, true),
    "its i says it needs the game's box replaced")
-- ... and "Show Quest Helper highlights" (Quest Helper draws them on the game's own box itself), its "i" saying so,
-- and that Quest Helper is needed.
local questBox = latest("showQuestHelper")
assert(questBox ~= nil and questBox.disabled == true and questBox.items[1].selected == false
    and Settings.values.showQuestHelper == true, "Quest Helper highlights greyed out, shown unticked, kept")
local questInfo = lastInfo("Quest Helper highlights for your quest")
assert(questInfo:find("Requires the Quest Helper plugin", 1, true)
    and questInfo:find("Only available while the game's dialogue box", 1, true), "its i says what it needs")
Settings.values.dialogueMode = "window"
SettingsPage.refresh()
Reader.tick(0.1)
assert(questBox.disabled ~= true and questBox.items[1].selected == true,
    "Quest Helper highlights free again with the box replaced")
Settings.values.hideContinueArrow = false
-- Labels wrapped by PrettyUI as the page resizes (cut at 2 lines); a checkbox with an "i" stops short of it, and
-- every "i" sits at its category's right edge (the category has no padding of its own: the page's 14 is around it),
-- level with its setting's first line.
local always, plain = latest("chatHeadsAlwaysNpc"), latest("centreNamesReader")
assert(always.options.maxLines == 2 and plain.options.maxLines == 2, "labels may wrap onto a second line")
assert(always.options.width == -28 and always.options.widthAnchor == 1.0, "stops short of its \"i\"")
assert(plain.options.width == nil, "one with no \"i\" fills the page (PrettyUI's own width)")
-- A colour's label fills the row after its swatch up to the "i"s, wrapping onto a second line at most.
local searchLabel
for i = #texts, 1, -1 do if texts[i].content == "Search matches" then searchLabel = texts[i] break end end
assert(searchLabel ~= nil, "the search colour's label")
local o = searchLabel.options
assert(o.inline and o.widthAnchor == 1.0 and o.maxLines == 2 and o.width == -(o.x + 28),
    "fills the row to the \"i\"s: " .. tostring(o.width) .. " from " .. tostring(o.x))
for _, icon in ipairs(infoIcons) do
    local io = icon.options
    assert(io.x == -20 and io.xAnchor == 1.0 and io.inline == true, "at the right edge, on its row")
end
-- The reader resized: the page isn't made again (PrettyUI re-wraps it).
local before = #checkboxes
local reader
for i = #windows, 1, -1 do if not windows[i].destroyed and windows[i].title == "Read Later" then reader = windows[i] break end end
-- Only the tab shown is drawn for the new width; the others once they're opened.
local tabs = tabsMade[#tabsMade]
local State = ReaderStateEarly
local dialogueIndex
for index, key in ipairs(State.tabKeys) do if key == "dialogue" then dialogueIndex = index end end
tabs.onChange(nil, dialogueIndex)
Reader.tick(0.3)
State.pending.books = false
reader:SetSize(reader.root.width + 200, reader.root.height)
assert(State.openTabKey == "dialogue" and State.pending.dialogue == true, "the tab shown drawn again")
assert(State.pending.books == false and State.resizedHidden.books == true, "the Books tab not yet")
Reader.tick(0.3)
Reader.tick(0.3)
assert(#checkboxes == before, "not made again")
for index, key in ipairs(State.tabKeys) do if key == "books" then tabs.onChange(nil, index) end end
assert(State.pending.books == true and State.resizedHidden.books == nil, "the Books tab drawn once opened")
Reader.tick(0.3)
-- The windows made again twice from the Settings tab: the Settings page back where it was scrolled to, and the
-- Dialogue tab (never drawn in between) still given the view it was being read at.
openTab("settings")
-- (the stand-in tab page the Settings page is built on: the same one each time the reader is made)
local function settingsTabPage()
    for index, tabKey in ipairs(ReaderStateEarly.tabKeys) do if tabKey == "settings" then return pages[index] end end
end
local settingsPage = settingsTabPage()
settingsPage._scroll.scrollY = 120
ReaderStateEarly.pendingView = { scrollY = 77 } -- (as a Dialogue page not drawn yet holds it)
for _ = 1, 2 do
    Reader.rebuild()
    for _ = 1, 4 do Reader.tick(0.3) end
end
assert(ReaderStateEarly.openTabKey == "settings", "still on Settings")
assert(settingsTabPage().scrolledTo == 120, "Settings scrolled back: " .. tostring(settingsTabPage().scrolledTo))
assert(ReaderStateEarly.pendingView ~= nil and ReaderStateEarly.pendingView.scrollY == 77, "the Dialogue tab's view kept")
-- "Options you can pick now": greyed out without the game's box replaced, its "i" saying so.
local function pickerFor(title)
    local picked
    for _, c in ipairs(colourPickers or {}) do
        if c.options.windowTitle == title then picked = c end
    end
    return picked
end
local function labelFor(title)
    for i = #texts, 1, -1 do if texts[i].content == title then return texts[i] end end
end
Settings.values.dialogueMode, Settings.fullScreenDialogue = "window", false
SettingsPage.refresh()
Reader.tick(0.1)
assert(pickerFor("Options you can pick now").disabled ~= true, "with replace on: can be picked")
assert(labelFor("Options you can pick now").rgba == 0xE7D7B0FF, "its label PrettyUI's colour")
Settings.values.dialogueMode = "native"
SettingsPage.refresh()
Reader.tick(0.1)
assert(pickerFor("Options you can pick now").disabled == true, "with replace off: greyed out")
assert(labelFor("Options you can pick now").rgba == 0x8B8882FF, "its label greyed in place")
assert(lastInfo("The options in the dialogue you can click"):find("Only available while the game's dialogue box is replaced", 1, true),
    "its i says it needs the game's box replaced")
-- With the game's box not replaced, everything that only colours what stands in for it is greyed out too (it has no
-- effect): the current dialogue's text and background colours, and the game's background picture (shown unticked).
local function backgroundPicker() return pickerFor("Dialogue box background") end
Settings.values.gameBackground = true
SettingsPage.refresh()
Reader.tick(0.1)
assert(pickerFor("Current Dialogue text color").disabled == true and backgroundPicker().disabled == true,
    "the current dialogue's colours greyed out")
assert(latest("gameBackground").disabled == true and latest("gameBackground").items[1].selected == false
    and Settings.values.gameBackground == true, "the game's picture greyed out, shown unticked, the setting kept")
Settings.values.gameBackground = false
Settings.values.dialogueMode = "window"
SettingsPage.refresh()
Reader.tick(0.1)
assert(pickerFor("Current Dialogue text color").disabled ~= true and latest("gameBackground").disabled ~= true,
    "the box replaced: free again")
-- "Use the game's dialogue background": right after the background colour, greying it out when ticked.
local useGame = latest("gameBackground")
assert(useGame ~= nil and useGame.items[1].selected == false, "the checkbox, off")
assert(backgroundPicker().disabled ~= true, "the colour can be picked")
useGame.options.onChange(useGame, nil, "gameBackground", true)
assert(Settings.values.gameBackground == true, "saved")
Reader.tick(0.1)
assert(backgroundPicker().disabled == true, "the colour greyed out with the game's picture")
useGame.options.onChange(useGame, nil, "gameBackground", false)
Reader.tick(0.1)
assert(backgroundPicker().disabled ~= true, "free again")
-- "Old conversations to keep": applied only once the field is done with (Enter or focus lost), not while typing;
-- past 200 pulled back to 200; Escape puts the saved number back.
local keepField
for i = #textFields, 1, -1 do
    if textFields[i].options.filterMode ~= nil then keepField = textFields[i] break end
end
assert(keepField, "the number field made")
local was = Settings.values.conversationsKept
keepField.options.onChange(keepField, "CONTENT_CHANGE", "1")
assert(Settings.values.conversationsKept == was, "typing: nothing applied yet")
keepField.options.onChange(keepField, "SUBMIT_ON_FOCUS_LOSS", "15")
assert(Settings.values.conversationsKept == 15, "clicked away: applied")
keepField.options.onChange(keepField, "CONTENT_CHANGE", "999")
assert(keepField.text == "200" and Settings.values.conversationsKept == 15, "past 200: shown as 200, not applied")
keepField.options.onChange(keepField, "SUBMIT_ON_ESCAPE", "200")
assert(keepField.text == "15" and Settings.values.conversationsKept == 15, "Escape: the saved number back")
keepField.options.onChange(keepField, "SUBMIT", "200")
assert(Settings.values.conversationsKept == 200, "Enter: applied")
-- "Restore default settings": asked first, as clearing the history is; then every setting back to its
-- default.
local restore
for _, c in ipairs(simpleButtons or {}) do if c.label == "Restore default settings" then restore = c end end
assert(restore ~= nil, "a restore default settings button")
local clear
for _, c in ipairs(simpleButtons or {}) do if c.label == "Clear dialogue" then clear = c end end
Settings.set("size", 31)
restore.action()
local asked = confirmations[#confirmations]
assert(asked ~= nil and asked.title == "Restore default settings" and asked.confirmLabel == "Restore", "asked first")
assert(Settings.values.size == 31, "not yet")
if clear then
    clear.action()
    local clearAsked = confirmations[#confirmations]
    assert(clearAsked.confirmLabel == "Clear" and clearAsked.onConfirm ~= nil, "as clearing the history asks")
end
asked.onConfirm()
assert(Settings.values.size == 20, "restored once confirmed")
print("ok")
