-- Works out which option the player picked from an options box without pressed buttons to show it, whether by
-- clicking it in the game's box or pressing a number key.

local Dev = require("src/dev")
local TextClean = require("src/data/text_clean")

local OptionPicks = {}

-- The number of the option a click picked in the open options box, or nil if the click shows none. entry is the
-- game's menu entry for the click, and openOptions capture's record of the open options box.
function OptionPicks.fromClick(entry, openOptions)
    local entryText = TextClean.plain(entry.fullText)
    local clickedComponent = entry.componentData.component
    local y, height = clickedComponent.xyGlobal.y, clickedComponent.height
    -- The clicked component's own text, if it is a label, first as the game holds it and then cleaned.
    local rawText = clickedComponent.type == ui.ComponentType.LABEL and clickedComponent.content or nil
    if Dev.log then
        Dev.log(("click while choosing: '%s' on %s/%s (dynamic %s) y=%s height=%s text=%s"):format(
            entryText, clickedComponent.interfaceID, clickedComponent.staticID, clickedComponent.dynamicID, y, height,
            tostring(rawText)))
    end
    local text = rawText and TextClean.plain(rawText)

    -- First, an option named by the click, preferring the longest so that "No" doesn't beat "Not now".
    local options = openOptions.line.options
    local namedIndex, namedLength = nil, 0
    for index, option in ipairs(options) do
        -- The menu entry names an option when it is the option or ends with it as whole words.
        local inEntry = entryText == option
            or (#entryText > #option and entryText:sub(-#option - 1) == " " .. option)
        if (option == text or inEntry) and #option > namedLength then
            namedIndex, namedLength = index, #option
        end
    end
    if namedIndex then return namedIndex end
    -- If the click names no option, fall back to the one option whose label lies within the clicked row, using
    -- positions read now because the list is laid out again after its text arrives.
    if clickedComponent.interfaceID ~= openOptions.interfaceID then return nil end
    -- If more than one option lies in the row, none is picked. So rowIndex is nil until an option is found in the
    -- row, then that option's number, and false once a second one is found.
    local rowIndex = nil
    for _, label in ipairs(openOptions.readLabels()) do
        local middle = label.y + label.height / 2
        if middle >= y and middle <= y + height then
            for index, option in ipairs(options) do
                if option == label.text then rowIndex = rowIndex == nil and index or false end
            end
        end
    end
    if Dev.log and not rowIndex then
        local parts = {}
        for _, label in ipairs(openOptions.readLabels()) do parts[#parts + 1] = label.y .. "='" .. label.text .. "'" end
        Dev.log("no option at that row; labels now: " .. table.concat(parts, " | "))
    end
    return rowIndex or nil
end

-- The game ignores number keys while the player is typing, so a key press only counts as a pick if the box closes
-- within a few server ticks of it.
local KEY_PICK_TICKS = 3
-- The last number key pressed while an options box was up, as its options line, the option's number and the server
-- tick it was pressed at. It is nil once taken.
local keyPick = nil

-- Remembers a number key pressed while an options box was up.
function OptionPicks.keyPressed(line, index, tick)
    keyPick = { line = line, index = index, at = tick }
end

-- When the options box closes, forgets the number key's pick and returns the option's number if the key was pressed
-- for this box's line and in time, or nil otherwise.
function OptionPicks.takeKey(line, tick)
    local pick = keyPick
    keyPick = nil
    if pick ~= nil and pick.line == line and tick - pick.at <= KEY_PICK_TICKS then return pick.index end
    return nil
end

return OptionPicks
