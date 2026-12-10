-- Gives each NPC's name a colour of its own when the player turns that setting on.

local Settings = require("src/data/settings")

local NameColours = {}

-- The ranges a name's hue, saturation and brightness are picked from, kept to colours that read well on dark panels.
local NAME_HUES = 360
local NAME_SATURATION_MIN, NAME_SATURATION_MAX = 0.45, 1.00
local NAME_BRIGHTNESS_MIN, NAME_BRIGHTNESS_MAX = 0.80, 1.00
local NAME_STEPS = 2048 -- The number of saturation and brightness levels.
-- Dark blues are too dark to read on the panels when strongly saturated, so they are held to this saturation.
local DARK_BLUE_FIRST, DARK_BLUE_LAST = 220, 260
local DARK_BLUE_SATURATION = 0.75
-- The starting value and the multiplier of the 32-bit FNV-1a hash.
local FNV_OFFSET_BASIS = 2166136261
local FNV_PRIME = 16777619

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

-- An NPC's own colour, picked from a hash of its name so it never changes, or the accent colour if the setting is off.
function NameColours.npcColour(name)
    local values = Settings.values
    -- If the name is missing, use the accent colour too.
    if not values.npcNameColours or name == nil or name == "" then return values.accentColour end
    -- A 32-bit FNV-1a hash of the lower-case name, which picks the hue, saturation and brightness.
    local lowerName = name:lower()
    local hash = FNV_OFFSET_BASIS
    for index = 1, #lowerName do
        hash = ((hash ~ lowerName:byte(index)) * FNV_PRIME) & 0xFFFFFFFF
    end
    -- The hash's remainder picks the hue, and the rest of it picks a saturation level and then a brightness level.
    local hue = hash % NAME_HUES
    local hashRest = hash // NAME_HUES
    local saturationPart = (hashRest % NAME_STEPS) / (NAME_STEPS - 1) -- From 0 to 1 within the saturation range.
    local brightnessPart = (hashRest // NAME_STEPS % NAME_STEPS) / (NAME_STEPS - 1) -- The same for brightness.
    local saturation = NAME_SATURATION_MIN + (NAME_SATURATION_MAX - NAME_SATURATION_MIN) * saturationPart
    local brightness = NAME_BRIGHTNESS_MIN + (NAME_BRIGHTNESS_MAX - NAME_BRIGHTNESS_MIN) * brightnessPart
    -- Turns the hue, saturation and brightness into a colour, toning down saturated dark blues.
    if hue >= DARK_BLUE_FIRST and hue <= DARK_BLUE_LAST then
        saturation = math.min(saturation, DARK_BLUE_SATURATION)
    end
    local r, g, b = hueChannels(hue)
    local function channelByte(channel)
        return math.floor(brightness * (1 - saturation + saturation * channel) * 255 + 0.5)
    end
    return (channelByte(r) << 24) | (channelByte(g) << 16) | (channelByte(b) << 8) | 0xFF
end

return NameColours
