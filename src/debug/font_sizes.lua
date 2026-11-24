-- Measures the sizes of game fonts that have no size in their names, for a family added to Fonts.FAMILIES with a
-- `named` list of fonts (and `namedBold`) instead of sizes. Each font's line height is compared with Noto Sans, and the
-- family's entry is printed ready to paste into FAMILIES, which release builds need since they don't measure.

local Fonts = require("src/data/fonts")

local FontSizes = {}

local REFERENCE_SIZE = 16

local function lineHeight(name)
    local fontID = id.Font[name]
    if fontID == nil or fontID < 0 then return nil end
    local ok, height = pcall(function()
        local font = config.Font.FromID(fontID)
        return font:GetStringHeightAndLineCount("Ag", 1000, font.baseline, false, false, false)
    end)
    return ok and type(height) == "number" and height > 0 and height or nil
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

return FontSizes
