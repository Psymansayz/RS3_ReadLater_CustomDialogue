local f = io.open("src/ui/reader_state.lua") local src = f:read("a") f:close()
local a = src:find("local NAME_HUES", 1, true)
local b = src:find("local activeWindowOn = Settings.activeWindowOn", 1, true) -- (the code after npcColour)
Settings = { values = { npcNameColours = true, accentColour = 0x11223344 } }
local chunk = "local Settings = Settings\n" .. src:sub(a, b - 1) .. "\nreturn npcColour, nameColour"
local npcColour, nameColour = assert(load(chunk))()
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
-- Dark blues held to 75% saturation at any brightness; other hues go to full.
for _, value in ipairs({ 0.8, 1 }) do
  for _, hue in ipairs({ 220, 240, 260 }) do
    assert(nameColour(hue, 1, value) == nameColour(hue, 0.75, value), "dark blue held to 75% at " .. hue)
  end
end
assert(nameColour(240, 0.65, 1) ~= nameColour(240, 0.75, 1), "lower saturations left alone")
assert(nameColour(270, 1, 0.8) ~= nameColour(270, 0.75, 0.8), "purple goes to full")
assert(nameColour(0, 1, 0.8) == 0xCC0000FF, "full red untouched")
assert(nameColour(120, 1, 1) == 0x00FF00FF, "full green untouched")
Settings.values.npcNameColours = false
assert(npcColour("Hans") == 0x11223344, "off: accent")
Settings.values.npcNameColours = true
assert(npcColour("") == 0x11223344, "no name: accent")
print(("ok %08X %08X"):format(c1, npcColour("Snotgut")))
