-- The font families the player can choose for dialogue text and speaker names, and the game fonts that provide each
-- family at each size.

local Fonts = {}

local function range(first, last)
    local sizes = {}
    for size = first, last do sizes[#sizes + 1] = size end
    return sizes
end

-- The font families on offer, each mapping its sizes to the game's font names. A font with no size in its name is
-- given one by measuring it in a debug build (src/debug/font_sizes.lua).
-- Ids are saved in the settings, so never reuse or renumber one.
Fonts.FAMILIES = {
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
    { id = 11, label = "Quill", regular = { [22] = "QUILL_OBLIQUE_LARGE" }, sizes = { 22 } },
    { id = 12, label = "Quill Capitals", regular = { [46] = "QUILL_CAPS_LARGE" }, sizes = { 46 } },
    { id = 13, label = "RuneScape Plain", regular = { [9] = "P11_FULL", [12] = "P12_FULL" },
        bold = { [12] = "B12_FULL" }, sizes = { 9, 12 } },
    { id = 14, label = "RuneScape M", regular = { [11] = "M11_FULL", [12] = "M12_FULL" }, sizes = { 11, 12 } },
    { id = 15, label = "RuneScape Quill", regular = { [15] = "Q8_FULL" }, sizes = { 15 } },
    { id = 16, label = "Welcome",
        regular = { [14] = "WELCOME_FONT_TINY", [18] = "WELCOME_FONT_SMALL", [23] = "WELCOME_FONT_LARGE" },
        sizes = { 14, 18, 23 } },
    { id = 17, label = "Tutorial", regular = { [11] = "TUTORIAL_FONT", [14] = "TUTORIAL_FONT_BIG" },
        sizes = { 11, 14 } },
    { id = 18, label = "Menu", regular = { [15] = "MENU_FONT_SMALL" }, sizes = { 15 } },
    { id = 19, label = "Friends List", regular = { [11] = "FRIENDSLIST_FONT" }, sizes = { 11 } },
    { id = 20, label = "Surok", regular = { [14] = "SUROK_FONT" }, sizes = { 14 } },
    { id = 21, label = "Barbarian Assault", regular = { [21] = "BARBASSAULT_FONT" }, sizes = { 21 } },
    { id = 22, label = "Scratched", regular = { [14] = "LUC2_FONT_SCRATCH", [20] = "LUC2_FONT_SCRATCH_LARGE" }, --SCRATCH_LARGE doesn't seem to really work?
        sizes = { 14, 20 } },
}

-- Each family by its saved id.
Fonts.familyByID = {}
for _, family in ipairs(Fonts.FAMILIES) do Fonts.familyByID[family.id] = family end

-- The game's fonts by name, looked up once each because fonts are asked for on every render.
local fontsByName = {}

local function fontByName(name)
    local known = fontsByName[name]
    if known == nil then
        known = false
        -- The game gives -1 for an unknown name
        local fontID = id.Font[name]
        if fontID ~= nil and fontID >= 0 then
            local ok, fontConfig = pcall(function() return config.Font.FromID(fontID) end)
            if ok and fontConfig ~= nil then known = { id = fontID, config = fontConfig } end
        end
        fontsByName[name] = known
    end
    return known or nil
end

-- The game font name for a size, from either a table of names or a name pattern.
local function fontName(spec, size)
    if type(spec) == "table" then return spec[size] end
    return spec and spec:format(size)
end

-- Finds the family's font closest to the wanted size and weight, falling back to the game's default font.
local function findFont(family, bold, wanted)
    local first, second = family.regular, family.bold
    if bold then first, second = family.bold, family.regular end
    local sizes = {}
    for _, size in ipairs(family.sizes) do sizes[#sizes + 1] = size end
    table.sort(sizes, function(a, b)
        local da, db = math.abs(a - wanted), math.abs(b - wanted)
        if da ~= db then return da < db end
        return a < b
    end)
    for _, size in ipairs(sizes) do
        for weight = 1, 2 do -- Either weight may be missing, so ipairs can't be used.
            local name = fontName(weight == 1 and first or second, size)
            local font = name and fontByName(name)
            if font then return { id = font.id, config = font.config, size = size } end
        end
    end
    local museo = fontByName("MUSEO_SANS_15PT_REGULAR") -- The game's own default font, which always exists.
    return { id = museo.id, config = museo.config, size = 15 }
end

-- Remembered font choices, since fonts are asked for several times per render.
local fontsFound = {}

-- Returns the family's font closest to the wanted size, in regular or bold.
function Fonts.inFamily(family, bold, wanted)
    bold = bold == true
    local byWeight = fontsFound[family]
    if byWeight == nil then
        byWeight = { [true] = {}, [false] = {} }
        fontsFound[family] = byWeight
    end
    local font = byWeight[bold][wanted]
    if font == nil then
        font = findFont(family, bold, wanted)
        byWeight[bold][wanted] = font
    end
    return font
end

-- Whether the game has any of a family's fonts, so a family it drops leaves the menu.
function Fonts.usable(family)
    for _, size in ipairs(family.sizes) do
        local regular, bold = fontName(family.regular, size), fontName(family.bold, size)
        if (regular and fontByName(regular)) or (bold and fontByName(bold)) then return true end
    end
    return false
end

-- The smallest and biggest sizes a family comes in.
function Fonts.sizeRange(family)
    local sizes = family.sizes
    return sizes[1], sizes[#sizes]
end

-- Moves a size slider's value onto a size the family actually has.
function Fonts.snapSize(family, value, old, dragging)
    local sizes = family.sizes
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

return Fonts
