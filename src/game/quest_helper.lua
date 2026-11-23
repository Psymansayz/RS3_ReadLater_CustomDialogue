-- Quest Helper (another plugin) marks the option a quest step wants in the game's options box (CHOICE_V2; read the
-- same way in the overlay and FREM boxes, whose option texts have the same names): a filled rectangle it makes beside
-- the option's text, in the text's parent, at the text's place and size, in a dynamic category of its own
-- (HIGHLIGHT_CATEGORY, from its source: src/render/widgethighlight.lua, version 0.3.0), its colour pulsing. With the
-- game's box replaced, that box is hidden under ours, so its highlights are read here and shown on our own options
-- instead (src/ui/pass_through.lua, with "Show Quest Helper highlights" on).
-- Quest Helper exposes nothing to read its wanted options from (its main.lua returns nothing), so its highlights are
-- the only signal; without Quest Helper there are none.

local QuestHelper = {}

local HIGHLIGHT_CATEGORY = 224

-- Quest Helper's highlight on one option text, if it has one: its colour (0xRRGGBBAA).
local function highlightOn(text)
    local parent = text.parent
    if parent == nil or text.visibleGlobal ~= true then return nil end
    local found = nil
    parent:IterateDynamicComponents(function(child)
        if child.categoryID == HIGHLIGHT_CATEGORY and child.hidden ~= true and child.x == text.x
            and child.y == text.y then
            found = child.rgba
            return true -- (found: stop)
        end
        return false
    end)
    return found
end

-- The options Quest Helper highlights in the game's options box interfaceID now: { option index -> colour }, or nil
-- for none (no box, a box whose option texts aren't known, or nothing highlighted). optionIDs: the box's option texts'
-- static ids, top first (capture's spec.optionIDs, as OptionButtons.liveInterface gives them). The game's components
-- are the boundary: one that can't be read counts as not highlighted.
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
