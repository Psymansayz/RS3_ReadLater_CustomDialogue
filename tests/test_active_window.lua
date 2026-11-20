-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local CompMT = {}
local methods = {
    SetPos = function(s, x, y) s.x, s.y = x, y end,
    SetSize = function(s, w, h, wa, ha)
        if not wa or wa == 0 then s.width = w end
        if not ha or ha == 0 then s.height = h end
    end,
    Subscribe = function() end, Destroy = function(s) s.destroyed = true end, SetHeight = function(s, h) s.height = h end, MoveToFront = function() end,
    MoveToBack = function(s) s.movedToBack = true end,
    IterateDynamicComponents = function() end,
}
-- xyGlobal: its place on screen, through its parents (a window's text area sits in its scroll area).
CompMT.__index = function(s, key)
    if key == "xyGlobal" then
        local origin = rawget(s, "parent") and rawget(s, "parent").xyGlobal or { x = 0, y = 0 }
        return { x = origin.x + s.x, y = origin.y + s.y }
    end
    return methods[key]
end
local function comp(parent)
    local c = setmetatable({ x = 0, y = 0, width = 100, height = 100, hidden = false, visibleGlobal = true,
        parent = parent, children = {} }, CompMT)
    if parent and parent.children then parent.children[#parent.children + 1] = c end
    return c
end
local names = setmetatable({}, { __index = function(_, k) return k end })
ui = { AlignMode = names, Hook = names, SelectionChangeEvent = names,
    Text = { new = comp }, Rectangle = { new = comp }, Sprite = { new = comp }, Layer = { new = comp } }
-- Fonts: an id per name; a font's line is its size + 4 high.
local fontSize, nextFont = {}, 1000
id = { Font = {}, Sprite = {} }
local function addFont(name, size) nextFont = nextFont + 1 id.Font[name] = nextFont fontSize[nextFont] = size end
for size = 10, 50 do addFont("NOTOSANS_" .. size, size) addFont("NOTOSANS_BOLD_" .. size, size) end
addFont("MUSEO_SANS_15PT_REGULAR", 15) -- (the fallback font, always in the game)
addFont("PALATINO_LINOTYPE_14PT_REGULAR", 14) addFont("PALATINO_LINOTYPE_18PT_REGULAR", 18)
config = { Font = { FromID = function(fontID)
    if fontSize[fontID] == nil then return nil end
    -- Text wraps at the width given: each character half the font size wide.
    return { baseline = 0, GetStringHeightAndLineCount = function(_, text, width)
            local lines = math.max(1, math.ceil(#text * fontSize[fontID] // 2 / math.max(1, width or 1000)))
            return (fontSize[fontID] + 4) * lines, lines
        end,
        GetStringWidth = function(_, text) return #text * fontSize[fontID] // 2 end }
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
    placeAll = function() placed = placed + 1 return true end,
    placeContinue = function(rect) continueRect = rect return false end,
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
    w.SetTitle = function(self, t) self.title = t end
    w.titleText = comp(w.root)
    w.root = comp(parent)
    w.root:SetPos(o.x, o.y)
    -- (kept within its smallest size, resizable and titled, as PrettyUI's windows are)
    w.minWidth, w.minHeight = o.minWidth or 0, o.minHeight or 0
    w.root.width, w.root.height = math.max(o.width, w.minWidth), math.max(o.height, w.minHeight)
    w.resize = { SetEnabled = function() end }
    local scrollRoot = comp(w.root)
    w.content = comp(scrollRoot)
    w.closeButton = comp(w.root)
    for _, part in ipairs({ "titleLeft", "titleCentreLeft", "titleCentre", "titleCentreRight", "titleRight",
        "background", "leftBorder", "rightBorder" }) do w[part] = comp(w.root) end
    -- (PrettyUI 1.4.0's title bar: its middle tiled; without a close button, the piece before the right end tiled
    -- too and the right end the left end mirrored)
    w.titleCentre.isTiling = true
    if o.hideCloseButton then w.titleCentreRight.isTiling, w.titleRight.isFlippedHorizontally = true, true end
    w.titleDrag = comp(parent)
    w.titleDrag:SetSize(o.width - 34, 32)
    w._scroll = { root = scrollRoot, viewport = comp(w.root), content = w.content, scrollY = 0, scrollHeight = 0, height = 100,
        Refresh = function() end, SetSize = function(self, ...) self.root:SetSize(...) end }
    w._scroll.root.width, w._scroll.root.height = o.width - 16, o.height - 16
    -- (as PrettyUI: its overlays laid out whenever it's shown, moved or resized)
    w.overlays = {}
    w._RegisterOverlay = function(self, component, _, layout) self.overlays[component] = layout end
    w._SyncOverlays = function(self) for _, layout in pairs(self.overlays) do layout() end end
    w.Show = function(self) self.root.hidden = false self:_SyncOverlays(false) end
    w.Hide = function(self) self.root.hidden = true end
    w.SetContentHeight = function() end
    w.SetScrollPosition = function() end
    w.SetSize = function(self, width, height)
        self.root.width, self.root.height = math.max(width, self.minWidth), math.max(height, self.minHeight)
        self:_SyncOverlays(false)
    end
    w.Destroy = function(self) self:_SyncOverlays(false) self.destroyed = true end -- (as PrettyUI: a drag stopped)
    windows[#windows + 1] = w
    return w
end
local PrettyUI = { Window = { new = window }, CheckboxButton = { getSize = function() return 200 end }, Tooltip = { attach = function() return { Destroy = function() end } end },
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
    SpriteButton = { new = function(parent, name, action, o) return { root = comp(parent), name = name } end } }

local Settings = require("src/data/settings")
Settings.load()
Settings.values.size, Settings.values.nameSize = 16, 16 -- (written when both defaulted to 16)
Settings.values.npcNameColours = false -- (written when this defaulted to off)
local History = require("src/data/history")
History.load("x")
local Reader = require("src/ui/reader")
-- (the Dialogue tab's title colour, from its locals)
local DialogueTab = require("src/ui/dialogue_tab")
local titleColourOf = require("tests/locals")(DialogueTab, "titleColour")
local conversationTitle = require("tests/locals")(DialogueTab, "conversationTitle")
local function titleColour(conversation) return titleColourOf(conversationTitle(conversation)) end
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
Reader.init(PrettyUI)
local box = nil
Reader.boxOnScreen = function() return box end
Reader.conversationInProgress = function() return true end
Reader.chatConversation = function() return nil end
Reader.lastChatConversation = function() return nil end

local function texts(w)
    local list = {}
    for _, c in ipairs(w.content.children) do
        if c.content ~= nil and not c.destroyed then list[#list + 1] = c.content end
    end
    return table.concat(list, " | ")
end
local function tick(seconds)
    for _ = 1, math.max(1, math.floor(seconds / 0.05)) do Reader.tick(0.05) end
end

-- Off: no window; the reader (closed here) has no box under it.
tick(0.2)
assert(#windows == 0 and covered == nil, "off: nothing")

Settings.set("dialogueMode", "window")
tick(0.2)
assert(#windows == 0, "on, but no box up: not shown")

History.addLine({ role = "npc", speaker = "Hans", text = "Hello there." }, true)
History.addLine({ role = "choice", speaker = "", text = "Are you sure?", options = { "Hi.", "Bye." } }, false)
box = 1184
tick(0.3)
local w = windows[1]
assert(w ~= nil and w.title == "Zezima", "titled with who is speaking (an options box: the player): " .. tostring(w.title))
assert(w.titleText.rgba == Settings.values.playerColour, "the player's name colour in the title")
assert(w.options.hideCloseButton == true, "no close button")
-- A generic prompt ("What would you like to say?") heads the options instead of the player's name (the
-- window's title here), not a line of the text; once an option is picked it isn't shown at all.
local DialogueTab = package.loaded["src/ui/dialogue_tab"]
local ask = { role = "choice", speaker = "", text = "What would you like to say?", options = { "Hi.", "Bye." } }
assert(DialogueTab.promptHeading(ask) == "What would you like to say?", "the prompt heads the options")
assert(DialogueTab.promptHeading({ role = "choice", speaker = "", text = "Are you sure?", options = { "Yes" } }) == nil,
    "a real question stays in the text")
ask.chosen = 1
assert(DialogueTab.promptHeading(ask) == nil, "an option picked: not shown")
-- With the dialogue picked in it, never shorter than the game's dialogue box laid under it needs.
assert(w.minHeight == 121, "room for the game's box: " .. tostring(w.minHeight))
-- Never narrower than a character of its text and the continue arrow at its widest (5 lines of text tall,
-- 0.4 across, and its 10 gap) beside the room for a scrollbar, inside its borders and padding (22 + 12 * 2
-- + 8 * 2 + 8 * 2 = 78), following the text size.
local sizeWas = Settings.values.size
local arrowRoom = w.minWidth - sizeWas - 78
assert(arrowRoom >= 18 and arrowRoom % 1 == 0, "room for the arrow too: " .. tostring(w.minWidth))
Settings.set("size", sizeWas + 10)
Reader.dialogueChanged()
tick(0.3)
assert(w.minWidth > sizeWas + 10 + 78 + arrowRoom, "follows the text size (the arrow with it): " .. tostring(w.minWidth))
Settings.set("size", sizeWas)
-- The continue arrow hidden: a character and a scrollbar.
Settings.set("hideContinueArrow", true)
Reader.dialogueChanged()
tick(0.3)
assert(w.minWidth == sizeWas + 78, "a character and a scrollbar wide: " .. tostring(w.minWidth))
Settings.set("hideContinueArrow", false)
Reader.dialogueChanged()
tick(0.3)
-- The title bar in three bands of copies of its pieces; PrettyUI's own hidden.
local bands = require("src/ui/reader_state").active.bands
assert(bands and bands.top and bands.middle and bands.bottom, "three bands")
assert(w.titleLeft.hidden == true and w.titleRight.hidden == true and w.titleCentre.hidden == true, "PrettyUI's pieces hidden")
local function barHeight() return bands.bottom.layer.y + 16 end
-- Edges a fixed thickness: the top band shows the artwork's top half, the bottom its bottom half,
-- both at the artwork's own height.
local function edgesFixed()
    return bands.top.layer.height == 16 and bands.bottom.layer.height == 16
        and bands.top.sprites[1].height == 32 and bands.top.sprites[1].y == 0
        and bands.bottom.sprites[1].height == 32 and bands.bottom.sprites[1].y == -16
end
assert(edgesFixed(), "edges at their own thickness")
-- No close button frame, as PrettyUI lays it out: the right end is the left end mirrored, a wider tiled piece
-- before it.
local right, centreRight = bands.top.sprites[5], bands.top.sprites[4]
assert(right.isFlippedHorizontally == true and right.width == 28 and right.x == -28, "the left end mirrored at the right")
assert(centreRight.x == -28 - 100 and centreRight.width == 100 and centreRight.isTiling, "the piece before it")
assert(w.titleDrag.width == w.root.width, "drags by the whole bar")
assert(w.root.hidden ~= true, "shown")
-- Under the window: inside its border at the sides and bottom (its scroll area's), from 4 below its top
-- (an options box's header strip under the title bar; from the very top its frame showed above the window).
local inside = w._scroll.root
assert(type(covered) == "table" and covered.x == inside.xyGlobal.x and covered.y == 564 and covered.width == inside.width
    and covered.y + covered.height == inside.xyGlobal.y + inside.height,
    "the game's box goes under the new window: " .. (type(covered) == "table" and (covered.x .. "," .. covered.y .. " " .. covered.width .. "x" .. covered.height) or tostring(covered)))
assert(covered.x == 308, "inside the left border")
local shown = texts(w)
assert(shown:find("1. Hi.", 1, true) and not shown:find("Hello there.", 1, true), "only the box on screen: " .. shown)
assert(placed > 0, "options picked in the new window")
History.addLine({ role = "npc", speaker = "Hans", text = "Good choice." }, false)
Reader.dialogueChanged()
tick(0.3)
shown = texts(w)
assert(shown:find("Good choice.", 1, true) and not shown:find("1. Hi.", 1, true), "the next box replaces it: " .. shown)
assert(#History.currentConversation().lines == 3, "the whole conversation still saved")
assert(w.title == "Hans", "the NPC's box: titled with them: " .. tostring(w.title))
-- The window's background in the game's dialogue box colour: PrettyUI's texture hidden, a plain
-- rectangle behind everything instead, under the title bar; the text in a colour of its own (black, as
-- the game's box has it), not the reader's.
-- (the backdrop and the picture in a layer of their own, moved behind everything; the picture made after the
-- backdrop, so drawn over it)
local backing, backdrop, picture
for _, c in ipairs(w.root.children) do if c.movedToBack then backing = c end end
assert(backing ~= nil and #backing.children == 2, "a backing layer with the backdrop and the picture")
backdrop, picture = backing.children[1], backing.children[2]
assert(backdrop.fill == true and picture.fill ~= true, "the backdrop first, the picture over it")
assert(backdrop ~= nil and w.background.hidden == true, "a backdrop instead of PrettyUI's background")
assert(backdrop.rgba == 0xCCBA9AFF, ("background colour: %08X"):format(tonumber(backdrop.rgba) or 0))
for _, c in ipairs(w.content.children) do
    if c.content == "Good choice." and not c.destroyed then
        assert(c.rgba == Settings.values.activeTextColour and c.rgba == 0x000000FF and c.rgba ~= Settings.values.textColour,
            ("text in its own colour, black: %08X"):format(c.rgba))
    end
end
-- Always fully opaque, whatever the interface transparency setting (it has to hide the game's box under it).
w.background.alpha = 0.5
tick(0.05)
assert(backdrop.rgba == 0xCCBA9AFF, ("opaque with the interface transparent: %08X"):format(backdrop.rgba))
w.background.alpha = 1
tick(0.05)
-- A different colour picked, even a see-through one: opaque (on the render the colour picker asks for).
local State = require("src/ui/reader_state")
Settings.set("activeBackground", 0x20304080)
State.requestRenderAll()
tick(0.3)
assert(backdrop.rgba == 0x203040FF, ("colour changed, opaque: %08X"):format(backdrop.rgba))
-- The game's background picture instead: its sprite stretched over the backdrop (in front of it, behind the
-- text), the backdrop in the picture's tone (for the text's shadow), whatever colour was picked.
assert(picture.hidden == true, "a picture, hidden while the colour is used")
id.Sprite.RS3_UI_DIALOGUE_BACKGROUND = 6963
Settings.set("gameBackground", true)
State.requestRenderAll()
tick(0.3)
assert(picture.hidden == false and picture.spriteID == 6963 and picture.isTiling == false, "the game's picture shown")
-- Nothing over it: the dialogue's panel in this window has no fill of its own (see-through, still taking clicks).
local panelFill
for _, c in ipairs(w.content.children) do if not c.destroyed and c.fill == true then panelFill = c end end
assert(panelFill ~= nil and panelFill.rgba & 0xFF == 0 and panelFill.clickthrough == false,
    ("the panel see-through, clickable: %08X"):format(panelFill and panelFill.rgba or 0))
assert(backdrop.hidden ~= true and backdrop.rgba == Settings.GAME_BACKGROUND_TONE,
    ("the backdrop kept behind it (the picture is see-through in places), in its tone: %08X"):format(backdrop.rgba))
Settings.set("gameBackground", false)
State.requestRenderAll()
tick(0.3)
assert(picture.hidden == true and backdrop.rgba == 0x203040FF, "the colour again")
Settings.set("activeBackground", 0xCCBA9AFF)
State.requestRenderAll()
tick(0.3)
assert(w.titleText.rgba == Settings.values.accentColour, "an NPC's name colour in the title")
Settings.set("npcNameColours", true)
Reader.dialogueChanged()
tick(0.3)
assert(w.titleText.rgba == State.npcColour("Hans") and w.titleText.rgba ~= Settings.values.accentColour,
    ("Hans's own colour in the title: %08X"):format(w.titleText.rgba))
-- A pair box's line: each name in its own colour, as in the reader, the words between in the title's colour.
History.addLine({ role = "npc", speaker = "Snotgut and Hans", text = "Both of us.",
    speakers = { { name = "Snotgut" }, { name = "Hans" } } }, false)
Reader.dialogueChanged()
tick(0.3)
assert(w.title == ("<col=%06x>Snotgut</col> and <col=%06x>Hans</col>"):format(State.npcColour("Snotgut") >> 8,
    State.npcColour("Hans") >> 8) and w.titleText.rgba == 0xF4E4B8FF, "each name coloured: " .. tostring(w.title))
Settings.set("npcNameColours", false)
Reader.dialogueChanged()
tick(0.3)
assert(w.title == "Snotgut and Hans" and w.titleText.rgba == Settings.values.accentColour, "one colour with it off")

-- The title is in the names' font: by default Cinzel (the game's dialogue box's), at the nearest size it has.
assert(Settings.values.nameFamily == 7 and w.titleText.font == Settings.nameFont().id and Settings.nameFont().size == 15,
    "the names' font in the title (Cinzel, 15 for 16): " .. tostring(w.titleText.font))
assert(Settings.font(false).id == id.Font.NOTOSANS_16, "the text's own font")
-- A font of its own for names.
Settings.set("nameFamily", 6)
Reader.dialogueChanged()
tick(0.3)
assert(Settings.nameFont().id == id.Font.PALATINO_LINOTYPE_14PT_REGULAR, "names in Palatino (nearest size)")
assert(Settings.font(false).id == id.Font.NOTOSANS_16, "text unchanged")
assert(w.titleText.font == id.Font.PALATINO_LINOTYPE_14PT_REGULAR, "title follows the names' font")
-- At 16 the name fits PrettyUI's 32-high bar: left as it is.
Settings.set("nameFamily", Settings.values.family) -- (the text's font)
Reader.dialogueChanged()
tick(0.3)
assert(barHeight() == 32 and bands.middle.layer.hidden == true and w._scroll.root.y == 32, "bar not grown at 16")
-- Bigger than the bar: the bar grows to fit (30 + 4 + 2, and 4 above and below = 44), in the names' font at 30.
Settings.set("nameSize", 30)
Reader.dialogueChanged()
tick(0.3)
assert(w.titleText.font == id.Font.NOTOSANS_BOLD_30, "the title at the names' size: " .. tostring(w.titleText.font))
assert(barHeight() == 44 and w.titleText.height == 40, "the bar grown: " .. tostring(barHeight()))
assert(edgesFixed(), "taller, the edges keep their thickness")
assert(bands.middle.layer.hidden == false and bands.middle.layer.y == 16 and bands.middle.layer.height == 12, "the middle fills the rest")
-- Its rows from the artwork's middle, stretched: 2 rows to 12 high is a 192-high copy, centred.
assert(bands.middle.sprites[1].height == 192 and bands.middle.sprites[1].y == -90, "the middle rows stretched: "
    .. bands.middle.sprites[1].height .. " at " .. bands.middle.sprites[1].y)
assert(w.titleText.maxLines == 0, "the title may wrap")
assert(bands.middle.sprites[3].isTiling == false and bands.top.sprites[3].isTiling == true, "the tiled piece stretched in the middle band only")
assert(w._scroll.root.y == 44 and w.background.y == 44 and w.leftBorder.y == 44, "everything below it moved down")
for _, c in ipairs(w.root.children) do
    if c.movedToBack then assert(c.y == 44 - 8, "the backdrop too, a little up behind the bar: " .. tostring(c.y)) end
end
assert(w.titleDrag.height == 44, "the whole bar drags it: " .. tostring(w.titleDrag.height))
-- PrettyUI puts its drag area back to 32 after a resize, then lays its overlays out: put right then.
w.titleDrag:SetSize(w.root.width - 34, 32)
w:_SyncOverlays(false)
assert(w.titleDrag.height == 44, "drag area kept")
-- A name too long for one line: more lines, a taller bar (520 - 48 = 472 wide; 15 per character at 30).
History.addLine({ role = "npc", speaker = "Grand Exchange Tutor of the Western Kingdoms", text = "Welcome." }, false)
Reader.dialogueChanged()
tick(0.3)
assert(w.title == "Grand Exchange Tutor of the Western Kingdoms", "long name")
assert(barHeight() == 78, "two lines: 34 * 2 + 2, and 8 = 78, got " .. tostring(barHeight()))
assert(edgesFixed() and bands.middle.layer.height == 78 - 32, "two lines: edges still their own thickness")
assert(w._scroll.root.y == 78, "text below the taller bar")
-- A name too long for the window as it is (with the game's box under it, the window can be as short as the
-- box needs, 121): cut short to what fits, ending in "...", the bar no taller than leaves room for the text.
local longName = "Grand Exchange Tutor of the Western Kingdoms and of All Their Many Allies"
History.addLine({ role = "npc", speaker = longName, text = "Welcome again." }, false)
w.root.height = 121 w:_SyncOverlays(false)
Reader.dialogueChanged()
tick(0.3)
assert(w.minHeight == 121, "no taller than the box needs: " .. tostring(w.minHeight))
assert(w.title ~= longName and w.title:sub(-3) == "..." and longName:find(w.title:sub(1, -4), 1, true) == 1,
    "cut short: " .. tostring(w.title))
assert(barHeight() <= 121 - 8 - 30, "leaves room for the text: " .. tostring(barHeight()))
-- A name with Latin-1 letters.
History.addLine({ role = "npc", speaker = longName .. " \xE9t\xE9", text = "Bienvenue." }, false)
Reader.dialogueChanged()
tick(0.3)
assert(w.title:sub(-3) == "..." and longName:find(w.title:sub(1, -4), 1, true) == 1, "cut short: " .. tostring(w.title))
History.addLine({ role = "npc", speaker = longName, text = "Welcome again." }, false)
Reader.dialogueChanged()
tick(0.3)
-- So narrow a line holds only a few characters: one line, the "..." left off when it doesn't fit.
local widthWas = w.root.width
Settings.set("hideContinueArrow", true) -- (no room kept for it: as narrow as 98)
w.root.width = 98 -- (98 - 48 = 50 across: 3 characters at 15 each) w:_SyncOverlays(false)
Reader.dialogueChanged()
tick(0.3)
assert(barHeight() == 44, "one line (44 at this name size): " .. tostring(barHeight()))
assert(#w.title <= 3 and longName:find(w.title, 1, true) == 1, "as many characters as fit, no '...': " .. tostring(w.title))
Settings.set("hideContinueArrow", false)
w.root.width = widthWas w:_SyncOverlays(false)
Reader.dialogueChanged()
tick(0.3)
-- Made taller: all of it.
w.root.height = 300 w:_SyncOverlays(false)
Reader.dialogueChanged()
tick(0.3)
assert(w.title == longName, "all of it with room: " .. tostring(w.title))
w.root.height = 200 w:_SyncOverlays(false)
History.addLine({ role = "npc", speaker = "Grand Exchange Tutor of the Western Kingdoms", text = "Welcome." }, false)
Reader.dialogueChanged()
tick(0.3)
-- Back to 16: back to 32.
Settings.set("nameSize", 16)
Reader.dialogueChanged()
tick(0.3)
assert(barHeight() == 32 and bands.middle.layer.hidden == true and w._scroll.root.y == 32, "back to PrettyUI's own height: " .. tostring(barHeight()))
for _, c in ipairs(w.content.children) do
    assert(c.destroyed or c.content ~= "Hans", "the name is in the title, not above the line")
end

-- The box closes between boxes for a moment: still shown; gone for longer: hidden.
box = nil
tick(0.1)
assert(w.root.hidden ~= true, "kept up between boxes")
tick(0.1)
assert(w.root.hidden == true and covered == nil, "hidden once no box is up")

-- Always shown: even with no box, and with no dialogue going it says so.
Settings.set("activeWindowAlways", true)
Reader.conversationInProgress = function() return false end
Reader.dialogueChanged()
tick(0.3)
assert(w.root.hidden ~= true, "always shown")
assert(texts(w):find("No dialogue right now.", 1, true), "empty: " .. texts(w))
assert(w.title == "Dialogue" and w.titleText.rgba == 0xF4E4B8FF, "nobody speaking: " .. tostring(w.title))
assert(#windows == 1, "the same window again")

-- A chatbox scene isn't shown in it.
Reader.conversationInProgress = function() return true end
-- (added as main.lua adds it: a panel of its own, never the current conversation)
local chat = History.addLine({ role = "npc", speaker = "Guard", text = "Move along." }, false, true)
Reader.chatConversation = function() return chat end
Reader.dialogueChanged()
tick(0.3)
assert(not texts(w):find("Move along.", 1, true), "no chatbox dialogue: " .. texts(w))

-- Off again: destroyed (not just hidden), and the box (if any) goes back to the reader.
Settings.set("dialogueMode", "reader")
box = 1184
tick(0.2)
assert(w.destroyed == true, "off: destroyed")
assert(covered == nil, "reader closed: nothing covered")
-- A collapsed conversation titled with the player's name is in the player's colour, not an NPC's.
local v = Settings.values
Settings.set("npcNameColours", true)
local mine = { lines = { { role = "player", speaker = "Zezima", text = "Hmm." } } }
assert(titleColour(mine) == v.playerColour, ("player's title: %08X"):format(titleColour(mine)))
Settings.set("npcNameColours", false)
assert(titleColour(mine) == v.playerColour, "player's title, NPC colours off")
local theirs = { title = "Hans", lines = { { role = "npc", speaker = "Hans", text = "Hi." } } }
assert(titleColour(theirs) == v.accentColour, "an NPC's title")
assert(titleColour({ lines = { { role = "narration", text = "x" } } }) == v.messageColour, "game message")
-- Made again (a full-screen dialogue up: in the layer behind it): a new window in the layer given now.
Settings.set("dialogueMode", "window")
Settings.set("activeWindowAlways", true)
tick(0.2)
local before = #windows
local behind = comp(nil)
behind.width, behind.height = 1920, 1080
package.loaded["src/ui/window_style"].parentLayer = function() return behind end
Reader.rebuild()
tick(0.05)
-- The old window kept on screen while the new one is made hidden and drawn; then swapped in one frame.
assert(#windows == before + 1 and not windows[before].destroyed and windows[#windows].root.hidden == true,
  "the old window kept until the new one is drawn")
for _ = 1, 10 do tick(0.05) end
assert(windows[before].destroyed and windows[#windows].parent == behind, "rebuilt in the layer behind the dialogue")
assert(windows[#windows].root.hidden ~= true, "and shown there")
package.loaded["src/ui/window_style"].parentLayer = function() return screen end
Reader.rebuild()
for _ = 1, 10 do tick(0.05) end
assert(windows[#windows].parent == screen, "and back on top after")
-- Made again in a smaller game window than where it was left: kept on the screen.
local rectWas = Settings.values.activeWindow
local small = comp(nil)
small.width, small.height = 800, 600
Settings.set("activeWindow", { x = 1500, y = 900, width = 400, height = 200 })
package.loaded["src/ui/window_style"].parentLayer = function() return small end
Reader.rebuild()
for _ = 1, 10 do tick(0.05) end
local fitted = windows[#windows].root
assert(fitted.x == 400 and fitted.y == 400, ("on the screen: %s,%s"):format(tostring(fitted.x), tostring(fitted.y)))
Settings.set("activeWindow", rectWas)
package.loaded["src/ui/window_style"].parentLayer = function() return screen end
Reader.rebuild()
for _ = 1, 10 do tick(0.05) end
w = windows[#windows]
-- A box to continue: the continue arrow centred top to bottom in the dialogue's panel there.
ui.Canvas = { new = function(parent)
    local c = comp(parent)
    c.isCanvas = true
    c.AddTriangle = function() end
    c.Clear = function() end
    return c
end }
Reader.chatConversation = function() return nil end
History.addLine({ role = "npc", speaker = "Hans", text = "Off you go." }, true)
CONTINUE_SHOWING = true
box = 1184
Reader.dialogueChanged()
tick(0.3)
local arrow, panelBack
for _, c in ipairs(w.content.children) do
    if not c.destroyed then
        if c.isCanvas then arrow = c elseif panelBack == nil and c.content == nil then panelBack = c end
    end
end
assert(arrow ~= nil and panelBack ~= nil, "the arrow and the panel")
local above, below = arrow.y - panelBack.y, panelBack.y + panelBack.height - (arrow.y + arrow.height)
assert(math.abs(above - below) <= 1, ("centred: %d above, %d below"):format(above, below))
-- No scrollbar: out in the room kept for one (10 in from the window's edge, past the panel's).
assert(arrow.x + arrow.width == panelBack.x + panelBack.width + 22 + 12 - 10,
    ("in the scrollbar's room: %d vs panel's right %d"):format(arrow.x + arrow.width, panelBack.x + panelBack.width))
-- Too tall for the window (a scrollbar shows): left of the scrollbar, 10 in from the panel's edge.
w._scroll.root.height = 20
Reader.dialogueChanged()
tick(0.3)
arrow, panelBack = nil, nil
for _, c in ipairs(w.content.children) do
    if not c.destroyed then
        if c.isCanvas then arrow = c elseif panelBack == nil and c.content == nil then panelBack = c end
    end
end
assert(arrow ~= nil and arrow.x + arrow.width == panelBack.x + panelBack.width - 10,
    ("left of the scrollbar: %d vs panel's right %d"):format(arrow and arrow.x + arrow.width or -1, panelBack.x + panelBack.width))
for _, c in ipairs(w.content.children) do
    if not c.destroyed and type(c.content) == "string" then
        assert(c.x + c.width <= arrow.x, "a line clear of the arrow: " .. c.content)
    end
end
-- The game's continue button under all of the window's inside, not just the panel (no dead space round it).
assert(type(continueRect) == "table" and type(covered) == "table" and continueRect.x == math.floor(covered.x)
    and continueRect.y == math.floor(covered.y) and continueRect.width == math.floor(covered.width)
    and continueRect.height == math.floor(covered.height), "the continue button under the whole window")
CONTINUE_SHOWING = false
Settings.set("activeWindowAlways", false)
Reader.destroy()
assert(w.destroyed, "destroyed at logout")
print("ok", chat ~= nil)
