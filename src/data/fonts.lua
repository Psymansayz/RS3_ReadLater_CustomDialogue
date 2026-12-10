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
    { id = 1, label = "Noto Sans", regular = "NOTOSANS_%d", bold = "NOTOSANS_BOLD_%d", sizes = range(9, 70) },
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
    { id = 7, label = "Cinzel", regular = { [12] = "CINZEL_12PT_BOLD", [13] = "CINZEL_13PT_BOLD",
        [15] = "CINZEL_15PT_BOLD", [18] = "CINZEL_18PT_BOLD", [25] = "CINZEL_25PT_BOLD_MULTILINE",
        [35] = "CINZEL_35PT_BOLD", [48] = "CINZEL_48PT_BOLD", [72] = "CINZEL_72PT_BOLD", [90] = "CINZEL_90PT_BOLD" },
        sizes = { 12, 13, 15, 18, 25, 35, 48, 72, 90 } },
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
    { id = 22, label = "Scratched", regular = { [14] = "LUC2_FONT_SCRATCH" }, sizes = { 14 } },
    { id = 23, label = "Cinzel Symbol", regular = { [18] = "CINZEL_18PT_BOLD_SYMBOL" }, sizes = { 18 } },
    { id = 24, label = "Museo Sans Hitmark", regular = { [15] = "MUSEO_SANS_15PT_BOLD_HITMARK" }, sizes = { 15 } },
    { id = 25, label = "Server Dialogue", regular = { [11] = "DIALOG_SERVER_TEXT_SPLIT" }, sizes = { 11 } },
    { id = 26, label = "Server Trail", regular = { [11] = "FULL_TRAIL_SERVER_TEXT_SPLIT" }, sizes = { 11 } },
    { id = 27, label = "Server Scroll", regular = { [13] = "FULLSCROLL_SERVER_TEXT_SPLIT" }, sizes = { 13 } },
    { id = 28, label = "Server Mobile Chat", regular = { [17] = "MOBILE_CHAT_SERVER_TEXT_SPLIT" }, sizes = { 17 } },
}

-- Each family by its saved id.
Fonts.familyByID = {}
for _, family in ipairs(Fonts.FAMILIES) do Fonts.familyByID[family.id] = family end

-- The game's fonts by name, each fetched from the game only once.
local fontsByName = {}

-- The game's font for a size, or nil when there is none. spec is a family's regular or bold entry, which is a table
-- of names by size, a name pattern that takes the size, or nil when the family has no such weight.
local function fontAt(spec, size)
    local name = spec
    if type(spec) == "table" then
        name = spec[size]
    elseif spec ~= nil then
        name = spec:format(size)
    end
    if not name then return nil end
    local font = fontsByName[name]
    if font == nil then
        font = false
        local fontID = id.Font[name]
        -- If the game no longer has this font, keep false so it isn't looked up again.
        if fontID >= 0 then
            local fontConfig = config.Font.FromID(fontID)
            if fontConfig ~= nil then font = { id = fontID, config = fontConfig, size = size } end
        end
        fontsByName[name] = font
    end
    return font or nil
end

-- Remembered font choices, since fonts are asked for several times per render.
local fontsFound = {}

-- Returns the family's font closest to the wanted size, in regular or bold.
function Fonts.inFamily(family, bold, wantedSize)
    local byWeight = fontsFound[family] or { [true] = {}, [false] = {} }
    fontsFound[family] = byWeight
    local found = byWeight[bold][wantedSize]
    if found ~= nil then return found end
    local preferredNames, fallbackNames = family.regular, family.bold
    if bold then preferredNames, fallbackNames = family.bold, family.regular end
    -- The family's sizes, nearest the wanted size first, with the smaller first of two equally near.
    local sizes = { table.unpack(family.sizes) }
    table.sort(sizes, function(a, b)
        local distanceA, distanceB = math.abs(a - wantedSize), math.abs(b - wantedSize)
        if distanceA ~= distanceB then return distanceA < distanceB end
        return a < b
    end)
    -- If the nearest size has no font in the wanted weight, use the other weight, then the next nearest size.
    for _, size in ipairs(sizes) do
        local font = fontAt(preferredNames, size) or fontAt(fallbackNames, size)
        if font then
            byWeight[bold][wantedSize] = font
            return font
        end
    end
end

-- Whether the game has any of a family's fonts, so a family it drops leaves the menu.
function Fonts.usable(family)
    for _, size in ipairs(family.sizes) do
        if fontAt(family.regular, size) or fontAt(family.bold, size) then return true end
    end
    return false
end

-- The smallest and biggest sizes a family comes in.
function Fonts.sizeRange(family)
    local sizes = family.sizes
    return sizes[1], sizes[#sizes]
end

-- Moves a size slider's value onto a size the family actually has. value is where the slider is now, previousSize
-- is the size it was at before, and dragging is whether the slider is being dragged rather than stepped.
function Fonts.snapSize(family, value, previousSize, dragging)
    local sizes = family.sizes
    local up = value > previousSize
    -- A step of one that isn't a drag goes to the family's next size in that direction, so a step always changes
    -- the size even where the family's sizes are far apart. Past the last size it stays on it.
    if not dragging and math.abs(value - previousSize) == 1 then
        if up then
            for _, size in ipairs(sizes) do if size > previousSize then return size end end
            return sizes[#sizes]
        end
        for index = #sizes, 1, -1 do if sizes[index] < previousSize then return sizes[index] end end
        return sizes[1]
    end
    -- Anything else goes to the nearest size, and a tie goes the way the slider moved, or down if it didn't move.
    local best = sizes[1]
    for _, size in ipairs(sizes) do
        local distance, bestDistance = math.abs(size - value), math.abs(best - value)
        if distance < bestDistance
            or (distance == bestDistance and ((up and size > best) or (not up and size < best))) then
            best = size
        end
    end
    return best
end

return Fonts
