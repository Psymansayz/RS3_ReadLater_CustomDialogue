-- Measures the sizes of game fonts that have no size in their names, for a family added to Fonts.FAMILIES with a
-- `named` list of fonts (and `namedBold`) instead of sizes. Each font's line height is compared with Noto Sans, and the
-- family's entry is printed ready to paste into FAMILIES, which release builds need since they don't measure.

local Fonts = require("src/data/fonts")

local FontSizes = {}

local REFERENCE_SIZE = 16

local function fontLineHeight(font)
    local ok, height = pcall(function()
        return font:GetStringHeightAndLineCount("Ag", 1000, font.baseline, false, false, false)
    end)
    return ok and type(height) == "number" and height > 0 and height or nil
end

local function lineHeight(name)
    local fontID = id.Font[name]
    if fontID == nil or fontID < 0 then return nil end
    local ok, font = pcall(function() return config.Font.FromID(fontID) end)
    return ok and font ~= nil and fontLineHeight(font) or nil
end

-- Gives a family listed by name its sizes, so a debug build can use it, and prints the entry to write in.
local function measure(family, reference, log)
    local regular, bold, sizes = {}, {}, {}
    local function place(names, into)
        for _, name in ipairs(names or {}) do
            local height = lineHeight(name)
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
    local function listed(names)
        local parts = {}
        for _, size in ipairs(family.sizes) do
            if names[size] then parts[#parts + 1] = ("[%d] = \"%s\""):format(size, names[size]) end
        end
        return "{ " .. table.concat(parts, ", ") .. " }"
    end
    log(("FONTSIZES|id %d %s|regular = %s|bold = %s|sizes = { %s }"):format(family.id, family.label,
        listed(regular), family.bold and listed(bold) or "nil", table.concat(family.sizes, ", ")))
end

-- Measures every family that is listed by name without sizes.
function FontSizes.measureUnsized(log)
    local reference = nil
    for _, family in ipairs(Fonts.FAMILIES) do
        if family.sizes == nil then
            reference = reference or lineHeight("NOTOSANS_" .. REFERENCE_SIZE)
            if reference == nil then
                log("FONTSIZES|NOTOSANS_" .. REFERENCE_SIZE .. " unknown to the game: nothing measured")
                return
            end
            measure(family, reference, log)
        end
    end
end

-- Logs every game font the families don't offer, with what adding it needs: its size (from its name, and measured
-- against Noto Sans) and the printable characters it can't draw. The game can't list its fonts, so ids are walked
-- until a long run of them is missing.
local MISSES_TO_STOP = 200
-- A character with no glyph is taken to draw as nothing, or as wide as a control character that no font draws.
local function missingCharacters(font)
    local function width(text)
        local ok, value = pcall(function() return font:GetStringWidth(text, true) end)
        return ok and type(value) == "number" and value or 0
    end
    local unknownWidth = width("")
    local missing = {}
    for code = 32, 126 do
        local character = string.char(code)
        local drawn = width(character)
        if drawn <= 0 or (unknownWidth > 0 and drawn == unknownWidth and code ~= 32) then
            missing[#missing + 1] = code == 32 and "space" or character
        end
    end
    return missing, unknownWidth
end

function FontSizes.logUnoffered(log)
    local offered = {}
    for _, family in ipairs(Fonts.FAMILIES) do
        for _, names in ipairs({ family.regular or false, family.bold or false }) do
            for _, size in ipairs(names and family.sizes or {}) do
                local name
                if type(names) == "table" then name = names[size] else name = names:format(size) end
                if name ~= nil then offered[name] = true end
            end
        end
    end
    local reference = lineHeight("NOTOSANS_" .. REFERENCE_SIZE)
    local found, unoffered, misses, fontID = 0, 0, 0, 0
    while misses < MISSES_TO_STOP do
        local ok, font = pcall(function() return config.Font.FromID(fontID) end)
        local name = ok and font ~= nil and font.configName or nil
        if name == nil or name == "" then
            misses = misses + 1
        else
            misses, found = 0, found + 1
            if not offered[name] then
                unoffered = unoffered + 1
                local named = name:match("_(%d+)PT") or name:match("_(%d+)$") or "-"
                local height = fontLineHeight(font)
                local measured = reference and height and math.floor(REFERENCE_SIZE * height / reference + 0.5) or "?"
                local missing, unknownWidth = missingCharacters(font)
                log(("FONTSCAN|%d %s|size named %s measured %s|missing %d of 95: %s|unknown glyph width %d")
                    :format(fontID, name, named, tostring(measured), #missing,
                        #missing > 0 and table.concat(missing, " ") or "none", unknownWidth))
            end
        end
        fontID = fontID + 1
    end
    log(("FONTSCAN|%d fonts found in ids 0 to %d, %d not offered"):format(found, fontID - MISSES_TO_STOP - 1,
        unoffered))
end

return FontSizes
