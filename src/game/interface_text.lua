-- Reading text from the game's interfaces, shared by the dialogue boxes (src/game/capture.lua) and the documents
-- (src/game/documents.lua). The game's components are read directly: a part that's missing, or of an interface that
-- isn't loaded, reads nil.

local GameIDs = require("src/game/game_ids")
local TextClean = require("src/data/text_clean")

local InterfaceText = {}

-- What a label shows before its text arrives: such reads are skipped.
local PLACEHOLDERS = { ["Name"] = true, ["(Text)"] = true, ["X"] = true }
InterfaceText.PLACEHOLDERS = PLACEHOLDERS

-- A part's static id within a box's interface, from its name ("CHAT_V2_LEFT" and "TITLE_TEXT": the game's
-- CHAT_V2_LEFT__TITLE_TEXT), or nil if the game doesn't know it.
local function partID(spec, part)
    return part ~= nil and GameIDs.staticID(spec.name .. "__" .. part) or nil
end

local MAX_SCAN_ID = 120

local function get(interface, staticID)
    return ui.Interfaces:GetComponent(interface, staticID)
end

local function isVisibleLabel(component)
    return component.type == ui.ComponentType.LABEL and component.visibleGlobal == true
end

-- A visible label's raw content, position and height, read at once; nil if it isn't a visible label.
local function visibleLabel(component)
    if not isVisibleLabel(component) then return nil end
    local position = component.xyGlobal
    return component.content, position.x, position.y, component.height
end

local collected = nil -- the dynamic children collectChild has found, made only once there is one
local function collectChild(child)
    collected = collected or {}
    collected[#collected + 1] = child
    return false
end

local function iterateChildren(component)
    component:IterateDynamicComponents(collectChild)
end

-- A component's dynamic children, or nil if it has none.
-- Some of the game's components have no IterateDynamicComponents at all (seen in game on the dialogue boxes'
-- parts as a box changes), so the call is guarded: such a component has no children.
local function dynamicChildren(component)
    collected = nil
    pcall(iterateChildren, component)
    local children = collected
    collected = nil
    return children
end

-- The part at staticID if it shows (visibleGlobal), or nil.
local function shows(interface, staticID)
    local component = get(interface, staticID)
    if component ~= nil and component.visibleGlobal == true then return component end
    return nil
end

-- Whether one of a layer's dynamic children shows (an option's or continue button's HIT layer: its pressed sprite).
local function childShown(layer)
    for _, child in ipairs(dynamicChildren(layer) or {}) do
        if child.visibleGlobal == true then return true end
    end
    return false
end

-- The visible label at staticID, or the first visible label among its dynamic children.
local function findLabel(interface, staticID)
    local component = get(interface, staticID)
    if component == nil then return nil end
    if isVisibleLabel(component) then return component end
    local children = dynamicChildren(component)
    if children == nil then return nil end
    for _, child in ipairs(children) do
        if isVisibleLabel(child) then return child end
    end
    return nil
end

-- A label's text cleaned (TextClean.plain), each raw text once: a box's labels are read again on every poll, mostly
-- unchanged, so cleaning them again each time was wasted. Started over past PLAIN_MEMO_SIZE texts.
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

-- Clean text of a visible label and its raw content, or nil if missing, hidden or a placeholder.
local function labelText(interface, staticID)
    local label = findLabel(interface, staticID)
    if label == nil then return nil end
    local raw = label.content
    local text = plainOf(raw)
    if text == "" or PLACEHOLDERS[text] then return nil end
    return text, raw
end

local function isLoaded(interface)
    return ui.Interfaces:GetInterface(interface) ~= nil
end

-- The static ids that exist in a loaded interface, of 0..last (MAX_SCAN_ID if nil), stopping after maxGap missing
-- in a row (never if nil).
local function scanParts(interface, last, maxGap)
    local parts = {}
    local handle = ui.Interfaces:GetInterface(interface)
    if handle == nil then return parts end
    local gap = 0
    for staticID = 0, last or MAX_SCAN_ID do
        if handle:GetComponent(staticID) ~= nil then
            parts[#parts + 1], gap = staticID, 0
        else
            gap = gap + 1
            if maxGap ~= nil and gap > maxGap then break end
        end
    end
    return parts
end

-- A dialogue box's parts (scanParts), looked up once per opening rather than on every read: interfaceID ->
-- { staticID... }. Forgotten when the box is closed (forgetParts), so one opened again is looked at afresh.
local existingParts = {}

function InterfaceText.partsKnown(interface)
    return existingParts[interface] ~= nil
end

function InterfaceText.forgetParts(interface)
    existingParts[interface] = nil
end

local function partsOf(interface)
    local parts = existingParts[interface]
    if parts == nil then
        parts = scanParts(interface)
        existingParts[interface] = parts
    end
    return parts
end

-- A visible label's { staticID, text (cleaned), raw, x, y, height }, or nil if it isn't one or shows nothing.
local function labelEntry(component, staticID)
    local raw, x, y, height = visibleLabel(component)
    if raw == nil then return nil end
    local text = plainOf(raw)
    if text == "" then return nil end
    return { staticID = staticID, text = text, raw = raw, x = x, y = y, height = height }
end

-- Every visible label in an interface (its existing static ids, partsOf, and their dynamic children),
-- skipping the static ids in `skip`, as labelEntry gives them, in reading order.
local function visibleLabels(interface, skip)
    local labels = {}
    local function add(component, staticID)
        labels[#labels + 1] = labelEntry(component, staticID)
    end
    local handle = ui.Interfaces:GetInterface(interface)
    if handle == nil then return labels end
    for _, staticID in ipairs(partsOf(interface)) do
        if not (skip and skip[staticID]) then
            local component = handle:GetComponent(staticID)
            if component ~= nil then
                add(component, staticID)
                local children = dynamicChildren(component)
                if children then
                    for _, child in ipairs(children) do add(child, staticID) end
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
InterfaceText.get = get
InterfaceText.shows = shows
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

return InterfaceText
