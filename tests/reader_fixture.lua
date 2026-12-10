-- The reader's tests' shared setup: stand-ins for the game's components (ui, id, config.Font, Player,
-- PersistentDB), for PrettyUI (windows, tab pages and their controls, tabs, text fields, buttons) and for the
-- game modules the reader reads (option buttons, capture, chatbox, chat heads); then the settings, the history
-- and the reader loaded. The test adds what it starts from (settings, lines) and calls F.init() for
-- Reader.init. Each test runs in a fresh Lua state (tests/run.py), so the globals set here don't leak.
-- Usage: local F = require("tests/reader_fixture")({ ... options ... })
-- Options:
--   lineCount(size, text, width) -> height, lines   text's height (default: one line, size + 4 high)
--   closedSections   Settings categories start closed (default: opened at once, as a click would)
--   scrollMoves      a scroll position set moves the scroll area (scrollY; default: only recorded)
--   saved            the settings loaded (PersistentDB's stored data while Settings.load runs)
--   sampleLines      three lines added to the history (narration, Hans, Bob)
-- Handles: comp, windows, pages, page (makes one), sliders, combos, texts, checkboxes, textFields,
-- confirmations, screen, fontSize, spriteNames, PrettyUI, Settings, History, Reader, OptionButtons; F.covered
-- (the bounds the game's box was last covered at, "unset" before) and F.placed (how many times options were
-- laid out). Globals, as the tests read them: MAKE_PAGE, tabsMade, fields, buttons, headers, tooltips,
-- tabsRoot, lastTabs, infoIcons, pageItems, colourPickers, simpleButtons, SIMPLE_BUTTONS, COVER_CALLS; the
-- test sets CONTINUE_SHOWING, CONTINUE_PRESSED and CONTINUE_PLACED.
return function(opts)
    opts = opts or {}
    local F = {}
    local CompMT = {}
    CompMT.__index = {
        -- (anchored across its parent: x is from parentX of the parent's width, which anchorX keeps)
        SetPos = function(s, x, y, parentX)
            s.anchorX = parentX ~= nil and parentX ~= 0 and { x, parentX } or nil
            if s.anchorX then x = x + math.floor(s.parent.width * parentX) end
            s.x, s.y = x, y; s.xyGlobal = { x = x, y = y }
        end,
        SetSize = function(s, w, h, wa, ha)
            if not wa or wa == 0 then s.width = w end
            if not ha or ha == 0 then s.height = h end
        end,
        Subscribe = function(s, hook, a, b) s.hooks = s.hooks or {} s.hooks[hook] = b or a end,
        Destroy = function(s) s.destroyed = true end, SetHeight = function(s, h) s.height = h end,
        MoveToFront = function(s) s.raised = (s.raised or 0) + 1 end,
        IterateDynamicComponents = function() end,
    }
    local function comp(parent)
        local c = setmetatable({ x = 0, y = 0, width = 100, height = 100, hidden = false, visibleGlobal = true,
            parent = parent, xyGlobal = { x = 0, y = 0 }, children = {} }, CompMT)
        if parent and parent.children then parent.children[#parent.children + 1] = c end
        return c
    end
    F.comp = comp
    local names = setmetatable({}, { __index = function(_, k) return k end })
    ui = { InputFieldFilterMode = names, InputFieldActionResult = names, AlignMode = names, Hook = names,
        SelectionChangeEvent = names,
        Text = { new = function(p) local t = comp(p) ui.madeTexts[#ui.madeTexts + 1] = t return t end },
        Rectangle = { new = comp }, Sprite = { new = comp }, Layer = { new = comp } }
    ui.madeTexts = {}
    -- Fonts: an id per name; a font's line is its size + 4 high.
    local fontSize, nextFont = {}, 1000
    -- Sprites by name: each a number of its own (so the panels' icons are drawn).
    local spriteNames, nextSprite = {}, 0
    F.fontSize, F.spriteNames = fontSize, spriteNames
    id = { Font = setmetatable({}, { __index = function() return -1 end }), Interface = {}, VarPlayer = {}, Sprite = setmetatable({}, { __index = function(t, k)
        nextSprite = nextSprite + 1 rawset(t, k, nextSprite) spriteNames[nextSprite] = k return nextSprite end }) }
    local function addFont(name, size) nextFont = nextFont + 1 id.Font[name] = nextFont fontSize[nextFont] = size end
    for line in io.lines(TESTS_DIR .. "/fonts.txt") do
        local _, name = line:match("^(%d+) (%S+)")
        if name then addFont(name, tonumber(name:match("_(%d+)PT") or name:match("_(%d+)$") or 15)) end
    end
    local lineCount = opts.lineCount or function(size) return size + 4, 1 end
    config = { Font = { FromID = function(fontID)
        if fontSize[fontID] == nil then return nil end
        return { baseline = 0,
            GetStringHeightAndLineCount = function(_, text, width) return lineCount(fontSize[fontID], text, width) end,
            GetStringWidth = function(_, text) return #text * 7 end }
    end } }
    Player = { GetEntity = function() return { displayName = "Zezima" } end }
    PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }

    F.covered, F.placed = "unset", 0
    -- (whether the box read is one to continue: as the test sets it)
    require("src/game/box_state").continueShowing = function() return CONTINUE_SHOWING == true end
    package.loaded["src/game/option_buttons"] = {
        -- (as if capture read the box every frame: the game's box laid under the window every frame)
        continuePressed = function() return CONTINUE_PRESSED == true end, -- (the game's own continue button pressed)
        enabled = true,
        isOpenAndReplacing = function() return true end, isPickable = function() return true end,
        pickableInterface = function() return nil end, -- (no game options box: Quest Helper highlights faked where tested)
        optionsOpen = function() return false end,
        placeAll = function() F.placed = F.placed + 1 return true end,
        placeContinue = function() return CONTINUE_PLACED end,
        cover = function(bounds) F.covered = bounds COVER_CALLS = (COVER_CALLS or 0) + 1 end,
        covering = function() return F.covered ~= nil end,
        releaseButtons = function() end,
    }
    F.OptionButtons = package.loaded["src/game/option_buttons"]
    local screen = comp(nil)
    screen.width, screen.height = 1920, 1080
    F.screen = screen
    package.loaded["src/ui/window_style"] = require("tests/window_style_mock")({ hoverSprite = function() end,
        onTopLayer = function() return false end, attachNisPanel = function() end, -- (NIS panels)
        parentLayer = function() return screen end,
        bringToFront = function() end, attach = function() end, detach = function() end,
        destroy = function(window) window:Destroy() end,
        show = function(w) w:Show() end, hide = function(w) w.root.hidden = true end, refresh = function() end,
        setGhost = function() end,
        setCloseHidden = function(window, on) window.closeHidden = on end,
        setClickThrough = function(w, on) w.clickThroughOn = on end,
        TITLE_BAR = 32, BORDER = 8, CORNER = 16, TITLE_LEFT = 28, TITLE_INNER = 64, TITLE_RIGHT = 64,
        TITLE_CLOSED_INNER = 100, MIN_WIDTH = 32, MIN_HEIGHT = 70, MIN_CONTENT = 30, HIDE_DELAY = 0.15,
        setOpaque = function(w, on) w.opaqueOn = on end, addMoveGrip = function() end,
    })

    -- A scroll area's arrows, as PrettyUI's (the dialogue's flash takes them).
    local function addArrows(scroll)
        scroll.upArrow, scroll.downArrow = comp(scroll.root), comp(scroll.root)
        scroll.upArrow.rgba, scroll.downArrow.rgba = 0xFFFFFFFF, 0xFFFFFFFF
    end
    local function scrollTo(self, y)
        if opts.scrollMoves then self._scroll.scrollY = y end
        self.scrolledTo = y
    end
    local windows = {}
    F.windows = windows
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
        w._scroll = setmetatable({ root = comp(w.root), viewport = comp(w.root), content = w.content, scrollY = 0,
            scrollHeight = 0, height = 100, Refresh = function() end,
            SetSize = function(self, width, height, wa, ha) self.sized = { width, height, wa, ha } end },
            { __index = function(self, key) if key == "contentWidth" then return self.content.width end end })
        addArrows(w._scroll)
        w._scroll.root:SetPos(8, 32)
        w._scroll.root.width, w._scroll.root.height = o.width - 16, o.height - 16
        w.Show = function(self) self.root.hidden = false self:_SyncOverlays(false) end
        w.Hide = function(self) self.root.hidden = true end
        w.SetContentHeight = function() end
        w.SetScrollPosition = scrollTo
        w._managedFlowEntries, w.RefreshLayout = {}, function() end -- (its layout: PageControls)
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
    local sliders, combos, texts, checkboxes, textFields = {}, {}, {}, {}, {}
    F.sliders, F.combos, F.texts, F.checkboxes, F.textFields = sliders, combos, texts, checkboxes, textFields
    -- (the Books tab's dropdown in use: the newest live one listing the blank page first)
    function F.booksCombo()
        for i = #combos, 1, -1 do
            local c = combos[i]
            local first = c.options.entries and c.options.entries[1]
            if not c.destroyed and first and first.label == "(Blank page)" then return c end
        end
    end
    local function control()
        local c = comp(nil)
        c.root = comp(nil)
        c.root.width = 400
        -- (what every PrettyUI control here has; checkboxes and others replace these with their own)
        c.SetDisabled = function(self, d) self.disabled = d end
        c.SetTooltip = function(self, t) self.tooltip = t end
        c.Refresh = function() end
        return c
    end
    -- A Settings category opened and closed by its header (all closed to start): each control added in it
    -- listed in its layout, as PrettyUI keeps it: its own controls' Destroy takes them out, a text's (a game
    -- component) doesn't.
    local function closedSection(p, c)
        local base = getmetatable(c).__index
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
                        for i = #entries, 1, -1 do
                            if entries[i].component == component then table.remove(entries, i) end
                        end
                        return destroy(component)
                    end
                end
                return made
            end
        end })
        c._Resize = function(self) self.laidOut = self:_ExpandedHeight() end
        headers[#headers + 1] = c
    end
    local function page()
        local p = { root = comp(nil), content = comp(nil) }
        p._scroll = setmetatable({ root = comp(p.root), viewport = comp(nil), content = p.content, scrollY = 0,
            scrollHeight = 0, height = 100, Refresh = function() end,
            SetSize = function(self, w, h, wa, ha) self.sized = { w, h, wa, ha } end },
            { __index = function(self, key) if key == "contentWidth" then return self.content.width end end })
        addArrows(p._scroll)
        p._scroll.upArrow:SetPos(380, 0)
        p._scroll.upArrow.width, p._scroll.upArrow.height = 16, 16
        p._scroll.downArrow:SetPos(380, 84)
        p._scroll.downArrow.width, p._scroll.downArrow.height = 16, 16
        p.SetContentHeight = function() end
        -- (as PrettyUI configures a page when it's made: its layout, and its content width, here its root's)
        p._flowLayout = { paddingLeft = 14, paddingRight = 14, columnGap = 8, startY = 0 }
        p._managedFlowEntries = {} -- (its layout: PageControls)
        p.RefreshLayout = function(self) self.refreshed = (self.refreshed or 0) + 1 end
        setmetatable(p, { __index = function(self, key) if key == "contentWidth" then return self.root.width end end })
        p.SetScrollPosition = scrollTo
        -- (titles and checkboxes as added, in order: pageItems)
        p.AddTitle = function(_, text)
            pageItems = pageItems or {}
            pageItems[#pageItems + 1] = { title = text }
            return control()
        end
        p.AddText = function(_, t) -- (in PrettyUI's text colour)
            local c = control()
            c.rgba, c.width = 0xE7D7B0FF, 400
            c.SetWidth = function(self, w) self.width = w end
            c.options = type(t) == "table" and t or nil
            c.content = type(t) == "table" and t.text or t
            texts[#texts + 1] = c
            return c
        end
        -- An info icon: recorded with its explanation (infoIcons).
        p.AddSpriteButton = function(_, name, action, o)
            local c = control()
            c.sprite, c.options = name, o
            infoIcons = infoIcons or {}
            infoIcons[#infoIcons + 1] = c
            return c
        end
        -- A Settings category's header: opened at once, as a click would (so every setting is on the page),
        -- unless the test starts them closed.
        p.AddCollapseButton = function(_, title, o)
            local c = control()
            -- (a category: its settings added in it, recorded as the page's, laid out with no padding of its own)
            c.content, c.indent, c.expanded, c.contentHeight = comp(nil), 0, o and o.expanded, 0
            c._flowLayout, c._managedFlowEntries = { paddingLeft = 0, paddingRight = 0, columnGap = 8, startY = 0 }, {}
            c.RefreshLayout = function(self) self.refreshed = (self.refreshed or 0) + 1 end
            c.title, c.options = title, o
            c.left, c.middle, c.right, c.label = comp(c.root), comp(c.root), comp(c.root), comp(c.root) -- (its parts)
            if opts.closedSections then
                closedSection(p, c)
                return c
            end
            local base = getmetatable(c).__index
            setmetatable(c, { __index = function(_, key)
                if base[key] ~= nil then return base[key] end
                return p[key]
            end })
            c._Resize = function() end
            if o and not o.expanded and o.onToggle then o.onToggle(c, true) end
            return c
        end
        p.AddCheckboxButton = function(_, items, o)
            local c = control()
            c.items, c.options, c.disabled = items, o or {}, (o or {}).disabled == true
            for _, item in ipairs(items) do item.row, item.label = comp(c.root), comp(c.root) end -- (each row's parts)
            c.SetDisabled = function(self, d) self.disabled = d end
            c.SetSelected = function(self, value, selected)
                for _, item in ipairs(self.items) do if item.value == value then item.selected = selected end end
            end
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
            c.GetSelectedLabel = function(self)
                for _, e in ipairs(self.entries or {}) do if e.id == self.selected then return e.label end end
            end
            c.Select = function(self, entryID) self.selected = entryID end
            -- (nativeCombo: the game's combo field, filled and selected directly)
            c.root.Clear = function(r) c.entries = {} r.numEntries = 0 r.entries = {} end
            c.root.Add = function(r, label, entryID)
                c.entries[#c.entries + 1] = { label = label, id = entryID }
                r.entries[#r.entries + 1] = { text = label, id = entryID }
                r.numEntries = #r.entries
            end
            c.root.Select = function(r, entryID)
                c.selected, r.selectedID = entryID, entryID
                for _, e in ipairs(r.entries) do if e.id == entryID then r.selectedLabel = e.text end end
            end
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
    F.page = page
    local pages = { page(), page(), page() }
    F.pages = pages
    MAKE_PAGE = page
    tabsMade = {}
    fields, buttons, headers, tooltips = {}, {}, {}, {}
    local confirmations = {}
    F.confirmations = confirmations
    local PrettyUI = { Window = { new = window }, CheckboxButton = { getSize = function() return 200 end },
        Confirm = { new = function(_, o) confirmations[#confirmations + 1] = o end },
        TextField = { new = function(parent, o)
            local f = { root = comp(parent), o = o, text = o.text or "",
                Destroy = function(self) self.destroyed = true end }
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
            SIMPLE_BUTTONS = SIMPLE_BUTTONS or {}
            SIMPLE_BUTTONS[#SIMPLE_BUTTONS + 1] = b
            return b
        end },
        SpriteButton = { new = function(parent, name, action, o)
            local b = { root = comp(parent), name = name, action = action, o = o,
                Destroy = function(self) self.destroyed = true end }
            buttons[#buttons + 1] = b
            return b
        end },
        Tooltip = { attach = function(target, _, o)
            tooltips[#tooltips + 1] = { target = target, text = o and o.text }
            return { Destroy = function() end }
        end },
        Tabs = { new = function(_, values, o)
            o.values = values
            tabsMade[#tabsMade + 1] = o
            tabsRoot = comp(nil)
            -- (each tab's label and artwork, as PrettyUI's; _UpdateTab draws it as chosen or not again)
            local made = { GetPage = function(_, i) return pages[i] end,
                GetTab = function(self, i) return self.tabs[i] end,
                Destroy = function(self) self.destroyed = true end, root = tabsRoot, tabs = {},
                activeIndex = o.activeIndex,
                SetActive = function(self, i) o.shown = i o.onChange(self, i) return true end }
            for i in ipairs(values) do
                made.tabs[i] = { index = i, label = { rgba = 0xE9E5DDFF, alpha = 1 }, left = {}, middle = {},
                    right = {} }
            end
            made._UpdateTab = function(self, tab)
                local sprite = self.activeIndex == tab.index and "current" or "unselected"
                tab.left.spriteID, tab.middle.spriteID, tab.right.spriteID = sprite, sprite, sprite
                tab.updated = (tab.updated or 0) + 1
            end
            for _, tab in ipairs(made.tabs) do made:_UpdateTab(tab) end
            o.made, lastTabs = made, made
            return made
        end } }
    F.PrettyUI = PrettyUI
    -- The game modules the reader reads (the dialogue in progress, the chatbox scene), as stand-ins.
    package.loaded["src/game/capture"] = { inConversation = function() return false end,
        conversationJoinable = function() return false end }
    package.loaded["src/game/chatbox"] = { hasAccess = false, sceneConversation = function() end,
        lastSceneConversation = function() end }
    package.loaded["src/ui/chat_heads"] = { rebuild = function() end } -- (made again with the settings restored)
    -- (the Books tab's scan, off; a document open in game unless a test says otherwise)
    F.documentOpen = true
    package.loaded["src/game/documents"] = package.loaded["src/game/documents"]
        or { scanning = function() return false end, setScanning = function() end,
            documentOpen = function() return F.documentOpen end }
    local Settings = require("src/data/settings")
    local getStored = PersistentDB.GetStructuredData
    if opts.saved then PersistentDB.GetStructuredData = function() return opts.saved end end
    Settings.load("x")
    PersistentDB.GetStructuredData = getStored
    local History = require("src/data/history")
    History.load("x")
    if opts.sampleLines then
        History.addLine({ role = "message", speaker = "", text = "You find a coin." }, true)
        History.addLine({ role = "npc", speaker = "Hans", text = "Hello there, friend." }, true)
        History.addLine({ role = "npc", speaker = "Bob", text = "Axes!" }, true)
    end
    local Reader = require("src/ui/reader")
    F.Settings, F.History, F.Reader = Settings, History, Reader
    do -- a frame as main.lua's Draw runs it: what was put off (Later) first
        local Later, readerTick = require("src/later"), Reader.onFrame
        -- (and the box on screen, as main.lua keeps it: BoxState, from the test's Reader.boxOnScreen)
        local BoxState = require("src/game/box_state")
        Reader.onFrame = function(dt, ...)
            Later.onFrame(dt)
            BoxState.setOnScreen(Reader.boxOnScreen and Reader.boxOnScreen() or nil, dt)
            return readerTick(dt, ...)
        end
    end
    -- Reader.init, as main.lua runs it, and then no dialogue in progress nor chatbox scene.
    function F.init()
        -- (PrettyUI 1.3.0's guarded construction)
        PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end
        PrettyUI.NisPanel = require("tests/nis_stub")(PrettyUI.Window.new) -- (PrettyUI 1.4.0's panels)
        Reader.init(PrettyUI)
        Settings.onChanged = Reader.settingsChanged -- (as main.lua passes changes on: syncModules)
        package.loaded["src/game/capture"].inConversation = function() return false end
        package.loaded["src/game/chatbox"].sceneConversation = function() return nil end
        package.loaded["src/game/chatbox"].lastSceneConversation = function() return nil end
    end
    return F
end
