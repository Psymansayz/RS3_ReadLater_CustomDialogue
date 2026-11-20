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
    boxRevision = function() TEST_POLLS = (TEST_POLLS or 0) + 1 return TEST_POLLS end,
    continueShowing = function() return CONTINUE_SHOWING == true end,
    enabled = true,
    isOpen = function() return true end, isLive = function() return true end,
    liveInterface = function() return nil end, -- (no game options box: Quest Helper highlights faked where tested)
    placeAll = function() placed = placed + 1 return true end,
    placeContinue = function() return false end,
    cover = function(bounds) covered = bounds end,
    covering = function() return covered ~= nil end,
    clear = function() end,
}
local screen = comp(nil)
screen.width, screen.height = 1920, 1080
package.loaded["src/ui/window_style"] = {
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
    return c
end
local function page()
    local p = { root = comp(nil), content = comp(nil) }
    p._scroll = { root = comp(p.root), viewport = comp(nil), content = p.content, scrollY = 0, scrollHeight = 0, height = 100, Refresh = function() end,
        SetSize = function(self, w, h, wa, ha) self.sized = { w, h, wa, ha } end }
    p.SetContentHeight = function() end
    -- (as PrettyUI configures a page when it's made: its layout, and its content width, here its root's)
    p._flowLayout = { paddingLeft = 14, paddingRight = 14, startY = 0 }
    setmetatable(p, { __index = function(self, key) if key == "contentWidth" then return self.root.width end end })
    p.SetScrollPosition = function() end
    -- (titles and checkboxes as added, in order: pageItems)
    p.AddTitle = function(_, text)
        pageItems = pageItems or {}
        pageItems[#pageItems + 1] = { title = text }
        return control()
    end
    p.AddText = function(_, t) local c = control() c.SetWidth = function(self, w) self.width = w end c.content = type(t) == "table" and t.text or t texts[#texts + 1] = c return c end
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
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
Reader.init(PrettyUI)
Reader.conversationInProgress = function() return false end
Reader.chatConversation = function() return nil end
Reader.lastChatConversation = function() return nil end

-- The Settings tab in categories, each opened and closed by its header (all closed to start); the page
-- made again on the next frame with the open ones' settings.
Reader.show()
for _ = 1, 3 do Reader.tick(0.5) end
local function titles(from)
    local t = {}
    for i = from or 1, #headers do t[#t + 1] = headers[i].title end
    return table.concat(t, ",")
end
assert(titles() == "Text,Chat heads,Interfaces,Transcribed text,Plugin behaviour", "the categories: " .. titles())
for _, h in ipairs(headers) do assert(h.options.expanded == false, "closed to start: " .. h.title) end
-- As tall as the font menus (30): its artwork, label and the height laid out for it.
local h = headers[1]
assert(h.left.height == 30 and h.right.height == 30 and h.middle.height == 30 and h.label.height == 30, "30 high")
assert(h.right.width == 30 and h.middle.x == 30, "its ends 30 wide")
assert(h.laidOut == 30, "laid out 30 high: " .. tostring(h.laidOut))
assert(h.middle.isTiling == false, "its middle stretched, not tiled (or its bottom edge stays 20 down)")
local function has(value, since)
    for i = #checkboxes, since or 1, -1 do
        for _, item in ipairs(checkboxes[i].items) do if item.value == value then return true end end
    end
    return false
end
assert(not has("separateDialogue") and not has("chatHeadPanels"), "no settings showing")
local function header(title)
    for i = #headers, 1, -1 do if headers[i].title == title then return headers[i] end end
end
-- Interfaces opened: its settings, not the others'.
local before, headersBefore = #checkboxes + 1, #headers + 1
header("Interfaces").options.onToggle(header("Interfaces"), true)
assert(not has("separateDialogue", before), "not made again inside the click")
Reader.tick(0.1)
assert(has("separateDialogue", before), "Interfaces' settings")
assert(not has("activeWindowAlways", before), "always show the dialogue box isn't in Interfaces")
assert(not has("chatHeadPanels", before) and not has("captureDialogue", before), "not the other categories'")
assert(titles(headersBefore) == "Text,Chat heads,Interfaces,Transcribed text,Plugin behaviour", "every header again")
assert(header("Interfaces").options.expanded == true and header("Text").options.expanded == false, "shown open and closed")
-- A line's space before the header after an open category, none after a closed one.
assert(header("Transcribed text").options.marginTop == 20, "space after the open Interfaces")
assert(header("Interfaces").options.marginTop == nil and header("Chat heads").options.marginTop == nil
    and header("Plugin behaviour").options.marginTop == nil, "none after closed ones")
-- Chat heads opened too: both open.
before = #checkboxes + 1
header("Chat heads").options.onToggle(header("Chat heads"), true)
Reader.tick(0.1)
assert(has("chatHeadPanels", before) and has("chatHeadsFollow", before) and has("separateDialogue", before), "both open")
-- Interfaces closed again: only chat heads.
before = #checkboxes + 1
header("Interfaces").options.onToggle(header("Interfaces"), false)
Reader.tick(0.1)
assert(has("chatHeadPanels", before) and not has("separateDialogue", before), "Interfaces closed")
-- Plugin behaviour: the Dialogue box menu, with always show under it; Transcribed text: what's captured.
before = #checkboxes + 1
header("Plugin behaviour").options.onToggle(header("Plugin behaviour"), true)
header("Transcribed text").options.onToggle(header("Transcribed text"), true)
Reader.tick(0.1)
assert(has("activeWindowAlways", before) and has("readDialogueBoxes", before) and has("newestOnTop", before), "those two")
local ReaderStateEarly = require("src/ui/reader_state")
local function modeMenu() return ReaderStateEarly.settingsControls.replaceNative end
assert(modeMenu() ~= nil and #modeMenu().options.entries == #Settings.DIALOGUE_MODES, "the Dialogue box menu")
-- Each kind of transcribed text a checkbox of its own, with what it captures in its "i".
local kinds = { readDialogueBoxes = "game messages and narration", captureBooks = "Books, scrolls",
    captureChatbox = "in the chatbox" }
local seenKinds = 0
for i = #checkboxes, before, -1 do
    local box = checkboxes[i]
    local value = box.items[1] and box.items[1].value
    if kinds[value] ~= nil then
        assert(#box.items == 1, "on its own: " .. value)
        seenKinds = seenKinds + 1
    end
end
assert(seenKinds == 3, "three kinds, each its own checkbox: " .. seenKinds)
local order = {}
for i = before, #checkboxes do
    local value = checkboxes[i].items[1] and checkboxes[i].items[1].value
    if kinds[value] ~= nil then order[#order + 1] = value end
end
assert(table.concat(order, ",") == "readDialogueBoxes,captureBooks,captureChatbox",
    "in order: " .. table.concat(order, ","))
for _, gone in ipairs({ "captureDialogue", "captureMessages", "captureNarration" }) do
    assert(not has(gone, before), "no longer a setting: " .. gone)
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
for i = #checkboxes, before, -1 do
    if checkboxes[i].items[1].value == "captureBooks" then
        checkboxes[i].options.onChange(checkboxes[i], nil, "captureBooks", false)
        break
    end
end
assert(Settings.values.captureBooks == false and Settings.values.readDialogueBoxes == true, "only that one changed")
Settings.set("captureBooks", true)
local function latest(value)
    for i = #checkboxes, 1, -1 do
        if checkboxes[i].items[1] and checkboxes[i].items[1].value == value then return checkboxes[i] end
    end
end
-- Dialogue boxes not read: replace unticked and greyed out (the setting kept), ticked and free again with them.
local chosenMode = Settings.values.dialogueMode -- (the reader, set further up)
Settings.values.dialogueMode = "window"
local boxesBox = latest("readDialogueBoxes")
assert(boxesBox.disabled == false and boxesBox.items[1].selected == true, "free, ticked")
boxesBox.options.onChange(boxesBox, nil, "readDialogueBoxes", false)
Reader.tick(0.1)
local function modeAt(menu) return Settings.DIALOGUE_MODES[menu.options.selectedID].mode end
local replaceBox = modeMenu()
assert(replaceBox.options.disabled == true and modeAt(replaceBox) == "native", "the game's own with the boxes not read")
assert(Settings.values.dialogueMode == "window", "its setting kept")
assert(latest("activeWindowAlways").disabled == true, "always show greyed out with it")
boxesBox = latest("readDialogueBoxes")
boxesBox.options.onChange(boxesBox, nil, "readDialogueBoxes", true)
Reader.tick(0.1)
replaceBox = modeMenu()
assert(replaceBox.options.disabled == false and modeAt(replaceBox) == "window", "back as it was")
assert(latest("activeWindowAlways").disabled == false, "always show free again")
-- Picking a mode: saved by name; the page made again (always show greyed out but in its own window).
replaceBox.options.onChange(replaceBox, 2, nil, ui.SelectionChangeEvent.SELECTED)
assert(Settings.values.dialogueMode == "reader", "picked: the reader")
Reader.tick(0.1)
assert(latest("activeWindowAlways").disabled == true, "always show only with its own window")
modeMenu().options.onChange(modeMenu(), 3, nil, ui.SelectionChangeEvent.SELECTED)
Reader.tick(0.1)
assert(Settings.values.dialogueMode == "window" and latest("activeWindowAlways").disabled == false, "and back")
Settings.values.dialogueMode = chosenMode
-- A dialogue box up: reading the boxes greyed out too, where it is.
Reader.setReplaceLocked(true)
assert(latest("readDialogueBoxes").disabled == true, "boxes greyed out during a dialogue")
Reader.setReplaceLocked(false)
assert(latest("readDialogueBoxes").disabled == false, "free after")
-- A dialogue box up: replace greyed out where it is (no rebuild), and made that way while it lasts; free after.
replaceBox = modeMenu()
assert(replaceBox.options.disabled == false, "free with no box up")
Reader.setReplaceLocked(true)
assert(replaceBox.disabledNow == true, "greyed out during a dialogue")
require("src/ui/settings_page").sections.pending = true
Reader.tick(0.1)
assert(modeMenu().options.disabled == true, "made again: still greyed out")
Reader.setReplaceLocked(false)
assert(modeMenu().disabledNow == false, "free once the dialogue is over")
-- Chatbox dialogue without the chat access permission (none here): greyed out and unticked (the setting kept),
-- its "i" its description, then that the permission is needed and how to grant it.
local function lastInfo(words)
    for i = #infoIcons, 1, -1 do
        local tip = infoIcons[i].options and infoIcons[i].options.tooltip
        if tip and tip.text:find(words, 1, true) then return tip.text end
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
chatBox = latest("captureChatbox")
assert(chatBox.disabled == false and chatBox.items[1].selected == true, "free with the permission, ticked as chosen")
tip = lastInfo("NPCs talking in the chatbox")
assert(not tip:find("Requires", 1, true), "just its description: " .. tip)
-- Chosen off, then revoked and granted again: off, as chosen.
chatBox.options.onChange(chatBox, nil, "captureChatbox", false)
Reader.hasChatAccess = function() return false end -- (revoked)
Reader.chatAccessChanged()
Reader.tick(0.1)
chatBox = latest("captureChatbox")
assert(chatBox.disabled == true and chatBox.items[1].selected == false, "revoked: greyed out")
Reader.hasChatAccess = function() return true end -- (granted, as main.lua reports it)
Reader.chatAccessChanged()
Reader.tick(0.1)
chatBox = latest("captureChatbox")
assert(chatBox.disabled == false and chatBox.items[1].selected == false and Settings.values.captureChatbox == false,
    "granted again: off, as it was chosen")
Reader.hasChatAccess = function() return false end -- (revoked)
-- Made again: what PrettyUI laid out on the page destroyed and its layout started over (as PrettyUI does
-- for a page), and the number box's arrows (not in the layout) destroyed too.
local settingsPage = pages[3]
local old = { destroyed = false }
old.Destroy = function(self)
    assert(settingsPage._destroyingManagedFlow == true, "destroyed as PrettyUI does (not reflowed one by one)")
    self.destroyed = true
end
settingsPage._managedFlowEntries = { { component = old } }
settingsPage._flowLayout = { startY = 12, nextY = 900, row = {}, hasItems = true, minimumContentHeight = 0,
    paddingLeft = 14, paddingRight = 14 }
local heights = {}
settingsPage.SetContentHeight = function(_, h) heights[#heights + 1] = h end
header("Text").options.onToggle(header("Text"), true)
Reader.tick(0.1)
assert(old.destroyed, "the old controls destroyed")
assert(settingsPage._flowLayout.nextY == 12 and settingsPage._flowLayout.row == nil, "the layout started over")
assert(heights[1] == 0, "its height back to nothing first")
-- The game's colours setting, saying which colours it means.
local found = false
for i = #checkboxes, 1, -1 do
    for _, item in ipairs(checkboxes[i].items) do
        if item.value == "gameColours" then found = item.text break end
    end
    if found then break end
end
assert(found == "Keep the game's colours on specially coloured words", "its label: " .. tostring(found))
local noted = false
for _, icon in ipairs(infoIcons or {}) do
    local tip = icon.options and icon.options.tooltip
    if icon.sprite == "INFO" and tip and tip.text:find("displays in a unique colour", 1, true) then noted = true end
end
assert(noted, 'and what it means, in its "i"')
-- Unique NPC name colours: explained in an "i", not a note on the page.
local npcInfo = false
for _, icon in ipairs(infoIcons or {}) do
    local tip = icon.options and icon.options.tooltip
    if tip and tip.text:find("Derived from the NPC's name", 1, true) then npcInfo = true end
end
assert(npcInfo, "unique NPC colours: an i")
for _, t in ipairs(texts) do
    assert(not (type(t.content) == "string" and t.content:find("Derived from the NPC's name", 1, true)), "not a note on the page")
end
-- Each NPC's name a unique colour (on by default): the accent colour is then only for headings and
-- book titles, and says so; turned off, it's for NPC names again.
header("Text").options.onToggle(header("Text"), true)
Reader.tick(0.1)
local function lastLabel(...)
    local wanted = { ... }
    for i = #texts, 1, -1 do
        for _, w in ipairs(wanted) do if texts[i].content == w then return w end end
    end
end
assert(lastLabel("Headings and book titles", "NPC names, headings, and book titles") == "Headings and book titles", "with unique colours")
local npcBox
for i = #checkboxes, 1, -1 do
    for _, item in ipairs(checkboxes[i].items) do if item.value == "npcNameColours" then npcBox = checkboxes[i] npcName = item.text end end
    if npcBox then break end
end
assert(npcName == "Give each NPC's name a unique colour", "its name: " .. tostring(npcName))
npcBox.options.onChange(npcBox, nil, "npcNameColours", false)
Reader.tick(0.1)
assert(lastLabel("Headings and book titles", "NPC names, headings, and book titles") == "NPC names, headings, and book titles", "turned off: NPC names again")
-- "Show chat heads during dialogue" off: the rest of the chat head settings hidden (they'd do nothing).
before = #checkboxes + 1
header("Chat heads").options.onToggle(header("Chat heads"), true)
Reader.tick(0.1)
assert(has("chatHeadsAlwaysNpc", before) and has("chatHeadsFollow", before), "with it on: all of them")
local headsBox
for i = #checkboxes, 1, -1 do
    for _, item in ipairs(checkboxes[i].items) do
        if item.value == "chatHeadPanels" then headsBox, headsName = checkboxes[i], item.text end
    end
    if headsBox then break end
end
assert(headsName == "Show chat heads during dialogue", "its name: " .. tostring(headsName))
headsBox.options.onChange(headsBox, nil, "chatHeadPanels", false)
before = #checkboxes + 1
Reader.tick(0.1)
assert(has("chatHeadPanels", before), "the setting itself still there")
assert(not has("chatHeadsAlwaysNpc", before) and not has("chatHeadsFollow", before),
    "the rest hidden")
headsBox = checkboxes[#checkboxes]
for i = #checkboxes, before, -1 do
    for _, item in ipairs(checkboxes[i].items) do if item.value == "chatHeadPanels" then headsBox = checkboxes[i] end end
end
headsBox.options.onChange(headsBox, nil, "chatHeadPanels", true)
before = #checkboxes + 1
Reader.tick(0.1)
assert(has("chatHeadsAlwaysNpc", before) and has("chatHeadsFollow", before), "back on: the rest back")
-- Native +: it shows the heads in its box, so the chat head panels are greyed out and unticked (the setting kept, the
-- rest hidden), their "i" saying why; and "Hide continue arrow" greyed out (it shows the game's own continue button).
-- (picked from the menu, as the player does; the arrow hidden beforehand, to see it shown unticked meanwhile)
Settings.values.hideContinueArrow = true
local menu = ReaderStateEarly.settingsControls.replaceNative
local nativeIndex
for index, entry in ipairs(Settings.DIALOGUE_MODES) do if entry.mode == "nativePlus" then nativeIndex = index end end
menu.options.onChange(menu, nativeIndex, nil, ui.SelectionChangeEvent.SELECTED)
assert(Settings.values.dialogueMode == "nativePlus" and not Settings.chatHeadsOn(), "picked: chat head panels off")
header("Interfaces").options.onToggle(header("Interfaces"), true)
before = #checkboxes + 1
Reader.tick(0.1)
-- The same mode picked again: nothing changes (the page isn't made again).
local pending = require("src/ui/settings_page").sections
ReaderStateEarly.settingsControls.replaceNative.options.onChange(ReaderStateEarly.settingsControls.replaceNative,
    nativeIndex, nil, ui.SelectionChangeEvent.SELECTED)
assert(pending.pending == false and Settings.values.dialogueMode == "nativePlus", "picked again: nothing")
local nativeHeads = latest("chatHeadPanels")
assert(nativeHeads.disabled == true and nativeHeads.items[1].selected == false and Settings.values.chatHeadPanels,
    "chat head panels greyed out, unticked, the setting kept")
assert(not has("chatHeadsAlwaysNpc", before), "the rest hidden")
assert(lastInfo("Native + dialogue box, which shows the chat heads") ~= nil, "its i says why")
local hideArrow = latest("hideContinueArrow")
assert(hideArrow.disabled == true and hideArrow.items[1].selected == false and Settings.values.hideContinueArrow,
    "hide continue arrow greyed out, shown unticked (the setting kept)")
assert(lastInfo("Not used with Native +") ~= nil, "its i says why")
-- Back to the custom dialogue box: both free again.
Settings.values.dialogueMode = "window"
require("src/ui/settings_page").sections.pending = true
Reader.tick(0.1)
assert(latest("chatHeadPanels").disabled == false and latest("chatHeadPanels").items[1].selected == true,
    "chat head panels free again")
assert(latest("hideContinueArrow").disabled ~= true and latest("hideContinueArrow").items[1].selected == true,
    "hide continue arrow free again, ticked as it was")
-- The game's own box: no arrow at all, so "Hide continue arrow" greyed out too, its "i" saying why.
Settings.values.dialogueMode = "native"
require("src/ui/settings_page").sections.pending = true
Reader.tick(0.1)
assert(latest("hideContinueArrow").disabled == true and latest("hideContinueArrow").items[1].selected == false,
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
require("src/ui/settings_page").sections.pending = true
Reader.tick(0.1)
assert(latest("showQuestHelper").disabled ~= true and latest("showQuestHelper").items[1].selected == true,
    "Quest Helper highlights free again with the box replaced")
Settings.values.hideContinueArrow = false
header("Interfaces").options.onToggle(header("Interfaces"), false)
Reader.tick(0.1)
-- Labels wrapped to the page's width (PrettyUI's checkbox rows are one line): each row as tall as its
-- label needs, the checkbox as tall as its rows. A font that wraps at 7 a character, 18 a line.
CompMT.__index.SetHeight = function(self, h) self.height = h end
-- (the Settings page keeps the game's fonts once looked up: the measure is swapped on that font itself)
local measuredFont = require("src/data/settings").gameFont("MUSEO_SANS_15PT_REGULAR").config
local realMeasure = measuredFont.GetStringHeightAndLineCount
measuredFont.GetStringHeightAndLineCount = function(_, text, width)
    local lines = math.max(1, math.ceil(#text * 7 / width))
    return lines * 18, lines
end
-- PrettyUI's measure of a checkbox: its widest label and the box before it.
PrettyUI.CheckboxButton = { getSize = function(items)
    local widest = 0
    for _, item in ipairs(items) do widest = math.max(widest, #item.text * 7 + 22) end
    return widest
end }
settingsPage.contentWidth = 300 -- (narrow: 272 inside its padding)
before = #checkboxes + 1
header("Chat heads").options.onToggle(header("Chat heads"), true)
header("Interfaces").options.onToggle(header("Interfaces"), false)
Reader.tick(0.1)
local always
for i = #checkboxes, before, -1 do
    if checkboxes[i].items[1].value == "chatHeadsAlwaysNpc" then always = checkboxes[i] end
end
assert(always ~= nil, "the always-show pair")
-- With its "i", as wide as fits beside it: 272 - 28 = 244; labels 222 wide.
local first, second = always.items[1], always.items[2]
local function lines(text) return math.max(1, math.ceil(#text * 7 / 222)) end
assert(first.label.maxLines == 0, "may take several lines")
assert(first.row.height == math.max(22, lines(first.text) * 18 + 2), "first row as tall as its label: " .. tostring(first.row.height))
assert(second.row.y == first.row.height, "the next row below it")
assert(always.options.height == first.row.height + second.row.height, "room left for both")
assert(always.root.height == always.options.height, "and the checkbox that tall")
assert(first.row.height > 22, "(it did wrap)")
-- The reader made wider: wrapped again once it stops changing.
settingsPage.contentWidth = 2000
before = #checkboxes + 1
local reader
for i = #windows, 1, -1 do if not windows[i].destroyed and windows[i].title == "Read Later" then reader = windows[i] break end end
reader:SetSize(reader.root.width + 1, reader.root.height)
Reader.tick(0.1)
Reader.tick(0.1)
assert(#checkboxes < before, "not while it's changing")
Reader.tick(0.3)
local ReaderState = require("src/ui/reader_state")
local wasTab = ReaderState.openTabKey
ReaderState.openTabKey = "dialogue"
Reader.tick(0.1)
assert(#checkboxes < before, "not while another tab is shown")
ReaderState.openTabKey = "settings" -- (its tab opened)
Reader.tick(0.1)
ReaderState.openTabKey = wasTab
for i = #checkboxes, before, -1 do
    if checkboxes[i].items[1].value == "chatHeadsAlwaysNpc" then always = checkboxes[i] end
end
assert(always.items[1].row.height == 22, "one line again when wide: " .. tostring(always.items[1].row.height))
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
-- "Options you can pick now": greyed out without "replace native dialogue UI", its "i" saying so.
local function optionPicker()
    local found
    for _, c in ipairs(colourPickers or {}) do
        if c.options.windowTitle == "Options you can pick now" then found = c end
    end
    return found
end
Settings.values.dialogueMode, Settings.values.gameFullScreenDialogue = "window", false
header("Text").options.onToggle(header("Text"), true)
Reader.tick(0.1)
assert(optionPicker() and optionPicker().options.disabled ~= true, "with replace on: can be picked")
Settings.values.dialogueMode = "native"
header("Text").options.onToggle(header("Text"), false)
Reader.tick(0.1)
header("Text").options.onToggle(header("Text"), true)
Reader.tick(0.1)
assert(optionPicker().options.disabled == true, "with replace off: greyed out")
local said = false
for _, icon in ipairs(infoIcons) do
    local tip = icon.options and icon.options.tooltip
    if tip and tip.text:find("Only available while the game's dialogue box is replaced", 1, true) then said = true end
end
assert(said, "its i says it needs the game's box replaced")
-- With the game's box not replaced, everything that only colours what stands in for it is greyed out too (it has no
-- effect): the current dialogue's text and background colours, and the game's background picture (shown unticked).
local function pickerFor(title)
    local found
    for _, c in ipairs(colourPickers or {}) do
        if c.options.windowTitle == title then found = c end
    end
    return found
end
local function backgroundPicker() return pickerFor("Dialogue box background") end
Settings.values.gameBackground = true
require("src/ui/settings_page").sections.pending = true
Reader.tick(0.1)
assert(pickerFor("Current Dialogue text color").options.disabled == true and backgroundPicker().options.disabled == true,
    "the current dialogue's colours greyed out")
assert(latest("gameBackground").disabled == true and latest("gameBackground").items[1].selected == false
    and Settings.values.gameBackground == true, "the game's picture greyed out, shown unticked, the setting kept")
Settings.values.gameBackground = false
Settings.values.dialogueMode = "window"
require("src/ui/settings_page").sections.pending = true
Reader.tick(0.1)
assert(pickerFor("Current Dialogue text color").options.disabled ~= true and latest("gameBackground").disabled ~= true,
    "the box replaced: free again")
-- "Use the game's dialogue background": right after the background colour, greying it out when ticked.
local useGame = latest("gameBackground")
assert(useGame ~= nil and useGame.items[1].selected == false, "the checkbox, off")
assert(backgroundPicker().options.disabled ~= true, "the colour can be picked")
useGame.options.onChange(useGame, nil, "gameBackground", true)
assert(Settings.values.gameBackground == true, "saved")
Reader.tick(0.1)
assert(backgroundPicker().options.disabled == true, "the colour greyed out with the game's picture")
latest("gameBackground").options.onChange(latest("gameBackground"), nil, "gameBackground", false)
Reader.tick(0.1)
assert(backgroundPicker().options.disabled ~= true, "free again")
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
print("ok")
