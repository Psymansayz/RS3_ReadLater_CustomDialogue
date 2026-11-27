local f = io.open("src/ui/name_colours.lua") local src = f:read("a") f:close()
local a = src:find("local NAME_HUES", 1, true)
local b = src:find("return NameColours", 1, true)
Settings = { values = { npcNameColours = true, accentColour = 0x11223344 } }
local chunk = "local Settings = Settings\nlocal NameColours = {}\n" .. src:sub(a, b - 1)
    .. "\nreturn NameColours.npcColour"
local npcColour = assert(load(chunk))()
local c1, c2 = npcColour("Lumbridge Sage"), npcColour("Lumbridge Sage")
assert(c1 == c2, "same name, same colour")
assert(npcColour("lumbridge sage") == c1, "case doesn't matter")
assert(npcColour("Snotgut") ~= c1, "another name, another colour")
assert(c1 & 0xFF == 0xFF and c1 >= 0 and c1 <= 0xFFFFFFFF, "opaque RRGGBBAA")
local seen = {}
for _, n in ipairs({ "Snotgut", "Scrambles", "Lady Hefin", "Hans", "Bob", "Duke Horacio", "Lumbridge Sage" }) do
  seen[npcColour(n)] = true
end
local count = 0 for _ in pairs(seen) do count = count + 1 end
assert(count >= 6, "names spread over colours " .. count)
-- (hue, saturation and brightness all from the hash: names differ in more than hue)
local levels = {}
for i = 1, 200 do levels[npcColour("npc " .. i) & 0xFFFFFF00] = true end
local distinct = 0 for _ in pairs(levels) do distinct = distinct + 1 end
assert(distinct > 180, "200 names, mostly distinct colours: " .. distinct)
-- Brightness (the brightest channel) anywhere from 80% to full, not a few steps.
local brightnesses, lowest, highest = {}, 255, 0
for i = 1, 500 do
  local colour = npcColour("npc " .. i)
  local brightest = math.max(colour >> 24 & 0xFF, colour >> 16 & 0xFF, colour >> 8 & 0xFF)
  brightnesses[brightest] = true
  lowest, highest = math.min(lowest, brightest), math.max(highest, brightest)
end
local levelCount = 0 for _ in pairs(brightnesses) do levelCount = levelCount + 1 end
assert(levelCount > 30 and lowest <= 0.82 * 255 and lowest >= 0.8 * 255 - 1 and highest >= 0.98 * 255,
  ("brightness spread: %d levels, %d-%d"):format(levelCount, lowest, highest))
-- Dark blues held to 75% saturation at most (lower ones left alone); other hues go to full.
local function hueAndSaturation(colour)
  local r, g, b = colour >> 24 & 0xFF, colour >> 16 & 0xFF, colour >> 8 & 0xFF
  local high, low = math.max(r, g, b), math.min(r, g, b)
  local span, hue = high - low, 0
  if span == 0 then hue = 0
  elseif high == r then hue = 60 * (((g - b) / span) % 6)
  elseif high == g then hue = 60 * ((b - r) / span + 2)
  else hue = 60 * ((r - g) / span + 4) end
  return hue, span / high
end
local blueMax, blueMin, blueCount, otherMax = 0, 1, 0, 0
for i = 1, 3000 do
  local hue, saturation = hueAndSaturation(npcColour("npc " .. i))
  if hue >= 221 and hue <= 259 then
    blueMax, blueMin, blueCount = math.max(blueMax, saturation), math.min(blueMin, saturation), blueCount + 1
  elseif hue < 219 or hue > 261 then
    otherMax = math.max(otherMax, saturation)
  end
end
assert(blueCount > 100 and blueMax <= 0.76, ("dark blue held to 75%%: %d, %.3f"):format(blueCount, blueMax))
assert(blueMin < 0.6, "lower saturations left alone " .. blueMin)
assert(otherMax > 0.95, "other hues go to full " .. otherMax)
Settings.values.npcNameColours = false
assert(npcColour("Hans") == 0x11223344, "off: accent")
Settings.values.npcNameColours = true
assert(npcColour("") == 0x11223344, "no name: accent")
print(("ok %08X %08X"):format(c1, npcColour("Snotgut")))
