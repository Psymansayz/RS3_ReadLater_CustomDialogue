-- Reads the highlights that Quest Helper, another plugin, draws on the option a quest step wants in the game's options
-- box. When the game's box is hidden under ours, these highlights are shown on our own options instead. Quest Helper
-- offers no other way to learn which option it wants, so its highlight rectangles are the only signal.

local QuestHelper = {}

local HIGHLIGHT_CATEGORY = 224 -- the category id Quest Helper gives its highlights

-- Returns two values: Quest Helper's highlight at an option label's place in the label's parent, and its colour.
-- An option that isn't shown, or has no highlight, gives nil.
local function highlightAt(handle, staticID)
    local optionLabel = handle:GetComponent(staticID)
    if optionLabel.visibleGlobal ~= true then return nil end
    local x, y = optionLabel.x, optionLabel.y
    local found, colour = nil, nil
    -- The highlight is a dynamic child of the label's parent. The callback returns true to stop the game's iterator
    -- at the highlight, and false to carry on to the next child.
    optionLabel.parent:IterateDynamicComponents(function(child)
        if child.categoryID == HIGHLIGHT_CATEGORY and child.hidden ~= true and child.x == x and child.y == y then
            found, colour = child, child.rgba
            return true
        end
        return false
    end)
    return found, colour
end

-- The options Quest Helper highlights in an options box, as two tables, one from option number to colour and one to
-- the highlight itself. With no option highlighted it returns nil.
function QuestHelper.highlights(interfaceID, optionIDs)
    -- If the box's option labels are unknown, report no highlights.
    if optionIDs == nil then return nil end
    local handle = ui.Interfaces:GetInterface(interfaceID)
    local colours, highlights = {}, {}
    for index, staticID in ipairs(optionIDs) do
        -- If reading an option fails, as while the game changes its parts, count it as not highlighted.
        local ok, highlight, colour = pcall(highlightAt, handle, staticID)
        if ok and highlight ~= nil then colours[index], highlights[index] = colour, highlight end
    end
    if next(colours) == nil then return nil end
    return colours, highlights
end

-- Reads a highlight's colour, as a function so the read can be guarded.
local function readColour(highlight)
    return highlight.rgba
end

-- A highlight's colour now, as it pulses.
function QuestHelper.colourOf(highlight)
    -- If the highlight can't be read any more, return nil.
    local ok, colour = pcall(readColour, highlight)
    return ok and colour or nil
end

return QuestHelper
