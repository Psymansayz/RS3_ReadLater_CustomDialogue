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

return CaptureDebug
