-- Helpers for reading text from the game's interfaces, shared by the modules in src/game.

local GameIDs = require("src/game/game_ids")
local TextClean = require("src/data/text_clean")

local InterfaceText = {}

-- Text a label shows before its real text arrives, which is ignored.
InterfaceText.PLACEHOLDERS = { ["Name"] = true, ["(Text)"] = true, ["X"] = true }

-- Looks up a part's id in a box's interface by its name. A nil part, or one the game doesn't know, gives nil.
function InterfaceText.partID(spec, part)
    return part ~= nil and GameIDs.staticID(spec.name .. "__" .. part) or nil
end

-- Returns four values for a component that is a visible label: its raw text, its x and y on screen and its height.
-- Any other component gives nil.
function InterfaceText.labelContentAndPlace(component)
    if not (component.type == ui.ComponentType.LABEL and component.visibleGlobal == true) then return nil end
    local position = component.xyGlobal
    return component.content, position.x, position.y, component.height
end

local collected = nil -- the dynamic children found so far by the listing in progress, or nil before the first
local EMPTY = {} -- returned for a component without dynamic children, and never written to

-- Takes one dynamic child from the game's iterator. Returning false makes the iterator carry on to the next child,
-- where true would stop it.
local function collectChild(child)
    collected = collected or {}
    collected[#collected + 1] = child
    return false
end

-- Returns a component's dynamic children.
function InterfaceText.dynamicChildren(component)
    collected = nil
    local iterate = component.IterateDynamicComponents
    -- If the component can't list children, as dynamic children can't, return none.
    if iterate then iterate(component, collectChild) end
    return collected or EMPTY
end

-- Returns a part's component if it is visible, and nil otherwise.
function InterfaceText.shownComponent(interfaceID, staticID)
    local component = ui.Interfaces:GetComponent(interfaceID, staticID)
    return component ~= nil and component.visibleGlobal == true and component or nil
end

-- Whether any of a layer's dynamic children is visible, such as a button's pressed look.
function InterfaceText.childShown(layer)
    for _, child in ipairs(InterfaceText.dynamicChildren(layer)) do
        if child.visibleGlobal == true then return true end
    end
    return false
end

-- Returns the component of the visible label at a part: the part itself, or the first of its dynamic children that
-- is one.
function InterfaceText.labelComponent(interfaceID, staticID)
    local component = ui.Interfaces:GetComponent(interfaceID, staticID)
    -- If the part doesn't exist, there is no label.
    if component == nil then return nil end
    if component.type == ui.ComponentType.LABEL and component.visibleGlobal == true then return component end
    for _, child in ipairs(InterfaceText.dynamicChildren(component)) do
        if child.type == ui.ComponentType.LABEL and child.visibleGlobal == true then return child end
    end
    return nil
end

-- Cleans label text, remembering recent results because the same labels are read again and again.
local PLAIN_MEMO_SIZE = 500
local plainMemo, plainMemoCount = {}, 0
function InterfaceText.plainOf(raw)
    local text = plainMemo[raw]
    if text == nil then
        text = TextClean.plain(raw)
        if plainMemoCount >= PLAIN_MEMO_SIZE then plainMemo, plainMemoCount = {}, 0 end
        plainMemo[raw], plainMemoCount = text, plainMemoCount + 1
    end
    return text
end

-- Returns the cleaned and the raw text of the visible label at a part. An empty label, or one still holding a
-- placeholder, gives nil.
function InterfaceText.labelText(interfaceID, staticID)
    local label = InterfaceText.labelComponent(interfaceID, staticID)
    -- If the part has no visible label, there is no text.
    if label == nil then return nil end
    local raw = label.content
    local text = InterfaceText.plainOf(raw)
    if text == "" or InterfaceText.PLACEHOLDERS[text] then return nil end
    return text, raw
end

local MAX_SCAN_ID = 120 -- the highest part id scanned in a box

-- Lists the part ids that exist in a loaded interface. Both other parameters are optional: lastStaticID is the highest
-- id looked at (MAX_SCAN_ID without it), and maxGap ends the scan early after more than that many missing ids in a
-- row (without it the scan always runs to the last id).
function InterfaceText.scanParts(interfaceID, lastStaticID, maxGap)
    local parts = {}
    local handle = ui.Interfaces:GetInterface(interfaceID)
    local gap = 0
    for staticID = 0, lastStaticID or MAX_SCAN_ID do
        if handle:GetComponent(staticID) ~= nil then
            parts[#parts + 1] = staticID
            gap = 0
        else
            gap = gap + 1
            if maxGap ~= nil and gap > maxGap then break end
        end
    end
    return parts
end

-- Each box's part ids, scanned once since its static parts can't change.
local existingParts = {}

-- The part ids that exist in a box's interface, which must be loaded the first time it is asked for.
function InterfaceText.partsOf(interfaceID)
    existingParts[interfaceID] = existingParts[interfaceID] or InterfaceText.scanParts(interfaceID)
    return existingParts[interfaceID]
end

-- Describes a component that is a visible label with text, as a table of its part id, cleaned and raw text, place
-- on screen and height. This table is what the other modules call a label. Anything else gives nil.
function InterfaceText.labelEntry(component, staticID)
    local raw, x, y, height = InterfaceText.labelContentAndPlace(component)
    if raw == nil then return nil end
    local text = InterfaceText.plainOf(raw)
    if text == "" then return nil end
    return { staticID = staticID, text = text, raw = raw, x = x, y = y, height = height }
end

-- Collects a label entry (see labelEntry) for every visible label in an interface, among its parts and their dynamic
-- children, in reading order. skip is an optional set of part ids to leave out. A part that isn't a visible label
-- adds nothing, as its entry is nil.
function InterfaceText.visibleLabels(interfaceID, skip)
    local labels = {}
    local handle = ui.Interfaces:GetInterface(interfaceID)
    for _, staticID in ipairs(InterfaceText.partsOf(interfaceID)) do
        if not (skip and skip[staticID]) then
            local component = handle:GetComponent(staticID)
            -- If a part found by the scan is gone, skip it.
            if component ~= nil then
                labels[#labels + 1] = InterfaceText.labelEntry(component, staticID)
                for _, child in ipairs(InterfaceText.dynamicChildren(component)) do
                    labels[#labels + 1] = InterfaceText.labelEntry(child, staticID)
                end
            end
        end
    end
    -- Reading order is from the top down, and from the left within a row.
    table.sort(labels, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        return a.x < b.x
    end)
    return labels
end

return InterfaceText
