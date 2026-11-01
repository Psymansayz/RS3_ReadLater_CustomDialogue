-- Capture's debug hooks (Capture.debug), debug builds only: what capture reads from the game's
-- interfaces, logged to the console (ALT + `), and the scan that finds document interfaces by name.

local CaptureDebug = {}

function CaptureDebug.log(message)
    print("[read_later] " .. message)
end

-- The scan behind src/data/document_interfaces.lua: every interface whose id.Interface name has one of
-- these words in it and none of the excluded ones, beyond those already watched, as { interfaceID, name }.
-- Each one missing from the saved list is printed as a line to paste into it.
local DOCUMENT_WORDS = { "BOOK", "SCROLL", "PARCHMENT", "LETTER", "JOURNAL", "DIARY", "TOME" }
local DOCUMENT_EXCLUDE = { "ABILITY_BOOK", "SPELLBOOK", "TOPLEVEL", "DROPDOWN", "TOOLTIP", "BOOKCASE", "SCROLLBAR" }

local function containsAny(name, words)
    for _, word in ipairs(words) do
        if string.find(name, word, 1, true) then return true end
    end
    return false
end

function CaptureDebug.documentScan(watched)
    local found = {}
    pcall(function()
        -- (iterating id.Interface yields number -> name; either order is accepted)
        for k, v in pairs(id.Interface) do
            local value, name = k, v
            if type(k) ~= "number" then value, name = v, k end
            name = tostring(name)
            if type(value) == "number" and not watched[value]
                and containsAny(name, DOCUMENT_WORDS) and not containsAny(name, DOCUMENT_EXCLUDE) then
                found[#found + 1] = { interfaceID = value, name = name }
            end
        end
    end)
    table.sort(found, function(a, b) return a.interfaceID < b.interfaceID end)
    for _, spec in ipairs(found) do
        CaptureDebug.log(("document interface not in src/data/document_interfaces.lua:    [%d] = true, -- %s"):format(
            spec.interfaceID, spec.name))
    end
    return found
end

-- Where each label of a layout not yet verified sits, once per distinct view, to pin the layout down.
local layouts = {} -- interfaceID -> signature last logged
function CaptureDebug.layout(spec, labels)
    if #labels == 0 then return end
    local parts = {}
    for _, label in ipairs(labels) do parts[#parts + 1] = label.staticID .. "='" .. label.text .. "'" end
    local signature = table.concat(parts, " | ")
    if layouts[spec.interfaceID] == signature then return end
    layouts[spec.interfaceID] = signature
    CaptureDebug.log(spec.name .. " (" .. spec.interfaceID .. ") layout: " .. signature)
end

-- The font, line height and colour of a dialogue box's text (kind: "speaker", "text" or "option"), once
-- per box and kind: what the reader's defaults were matched to.
local styles = {} -- "interfaceID:kind" -> true once logged
function CaptureDebug.style(interfaceID, kind, label)
    if label == nil then return end
    local key = tostring(interfaceID) .. ":" .. kind
    if styles[key] then return end
    styles[key] = true
    pcall(function()
        local fontID = label.font
        local name = nil
        -- (iterating id.Font yields number -> name, though indexing it by name gives the number)
        for k, v in pairs(id.Font) do
            if k == fontID and type(v) == "string" then name = v end
            if v == fontID and type(k) == "string" then name = k end
        end
        local size = nil
        pcall(function()
            local font = config.Font.FromID(fontID)
            size = font:GetStringHeightAndLineCount("A", 1000, font.baseline, false, false, false)
        end)
        CaptureDebug.log(("native style: box %s %s: font %s (%s), line height %s, colour %08X, shadow %s"):format(
            tostring(interfaceID), kind, tostring(fontID), tostring(name), tostring(size), label.rgba or 0,
            tostring(label.isShadowed)))
    end)
end

return CaptureDebug
