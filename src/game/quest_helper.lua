-- Reads the highlights that Quest Helper, another plugin, draws on the option a quest step wants in the game's options
-- box. When the game's box is hidden under ours, these highlights are shown on our own options instead. Quest Helper
-- offers no other way to learn which option it wants, so its highlight rectangles are the only signal.

local QuestHelper = {}

local HIGHLIGHT_CATEGORY = 224

-- The colour of Quest Helper's highlight on one option text, or nil.
local function highlightOn(text)
    local parent = text.parent
    if parent == nil or text.visibleGlobal ~= true then return nil end
    local found = nil
    parent:IterateDynamicComponents(function(child)
        if child.categoryID == HIGHLIGHT_CATEGORY and child.hidden ~= true and child.x == text.x
            and child.y == text.y then
            found = child.rgba
            return true -- stop looking
        end
        return false
    end)
    return found
end

-- The options Quest Helper highlights in an options box, as a table from option number to colour, or nil for none.
function QuestHelper.highlights(interfaceID, optionIDs)
    if interfaceID == nil or optionIDs == nil then return nil end
    local handle = ui.Interfaces:GetInterface(interfaceID)
    if handle == nil then return nil end
    local found = nil
    for index, staticID in ipairs(optionIDs) do
        local ok, colour = pcall(function()
            local text = handle:GetComponent(staticID)
            return text ~= nil and highlightOn(text) or nil
        end)
        if ok and colour ~= nil then
            found = found or {}
            found[index] = colour
        end
    end
    return found
end

return QuestHelper
