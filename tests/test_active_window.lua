-- "Show the current dialogue in its own window": shown with a dialogue box (or always), takes the
-- game's box and the option picking from the reader, and shows only the dialogue in progress.
local CompMT = {}
local methods = {
    SetPos = function(s, x, y, parentX) s.x, s.y, s.parentX = x, y, parentX end, -- (x as given: from parentX across)
    SetSize = function(s, w, h, wa, ha)
        if not wa or wa == 0 then s.width = w end
        if not ha or ha == 0 then s.height = h end
    end,
    Subscribe = function() end, Destroy = function(s) s.destroyed = true end, SetHeight = function(s, h) s.height = h end, MoveToFront = function() end,
    MoveToBack = function(s) s.movedToBack = true end,
    IterateDynamicComponents = function() end,
    -- (models and their groups, for Native +'s heads)
    AddCamera = function() return 1 end, SwitchCamera = function() end, UpdateCamera = function() end,
    SetModel = function(s, modelType, modelID) s.modelType, s.modelID = modelType, modelID end,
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
    Text = { new = comp }, Rectangle = { new = comp }, Sprite = { new = comp }, Layer = { new = comp },
    ModelGroup = { new = comp }, Model = { new = comp }, ModelType = { NPC_HEAD = 1, PLAYER_HEAD = 2 },
    ModelCameraTransition = names,
    ModelCameraInfo = { new = function()
        return { SetFOV = function() end, SetLookAt = function() end, SetPosition = function() end,
            SetClipPlanes = function() end }
    end } }
Vector3 = { new = function(x, y, z) return { x = x, y = y, z = z } end }
Vector4 = Vector4 or { new = function(x, y, z, w) return { x = x, y = y, z = z, w = w } end }
-- Fonts: an id per name; a font's line is its size + 4 high.
local fontSize, nextFont = {}, 1000
id = { Font = setmetatable({}, { __index = function() return -1 end }), Interface = {}, VarPlayer = {}, Sprite = { BUTTON_ARROW_DIALOGUE_NEXT = 14966 } }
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
    continueShowing = function() return CONTINUE_SHOWING == true end,
    continuePressed = function() return CONTINUE_PRESSED == true end, -- (the game's own continue button pressed)
    enabled = true,
    isOpenAndEnabled = function() return true end, isLive = function() return true end,
    liveInterface = function() return nil end, -- (no game options box: Quest Helper highlights faked where tested)
    optionsOpen = function() return false end,
    placeAll = function() placed = placed + 1 return true end,
    placeContinue = function(rect) continueRect = rect return false end,
    cover = function(bounds) covered = bounds end,
    covering = function() return covered ~= nil end,
    clear = function() end,
}
local screen = comp(nil)
screen.width, screen.height = 1920, 1080
package.loaded["src/ui/window_style"] = require("tests/window_style_mock")({ hoverSprite = function() end,
    onTopLayer = function() return false end, attachPanel = function() end, -- (NIS panels)
    parentLayer = function() return screen end,
    bringToFront = function() end, attach = function() end, detach = function() end, destroy = function(window) window:Destroy() end,
    show = function(w) w:Show() end, hide = function(w) w.root.hidden = true end, refresh = function() end,
    setGhost = function() end,
    setCloseHidden = function(window, on) window.closeHidden = on end,
    setClickThrough = function(w, on) w.clickThroughOn = on end,
    TITLE_BAR = 32, BORDER = 8, CORNER = 16, TITLE_LEFT = 28, TITLE_INNER = 64, TITLE_RIGHT = 64, TITLE_CLOSED_INNER = 100,
    MIN_WIDTH = 32, MIN_HEIGHT = 70, MIN_CONTENT = 30, HIDE_DELAY = 0.15, setOpaque = function(w, on) w.opaqueOn = on end, addMoveGrip = function() end,
})

local windows = {}
local function window(parent, o)
    local w = { parent = parent, title = o.title, options = o }
    w.SetTitle = function(self, t) self.title = t end
    w.titleText = comp(w.root)
    w.titleText.rgba = 0xF4E4B8FF -- (PrettyUI's title colour)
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
    w._scroll = setmetatable({ root = scrollRoot, viewport = comp(w.root), content = w.content, scrollY = 0,
        scrollHeight = 0, height = 100, Refresh = function() end, SetSize = function(self, ...) self.root:SetSize(...) end },
        { __index = function(self, key) if key == "contentWidth" then return self.content.width end end })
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

-- The game modules the reader reads (the dialogue in progress, the chatbox scene), as stand-ins.
package.loaded["src/game/capture"] = { inConversation = function() return false end,
    conversationGoing = function() return false end }
package.loaded["src/game/chatbox"] = { hasAccess = false, conversation = function() end,
    lastConversation = function() end }
package.loaded["src/ui/chat_heads"] = { rebuild = function() end } -- (made again with the settings restored)
package.loaded["src/game/documents"] = { scanning = function() return false end } -- (the Books tab's scan, off)
local Settings = require("src/data/settings")
Settings.load("x")
Settings.values.gameBackground = false -- (the colour behind the dialogue, as these checks start from)
Settings.values.size, Settings.values.nameSize = 16, 16 -- (written when both defaulted to 16)
Settings.values.npcNameColours = false -- (written when this defaulted to off)
Settings.values.optionButtons = false -- (plain options, as these checks were written for)
local History = require("src/data/history")
History.load("x")
local Reader = require("src/ui/reader")
do -- a frame as main.lua's Draw runs it: what was put off (Later) first
    local Later, readerTick = require("src/later"), Reader.tick
    -- (and the box on screen, as main.lua keeps it: BoxState, from the test's Reader.boxOnScreen)
    local BoxState = require("src/game/box_state")
    Reader.tick = function(dt, ...)
        Later.tick(dt)
        BoxState.setOnScreen(Reader.boxOnScreen and Reader.boxOnScreen() or nil, dt)
        return readerTick(dt, ...)
    end
end
-- (the Dialogue tab's title colour, from its locals)
local DialogueTab = require("src/ui/dialogue_tab")
local titleColourOf = require("tests/locals")(DialogueTab, "titleColour")
local conversationTitle = require("tests/locals")(DialogueTab, "conversationTitle")
local function titleColour(conversation) return titleColourOf(conversationTitle(conversation)) end
PrettyUI.NewComponent = function(kind, parent) return kind.new(parent) end -- (PrettyUI 1.3.0's guarded construction)
Reader.init(PrettyUI)
require("src/data/settings").onChanged = Reader.settingsChanged -- (as main.lua passes changes on: syncModules)
local box = nil
Reader.boxOnScreen = function() return box end
require("src/game/capture").inConversation = function() return true end
require("src/game/chatbox").conversation = function() return nil end
require("src/game/chatbox").lastConversation = function() return nil end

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
-- An options box: titled with its question (as the game's is), not the player's name; the question not repeated in
-- the text, only the options there.
assert(w ~= nil and w.title == "Are you sure?", "titled with the question: " .. tostring(w.title))
assert(w.titleText.rgba == Settings.values.messageColour, "in the game message and narration colour")
assert(not texts(w):find("Are you sure?", 1, true) and texts(w):find("Hi.", 1, true), "only the options: " .. texts(w))
assert(w.options.hideCloseButton == true, "no close button")
-- A generic prompt ("What would you like to say?") heads the options instead of the player's name (the
-- window's title here), not a line of the text; once an option is picked it isn't shown at all.
local DialogueTab = package.loaded["src/ui/dialogue_tab"]
local ask = { role = "choice", speaker = "", text = "What would you like to say?", options = { "Hi.", "Bye." } }
local promptHeading = require("tests/locals")(DialogueTab, "promptHeading")
assert(promptHeading(ask) == "What would you like to say?", "the prompt heads the options")
assert(promptHeading({ role = "choice", speaker = "", text = "Are you sure?", options = { "Yes" } }) == nil,
    "a real question stays in the text")
ask.chosen = 1
assert(promptHeading(ask) == nil, "an option picked: not shown")
-- With the dialogue picked in it, never shorter than the game's dialogue box laid under it needs.
assert(w.minHeight == 121, "room for the game's box: " .. tostring(w.minHeight))
-- Never narrower than a character of its text beside the room for a scrollbar, inside its borders and padding
-- (22 + 12 * 2 + 8 * 2 + 8 * 2 = 78), following the text size. The continue arrow takes no room: it's behind the
-- text.
local sizeWas = Settings.values.size
assert(w.minWidth == sizeWas + 78, "a character and a scrollbar wide: " .. tostring(w.minWidth))
Settings.set("size", sizeWas + 10)
Reader.dialogueChanged()
tick(0.3)
assert(w.minWidth == sizeWas + 10 + 78, "follows the text size: " .. tostring(w.minWidth))
Settings.set("size", sizeWas)
Reader.dialogueChanged()
tick(0.3)
-- The title bar in three bands of copies of its pieces; PrettyUI's own hidden.
local bands = require("src/ui/reader_state").active.titleBands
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
State.restyle("dialogue", "books", "active")
tick(0.3)
assert(backdrop.rgba == 0x203040FF, ("colour changed, opaque: %08X"):format(backdrop.rgba))
-- The game's background picture instead: its sprite stretched over the backdrop (in front of it, behind the
-- text), the backdrop in the picture's tone (for the text's shadow), whatever colour was picked.
assert(picture.hidden == true, "a picture, hidden while the colour is used")
id.Sprite.RS3_UI_DIALOGUE_BACKGROUND = 6963
Settings.set("gameBackground", true)
State.restyle("dialogue", "books", "active")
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
State.restyle("dialogue", "books", "active")
tick(0.3)
assert(picture.hidden == true and backdrop.rgba == 0x203040FF, "the colour again")
Settings.set("activeBackground", 0xCCBA9AFF)
State.restyle("dialogue", "books", "active")
tick(0.3)
assert(w.titleText.rgba == Settings.values.accentColour, "an NPC's name colour in the title")
Settings.set("npcNameColours", true)
Reader.dialogueChanged()
tick(0.3)
assert(w.titleText.rgba == require("src/ui/name_colours").npcColour("Hans") and w.titleText.rgba ~= Settings.values.accentColour,
    ("Hans's own colour in the title: %08X"):format(w.titleText.rgba))
-- A pair box's line: each name in its own colour, as in the reader, the words between in the title's colour.
History.addLine({ role = "npc", speaker = "Snotgut and Hans", text = "Both of us.",
    speakers = { { name = "Snotgut" }, { name = "Hans" } } }, false)
Reader.dialogueChanged()
tick(0.3)
assert(w.title == ("<col=%06x>Snotgut</col> and <col=%06x>Hans</col>"):format(require("src/ui/name_colours").npcColour("Snotgut") >> 8,
    require("src/ui/name_colours").npcColour("Hans") >> 8) and w.titleText.rgba == 0xF4E4B8FF, "each name coloured: " .. tostring(w.title))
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
assert(w.titleText.maxLines == 2, "the title may wrap onto a second line")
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
-- A name longer than two lines: the title given whole, the text component cutting it at two lines (maxLines), the
-- bar two lines high. With the game's box under it the window can be as short as the box needs (121), and two lines
-- still leave room for the text there.
local longName = "Grand Exchange Tutor of the Western Kingdoms and of All Their Many Allies"
History.addLine({ role = "npc", speaker = longName, text = "Welcome again." }, false)
w.root.height = 121 w:_SyncOverlays(false)
Reader.dialogueChanged()
tick(0.3)
assert(w.minHeight == 121, "no taller than the box needs: " .. tostring(w.minHeight))
assert(w.title == longName and w.titleText.maxLines == 2, "cut at two lines: " .. tostring(w.titleText.maxLines))
assert(barHeight() == 78 and barHeight() <= 121 - 8 - 30, "leaves room for the text: " .. tostring(barHeight()))
-- A bigger name size, where two lines would leave no room for the text: one line.
Settings.set("nameSize", 40)
Reader.dialogueChanged()
tick(0.3)
assert(w.titleText.maxLines == 1 and barHeight() == 54, "one line (44 + 2, and 8): " .. tostring(barHeight()))
Settings.set("nameSize", 30)
Reader.dialogueChanged()
tick(0.3)
-- Made taller: still no more than two lines of it.
w.root.height = 300 w:_SyncOverlays(false)
Reader.dialogueChanged()
tick(0.3)
assert(w.titleText.maxLines == 2 and barHeight() == 78, "two lines at most: " .. tostring(barHeight()))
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
require("src/game/capture").inConversation = function() return false end
Reader.dialogueChanged()
tick(0.3)
assert(w.root.hidden ~= true, "always shown")
assert(texts(w):find("No dialogue right now.", 1, true), "empty: " .. texts(w))
assert(w.title == "Dialogue" and w.titleText.rgba == 0xF4E4B8FF, "nobody speaking: " .. tostring(w.title))
assert(#windows == 1, "the same window again")

-- A chatbox scene isn't shown in it.
require("src/game/capture").inConversation = function() return true end
-- (added as main.lua adds it: a panel of its own, never the current conversation)
local chat = History.addLine({ role = "npc", speaker = "Guard", text = "Move along." }, false, true)
require("src/game/chatbox").conversation = function() return chat end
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
-- (made again in the same layer and place: kept, as the separate panels are)
windows[before]:_SyncOverlays(false) -- (its place saved, as PrettyUI lays it out once shown)
Reader.rebuild()
for _ = 1, 10 do tick(0.05) end
assert(#windows == before and not windows[before].destroyed and windows[before].root.hidden ~= true,
    "the same layer: the window kept")
local behind = comp(nil)
behind.width, behind.height = 1920, 1080
package.loaded["src/ui/window_style"].parentLayer = function() return behind end
package.loaded["src/ui/window_style"].onTopLayer = function(key) return key == "active" end -- (a layer change)
Reader.rebuild()
tick(0.05)
-- The old window kept on screen while the new one is made hidden and drawn; then swapped in one frame.
assert(#windows == before + 1 and not windows[before].destroyed and windows[#windows].root.hidden == true,
  "the old window kept until the new one is drawn")
for _ = 1, 10 do tick(0.05) end
assert(windows[before].destroyed and windows[#windows].parent == behind, "rebuilt in the layer behind the dialogue")
assert(windows[#windows].root.hidden ~= true, "and shown there")
package.loaded["src/ui/window_style"].parentLayer = function() return screen end
package.loaded["src/ui/window_style"].onTopLayer = function() return false end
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
-- (a titled window may sit 2 past the right and bottom edges: WindowStyle.TITLED_EDGES)
assert(fitted.x == 402 and fitted.y == 402, ("on the screen: %s,%s"):format(tostring(fitted.x), tostring(fitted.y)))
Settings.set("activeWindow", rectWas)
package.loaded["src/ui/window_style"].parentLayer = function() return screen end
Reader.rebuild()
for _ = 1, 10 do tick(0.05) end
w = windows[#windows]
-- A box to continue: the continue arrow (the game's sprite) centred top to bottom in the dialogue's panel there.
require("src/game/chatbox").conversation = function() return nil end
History.addLine({ role = "npc", speaker = "Hans", text = "Off you go." }, true)
CONTINUE_SHOWING = true
box = 1184
Reader.dialogueChanged()
tick(0.3)
local arrow, panelBack
for _, c in ipairs(w.content.children) do
    if not c.destroyed then
        if c.spriteID == 14966 then arrow = c elseif panelBack == nil and c.content == nil then panelBack = c end
    end
end
assert(arrow ~= nil and panelBack ~= nil, "the arrow and the panel")
local above, below = arrow.y - panelBack.y, panelBack.y + panelBack.height - (arrow.y + arrow.height)
assert(math.abs(above - below) <= 1, ("centred: %d above, %d below"):format(above, below))
-- No scrollbar: out in the room kept for one (10 in from the window's edge, past the panel's).
-- (anchored to the content's right, so it keeps to it as the window is resized)
local function across(c) return c.x + (c.parentX and math.floor(c.parent.width * c.parentX) or 0) end
assert(arrow.parentX == 1.0 and across(arrow) + arrow.width == panelBack.x + panelBack.width + 22 + 12 - 10,
    ("in the scrollbar's room: %d vs panel's right %d"):format(across(arrow) + arrow.width, panelBack.x + panelBack.width))
-- Too tall for the window (a scrollbar shows): left of the scrollbar, 10 in from the panel's edge.
w._scroll.root.height = 20
Reader.dialogueChanged()
tick(0.3)
arrow, panelBack = nil, nil
for _, c in ipairs(w.content.children) do
    if not c.destroyed then
        if c.spriteID == 14966 then arrow = c elseif panelBack == nil and c.content == nil then panelBack = c end
    end
end
assert(arrow ~= nil and across(arrow) + arrow.width == panelBack.x + panelBack.width - 10,
    ("left of the scrollbar: %d vs panel's right %d"):format(arrow and across(arrow) + arrow.width or -1, panelBack.x + panelBack.width))
for _, c in ipairs(w.content.children) do -- (the text across the whole panel, behind the arrow)
    if not c.destroyed and type(c.content) == "string" then
        assert(c.x + c.width == panelBack.x + panelBack.width - 8, "a line across the panel: " .. c.content)
    end
end
-- The game's continue button under all of the window's inside, not just the panel (no dead space round it).
assert(type(continueRect) == "table" and type(covered) == "table" and continueRect.x == math.floor(covered.x)
    and continueRect.y == math.floor(covered.y) and continueRect.width == math.floor(covered.width)
    and continueRect.height == math.floor(covered.height), "the continue button under the whole window")
CONTINUE_SHOWING = false
-- Native +: the same window, the speakers' heads in it in head rings (the NPC's on the left, the player's on the
-- right), the text between them; each ring as tall as the box under its title bar, at most a quarter of its width.
-- The ring is the plugin's own two images (Plugin.resources), loaded on first use.
local function image(name)
    local resource = { name = name }
    function resource:Load() self.loaded = true end
    return resource
end
Plugin = Plugin or {}
Plugin.resources = { head_ring = image("ring") }
id.Sprite.RS3_BTN_GAME_DIALOGUE_CONTINUE_0 = 18635
id.Sprite.RS3_BTN_GAME_DIALOGUE_CONTINUE_1 = 18636
id.Sprite.RS3_BTN_GAME_DIALOGUE_CONTINUE_2 = 18637
local function rings()
    local found = {}
    for _, c in ipairs(w.root.children) do
        local back = c.children and c.children[1]
        if back ~= nil and back.sprite == Plugin.resources.head_ring and not c.hidden then
            found[#found + 1] = c
        end
    end
    return found
end
Settings.set("dialogueMode", "nativePlus")
-- (the reader never opened here, so the windows are made again for the new mode)
for _ = 1, 10 do tick(0.05) end
w = windows[#windows]
local page = w._scroll.root
assert(#rings() == 0 and page.x == 8, "no heads yet: no rings, the text the whole width")
local npcHead = { modelType = 1, modelID = 77, animationID = 9742, orthographic = false, viewDistance = 2150 }
local playerHead = { modelType = 2, modelID = -1, animationID = 37902, orthographic = true, viewDistance = 2150 }
Reader.headsChanged({ npc = { npcHead } })
tick(0.3)
local shown = rings()
assert(#shown == 1, "the NPC's ring: " .. #shown)
local npcRing = shown[1]
-- (in drawing order: the ring, then the head over it)
local back, slot = npcRing.children[1], npcRing.children[2]
assert(#npcRing.children == 2 and Plugin.resources.head_ring.loaded, "the ring's own image, loaded; the head over it")
assert(back.height == back.width, "square")
-- The head bigger than its ring: it fills a box rising from the ring's foot, a quarter as big again, centred across
-- it; but it's cut off only at the window's top and the box's foot (here the ring, held to a quarter of the width, is
-- smaller than the box): its box goes from the one to the other, the head lifted to stay where it was.
local headSize = math.floor(back.height * 1.25)
local areaBottom = State.active.titleHeight + w.root.height - State.active.titleHeight - 8
local headTop = back.y + back.height - headSize
-- (kept to even sizes: at odd ones a dotted line showed along its top and right edges)
assert(slot.y == 0 and slot.width == headSize - headSize % 2 and slot.width % 2 == 0 and slot.height % 2 == 0
    and areaBottom - (slot.y + slot.height) <= 1 and slot.x + slot.width / 2 >= back.x + back.width / 2 - 2,
    ("the head's box from the window's top to the box's foot: at %d,%d %dx%d"):format(slot.x, slot.y, slot.width,
        slot.height))
local npcSlot = State.active.native.sides.npc.head
assert(npcSlot.lift == ((areaBottom - (back.y + back.height)) - headTop) / 2, "the head lifted to stay where it was")
-- As big as the box allows (from just under its top to its foot), at most a quarter of its width; here the width
-- limits it, so it fits under the title bar, centred there, and the title stays where it is.
local header = State.active.titleHeight
local under = w.root.height - header - 8
local size = math.floor(math.min(header + under - 12, (w.root.width - 16) * 0.25))
assert(size <= under and back.height == size and back.y == header + math.floor((under - size) / 2),
    ("centred under the title bar: at %d, %d high (%d under it)"):format(back.y, back.height, under))
assert(w.titleText.x == 12, "the title where it is")
local model = slot.children[1]
assert(model.modelType == 1 and model.modelID == 77 and model.animID == 9742, "the NPC's head in it, animated")
-- The text centred, as the game's box has it.
local centredText = false
for _, c in ipairs(w.content.children) do
    if not c.destroyed and type(c.content) == "string" and c.content ~= "" then
        assert(c.alignHorizontal == "CENTRE", "centred: " .. c.content)
        centredText = true
    end
end
assert(centredText, "some text shown")
-- ... and down the box (in a box tall enough for it): the space above the text as the space below it.
local function textSpan()
    local top, bottom
    for _, c in ipairs(w.content.children) do
        if not c.destroyed and type(c.content) == "string" and c.content ~= "" then
            top = math.min(top or c.y, c.y)
            bottom = math.max(bottom or 0, c.y + c.height)
        end
    end
    return top, bottom
end
local shortHeight = w.root.height
w:SetSize(w.root.width, 700)
w._scroll.root.height = 700 - State.active.titleHeight - 8 -- (the test components don't size it from the window)
State.restyle("dialogue", "books", "active")
tick(0.3)
local textTop, textBottom = textSpan()
local view = State.viewArea(State.active.flow.page).height
assert(textTop > 40 and math.abs(textTop - (view - textBottom)) <= 13,
    ("centred down the box: %d above, %d below"):format(textTop, view - textBottom))
w:SetSize(w.root.width, shortHeight)
w._scroll.root.height = shortHeight - State.active.titleHeight - 8
State.restyle("dialogue", "books", "active")
tick(0.3)
local ringRight = back.x + back.width
-- (the page's width is set from its parent's, which the test components don't work out: the room the rings take)
local room = State.active.contentInsets
assert(page.x > ringRight and room.left == page.x - 8 and room.right == 0,
    ("the text right of it: page at %d, ring to %d"):format(page.x, ringRight))
local inside = w.root.width - 16
assert(back.width <= inside * 0.25 + 1, "at most a quarter of the width")
-- A new head: laid out at once (its camera placed once), and the text not drawn again while the rings take the same
-- room; then a new ring size: placed once more.
local cameraPlacements = 0
local updateCamera = methods.UpdateCamera
methods.UpdateCamera = function() cameraPlacements = cameraPlacements + 1 end
Reader.headsChanged({ npc = { { modelType = 1, modelID = 78, animationID = 9742,
    orthographic = false, viewDistance = 1800 } } })
assert(cameraPlacements == 1, "the new head's camera placed once: " .. cameraPlacements)
assert(not State.pending.active, "the same room: no render")
w:SetSize(w.root.width + 40, w.root.height)
tick(0.3)
assert(cameraPlacements == 2, "placed once for the new size: " .. cameraPlacements)
methods.UpdateCamera = updateCamera
Reader.headsChanged({ npc = { npcHead } })
w:SetSize(w.root.width - 40, w.root.height)
tick(0.3)
-- A wide box: the ring as tall as the box allows, reaching up over the title bar from the foot (as the game's
-- does); the title stays where it is.
local narrowWidth = w.root.width
w:SetSize(1200, w.root.height)
tick(0.3)
header, under = State.active.titleHeight, w.root.height - State.active.titleHeight - 8
size = header + under - 12
assert(back.height == size and back.y == 12 and back.y < header,
    ("up over the title bar, the game's room above it: at %d, %d high"):format(back.y, back.height))
assert(w.titleText.x == 12, "the title left where it is (the ring drawn over the title bar)")
w:SetSize(narrowWidth, w.root.height)
tick(0.3)
assert(w.titleText.x == 12, "narrow again: the title where it is")
-- The player too (a box of two): their ring on the right; the text between.
Reader.headsChanged({ npc = { npcHead }, player = { playerHead } })
tick(0.3)
shown = rings()
assert(#shown == 2, "both rings")
local playerRing = shown[1] == npcRing and shown[2] or shown[1]
local pBack = playerRing.children[1]
assert(pBack.x + pBack.width < w.root.width - 8 and pBack.x > back.x, "on the right, inside the border")
room = State.active.contentInsets
assert(w.root.width - 8 - room.right < pBack.x + 4, "the text left of the player's ring")
assert(playerRing.children[2].children[1].modelType == 2, "the player's head")
-- The player's head drawn smaller than the panels' camera frames it, and further right in its ring (the NPC's not).
local playerSlot = playerRing.children[2]
local sides = State.active.native.sides
assert(math.abs(sides.player.head.scale - 1 / 1.35) < 1e-9 and sides.npc.head.scale == 1, "the player's head smaller")
-- ... and turned as far as the NPC's (mirrored): the NPC camera's yaw, not the player camera's.
local HeadView = require("src/ui/head_view")
assert(sides.player.head.yaw == HeadView.CAMERAS.npc.yaw and sides.npc.head.yaw == nil, "turned as the NPC's")
local pRingCentre, pSlotCentre = pBack.x + pBack.width / 2, playerSlot.x + playerSlot.width / 2
-- (by 12% of the ring, even against the window's edge: the head's layer cuts it off there)
assert(math.abs(pSlotCentre - (pRingCentre + math.floor(pBack.width * 0.12))) <= 1,
    ("further right: head box centre %.1f, ring centre %.1f"):format(pSlotCentre, pRingCentre))
-- A box to continue: the game's continue button at its own size, centred at the box's foot, with the game's button
-- laid under just it (no continue arrow), the game's box reaching under ours.
CONTINUE_SHOWING = true
Reader.dialogueChanged()
tick(0.3)
local continueSprite
for _, c in ipairs(w.root.children) do
    local sprite = c.children and c.children[1]
    if sprite ~= nil and sprite.spriteID == 18635 and not c.hidden then continueSprite = sprite end
end
assert(continueSprite ~= nil and continueSprite.width == 80 and continueSprite.height == 19, "the game's continue button")
assert(continueSprite.y == w.root.height - 8 - 2 - 19, "at the foot: " .. continueSprite.y)
assert(continueSprite.x == 8 + math.floor((w.root.width - 16 - 80) / 2), "centred: " .. continueSprite.x)
assert(type(continueRect) == "table" and continueRect.width == 80 and continueRect.height == 19
    and continueRect.x == continueSprite.xyGlobal.x and continueRect.y == continueSprite.xyGlobal.y,
    "the game's continue button laid under it only")
assert(covered.y + covered.height >= continueSprite.xyGlobal.y + continueSprite.height,
    "the game's box reaches under our continue button")
for _, c in ipairs(w.content.children) do assert(not (c.spriteID == 14966 and not c.destroyed), "no continue arrow") end
-- The mouse over the game's continue button laid under it: lit as the game's is, and back off.
local OptionButtons = require("src/game/option_buttons")
OptionButtons.onHover("continue", true)
assert(continueSprite.spriteID == 18636, "lit with the mouse over it")
OptionButtons.onPress("continue", true)
assert(continueSprite.spriteID == 18637, "pressed")
OptionButtons.onPress("continue", false)
assert(continueSprite.spriteID == 18636, "let go: lit (the mouse still on it)")
OptionButtons.onHover("continue", false)
assert(continueSprite.spriteID == 18635, "back off")
-- Continued with the keyboard: pressed while the game shows its own button pressed, then back.
CONTINUE_PRESSED = true
tick(0.02)
assert(continueSprite.spriteID == 18637, "pressed with the key")
CONTINUE_PRESSED = false
tick(0.02)
assert(continueSprite.spriteID == 18635, "the key let go")
CONTINUE_SHOWING = false
Reader.dialogueChanged()
tick(0.3)
assert(continueSprite.parent.hidden == true, "hidden with no box to continue")
-- A message box (no heads): the rings hidden, the text the whole width again.
Reader.headsChanged({})
tick(0.3)
assert(#rings() == 0 and page.x == 8 and State.active.contentInsets.right == 0, "no rings, the whole width")
-- An options box: each option on the game's option button (its three pieces, end pieces the game's 35 across), all
-- as wide (the game's 253 at least), centred, the text centred on it; the game's button laid under the whole of it;
-- lit with the mouse over it. A button taller than the game's 20 (text on more lines) is drawn banded: its top and
-- bottom edges at the artwork's size, only its middle rows stretched.
for index = 0, 8 do id.Sprite["AIF_NPC_CHAT_SELECTBTN_1_" .. index] = 9059 + index end
Settings.values.optionButtons = true
History.addLine({ role = "choice", speaker = "", text = "Select an Option", options = { "Yes.",
    string.rep("No, thank you, I would rather not do that today. ", 6) } }, false)
Reader.dialogueChanged()
tick(0.3)
local live = State.active.flow.liveOptions
assert(live ~= nil and live.buttons ~= nil and #live.buttons == 2 and #live.areas == 2, "on the game's buttons")
local first, second = live.buttons[1], live.buttons[2]
local firstRow, secondRow = live.areas[1], live.areas[2]
local pieces = first.top.sprites
assert(pieces[1].spriteID == 9059 and pieces[2].spriteID == 9060 and pieces[3].spriteID == 9061, "the game's pieces")
assert(first.pieces[1].width == 35 and first.pieces[3].width == 35, "end pieces the game's width")
assert(firstRow.width == secondRow.width and firstRow.width >= 253, "as wide as each other, 253 at least")
assert(secondRow.y >= firstRow.y + firstRow.height + 7, "the game's gap between them")
local optionPage = State.active.flow:Width()
assert(math.abs((firstRow.x - 12) - (optionPage - firstRow.width) / 2) <= 1, "centred across the box")
assert(live.labels[1].alignHorizontal == "CENTRE" and live.labels[1].y >= firstRow.y
    and live.labels[1].y + live.labels[1].height <= firstRow.y + firstRow.height, "the text centred on its button")
-- Two or more lines: taller, its edges kept, the middle stretched.
assert(secondRow.height > 20 and second.middle.layer.hidden == false and second.top.layer.height == 10
    and second.bottom.layer.height == 10 and second.bottom.layer.y == secondRow.height - 10
    and second.middle.layer.height == secondRow.height - 20,
    ("a taller button banded: %d high, middle %d"):format(secondRow.height, second.middle.layer.height))
assert(live.labels[2].height + 6 <= secondRow.height, "its lines fit")
-- Each number at its button's left end (centred 25 in, as the game's), centred down the button (whatever lines its
-- text takes); the text without it.
local numbers = {}
for _, c in ipairs(State.active.flow.components) do
    if c.content == "1." or c.content == "2." then numbers[c.content] = c end
end
assert(numbers["1."] ~= nil and numbers["2."] ~= nil and live.labels[1].content == "Yes.", "the number on its own")
for _, pair in ipairs({ { numbers["1."], firstRow }, { numbers["2."], secondRow } }) do
    local number, row = pair[1], pair[2]
    -- (centred 25 in, or starting 16 in if it's wider: a bigger font's number clear of the end piece's edge)
    local wanted = math.max(row.x + 16, row.x + 25 - math.floor(number.width / 2))
    assert(number.x == wanted and number.x >= row.x + 16, ("the number placed: at %d, wanted %d"):format(number.x, wanted))
    assert(math.abs(number.y + number.height / 2 - (row.y + row.height / 2)) <= 1,
        ("centred down the button: %d in a %d-high button at %d"):format(number.y, row.height, row.y))
end
assert(live.labels[2].x >= numbers["2."].x + numbers["2."].width, "the text clear of the number")
-- Pressed (the game's button laid under it says so): the game's pressed pieces; let go: lit again (the mouse still on it).
OptionButtons.onHover(1, true)
OptionButtons.onPress(1, true)
assert(first.top.sprites[1].spriteID == 9065 and first.middle.sprites[2].spriteID == 9066
    and first.bottom.sprites[3].spriteID == 9067, "pressed")
OptionButtons.onPress(1, false)
assert(first.top.sprites[1].spriteID == 9062, "let go: lit")
OptionButtons.onHover(1, false)
assert(first.top.sprites[1].spriteID == 9059, "the mouse off it")
OptionButtons.onHover(2, true)
for _, band in ipairs({ second.top, second.middle, second.bottom }) do
    assert(band.sprites[1].spriteID == 9062 and band.sprites[2].spriteID == 9063 and band.sprites[3].spriteID == 9064,
        "lit, every band")
end
assert(first.top.sprites[1].spriteID == 9059, "the other not")
OptionButtons.onHover(2, false)
assert(second.middle.sprites[1].spriteID == 9059, "back off")
-- With the game's buttons turned off, the options are plain numbered text lines that can still be picked.
Settings.set("optionButtons", false)
tick(0.3)
local plain = State.active.flow.liveOptions
assert(plain ~= nil and plain.buttons == nil and #plain.labels == 2 and plain.labels[1].content == "1. Yes.",
    "plain options without the buttons")
Settings.set("optionButtons", true)
tick(0.3)
live = State.active.flow.liveOptions
assert(live ~= nil and live.buttons ~= nil and #live.buttons == 2, "back on the game's buttons")
-- Quest Helper's highlight ("Show Quest Helper highlights", on by default): the option it highlights in the game's box
-- marked on ours (in Native +, over its button), in its colour as it pulses; kept until the options change, hidden
-- with the setting off. The game's box is searched every frame for a while after the options come (Quest Helper
-- draws a little later), and no longer once found.
local QuestHelperModule = require("src/game/quest_helper")
local realHighlights = QuestHelperModule.highlights
local optionButtonsStub = package.loaded["src/game/option_buttons"]
local highlight = { rgba = 0xFFD70080 }
local quest, searches = nil, 0
optionButtonsStub.liveInterface = function() return 1188, { 6, 11 } end
optionButtonsStub.optionsOpen = function() return true end
QuestHelperModule.highlights = function(interfaceID)
    searches = searches + 1
    if interfaceID ~= 1188 or quest == nil then return nil end
    return quest, { [2] = highlight }
end
tick(0.05)
live = State.active.flow.liveOptions
-- The marks are the components the flow gains once Quest Helper's highlight is found.
local flowComponents = State.active.flow.components
local before = #flowComponents
assert(searches == 1, "searched as the options come: nothing yet")
tick(0.5)
assert(searches == 11 and #flowComponents == before, "searched every frame while nothing is found")
quest = { [2] = 0xFFD70080 }
tick(0.05)
local marks = { [2] = flowComponents[before + 1] }
assert(searches == 12 and #flowComponents == before + 1 and marks[2] ~= nil and marks[2].hidden == false
    and marks[2].rgba == 0xFFD70080, "once drawn: option 2 marked, in Quest Helper's colour")
local markedRow = live.areas[2]
assert(marks[2].x == markedRow.x and marks[2].y == markedRow.y and marks[2].width == markedRow.width
    and marks[2].height == markedRow.height, "over its button")
highlight.rgba = 0xFFD70030
tick(0.05)
assert(marks[2].rgba == 0xFFD70030, "its colour followed as it pulses")
quest = nil
tick(0.5)
assert(searches == 12 and marks[2].hidden == false, "not searched again: kept until the options change")
Settings.values.showQuestHelper = false
tick(0.05)
assert(marks[2].hidden == true, "not with the setting off")
Settings.values.showQuestHelper = true
tick(0.05)
assert(marks[2].hidden == false and searches == 12, "back with the setting on, from what was found")
QuestHelperModule.highlights = realHighlights
optionButtonsStub.liveInterface = function() return nil end
-- An option picked while the game's options box is still open (until the next box comes): the options kept on their
-- buttons, the picked one pressed, as the game's box shows them (not replaced by the picked line at once).
local optionsLine = History.currentConversation().lines[#History.currentConversation().lines]
optionsLine.chosen = 2
Reader.dialogueChanged()
tick(0.3)
live = State.active.flow.liveOptions
assert(live ~= nil and live.buttons ~= nil and #live.buttons == 2, "still on their buttons")
assert(live.buttons[2].top.sprites[1].spriteID == 9065 and live.buttons[1].top.sprites[1].spriteID == 9059,
    "the picked one pressed")
-- ... and still once the game's box has closed with nothing after it (the conversation over): never the picked line.
local optionButtons = package.loaded["src/game/option_buttons"]
local isOpen = optionButtons.isOpenAndEnabled
optionButtons.isOpenAndEnabled = function() return false end
Reader.dialogueChanged()
tick(0.3)
live = State.active.flow.liveOptions
assert(live ~= nil and live.buttons ~= nil and live.buttons[2].top.sprites[1].spriteID == 9065,
    "the box closed: the options still shown, the picked one pressed")
optionButtons.isOpenAndEnabled = isOpen
-- Back to the custom dialogue box: no rings, whatever the heads.
Settings.values.optionButtons = false -- (option text on buttons is centred)
Reader.headsChanged({ npc = { npcHead } })
Settings.set("dialogueMode", "window")
for _ = 1, 10 do tick(0.05) end
w = windows[#windows] -- (made again for the new mode, as above)
page = w._scroll.root
assert(#rings() == 0 and page.x == 8, "the custom dialogue box has no rings")
for _, c in ipairs(w.content.children) do
    if not c.destroyed and type(c.content) == "string" and c.content ~= "" then
        assert(c.alignHorizontal ~= "CENTRE", "the custom dialogue box's text left-aligned: " .. c.content)
    end
end
Settings.set("activeWindowAlways", false)
Reader.destroy()
assert(w.destroyed, "destroyed at logout")
print("ok", chat ~= nil)
