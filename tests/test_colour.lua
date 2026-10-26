-- PersistentDB mock that rounds numbers to float32, as the client does.
local function f32(n) return string.unpack("f", string.pack("f", n)) end
local function roundTrip(v)
  if type(v) == "number" then return f32(v) end
  if type(v) ~= "table" then return v end
  local t = {} for k, x in pairs(v) do t[k] = roundTrip(x) end return t
end
local db = { settings = { textColour = 3889672448.0, accentColour = 3843084032.0, playerColour = 224834816 } } -- old saves from the log
PersistentDB = {}
function PersistentDB:GetStructuredData(k) return roundTrip(db.v or db.settings) end
function PersistentDB:SetStructuredData(k, v) db.v = roundTrip(v) end
id = { Font = {} } config = { Font = {} }
local S = require("src/data/settings")
S.load()
for _, k in ipairs({ "textColour", "accentColour", "playerColour" }) do print("legacy", k, string.format("%08X", S.values[k])) end
S.values.textColour = 0xE7D7B0FF
S.save() S.load()
print("round trip", string.format("%08X", S.values.textColour), math.type(S.values.textColour))
assert(S.values.textColour == 0xE7D7B0FF and S.values.accentColour & 0xFF == 0xFF)
print("ok")
