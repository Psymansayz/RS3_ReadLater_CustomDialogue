-- Every text font the game has is offered (the list read from the game: fonts.txt, "id NAME" lines),
-- and every name the families use exists.
local fontsFile = assert(io.open(FONTS_FILE or (TESTS_DIR .. "/fonts.txt")), "fonts.txt")
id = { Font = setmetatable({}, { __index = function() return -1 end }) }
local heights = {}
for line in fontsFile:lines() do
    local fontID, name = line:match("^(%d+) (%S+)")
    if fontID then
        id.Font[name] = tonumber(fontID)
        -- A pretend line height: the size in the name if it has one, else 20.
        heights[tonumber(fontID)] = tonumber(name:match("_(%d+)PT") or name:match("_(%d+)$") or name:match("^[A-Z](%d+)_") or 20) + 6
    end
end
fontsFile:close()
config = { Font = { FromID = function(fontID)
    if heights[fontID] == nil then return nil end
    return { baseline = 0, GetStringHeightAndLineCount = function() return heights[fontID], 1 end }
end } }
PersistentDB = { GetStructuredData = function() return nil end, SetStructuredData = function() end }
local S = require("src/data/settings")
S.load("x")

local used = {}
for _, family in ipairs(require("src/data/fonts").FAMILIES) do
    S.values.family = family.id
    S.values.nameFamily = family.id
    -- Every size in both weights; the names it reaches must exist.
    for size = 1, 100 do
        S.values.size = size
        local font, bold = S.font(false), S.font(true)
        local fallback = id.Font.MUSEO_SANS_15PT_REGULAR
        assert(family.id == 4 or (font.id ~= fallback and bold.id ~= fallback), family.label .. " fell back at " .. size)
        used[font.id], used[bold.id] = true, true
    end
    assert(#family.sizes > 0, family.label .. ": no sizes")
    for _, spec in ipairs({ family.regular, family.bold }) do
        if type(spec) == "table" then
            for _, name in pairs(spec) do assert(id.Font[name], family.label .. ": no font " .. name) end
        elseif type(spec) == "string" then
            for _, size in ipairs(family.sizes) do
                local name = spec:format(size)
                -- A pattern may miss a size its other weight has (Museo Sans 27 is bold only).
                if id.Font[name] then used[id.Font[name]] = true end
            end
        end
    end
end
-- Ids unique.
local seen = {}
for _, family in ipairs(require("src/data/fonts").FAMILIES) do
    assert(not seen[family.id], "id used twice: " .. family.id)
    seen[family.id] = true
end
-- What isn't offered is only what's left out on purpose.
local leftOut = {
    "^MUSEO_SANS_CRITICAL_HIT_", "^MUSEO_SANS_15PT_BOLD_HITMARK$", "^LUNAR_ALPHABET", "^TZHAAR_NUMBERS$",
    "^CINZEL_18PT_BOLD_SYMBOL$", "_MULTILINE$", "^MUSEO_SANS_15PT_HEAVY_ITALIC_OTHER$", "_SERVER_TEXT_SPLIT$",
    "^LUC2_FONT_SCRATCH_LARGE$",
    "^NOTOSANS_%d+$", -- sizes past the slider (51 to 70)
}
local missing = {}
for name, fontID in pairs(id.Font) do
    if not used[fontID] then
        local expected = false
        for _, pattern in ipairs(leftOut) do if name:find(pattern) then expected = true end end
        if name:match("^NOTOSANS_(%d+)$") and tonumber(name:match("%d+")) <= 50 then expected = false end
        if not expected then missing[#missing + 1] = name end
    end
end
table.sort(missing)
assert(#missing == 0, "not offered: " .. table.concat(missing, ", "))
-- Named fonts get sizes from their heights: RuneScape Plain's p11 and p12 at different sizes, b12 bold.
local plain
for _, family in ipairs(require("src/data/fonts").FAMILIES) do if family.label == "RuneScape Plain" then plain = family end end
S.values.family = plain.id
S.values.size = 30
assert(S.font(true).id == id.Font.B12_FULL, "classic bold")
assert(#plain.sizes >= 2, "two sizes")
-- Old settings ids still mean the same fonts.
S.values.family, S.values.size = 4, 15
assert(S.font(false).id == id.Font.MUSEO_SANS_15PT_REGULAR and S.font(true).id == id.Font.MUSEO_SANS_15PT_BOLD, "Museo Sans")
S.values.family = 5
assert(S.font(true).id == id.Font.VERDANA_15PT_REGULAR, "Verdana 15 has no bold: the regular at 15, not bold at 13")
S.values.size = 13
assert(S.font(true).id == id.Font.VERDANA_13PT_BOLD, "Verdana bold at 13")
-- A font the game no longer has (a game update renamed it): a family with none left isn't usable, and its text falls
-- back to Museo Sans 15; a family with one left still is.
local Fonts = require("src/data/fonts")
local gone = { id = 99, label = "Gone", regular = { [20] = "NO_SUCH_FONT" }, sizes = { 20 } }
assert(Fonts.usable(gone) == false, "no font left: not usable")
assert(Fonts.inFamily(gone, false, 20).id == id.Font.MUSEO_SANS_15PT_REGULAR, "its text in the game's default")
local partly = { id = 98, label = "Partly", regular = { [11] = "NO_SUCH_FONT", [12] = "P12_FULL" }, sizes = { 11, 12 } }
assert(Fonts.usable(partly), "the font it still has kept")
assert(Fonts.inFamily(partly, false, 11).id == id.Font.P12_FULL, "the size it still has")
print("ok", #require("src/data/fonts").FAMILIES .. " families")
