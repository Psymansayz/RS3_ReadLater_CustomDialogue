-- Reader settings (font, colours, spacing, what to capture, window geometry), saved in PersistentDB.
-- Shared by every character on this PC.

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

-- Each family maps a point size to an id.Font name: regular and bold are a pattern for its sizes
-- ("%d" the size) or a table of size -> name. Fonts only come in fixed sizes, so the size slider
-- picks the nearest size the family has; a size missing from one weight falls back to the other.
-- A family of fonts with no size in their names lists them in `named` (and `namedBold`): their sizes
-- are worked out in game from their line heights (see resolveNamed).
--
-- Every text font the game has (id.Font, checked in game: 225 fonts). Left out as not for text:
-- the critical hit and hitmark numbers (MUSEO_SANS_CRITICAL_HIT_*, MUSEO_SANS_15PT_BOLD_HITMARK),
-- LUNAR_ALPHABET(_LRG), TZHAAR_NUMBERS, CINZEL_18PT_BOLD_SYMBOL, and copies of fonts here for other
-- layouts (*_MULTILINE, MUSEO_SANS_15PT_HEAVY_ITALIC_OTHER, *_SERVER_TEXT_SPLIT).
-- Ids are saved in the settings: never reuse or renumber one.
Settings.FAMILIES = {
    { id = 1, label = "Noto Sans", regular = "NOTOSANS_%d", bold = "NOTOSANS_BOLD_%d", sizes = range(9, 50) },
    { id = 2, label = "Noto Sans Semibold", regular = "NOTOSANS_SEMIBOLD_%d", bold = "NOTOSANS_BOLD_%d", sizes = range(10, 50) },
    { id = 3, label = "Noto Sans Bold", regular = "NOTOSANS_BOLD_%d", bold = "NOTOSANS_BOLD_%d", sizes = range(10, 50) },
    { id = 9, label = "Noto Sans Outline",
        regular = { [9] = "NOTO_SANS_09PT_REGULAR_OUTLINE" },
        bold = { [11] = "NOTO_SANS_11PT_BOLD_OUTLINE", [13] = "NOTO_SANS_13PT_BOLD_OUTLINE", [21] = "NOTO_SANS_21PT_BOLD_OUTLINE" },
        sizes = { 9, 11, 13, 21 } },
    { id = 10, label = "Noto Sans Shadow",
        regular = { [9] = "NOTO_SANS_09PT_REGULAR_SHADOW" },
        bold = { [11] = "NOTO_SANS_11PT_BOLD_SHADOW", [21] = "NOTO_SANS_21PT_BOLD_SHADOW" },
        sizes = { 9, 11, 21 } },
    { id = 4, label = "Museo Sans", regular = "MUSEO_SANS_%dPT_REGULAR", bold = "MUSEO_SANS_%dPT_BOLD", sizes = { 11, 13, 15, 17, 19, 21, 24, 27 } },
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

-- nameFamily as saved by older versions for "same as text (bold)" (no longer offered: not every font has
-- a bold): read as the default (Cinzel).
Settings.SAME_FAMILY = 0

local DEFAULTS = {
    family = 1,                 -- the text's font: Noto Sans (the game's dialogue box text, NOTOSANS_12)
    nameFamily = 7,             -- names and headings' font: Cinzel (the game's dialogue box speaker, CINZEL_12PT_BOLD)
    size = 20,                  -- the text's size
    nameSize = 18,              -- names and headings' size
    paragraphGap = 3,
    chatHeadPanels = true,      -- floating panels showing who is talking (src/chat_heads.lua)
    chatHeadsAlwaysNpc = true,  -- ... the NPC's shown even when nobody is talking (off once its X closes it)
    chatHeadsAlwaysPlayer = true, -- ... and yours
    chatHeadsOnly = false,      -- ... the panels invisible and click-through: only the heads show
    chatHeadsFollow = true,     -- ... the heads turned by where their panel is on screen
    gameColours = true,         -- lines the game colours keep their colours
    welcomeDismissed = false,   -- the "nothing here yet" panel closed (not shown again)
    hideTitleBars = false,      -- the reader and the chat head panels without title bars (not the current dialogue's)
    hideContinueArrow = false,  -- no ">" beside the dialogue in progress while the game waits for a click to continue
    readerClickThrough = false,       -- clicks go through the reader to the game, but on its panels and controls...
    readerClickThroughChosen = false, -- ... as chosen here; until then, as the game's "click-through chatbox"
    newestOnTop = false,        -- newest conversations (and lines) at the top instead of the bottom
    centreNamesReader = false,  -- speakers' names centred in the reader's Dialogue tab
    -- (No x, y until moved: the NPC's starts left of the reader, yours right of it, Settings.headRect.)
    npcHeadWindow = { width = 180, height = 200 },
    playerHeadWindow = { width = 180, height = 200 },
    textColour = 0xFFFF00FF,   -- yellow
    accentColour = 0xFF00FFFF,  -- NPC names, headings, book titles (magenta)
    playerColour = 0xCC66FFFF,  -- your character's name (purple-magenta)
    messageColour = 0xA9B7C6FF, -- "Game message" and "Narration" panel titles
    optionColour = 0x0007FFFF,  -- options that can be picked now (the options box open in game; blue)
    searchColour = 0xFF3333FF,  -- text matching a search, where it's shown (red)
    activeBackground = 0xCCBA9AFF, -- the current dialogue's own window's background (the game's dialogue box)
    activeTextColour = 0x000000FF, -- ... its text (black, as the game's dialogue box has it)
    npcNameColours = true,      -- each NPC's name in a colour of its own (from its name)
    captureDialogue = true,
    captureBooks = true,
    captureMessages = true,     -- game messages that aren't part of a conversation
    captureNarration = true,    -- narration that isn't part of a conversation
    captureChatbox = true,      -- NPC dialogue printed into the chatbox (needs the chatAccess permission)
    conversationsKept = 200,    -- finished conversations kept (0 to 200); older ones deleted
    gameFullScreenDialogue = false, -- the game's "use full screen dialogue boxes" is on (the last box seen was
                                    -- a full-screen one); "replace native dialogue UI" can't be used meanwhile
    pickOptionsInReader = true, -- "replace native dialogue UI": the game's dialogue box hidden under the
                                 -- reader, its option buttons moved under the reader's options
    activeDialogueWindow = true, -- the dialogue box on screen also shown in a window of its own (the speaker as its title),
                                  -- which takes the reader's place over the game's dialogue box
    activeWindowAlways = false,   -- ... shown even with no dialogue box up (to arrange it)
    activeWindow = { x = 300, y = 560, width = 520, height = 200 },
    windowOpen = true,
    window = { width = 440, height = 520 }, -- (no x, y until moved: it starts in the middle of the screen)
    separateDialogue = false,   -- the Dialogue tab a window of its own, not a tab of the reader
    separateBooks = false,      -- ... and the Books tab
    dialogueWindow = { x = 540, y = 80, width = 440, height = 520 }, -- where those windows are
    booksWindow = { x = 1000, y = 80, width = 440, height = 520 },
}

Settings.values = {}

local dirty = false
local sinceChange = 0

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = copy(v) end
    return result
end

local COLOUR_KEYS = { "textColour", "accentColour", "playerColour", "messageColour", "optionColour", "searchColour",
    "activeBackground", "activeTextColour" }

-- 0xRRGGBBAA as a Lua integer, or nil.
local function toColour(value)
    if type(value) ~= "number" then return nil end
    local n = math.tointeger(value) or math.tointeger(math.floor(value + 0.5))
    return n and (n & 0xFFFFFFFF) or nil
end

-- PersistentDB keeps numbers as 32-bit floats, which hold only 24 bits exactly: a stored
-- 0xE7D7B0FF comes back as 0xE7D7B100, its alpha gone, and draws transparent. Colours are
-- therefore stored as "RRGGBBAA" strings.
local function storedColour(value)
    if type(value) == "string" then return toColour(tonumber(value, 16)) end
    local n = toColour(value)
    if n == nil then return nil end
    -- Saved by an older version as a number: the alpha byte is lost, so make it opaque.
    return (n & 0xFFFFFF00) | 0xFF
end

-- Where the reader starts: where it was left, or (never moved) in the middle of the screen, of
-- screenWidth x screenHeight. Returns x, y, width, height.
function Settings.readerRect(screenWidth, screenHeight)
    local g = Settings.values.window
    local width, height = g.width, g.height
    if type(screenWidth) ~= "number" or type(screenHeight) ~= "number" then
        return g.x or 80, g.y or 80, width, height -- (no screen size to centre it on)
    end
    local x = g.x or math.floor((screenWidth - width) / 2)
    local y = g.y or math.floor((screenHeight - height) / 2)
    return x, y, width, height
end

-- Where a chat head panel starts (setting: npcHeadWindow or playerHeadWindow): where it was left, or
-- (never moved) beside the reader, half way down it: the NPC's to its left, yours to its right, kept on
-- the screen. Returns x, y, width, height.
local HEAD_GAP = 8
function Settings.headRect(setting, screenWidth, screenHeight)
    local g = Settings.values[setting]
    local width, height = g.width, g.height
    if g.x ~= nil and g.y ~= nil then return g.x, g.y, width, height end
    local rx, ry, rw, rh = Settings.readerRect(screenWidth, screenHeight)
    local x = setting == "npcHeadWindow" and rx - HEAD_GAP - width or rx + rw + HEAD_GAP
    local y = ry + math.floor((rh - height) / 2)
    if type(screenWidth) == "number" and type(screenHeight) == "number" then
        x = math.max(0, math.min(x, screenWidth - width))
        y = math.max(0, math.min(y, screenHeight - height))
    end
    return math.max(0, x), math.max(0, y), width, height
end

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
    -- Saved before names had a size of their own: the text's.
    if stored.nameSize == nil and type(stored.size) == "number" then Settings.values.nameSize = stored.size end
    -- Saved as "same as text (bold)", no longer offered: the default.
    if Settings.values.nameFamily == Settings.SAME_FAMILY then Settings.values.nameFamily = DEFAULTS.nameFamily end
    -- "Replace native dialogue UI" on needs dialogue, game messages and narration captured.
    if Settings.values.pickOptionsInReader == true then
        Settings.values.captureDialogue, Settings.values.captureMessages, Settings.values.captureNarration = true, true, true
    end
    -- Saved before the limit was 200: "keepConversations", 0 to 99, or 100 and up for all.
    local old = tonumber(stored.keepConversations)
    if stored.conversationsKept == nil and old ~= nil then
        Settings.values.conversationsKept = old >= 100 and Settings.KEEP_MAX or math.max(0, math.floor(old))
    end
end

-- Not settings, kept by Settings.restoreDefaults: whether the reader is open, the game's dialogue style as
-- last seen, the "nothing here yet" panel closed.
local KEPT_ON_RESTORE = { windowOpen = true, gameFullScreenDialogue = true, welcomeDismissed = true }

-- Every setting back to its default (the windows' places and sizes too), saved at once.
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
    for _, key in ipairs(COLOUR_KEYS) do data[key] = string.format("%08X", Settings.values[key]) end
    local ok, err = pcall(function() PersistentDB:SetStructuredData(KEY, data) end)
    if not ok then print("[read_later] could not save settings: " .. tostring(err)) end
end

Settings.toColour = toColour

-- Records a change; the save happens a moment later so dragging a slider doesn't write every frame.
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

-- The names and headings' font family (the text's, should its own not be found).
function Settings.nameFamily()
    return familyByID(Settings.values.nameFamily) or Settings.family()
end

local function fontByName(name)
    local ok, fontID = pcall(function() return id.Font[name] end)
    if not ok or type(fontID) ~= "number" then return nil end
    local okConfig, fontConfig = pcall(function() return config.Font.FromID(fontID) end)
    if not okConfig or fontConfig == nil then return nil end
    return { id = fontID, config = fontConfig }
end

-- Height of a line of text in a font (fontByName's), or nil.
local function lineHeight(font)
    if font == nil or font.config == nil then return nil end
    local ok, height = pcall(function()
        return font.config:GetStringHeightAndLineCount("Ag", 1000, font.config.baseline, false, false, false)
    end)
    return ok and type(height) == "number" and height > 0 and height or nil
end

-- A family of named fonts gets its sizes, once: each font's line height against Noto Sans 16's
-- gives the size Noto would have at that height (so the size slider means the same in every
-- family). Fonts that can't be measured are given sizes from 10 up, in the order listed.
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
            while into[size] do size = size + 1 end -- two the same height: still two sizes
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

-- Sizes in the family ordered by distance from the wanted size, nearest first.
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

-- { id, config, size } in family at the size nearest wanted (bold if asked). At each size, from the
-- nearest out, the weight asked for, else the other one; then Museo Sans 15.
local function fontIn(family, bold, wanted)
    resolveNamed(family) -- (its weights too)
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

-- The text's font at the current size (bold: an option under the mouse).
function Settings.font(bold)
    return fontIn(Settings.family(), bold, Settings.values.size)
end

-- The font for names and headings: in bold where the family has one, at their size or `size`.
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

-- The size a size slider lands on: a size the family has. From `old`, a step of one (its + and -
-- buttons) goes on to the next size that way; anything else (a click on it, a drag) goes to the
-- nearest size, a tie going the way it moved.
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
