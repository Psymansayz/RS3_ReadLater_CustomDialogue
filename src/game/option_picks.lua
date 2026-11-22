-- Which option the player picked from an options box: by clicking it (in the game's box, or on one of its buttons
-- moved under the reader), or by a number key.

local OptionButtons = require("src/game/option_buttons")
local TextClean = require("src/data/text_clean")

local OptionPicks = {}

OptionPicks.log = nil -- function(message): debug builds' log (set by src/debug/debug.lua)

-- Which option of the open choice (Capture's openChoice: { interfaceID, line, readLabels }) a click picked: its
-- index, or nil.
function OptionPicks.fromClick(entry, openChoice)
    local entryText = TextClean.plain(entry.fullText)
    -- (the clicked component is the game's: read guarded)
    local ok, clicked, interfaceID, staticID, y, height, text = pcall(function()
        local component = entry.componentData.component
        local content = component.type == ui.ComponentType.LABEL and component.content or nil
        return component, component.interfaceID, component.staticID, component.xyGlobal.y, component.height,
            content
    end)
    if OptionPicks.log then
        local dynamicID = ok and pcall(function() return clicked.dynamicID end) and clicked.dynamicID or "?"
        OptionPicks.log(("click while choosing: '%s' on %s/%s (dynamic %s) y=%s height=%s text=%s"):format(
            tostring(entryText), tostring(ok and interfaceID), tostring(ok and staticID), tostring(dynamicID),
            tostring(ok and y), tostring(ok and height), tostring(ok and text)))
    end
    text = ok and text and TextClean.plain(text) or nil

    -- 0. One of the game's option buttons moved into the reader (Settings > pick options in the reader).
    local moved = ok and OptionButtons.indexOf(clicked) or nil
    if moved then return moved end

    -- 1. The clicked label is the option, or the menu entry's text is (or ends with) it; the
    -- longest such option wins, so "No" doesn't beat "Not now".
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
    -- 2. The one option whose label sits within the clicked component's rows (an option's button).
    -- Workaround: the list is laid out again after its text arrives, so positions from when it was
    -- captured can be stale: they are read now. A click spanning several options is left to the
    -- next-line match.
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
    if OptionPicks.log and not within then
        local parts = {}
        for _, label in ipairs(openChoice.readLabels()) do parts[#parts + 1] = label.y .. "='" .. label.text .. "'" end
        OptionPicks.log("no option at that row; labels now: " .. table.concat(parts, " | "))
    end
    return within or nil
end

-- Workaround: the game ignores a number key while the player types in the chatbox or a text field, and that
-- can't be told from the key itself; so in an options box that doesn't show its picked button pressed (the full-screen
-- one: a box that does tells the pick itself, Capture's pickPressed), a number key pressed with options up only counts
-- as their pick once the box goes within KEY_PICK_TICKS server ticks of it (the game answering it). Whichever comes
-- first of that, a click on an option and the player's next line saying one, picks.
local KEY_PICK_TICKS = 3
local keyPick = nil -- { line, index, at (the server tick) }

-- A number key pressed with an options line's box up (tick: the server tick now).
function OptionPicks.keyPressed(line, index, tick)
    keyPick = { line = line, index = index, at = tick }
end

-- The options box gone: the number key's pick for its line (taken: forgotten), if it was pressed in time; or nil.
function OptionPicks.takeKey(line, tick)
    local pick = keyPick
    keyPick = nil
    if pick ~= nil and pick.line == line and tick - pick.at <= KEY_PICK_TICKS then return pick.index end
    return nil
end

return OptionPicks
