-- Capture's debug hooks, used only in debug builds. They log what capture and the document readers find in the game's
-- interfaces to the console (ALT + `).

local Dev = require("src/dev")
local InterfaceText = require("src/game/interface_text")

local CaptureDebug = {}

-- Switches for the logs that answered a question once and are kept off until the next one.
CaptureDebug.logLabelNames = false -- LABELNAMES: the game's names for the labels of boxes read from every label
CaptureDebug.logLayouts = false    -- DOCLAYOUT: every part of each dialogue box as it first shows

-- Words that make an interface name look like a document, used to spot new books after a game update.
local DOCUMENT_WORDS = { "BOOK", "SCROLL", "PARCHMENT", "LETTER", "JOURNAL", "DIARY", "TOME" }
-- Names that contain those words but aren't books or hold no text, so they aren't reported.
local DOCUMENT_EXCLUDE = { "ABILITY_BOOK", "SPELLBOOK", "TOPLEVEL", "DROPDOWN", "TOOLTIP", "BOOKCASE", "SCROLLBAR",
    "ARCH_JOURNAL", "FMC_JOURNAL", "NXTWT_BOOK" }

local function containsAny(name, words)
    for _, word in ipairs(words) do
        if name:find(word, 1, true) then return true end
    end
    return false
end

-- The interfaces named like documents that the plugin doesn't watch yet, sorted by name.
function CaptureDebug.unlistedDocuments(watched)
    local found = {}
    pcall(function()
        for interfaceID, name in pairs(id.Interface) do
            name = tostring(name)
            if not watched[name] and containsAny(name, DOCUMENT_WORDS) and not containsAny(name, DOCUMENT_EXCLUDE) then
                found[#found + 1] = name .. " (" .. tostring(interfaceID) .. ")"
            end
        end
    end)
    table.sort(found)
    return found
end

-- Logs where each label of an unverified layout sits, once for each distinct view.
local layouts = {} -- the last signature logged for each interface
function CaptureDebug.layout(spec, labels)
    if #labels == 0 then return end
    local parts = {}
    for _, label in ipairs(labels) do parts[#parts + 1] = label.staticID .. "='" .. label.text .. "'" end
    local signature = table.concat(parts, " | ")
    if layouts[spec.interfaceID] == signature then return end
    layouts[spec.interfaceID] = signature
    Dev.log(spec.name .. " (" .. spec.interfaceID .. ") layout: " .. signature)
end

-- Logs a document window's parts by the game's names, once per session, to help find its next page arrow.
local MAX_PART_ID = 200
local listedParts = {} -- the interfaces already listed
function CaptureDebug.documentParts(spec)
    if listedParts[spec.interfaceID] then return end
    listedParts[spec.interfaceID] = true
    local names = {}
    for staticID = 0, MAX_PART_ID do
        local ok, name = pcall(function() return id.Component.FromID((spec.interfaceID << 16) | staticID) end)
        if ok and name ~= nil and tostring(name) ~= "" then names[#names + 1] = staticID .. "=" .. tostring(name) end
    end
    Dev.log("document " .. spec.name .. " parts: " .. (#names > 0 and table.concat(names, ", ") or "none"))
end

-- Logs the game's names for the labels of a box read by scanning every label, once per box, so that it can be read by
-- name instead.
local labelNamesLogged = {}
local function constantName(constants, value)
    local ok, name = pcall(function() return constants.FromID(value) end)
    if not ok or name == nil or name == "" then return nil end
    return tostring(name)
end
function CaptureDebug.labelNames(interface, allLabels, isContent)
    if not CaptureDebug.logLabelNames or labelNamesLogged[interface] then return end
    labelNamesLogged[interface] = true
    local interfaceName = constantName(id.Interface, interface) or tostring(interface)
    for _, label in ipairs(allLabels) do
        local name = constantName(id.Component, (interface << 16) | label.staticID)
            or (interfaceName .. " static " .. label.staticID)
        Dev.log(("LABELNAMES|%s|%s|static %d|%s|%s"):format(interfaceName,
            label.dynamic and ("dynamic child of " .. name) or name, label.staticID,
            isContent(label.text) and "read" or "skipped", label.text:sub(1, 40)))
    end
end

-- Logs every component of a dialogue box once per session, to learn layouts not yet known.
local TEXT_SHOWN = 120
local layoutPolls = {} -- how many times each interface has been looked at while loaded
-- Describes each part's sprite, font, colour and head camera, with the game's names for them.
local function named(constants, value)
    local ok, name = pcall(function() return constants.FromID(value) end)
    return value .. "=" .. ((ok and name ~= nil) and tostring(name) or "?")
end
local function appearance(component)
    local parts = {}
    local function add(read)
        local ok, text = pcall(read)
        if ok and text ~= nil then parts[#parts + 1] = text end
    end
    add(function()
        local sprite = component.spriteID
        if sprite ~= nil and sprite >= 0 then return "sprite " .. named(id.Sprite, sprite) end
    end)
    add(function()
        local font = component.font
        if font ~= nil and font >= 0 then return "font " .. named(id.Font, font) end
    end)
    add(function() return ("rgba %08X"):format(component.rgba) end)
    add(function()
        local distance = component.viewDistance
        if distance ~= nil then return ("head %s ortho %s"):format(distance, tostring(component.orthographic)) end
    end)
    return #parts > 0 and (" " .. table.concat(parts, " ")) or ""
end
local function describe(component)
    local raw = component.content
    local text = type(raw) == "string" and raw ~= "" and (" '" .. raw:sub(1, TEXT_SHOWN) .. "'") or ""
    local at = component.xyGlobal
    local shown = component.visibleGlobal and "shown" or "hidden"
    return ("type %s %s %d,%d %dx%d%s%s"):format(tostring(component.type), shown, at.x, at.y, component.width,
        component.height, appearance(component), text)
end
local function documentLayout(spec)
    local polls = (layoutPolls[spec.interfaceID] or 0) + 1
    layoutPolls[spec.interfaceID] = polls
    if polls ~= 2 then return end
    local out = {}
    local function line(text) out[#out + 1] = "[read_later] DOCLAYOUT|" .. spec.name .. " " .. text end
    for staticID = 0, MAX_PART_ID do
        local ok, component = pcall(function() return ui.Interfaces:GetComponent(spec.interfaceID, staticID) end)
        if ok and component ~= nil then
            local okName, name = pcall(function() return id.Component.FromID((spec.interfaceID << 16) | staticID) end)
            local okText, text = pcall(describe, component)
            line(staticID .. " " .. tostring(okName and name or "?") .. " " .. (okText and text or "?"))
            pcall(function()
                component:IterateDynamicComponents(function(child)
                    local okChild, childText = pcall(describe, child)
                    line(("%d.%s %s"):format(staticID, tostring(child.dynamicID), okChild and childText or "?"))
                    return false
                end)
            end)
        end
    end
    for _, text in ipairs(out) do print(text) end
end

-- Logs the parts of each loaded dialogue box, given every box capture reads.
function CaptureDebug.boxLayouts(boxes)
    if not CaptureDebug.logLayouts then return end
    for _, spec in ipairs(boxes) do
        if InterfaceText.isLoaded(spec.interfaceID) then documentLayout(spec) end
    end
end

return CaptureDebug
