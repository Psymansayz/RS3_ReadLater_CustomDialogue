-- Reads the highlights that Quest Helper, another plugin, draws on the option a quest step wants in the game's options
-- box. When the game's box is hidden under ours, these highlights are shown on our own options instead. Quest Helper
-- offers no other way to learn which option it wants, so its highlight rectangles are the only signal.

local QuestHelper = {}

local HIGHLIGHT_CATEGORY = 224

local function idsOf(control)
    local dynamicID = control.dynamicID
    return control.interfaceID, control.staticID, (dynamicID ~= nil and dynamicID >= 0) and dynamicID or -1
end

-- An option text's parent and place, or nil while the text isn't shown.
local function readText(handle, staticID)
    local text = handle:GetComponent(staticID)
    if text == nil or text.visibleGlobal ~= true or text.parent == nil then return nil end
    return text.parent, text.x, text.y
end

-- The shown option texts grouped by parent, so each parent is searched once. The game can call two different
-- components equal, so parents are told apart by their ids.
local function groupTexts(handle, optionIDs)
    local groups = {}
    for index, staticID in ipairs(optionIDs) do
        local ok, parent, x, y = pcall(readText, handle, staticID)
        local okIds, interfaceID, staticPart, dynamicPart = false, nil, nil, nil
        if ok and parent ~= nil then okIds, interfaceID, staticPart, dynamicPart = pcall(idsOf, parent) end
        if okIds then
            local group = nil
            for _, other in ipairs(groups) do
                if other.interfaceID == interfaceID and other.staticID == staticPart
                    and other.dynamicID == dynamicPart then
                    group = other
                    break
                end
            end
            if group == nil then
                group = { parent = parent, interfaceID = interfaceID, staticID = staticPart, dynamicID = dynamicPart }
                groups[#groups + 1] = group
            end
            group[#group + 1] = { index = index, x = x, y = y }
        end
    end
    return groups
end

-- Looks through one parent's dynamic children once for highlights at its option texts.
local function searchGroup(group, colours, highlights)
    group.parent:IterateDynamicComponents(function(child)
        if child.categoryID == HIGHLIGHT_CATEGORY and child.hidden ~= true then
            for _, text in ipairs(group) do
                if colours[text.index] == nil and child.x == text.x and child.y == text.y then
                    colours[text.index], highlights[text.index] = child.rgba, child
                end
            end
        end
        return false
    end)
end

-- The options Quest Helper highlights in an options box, as tables from option number to colour and to the highlight
-- itself, or nil for none.
function QuestHelper.highlights(interfaceID, optionIDs)
    if interfaceID == nil or optionIDs == nil then return nil end
    local handle = ui.Interfaces:GetInterface(interfaceID)
    if handle == nil then return nil end
    local colours, highlights = {}, {}
    for _, group in ipairs(groupTexts(handle, optionIDs)) do
        pcall(searchGroup, group, colours, highlights)
    end
    if next(colours) == nil then return nil end
    return colours, highlights
end

local function readColour(highlight)
    return highlight.rgba
end

-- A highlight's colour now, as it pulses, or nil if it can't be read.
function QuestHelper.colourOf(highlight)
    local ok, colour = pcall(readColour, highlight)
    return ok and colour or nil
end

return QuestHelper
