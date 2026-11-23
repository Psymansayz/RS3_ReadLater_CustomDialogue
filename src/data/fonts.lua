-- The font families the player can choose for dialogue text and speaker names, and the game fonts that provide each
-- family at each size.

local Fonts = {}

local function range(first, last)
    local sizes = {}
    for size = first, last do sizes[#sizes + 1] = size end
    return sizes
end

-- The font families on offer, each mapping its sizes to the game's font names.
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

-- Each family by its saved id.
Fonts.familyByID = {}
for _, family in ipairs(Fonts.FAMILIES) do Fonts.familyByID[family.id] = family end

-- The game's fonts by name, looked up once each because fonts are asked for on every render.
local fontsByName = {}

local function fontByName(name)
    local known = fontsByName[name]
    if known == nil then
        known = false
        -- The game gives -1 for an unknown name, while the tests give nil.
        local fontID = id.Font[name]
        if fontID ~= nil and fontID >= 0 then
            local ok, fontConfig = pcall(function() return config.Font.FromID(fontID) end)
            if ok and fontConfig ~= nil then known = { id = fontID, config = fontConfig } end
        end
        fontsByName[name] = known
    end
    return known or nil
end

-- The height of a line of text in a font, or nil.
local function lineHeight(font)
    if font == nil then return nil end
    local ok, height = pcall(function()
        return font.config:GetStringHeightAndLineCount("Ag", 1000, font.config.baseline, false, false, false)
    end)
    return ok and type(height) == "number" and height > 0 and height or nil
end

-- Some game fonts have no size in their names, so their sizes are worked out by comparing line heights with Noto Sans.
-- This keeps the size slider meaning the same thing in every family.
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
                while into[size] do size = size + 1 end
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

-- The game font name for a size, from either a table of names or a name pattern.
local function fontName(spec, size)
    if type(spec) == "table" then return spec[size] end
    return spec and spec:format(size)
end

-- Finds the family's font closest to the wanted size and weight, falling back to the game's default font.
local function findFont(family, bold, wanted)
    resolveNamed(family)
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

-- Whether the game can draw a family at any size.
function Fonts.usable(family)
    resolveNamed(family)
    return #family.sizes > 0
end

-- The smallest and biggest sizes a family comes in.
function Fonts.sizeRange(family)
    resolveNamed(family)
    local sizes = family.sizes
    return sizes[1], sizes[#sizes]
end

-- Moves a size slider's value onto a size the family actually has.
function Fonts.snapSize(family, value, old, dragging)
    resolveNamed(family)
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
