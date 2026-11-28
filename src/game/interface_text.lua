-- Helpers for reading text from the game's interfaces, shared by the modules in src/game.

local GameIDs = require("src/game/game_ids")
local TextClean = require("src/data/text_clean")

local InterfaceText = {}

-- Text a label shows before its real text arrives, which is ignored.
InterfaceText.PLACEHOLDERS = { ["Name"] = true, ["(Text)"] = true, ["X"] = true }

-- Looks up a part's id in a box's interface by its name.
function InterfaceText.partID(spec, part)
    return part ~= nil and GameIDs.staticID(spec.name .. "__" .. part) or nil
end

local MAX_SCAN_ID = 120 -- the highest part id scanned in a box

function InterfaceText.getComponent(interfaceID, staticID)
    return ui.Interfaces:GetComponent(interfaceID, staticID)
end

-- Returns a visible label's raw text, position and height.
function InterfaceText.visibleLabel(component)
    if not (component.type == ui.ComponentType.LABEL and component.visibleGlobal == true) then return nil end
    local position = component.xyGlobal
    return component.content, position.x, position.y, component.height
end

local collected = nil -- The dynamic children found so far.
local EMPTY = {} -- returned for a component without dynamic children, and never written to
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

-- Returns the part if it is visible.
function InterfaceText.shownComponent(interfaceID, staticID)
    local component = InterfaceText.getComponent(interfaceID, staticID)
    return component ~= nil and component.visibleGlobal == true and component or nil
end

-- Whether any of a layer's dynamic children is visible, such as a button's pressed look.
function InterfaceText.childShown(layer)
    for _, child in ipairs(InterfaceText.dynamicChildren(layer)) do
        if child.visibleGlobal == true then return true end
    end
    return false
end

-- Finds the visible label at a part or among its dynamic children.
function InterfaceText.findLabel(interfaceID, staticID)
    local component = InterfaceText.getComponent(interfaceID, staticID)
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

-- Returns a visible label's cleaned and raw text.
function InterfaceText.labelText(interfaceID, staticID)
    local label = InterfaceText.findLabel(interfaceID, staticID)
    if label == nil then return nil end
    local raw = label.content
    local text = InterfaceText.plainOf(raw)
    if text == "" or InterfaceText.PLACEHOLDERS[text] then return nil end
    return text, raw
end

function InterfaceText.isLoaded(interfaceID)
    return ui.Interfaces:GetInterface(interfaceID) ~= nil
end

-- Lists the part ids that exist in a loaded interface.
function InterfaceText.scanParts(interfaceID, lastStaticID, maxGap)
    local parts = {}
    local handle = ui.Interfaces:GetInterface(interfaceID)
    local gap = 0
    for staticID = 0, lastStaticID or MAX_SCAN_ID do
        if handle:GetComponent(staticID) ~= nil then
            parts[#parts + 1], gap = staticID, 0
        else
            gap = gap + 1
            if maxGap ~= nil and gap > maxGap then break end
        end
    end
    return parts
end

-- Each box's part ids, scanned once since its static parts can't change.
local existingParts = {}

function InterfaceText.partsOf(interfaceID)
    existingParts[interfaceID] = existingParts[interfaceID] or InterfaceText.scanParts(interfaceID)
    return existingParts[interfaceID]
end

-- Describes a visible label's text and position.
function InterfaceText.labelEntry(component, staticID)
    local raw, x, y, height = InterfaceText.visibleLabel(component)
    if raw == nil then return nil end
    local text = InterfaceText.plainOf(raw)
    if text == "" then return nil end
    return { staticID = staticID, text = text, raw = raw, x = x, y = y, height = height }
end

-- Collects every visible label in an interface, and its parts' dynamic children, in reading order, apart from the
-- parts to skip. A part that isn't a visible label adds nothing, as its entry is nil.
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
    table.sort(labels, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        return a.x < b.x
    end)
    return labels
end

return InterfaceText
