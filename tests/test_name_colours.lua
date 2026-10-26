local f = io.open("src/ui/reader_state.lua") local src = f:read("a") f:close()
local a = src:find("local NAME_SATURATION", 1, true)
local b = src:find("Reader.npcColour = npcColour", 1, true)
Settings = { values = { npcNameColours = true, accentColour = 0x11223344 } }
local chunk = "local Settings = Settings\n" .. src:sub(a, b - 1) .. "\nreturn npcColour"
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
Settings.values.npcNameColours = false
assert(npcColour("Hans") == 0x11223344, "off: accent")
Settings.values.npcNameColours = true
assert(npcColour("") == 0x11223344, "no name: accent")
print(("ok %08X %08X"):format(c1, npcColour("Snotgut")))
