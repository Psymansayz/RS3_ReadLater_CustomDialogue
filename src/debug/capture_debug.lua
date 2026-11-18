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

-- A document window's parts by the game's names, once per window per session, so the next page arrow of one
-- read generically can be found and added to src/data/document_arrows.lua. (Development only: the release
-- never looks names up.)
local MAX_PART_ID = 200
local listedParts = {} -- interfaceID -> true
function CaptureDebug.documentParts(spec)
    if listedParts[spec.interfaceID] then return end
    listedParts[spec.interfaceID] = true
    local names = {}
    for staticID = 0, MAX_PART_ID do
        local ok, name = pcall(function() return id.Component.FromID((spec.interfaceID << 16) | staticID) end)
        if ok and name ~= nil and tostring(name) ~= "" then names[#names + 1] = staticID .. "=" .. tostring(name) end
    end
    CaptureDebug.log("document " .. spec.name .. " parts: " .. (#names > 0 and table.concat(names, ", ") or "none"))
end

-- TEMPORARY: the part names of every dialogue box that can be continued, once at load, to list each one's continue
-- button by name (option_buttons.lua's KNOWN_CONTINUE) instead of looking names up at run time:
-- "BOXNAMES|<box> (<id>): <static>=<name>, ...".
local CONTINUE_BOXES = { "CHAT_V2_LEFT", "CHAT_V2_RIGHT", "CHAT_V2_LEFT_OVERLAY", "CHAT_V2_RIGHT_OVERLAY",
    "CHAT_V2_PAIR", "CHAT_V3", "CHAT_V3_OVERLAY", "MESBOX_V2", "OBJBOX_V2", "OBJBOX_OVERLAY_V2" }
function CaptureDebug.continueBoxNames()
    for _, box in ipairs(CONTINUE_BOXES) do
        local interfaceID = id.Interface[box]
        local names = {}
        if interfaceID ~= nil and interfaceID >= 0 then
            for staticID = 0, MAX_PART_ID do
                local ok, name = pcall(function() return id.Component.FromID((interfaceID << 16) | staticID) end)
                if ok and name ~= nil and tostring(name) ~= "" then
                    names[#names + 1] = staticID .. "=" .. tostring(name):gsub("^.-__", "")
                end
            end
        end
        CaptureDebug.log(("BOXNAMES|%s (%s): %s"):format(box, tostring(interfaceID),
            #names > 0 and table.concat(names, ", ") or "none"))
    end
end

-- TEMPORARY: every component of a document window, as it shows the second server tick after it opens (once its
-- text has come), so windows read wrongly can get a layout of their own: "DOCLAYOUT|<window> <static> <name>
-- <type> <shown or hidden> x,y wxh '<raw text>'", dynamic children as "<static>.<dynamic>". Once per opening.
local TEXT_SHOWN = 120
local layoutPolls = {} -- interfaceID -> server ticks since it opened
local function describe(component)
    local raw = component.content
    local text = type(raw) == "string" and raw ~= "" and (" '" .. raw:sub(1, TEXT_SHOWN) .. "'") or ""
    local at = component.xyGlobal
    local shown = component.visibleGlobal and "shown" or "hidden"
    return ("type %s %s %d,%d %dx%d%s"):format(tostring(component.type), shown, at.x, at.y, component.width,
        component.height, text)
end
function CaptureDebug.documentLayout(spec)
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
function CaptureDebug.documentClosed(spec)
    layoutPolls[spec.interfaceID] = nil
end

return CaptureDebug
