-- Helpers for reading text from the game's interfaces, shared by dialogue capture (src/game/capture.lua) and document
-- reading (src/game/documents.lua). Parts that are missing, or belong to an interface that isn't loaded, read as nil.

local GameIDs = require("src/game/game_ids")
local TextClean = require("src/data/text_clean")

local InterfaceText = {}

-- Text a label shows before its real text arrives, which is ignored.
local PLACEHOLDERS = { ["Name"] = true, ["(Text)"] = true, ["X"] = true }
InterfaceText.PLACEHOLDERS = PLACEHOLDERS

-- Looks up a part's id in a box's interface by its name, or nil if the game doesn't know it.
local function partID(spec, part)
    return part ~= nil and GameIDs.staticID(spec.name .. "__" .. part) or nil
end

local MAX_SCAN_ID = 120

local function getComponent(interfaceID, staticID)
    return ui.Interfaces:GetComponent(interfaceID, staticID)
end

local function isVisibleLabel(component)
    return component.type == ui.ComponentType.LABEL and component.visibleGlobal == true
end

-- Returns a visible label's text, position and height, or nil if it isn't a visible label.
local function visibleLabel(component)
    if not isVisibleLabel(component) then return nil end
    local position = component.xyGlobal
    return component.content, position.x, position.y, component.height
end

local collected = nil -- The dynamic children found so far.
local function collectChild(child)
    collected = collected or {}
    collected[#collected + 1] = child
    return false
end

local function iterateChildren(component)
    component:IterateDynamicComponents(collectChild)
end

-- Returns a component's dynamic children, or nil if it has none.
-- Some components can't list their children at all, so the call is guarded.
local function dynamicChildren(component)
    collected = nil
    pcall(iterateChildren, component)
    local children = collected
    collected = nil
    return children
end

-- Returns the part if it is visible, or nil.
local function shownComponent(interfaceID, staticID)
    local component = getComponent(interfaceID, staticID)
    if component ~= nil and component.visibleGlobal == true then return component end
    return nil
end

-- Whether any of a layer's dynamic children is visible, such as a button's pressed look.
local function childShown(layer)
    for _, child in ipairs(dynamicChildren(layer) or {}) do
        if child.visibleGlobal == true then return true end
    end
    return false
end

-- Finds the visible label at a part or among its dynamic children.
local function findLabel(interfaceID, staticID)
    local component = getComponent(interfaceID, staticID)
    if component == nil then return nil end
    if isVisibleLabel(component) then return component end
    local children = dynamicChildren(component)
    if children == nil then return nil end
    for _, child in ipairs(children) do
        if isVisibleLabel(child) then return child end
    end
    return nil
end

-- Cleans label text, remembering recent results because the same labels are read again and again.
local PLAIN_MEMO_SIZE = 500
local plainMemo, plainMemoCount = {}, 0
local function plainOf(raw)
    local text = plainMemo[raw]
    if text == nil then
        text = TextClean.plain(raw)
        if plainMemoCount >= PLAIN_MEMO_SIZE then plainMemo, plainMemoCount = {}, 0 end
        plainMemo[raw], plainMemoCount = text, plainMemoCount + 1
    end
    return text
end

-- Returns a visible label's cleaned and raw text, or nil if there is nothing real to read.
local function labelText(interfaceID, staticID)
    local label = findLabel(interfaceID, staticID)
    if label == nil then return nil end
    local raw = label.content
    local text = plainOf(raw)
    if text == "" or PLACEHOLDERS[text] then return nil end
    return text, raw
end

local function isLoaded(interfaceID)
    return ui.Interfaces:GetInterface(interfaceID) ~= nil
end

-- Lists the part ids that exist in an interface, and whether it was loaded to look in.
local function scanParts(interfaceID, lastStaticID, maxGap)
    local parts = {}
    local handle = ui.Interfaces:GetInterface(interfaceID)
    if handle == nil then return parts, false end
    local gap = 0
    for staticID = 0, lastStaticID or MAX_SCAN_ID do
        if handle:GetComponent(staticID) ~= nil then
            parts[#parts + 1], gap = staticID, 0
        else
            gap = gap + 1
            if maxGap ~= nil and gap > maxGap then break end
        end
    end
    return parts, true
end

-- Each dialogue box's parts, found the first time it is loaded and kept, since a box's static parts can't change
-- while the plugin runs.
local existingParts = {}

local function partsOf(interfaceID)
    local parts = existingParts[interfaceID]
    if parts == nil then
        local loaded
        parts, loaded = scanParts(interfaceID)
        if loaded then existingParts[interfaceID] = parts end
    end
    return parts
end

-- Describes a visible label's text and position, or returns nil if it shows nothing.
local function labelEntry(component, staticID)
    local raw, x, y, height = visibleLabel(component)
    if raw == nil then return nil end
    local text = plainOf(raw)
    if text == "" then return nil end
    return { staticID = staticID, text = text, raw = raw, x = x, y = y, height = height }
end

-- Returns a visible label's cleaned text, without reading its place, or nil if it shows nothing.
local function visibleText(component)
    if not isVisibleLabel(component) then return nil end
    local text = plainOf(component.content)
    if text == "" then return nil end
    return text
end

-- Collects every visible label in an interface in reading order, apart from the parts to skip. A label that is a
-- dynamic child of its part is marked `dynamic`.
local function visibleLabels(interfaceID, skip)
    local labels = {}
    local function add(component, staticID, dynamic)
        local entry = labelEntry(component, staticID)
        if entry ~= nil then
            entry.dynamic = dynamic
            labels[#labels + 1] = entry
        end
    end
    local handle = ui.Interfaces:GetInterface(interfaceID)
    if handle == nil then return labels end
    for _, staticID in ipairs(partsOf(interfaceID)) do
        if not (skip and skip[staticID]) then
            local component = handle:GetComponent(staticID)
            if component ~= nil then
                add(component, staticID)
                local children = dynamicChildren(component)
                if children then
                    for _, child in ipairs(children) do add(child, staticID, true) end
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

InterfaceText.partID = partID
InterfaceText.getComponent = getComponent
InterfaceText.shownComponent = shownComponent
InterfaceText.childShown = childShown
InterfaceText.visibleLabel = visibleLabel
InterfaceText.dynamicChildren = dynamicChildren
InterfaceText.findLabel = findLabel
InterfaceText.plainOf = plainOf
InterfaceText.labelText = labelText
InterfaceText.isLoaded = isLoaded
InterfaceText.scanParts = scanParts
InterfaceText.partsOf = partsOf
InterfaceText.visibleLabels = visibleLabels
InterfaceText.labelEntry = labelEntry
InterfaceText.visibleText = visibleText

return InterfaceText
