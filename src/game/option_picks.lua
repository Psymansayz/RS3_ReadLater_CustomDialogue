-- Works out which option the player picked from an options box, whether by clicking it in the game's box, clicking one
-- of its buttons moved under the reader, or pressing a number key.

local Dev = require("src/dev")
local OptionButtons = require("src/game/option_buttons")
local TextClean = require("src/data/text_clean")

local OptionPicks = {}

-- The number of the option a click picked in the open choice, or nil.
function OptionPicks.fromClick(entry, openChoice)
    local entryText = TextClean.plain(entry.fullText)
    local ok, clicked, interfaceID, staticID, y, height, text = pcall(function()
        local component = entry.componentData.component
        local content = component.type == ui.ComponentType.LABEL and component.content or nil
        return component, component.interfaceID, component.staticID, component.xyGlobal.y, component.height,
            content
    end)
    if Dev.log then
        local dynamicID = ok and pcall(function() return clicked.dynamicID end) and clicked.dynamicID or "?"
        Dev.log(("click while choosing: '%s' on %s/%s (dynamic %s) y=%s height=%s text=%s"):format(
            tostring(entryText), tostring(ok and interfaceID), tostring(ok and staticID), tostring(dynamicID),
            tostring(ok and y), tostring(ok and height), tostring(ok and text)))
    end
    text = ok and text and TextClean.plain(text) or nil

    -- First, one of the game's option buttons moved into the reader.
    local moved = ok and OptionButtons.indexOf(clicked) or nil
    if moved then return moved end

    -- Next, an option named by the click, preferring the longest so that "No" doesn't beat "Not now".
    local options = openChoice.line.options
    local named, namedLength = nil, 0
    for index, option in ipairs(options) do
        local inEntry = entryText ~= nil and (entryText == option
            or (#entryText > #option and entryText:sub(-#option - 1) == " " .. option))
        if (option == text or inEntry) and #option > namedLength then
            named, namedLength = index, #option
        end
    end
    if named then return named end
    -- Last, the one option whose label lies within the clicked row, using positions read now because the list is
    -- laid out again after its text arrives.
    if not ok or interfaceID ~= openChoice.interfaceID then return nil end
    local within = nil
    for _, label in ipairs(openChoice.readLabels()) do
        local middle = label.y + label.height / 2
        if middle >= y and middle <= y + height then
            for index, option in ipairs(options) do
                if option == label.text then within = within == nil and index or false end
            end
        end
    end
    if Dev.log and not within then
        local parts = {}
        for _, label in ipairs(openChoice.readLabels()) do parts[#parts + 1] = label.y .. "='" .. label.text .. "'" end
        Dev.log("no option at that row; labels now: " .. table.concat(parts, " | "))
    end
    return within or nil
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
