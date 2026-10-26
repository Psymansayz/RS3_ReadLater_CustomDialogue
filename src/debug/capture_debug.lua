-- Capture's debug hooks (Capture.debug), debug builds only: what capture reads from the game's
-- interfaces, logged to the console (ALT + `).

local CaptureDebug = {}

function CaptureDebug.log(message)
    print("[read_later] " .. message)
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
