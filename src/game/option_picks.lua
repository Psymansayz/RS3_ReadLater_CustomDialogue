-- Works out which option the player picked from an options box without pressed buttons to show it, whether by
-- clicking it in the game's box or pressing a number key.

local Dev = require("src/dev")
local TextClean = require("src/data/text_clean")

local OptionPicks = {}

-- The number of the option a click picked in the open choice, or nil.
function OptionPicks.fromClick(entry, openChoice)
    local entryText = TextClean.plain(entry.fullText)
    local clickedComponent = entry.componentData.component
    local y, height = clickedComponent.xyGlobal.y, clickedComponent.height
    local text = clickedComponent.type == ui.ComponentType.LABEL and clickedComponent.content or nil
    if Dev.log then
        local dynamicID = pcall(function() return clickedComponent.dynamicID end) and clickedComponent.dynamicID or "?"
        Dev.log(("click while choosing: '%s' on %s/%s (dynamic %s) y=%s height=%s text=%s"):format(
            entryText, tostring(clickedComponent.interfaceID), tostring(clickedComponent.staticID), tostring(dynamicID),
            tostring(y), tostring(height), tostring(text)))
    end
    text = text and TextClean.plain(text)

    -- First, an option named by the click, preferring the longest so that "No" doesn't beat "Not now".
    local options = openChoice.line.options
    local namedIndex, namedLength = nil, 0
    for index, option in ipairs(options) do
        local inEntry = entryText == option
            or (#entryText > #option and entryText:sub(-#option - 1) == " " .. option)
        if (option == text or inEntry) and #option > namedLength then
            namedIndex, namedLength = index, #option
        end
    end
    if namedIndex then return namedIndex end
    -- Last, the one option whose label lies within the clicked row, using positions read now because the list is
    -- laid out again after its text arrives.
    if clickedComponent.interfaceID ~= openChoice.interfaceID then return nil end
    local rowIndex = nil
    for _, label in ipairs(openChoice.readLabels()) do
        local middle = label.y + label.height / 2
        if middle >= y and middle <= y + height then
            for index, option in ipairs(options) do
                if option == label.text then rowIndex = rowIndex == nil and index or false end
            end
        end
    end
    if Dev.log and not rowIndex then
        local parts = {}
        for _, label in ipairs(openChoice.readLabels()) do parts[#parts + 1] = label.y .. "='" .. label.text .. "'" end
        Dev.log("no option at that row; labels now: " .. table.concat(parts, " | "))
    end
    return rowIndex or nil
end

-- The game ignores number keys while the player is typing, so a key press only counts as a pick if the box closes
-- within a few server ticks of it.
local KEY_PICK_TICKS = 3
local keyPick = nil

-- Remembers a number key pressed while an options box was up.
function OptionPicks.keyPressed(line, index, tick)
    keyPick = { line = line, index = index, at = tick }
end

-- When the options box closes, returns and forgets the number key's pick if it was pressed in time, or nil.
function OptionPicks.takeKey(line, tick)
    local pick = keyPick
    keyPick = nil
    if pick ~= nil and pick.line == line and tick - pick.at <= KEY_PICK_TICKS then return pick.index end
    return nil
end

return OptionPicks
