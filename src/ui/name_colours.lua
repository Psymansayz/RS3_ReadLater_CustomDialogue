-- Each NPC's name in a colour of its own ("Give each NPC's name a unique colour").

local Settings = require("src/data/settings")

local NameColours = {}

-- An NPC's own colour ("colour NPC names" on), from a hash of its name (FNV-1a), so the same NPC always has the
-- same colour: its hue (one of NAME_HUES), then, from the rest of the hash, a saturation and a brightness anywhere
-- in their ranges, kept to a band that reads well on the dark panels. Off: the accent colour.
local NAME_HUES = 360
local NAME_SATURATION_MIN, NAME_SATURATION_MAX = 0.45, 1.00
local NAME_VALUE_MIN, NAME_VALUE_MAX = 0.80, 1.00
local NAME_STEPS = 2048 -- (each of saturation and brightness: 11 bits of the hash's rest)
-- Dark blues are too dark to read on the panels when strongly saturated, so they are held to this saturation.
local DARK_BLUE_FIRST, DARK_BLUE_LAST = 220, 260
local DARK_BLUE_SATURATION = 0.75

local function nameHash(name)
    local hash = 2166136261
    for index = 1, #name do
        hash = ((hash ~ name:byte(index)) * 16777619) & 0xFFFFFFFF
    end
    return hash
end

-- The hue at full saturation and brightness, each channel from 0 to 1.
local function hueChannels(hue)
    local x = 1 - math.abs((hue / 60) % 2 - 1)
    if hue < 60 then return 1, x, 0
    elseif hue < 120 then return x, 1, 0
    elseif hue < 180 then return 0, 1, x
    elseif hue < 240 then return 0, x, 1
    elseif hue < 300 then return x, 0, 1 end
    return 1, 0, x
end

-- The colour (RRGGBBAA) of an HSV hue, saturation and brightness, a dark blue's saturation held back.
local function nameColour(hue, saturation, value)
    local r, g, b = hueChannels(hue)
    if hue >= DARK_BLUE_FIRST and hue <= DARK_BLUE_LAST then
        saturation = math.min(saturation, DARK_BLUE_SATURATION)
    end
    local function byte(f) return math.floor(value * (1 - saturation + saturation * f) * 255 + 0.5) end
    return (byte(r) << 24) | (byte(g) << 16) | (byte(b) << 8) | 0xFF
end

function NameColours.npcColour(name)
    local values = Settings.values
    if not values.npcNameColours or name == nil or name == "" then return values.accentColour end
    local hash = nameHash(name:lower())
    local rest = hash // NAME_HUES
    local saturationPart = (rest % NAME_STEPS) / (NAME_STEPS - 1)
    local valuePart = (rest // NAME_STEPS % NAME_STEPS) / (NAME_STEPS - 1)
    local saturation = NAME_SATURATION_MIN + (NAME_SATURATION_MAX - NAME_SATURATION_MIN) * saturationPart
    local value = NAME_VALUE_MIN + (NAME_VALUE_MAX - NAME_VALUE_MIN) * valuePart
    return nameColour(hash % NAME_HUES, saturation, value)
end

return NameColours
