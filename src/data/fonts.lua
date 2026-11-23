-- The font families offered for the text and the names, and the game's fonts found for them at each size.

local Fonts = {}

local function range(first, last)
    local sizes = {}
    for size = first, last do sizes[#sizes + 1] = size end
    return sizes
end

-- The font families offered. Each maps a point size to an id.Font name: `regular` and `bold` are a
-- pattern for its sizes ("%d" the size) or a table of size -> name. Families of fonts with no size in their
-- names list them in `named` (and `namedBold`); their sizes are worked out in game (resolveNamed).
-- `sizes` are listed smallest first. Ids are saved in the settings: never reuse or renumber one.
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

-- Each family by its id (as saved in the settings).
Fonts.familyByID = {}
for _, family in ipairs(Fonts.FAMILIES) do Fonts.familyByID[family.id] = family end

-- The game's font by its id.Font name: { id, config }, or nil if the game has no such font. Looked up in the
-- game once per name (the fonts don't change) as a font is asked for on every render and whenever the dialogue
-- window's minimum width is worked out. The same table is returned each time: don't change it.
local fontsByName = {} -- name -> { id, config }, or false for a name the game doesn't have

local function fontByName(name)
    local known = fontsByName[name]
    if known == nil then
        known = false
        -- An unknown name reads -1 in the game (nil only in the tests' plain tables).
        local fontID = id.Font[name]
        if fontID ~= nil and fontID >= 0 then
            local ok, fontConfig = pcall(function() return config.Font.FromID(fontID) end)
            if ok and fontConfig ~= nil then known = { id = fontID, config = fontConfig } end
        end
        fontsByName[name] = known
    end
    return known or nil
end

-- The height of a line of text in a font (fontByName's), or nil.
local function lineHeight(font)
    if font == nil then return nil end
    local ok, height = pcall(function()
        return font.config:GetStringHeightAndLineCount("Ag", 1000, font.config.baseline, false, false, false)
    end)
    return ok and type(height) == "number" and height > 0 and height or nil
end

-- Workaround: some of the game's fonts have no size in their names. A family of them gets sizes once, from
-- each font's line height against Noto Sans 16's (the size Noto would have at that height, so the size
-- slider means the same in every family). (Every named font could be measured, seen in game.) A font the game
-- doesn't have (a game update renamed it) is left out; with none left, the family has no sizes (Fonts.usable).
local REFERENCE_SIZE = 16
local function resolveNamed(family)
    if family.sizes ~= nil then return end
    local reference = lineHeight(fontByName("NOTOSANS_" .. REFERENCE_SIZE))
    local regular, bold, sizes = {}, {}, {}
    local function place(names, into)
        for _, name in ipairs(names or {}) do
            local height = reference and lineHeight(fontByName(name))
            if height ~= nil then
                local size = math.max(1, math.floor(REFERENCE_SIZE * height / reference + 0.5))
                while into[size] do size = size + 1 end -- (two the same height: still two sizes)
                into[size], sizes[size] = name, true
            end
        end
    end
    place(family.named, regular)
    place(family.namedBold, bold)
    family.regular, family.bold, family.sizes = regular, next(bold) and bold or nil, {}
    for size in pairs(sizes) do family.sizes[#family.sizes + 1] = size end
    table.sort(family.sizes)
end

-- A font's name at a size: spec is a { size -> name } table, a name pattern with the size in it, or nil.
local function fontName(spec, size)
    if type(spec) == "table" then return spec[size] end
    return spec and spec:format(size)
end

-- { id, config, size }: a font of the family at the size nearest `wanted`. At each size, from the nearest
-- out, the weight asked for, else the other one; failing all, Museo Sans 15.
local function findFont(family, bold, wanted)
    resolveNamed(family)
    local first, second = family.regular, family.bold
    if bold then first, second = family.bold, family.regular end
    -- (its sizes, nearest the wanted size first)
    local sizes = {}
    for _, size in ipairs(family.sizes) do sizes[#sizes + 1] = size end
    table.sort(sizes, function(a, b)
        local da, db = math.abs(a - wanted), math.abs(b - wanted)
        if da ~= db then return da < db end
        return a < b
    end)
    for _, size in ipairs(sizes) do
        for weight = 1, 2 do -- (either may be missing, so not ipairs)
            local name = fontName(weight == 1 and first or second, size)
            local font = name and fontByName(name)
            if font then return { id = font.id, config = font.config, size = size } end
        end
    end
    local museo = fontByName("MUSEO_SANS_15PT_REGULAR") -- (the game's own default, always there)
    return { id = museo.id, config = museo.config, size = 15 }
end

-- findFont's answers, as it's asked several times per render: family -> { [bold] = { [wanted] = font } }.
-- Shared tables: don't change them.
local fontsFound = {}

-- A font of the family ({ id, config, size }) at the size nearest `wanted`, bold or not.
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

-- Whether a family has any size the game can draw (a family of named fonts may have none left: resolveNamed).
function Fonts.usable(family)
    resolveNamed(family)
    return #family.sizes > 0
end

-- The smallest and biggest sizes a family comes in.
function Fonts.sizeRange(family)
    resolveNamed(family)
    local sizes = family.sizes -- (smallest first)
    return sizes[1], sizes[#sizes]
end

-- The size a size slider lands on (one the family has). A step of one from `old` (its + and - buttons)
-- goes to the next size that way; anything else (a click, a drag) goes to the nearest size, a tie going the
-- way it moved.
function Fonts.snapSize(family, value, old, dragging)
    resolveNamed(family)
    local sizes = family.sizes -- (smallest first)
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
