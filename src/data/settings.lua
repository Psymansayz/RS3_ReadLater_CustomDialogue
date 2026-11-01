-- The plugin's settings (fonts, colours, spacing, what's captured, window places and sizes), saved in
-- PersistentDB. Shared by every character on this PC.

local Settings = {}

-- The most finished conversations kept (as many as the history holds: History.MAX_CONVERSATIONS).
Settings.KEEP_MAX = 200

local KEY = "settings"
local SAVE_DELAY = 2.0 -- seconds after the last change

local function range(first, last)
    local sizes = {}
    for size = first, last do sizes[#sizes + 1] = size end
    return sizes
end

-- The font families offered. Each maps a point size to an id.Font name: `regular` and `bold` are a
-- pattern for its sizes ("%d" the size) or a table of size -> name. Families of fonts with no size in their
-- names list them in `named` (and `namedBold`); their sizes are worked out in game (resolveNamed).
-- Ids are saved in the settings: never reuse or renumber one.
Settings.FAMILIES = {
    { id = 1, label = "Noto Sans", regular = "NOTOSANS_%d", bold = "NOTOSANS_BOLD_%d", sizes = range(9, 50) },
    { id = 2, label = "Noto Sans Semibold", regular = "NOTOSANS_SEMIBOLD_%d", bold = "NOTOSANS_BOLD_%d",
        sizes = range(10, 50) },
    { id = 3, label = "Noto Sans Bold", regular = "NOTOSANS_BOLD_%d", bold = "NOTOSANS_BOLD_%d",
        sizes = range(10, 50) },
    { id = 9, label = "Noto Sans Outline",
        regular = { [9] = "NOTO_SANS_09PT_REGULAR_OUTLINE" },
        bold = { [11] = "NOTO_SANS_11PT_BOLD_OUTLINE", [13] = "NOTO_SANS_13PT_BOLD_OUTLINE",
            [21] = "NOTO_SANS_21PT_BOLD_OUTLINE" },
        sizes = { 9, 11, 13, 21 } },
    { id = 10, label = "Noto Sans Shadow",
        regular = { [9] = "NOTO_SANS_09PT_REGULAR_SHADOW" },
        bold = { [11] = "NOTO_SANS_11PT_BOLD_SHADOW", [21] = "NOTO_SANS_21PT_BOLD_SHADOW" },
        sizes = { 9, 11, 21 } },
    { id = 4, label = "Museo Sans", regular = "MUSEO_SANS_%dPT_REGULAR", bold = "MUSEO_SANS_%dPT_BOLD",
        sizes = { 11, 13, 15, 17, 19, 21, 24, 27 } },
    { id = 8, label = "Museo Sans Heavy Italic", regular = { [15] = "MUSEO_SANS_15PT_HEAVY_ITALIC" }, sizes = { 15 } },
    { id = 5, label = "Verdana", regular = "VERDANA_%dPT_REGULAR", bold = "VERDANA_%dPT_BOLD", sizes = { 11, 13, 15 } },
    { id = 6, label = "Palatino", regular = "PALATINO_LINOTYPE_%dPT_REGULAR", sizes = { 14, 18 } },
    { id = 7, label = "Cinzel", regular = "CINZEL_%dPT_BOLD", sizes = { 12, 13, 15, 18, 35, 48, 72, 90 } },
    { id = 11, label = "Quill", named = { "QUILL_OBLIQUE_LARGE" } },
    { id = 12, label = "Quill Capitals", named = { "QUILL_CAPS_LARGE" } },
    { id = 13, label = "RuneScape Plain", named = { "P11_FULL", "P12_FULL" }, namedBold = { "B12_FULL" } },
    { id = 14, label = "RuneScape M", named = { "M11_FULL", "M12_FULL" } },
    { id = 15, label = "RuneScape Quill", named = { "Q8_FULL" } },
    { id = 16, label = "Welcome", named = { "WELCOME_FONT_TINY", "WELCOME_FONT_SMALL", "WELCOME_FONT_LARGE" } },
    { id = 17, label = "Tutorial", named = { "TUTORIAL_FONT", "TUTORIAL_FONT_BIG" } },
    { id = 18, label = "Menu", named = { "MENU_FONT_SMALL" } },
    { id = 19, label = "Friends List", named = { "FRIENDSLIST_FONT" } },
    { id = 20, label = "Surok", named = { "SUROK_FONT" } },
    { id = 21, label = "Barbarian Assault", named = { "BARBASSAULT_FONT" } },
    { id = 22, label = "Scratched", named = { "LUC2_FONT_SCRATCH", "LUC2_FONT_SCRATCH_LARGE" } },
}

-- nameFamily as older versions saved "same as text (bold)", no longer offered: read as the default.
Settings.SAME_FAMILY = 0

local DEFAULTS = {
    family = 1,                 -- the text's font: Noto Sans (the game's dialogue box text)
    nameFamily = 7,             -- names' and headings' font: Cinzel (the game's dialogue box speaker)
    size = 20,                  -- the text's size
    nameSize = 18,              -- names' and headings' size
    paragraphGap = 3,
    chatHeadPanels = true,      -- panels showing the heads of who is talking (src/ui/chat_heads.lua)
    chatHeadsAlwaysNpc = true,  -- ... the NPC's shown even with nobody talking (off once its X closes it)
    chatHeadsAlwaysPlayer = true, -- ... and the player's
    chatHeadsOnly = false,      -- ... the panels invisible and click-through: only the heads show
    chatHeadsFollow = true,     -- ... the heads turned by where their panel is on screen
    gameColours = true,         -- text the game colours keeps its colours
    welcomeDismissed = false,   -- the "nothing here yet" panel closed for good
    hideTitleBars = false,      -- the reader and the chat head panels without title bars
    hideContinueArrow = false,  -- no continue arrow beside the dialogue waiting to be continued
    readerClickThrough = false,       -- clicks go through the reader to the game (but its panels and controls)
    readerClickThroughChosen = false, -- ... as chosen; until then, following the game's "click-through chatbox"
    newestOnTop = false,        -- newest conversations (and lines) at the top
    centreNamesReader = false,  -- speakers' names centred on the Dialogue tab
    -- (no x, y until moved: they start beside the reader, Settings.headRect)
    npcHeadWindow = { width = 180, height = 200 },
    playerHeadWindow = { width = 180, height = 200 },
    textColour = 0xFFFF00FF,
    accentColour = 0xFF00FFFF,  -- NPC names, headings, book titles
    playerColour = 0xCC66FFFF,  -- the player's name
    messageColour = 0xA9B7C6FF, -- "Game message" and "Narration" panel titles
    optionColour = 0x0007FFFF,  -- options that can be picked now
    searchColour = 0xFF3333FF,  -- search matches
    activeBackground = 0xCCBA9AFF, -- the current dialogue window's background (the game's dialogue box's)
    activeTextColour = 0x000000FF, -- ... its text (black, as the game's dialogue box)
    npcNameColours = true,      -- each NPC's name in a colour of its own
    captureDialogue = true,
    captureBooks = true,
    captureMessages = true,     -- game messages outside a conversation
    captureNarration = true,    -- narration outside a conversation
    captureChatbox = true,      -- NPC dialogue in the chatbox (needs the chatAccess permission)
    conversationsKept = 200,    -- finished conversations kept (0 to 200)
    gameFullScreenDialogue = false, -- the game's "use full screen dialogue boxes" is on, as last seen
    pickOptionsInReader = true, -- "replace native dialogue UI"
    activeDialogueWindow = true, -- "show the current dialogue in its own window"
    activeWindowAlways = false,   -- ... shown even with no dialogue box up
    activeWindow = { x = 300, y = 560, width = 520, height = 200 },
    windowOpen = true,
    window = { width = 440, height = 520 }, -- (no x, y until moved: it starts in the middle of the screen)
    separateDialogue = false,   -- the Dialogue tab in a window of its own
    separateBooks = false,      -- the Books tab in a window of its own
    dialogueWindow = { x = 540, y = 80, width = 440, height = 520 },
    booksWindow = { x = 1000, y = 80, width = 440, height = 520 },
}

-- Not settings, so kept by Settings.restoreDefaults: whether the reader is open, the game's dialogue style
-- as last seen, the "nothing here yet" panel closed.
local KEPT_ON_RESTORE = { windowOpen = true, gameFullScreenDialogue = true, welcomeDismissed = true }

local COLOUR_KEYS = { "textColour", "accentColour", "playerColour", "messageColour", "optionColour", "searchColour",
    "activeBackground", "activeTextColour" }

Settings.values = {}

local dirty = false
local sinceChange = 0

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = copy(v) end
    return result
end

-- 0xRRGGBBAA as a Lua integer, or nil.
local function toColour(value)
    if type(value) ~= "number" then return nil end
    local n = math.tointeger(value) or math.tointeger(math.floor(value + 0.5))
    return n and (n & 0xFFFFFFFF) or nil
end
Settings.toColour = toColour

-- Workarounds

-- Workaround: PersistentDB keeps numbers as 32-bit floats, which hold only 24 bits exactly, so a stored
-- 0xE7D7B0FF comes back as 0xE7D7B100: its alpha lost, and it draws transparent. Colours are saved as
-- "RRGGBBAA" strings; one saved as a number by an older version is made opaque.
local function storedColour(value)
    if type(value) == "string" then return toColour(tonumber(value, 16)) end
    local n = toColour(value)
    if n == nil then return nil end
    return (n & 0xFFFFFF00) | 0xFF
end

local function colourForSaving(colour)
    return string.format("%08X", colour)
end

-- Settings saved by older versions, read into today's (values: what's loaded, stored: what was saved).
local function migrate(values, stored)
    -- names had no size of their own: the text's
    if stored.nameSize == nil and type(stored.size) == "number" then values.nameSize = stored.size end
    -- "same as text (bold)", no longer offered: the default
    if values.nameFamily == Settings.SAME_FAMILY then values.nameFamily = DEFAULTS.nameFamily end
    -- "keepConversations": 0 to 99, or 100 and up for all
    local old = tonumber(stored.keepConversations)
    if stored.conversationsKept == nil and old ~= nil then
        values.conversationsKept = old >= 100 and Settings.KEEP_MAX or math.max(0, math.floor(old))
    end
end

-- Loading and saving

-- What's saved, over the defaults (a saved value of the wrong type ignored).
function Settings.load()
    local stored = nil
    pcall(function() stored = PersistentDB:GetStructuredData(KEY) end)
    Settings.values = copy(DEFAULTS)
    if type(stored) ~= "table" then return end
    for k, v in pairs(stored) do
        if DEFAULTS[k] ~= nil and type(v) == type(DEFAULTS[k]) then Settings.values[k] = copy(v) end
    end
    for _, key in ipairs(COLOUR_KEYS) do
        Settings.values[key] = storedColour(stored[key]) or DEFAULTS[key]
    end
    migrate(Settings.values, stored)
    -- "Replace native dialogue UI" needs dialogue, game messages and narration captured.
    if Settings.values.pickOptionsInReader == true then
        local values = Settings.values
        values.captureDialogue, values.captureMessages, values.captureNarration = true, true, true
    end
end

-- Every setting back to its default (windows' places and sizes too), saved at once.
function Settings.restoreDefaults()
    local kept = {}
    for key in pairs(KEPT_ON_RESTORE) do kept[key] = Settings.values[key] end
    Settings.values = copy(DEFAULTS)
    for key, value in pairs(kept) do Settings.values[key] = value end
    -- (with the game's full-screen dialogue boxes, "replace native dialogue UI" can't be on)
    if Settings.values.gameFullScreenDialogue == true then Settings.values.pickOptionsInReader = false end
    Settings.save()
end

function Settings.save()
    dirty = false
    local data = copy(Settings.values)
    for _, key in ipairs(COLOUR_KEYS) do data[key] = colourForSaving(Settings.values[key]) end
    local ok, err = pcall(function() PersistentDB:SetStructuredData(KEY, data) end)
    if not ok then print("[read_later] could not save settings: " .. tostring(err)) end
end

-- A change, saved a moment later (so dragging a slider doesn't write every frame).
function Settings.set(key, value)
    Settings.values[key] = value
    dirty = true
    sinceChange = 0
end

function Settings.tick(dt)
    if not dirty then return end
    sinceChange = sinceChange + dt
    if sinceChange >= SAVE_DELAY then Settings.save() end
end

function Settings.flush()
    if dirty then Settings.save() end
end

-- Where windows start, and where they are left

-- A window's place and size kept on a screenWidth x screenHeight screen: no bigger than it, and inside it.
-- Returns x, y, width, height.
function Settings.fitToScreen(x, y, width, height, screenWidth, screenHeight)
    width, height = math.min(width, screenWidth), math.min(height, screenHeight)
    x = math.max(0, math.min(x, screenWidth - width))
    y = math.max(0, math.min(y, screenHeight - height))
    return x, y, width, height
end

-- Remembers where a window (its root component) was moved or resized to, in the setting `key` (a
-- { x, y, width, height } table), when that differs from what's saved. Returns true if it was saved.
function Settings.trackWindow(key, root)
    local saved = Settings.values[key]
    if root.x == saved.x and root.y == saved.y and root.width == saved.width and root.height == saved.height then
        return false
    end
    Settings.set(key, { x = root.x, y = root.y, width = root.width, height = root.height })
    return true
end

-- The reader: where it was left, or (never moved) in the middle of a screenWidth x screenHeight screen
-- (at 80,80 with no screen size known). Returns x, y, width, height.
function Settings.readerRect(screenWidth, screenHeight)
    local saved = Settings.values.window
    local width, height = saved.width, saved.height
    if screenWidth == nil or screenHeight == nil then return saved.x or 80, saved.y or 80, width, height end
    local x = saved.x or math.floor((screenWidth - width) / 2)
    local y = saved.y or math.floor((screenHeight - height) / 2)
    return x, y, width, height
end

-- A chat head panel (setting: npcHeadWindow or playerHeadWindow): where it was left, or (never moved)
-- beside the reader, half way down it: the NPC's on its left, the player's on its right, on the screen.
-- Returns x, y, width, height.
local HEAD_GAP = 8
function Settings.headRect(setting, screenWidth, screenHeight)
    local saved = Settings.values[setting]
    local width, height = saved.width, saved.height
    if saved.x ~= nil and saved.y ~= nil then return saved.x, saved.y, width, height end
    local readerX, readerY, readerWidth, readerHeight = Settings.readerRect(screenWidth, screenHeight)
    local x = setting == "npcHeadWindow" and readerX - HEAD_GAP - width or readerX + readerWidth + HEAD_GAP
    local y = readerY + math.floor((readerHeight - height) / 2)
    if screenWidth ~= nil and screenHeight ~= nil then
        return Settings.fitToScreen(x, y, width, height, screenWidth, screenHeight)
    end
    return math.max(0, x), math.max(0, y), width, height
end

-- Fonts

local function familyByID(familyID)
    for _, family in ipairs(Settings.FAMILIES) do
        if family.id == familyID then return family end
    end
    return nil
end

-- The text's font family.
function Settings.family()
    return familyByID(Settings.values.family) or Settings.FAMILIES[1]
end

-- The names' and headings' font family (the text's if its own isn't found).
function Settings.nameFamily()
    return familyByID(Settings.values.nameFamily) or Settings.family()
end

-- The game's font by its id.Font name: { id, config }, or nil if the game has no such font. Looked up in the
-- game once per name (the fonts don't change) as a font is asked for on every render and, for the
-- dialogue window's minimum width, every frame.
local fontsByName = {} -- name -> { id, config }, or false for a name the game doesn't have

local function fontByName(name)
    local known = fontsByName[name]
    if known == nil then
        known = false
        local ok, fontID = pcall(function() return id.Font[name] end)
        if ok and type(fontID) == "number" then
            local okConfig, fontConfig = pcall(function() return config.Font.FromID(fontID) end)
            if okConfig and fontConfig ~= nil then known = { id = fontID, config = fontConfig } end
        end
        fontsByName[name] = known
    end
    if not known then return nil end
    return { id = known.id, config = known.config }
end
Settings.gameFont = fontByName

-- The height of a line of text in a font (fontByName's), or nil.
local function lineHeight(font)
    if font == nil or font.config == nil then return nil end
    local ok, height = pcall(function()
        return font.config:GetStringHeightAndLineCount("Ag", 1000, font.config.baseline, false, false, false)
    end)
    return ok and type(height) == "number" and height > 0 and height or nil
end

-- Workaround: some of the game's fonts have no size in their names. A family of them gets sizes once, from
-- each font's line height against Noto Sans 16's (the size Noto would have at that height, so the size
-- slider means the same in every family). A font that can't be measured gets a size from 10 up, in the
-- order listed.
local REFERENCE_SIZE = 16
local function resolveNamed(family)
    if family.sizes ~= nil then return end
    local reference = lineHeight(fontByName("NOTOSANS_" .. REFERENCE_SIZE))
    local regular, bold, sizes = {}, {}, {}
    local function place(names, into)
        for index, name in ipairs(names or {}) do
            local height = lineHeight(fontByName(name))
            local size = (reference and height) and math.max(1, math.floor(REFERENCE_SIZE * height / reference + 0.5))
                or 8 + index * 2
            while into[size] do size = size + 1 end -- (two the same height: still two sizes)
            into[size], sizes[size] = name, true
        end
    end
    place(family.named, regular)
    place(family.namedBold, bold)
    family.regular, family.bold, family.sizes = regular, next(bold) and bold or nil, {}
    for size in pairs(sizes) do family.sizes[#family.sizes + 1] = size end
    table.sort(family.sizes)
end

local function fontName(spec, size)
    if type(spec) == "table" then return spec[size] end
    if type(spec) == "string" then return string.format(spec, size) end
    return nil
end

-- A family's sizes, nearest the wanted size first.
local function sizesByDistance(family, wanted)
    resolveNamed(family)
    local sizes = {}
    for _, size in ipairs(family.sizes) do sizes[#sizes + 1] = size end
    table.sort(sizes, function(a, b)
        local da, db = math.abs(a - wanted), math.abs(b - wanted)
        if da ~= db then return da < db end
        return a < b
    end)
    return sizes
end

local fallbackFont = nil

-- { id, config, size }: a font of the family at the size nearest `wanted`. At each size, from the nearest
-- out, the weight asked for, else the other one; failing all, Museo Sans 15.
local function fontIn(family, bold, wanted)
    resolveNamed(family)
    local first, second = family.regular, family.bold
    if bold then first, second = family.bold, family.regular end
    for _, size in ipairs(sizesByDistance(family, wanted)) do
        for weight = 1, 2 do -- (either may be missing, so not ipairs)
            local name = fontName(weight == 1 and first or second, size)
            local font = name and fontByName(name)
            if font then
                font.size = size
                return font
            end
        end
    end
    if fallbackFont == nil then
        fallbackFont = fontByName("MUSEO_SANS_15PT_REGULAR") or { id = 30, size = 15 }
        fallbackFont.size = 15
    end
    return fallbackFont
end

-- The text's font (bold: for an option under the mouse).
function Settings.font(bold)
    return fontIn(Settings.family(), bold, Settings.values.size)
end

-- The names' and headings' font: bold where the family has one, at their size (or `size`).
function Settings.nameFont(size)
    return fontIn(Settings.nameFamily(), true, size or Settings.values.nameSize)
end

-- The smallest and biggest sizes a family comes in.
function Settings.sizeRange(family)
    resolveNamed(family)
    local low, high = math.huge, -math.huge
    for _, size in ipairs(family.sizes) do
        low, high = math.min(low, size), math.max(high, size)
    end
    return low, high
end

-- The sizes a family comes in, smallest first.
function Settings.sizesOf(family)
    resolveNamed(family)
    local sizes = {}
    for _, size in ipairs(family.sizes) do sizes[#sizes + 1] = size end
    table.sort(sizes)
    return sizes
end

-- The size a size slider lands on (one the family has). A step of one from `old` (its + and - buttons)
-- goes to the next size that way; anything else (a click, a drag) goes to the nearest size, a tie going the
-- way it moved.
function Settings.snapSize(family, value, old, dragging)
    local sizes = Settings.sizesOf(family)
    if #sizes == 0 then return value end
    local up = value > old
    if not dragging and math.abs(value - old) == 1 then
        if up then
            for _, size in ipairs(sizes) do if size > old then return size end end
            return sizes[#sizes]
        end
        for index = #sizes, 1, -1 do if sizes[index] < old then return sizes[index] end end
        return sizes[1]
    end
    local best = sizes[1]
    for _, size in ipairs(sizes) do
        local d, bestD = math.abs(size - value), math.abs(best - value)
        if d < bestD or (d == bestD and ((up and size > best) or (not up and size < best))) then best = size end
    end
    return best
end

return Settings
