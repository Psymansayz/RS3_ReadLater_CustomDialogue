-- Capture's debug hooks (Capture.debug), debug builds only: what capture reads from the game's
-- interfaces, logged to the console (ALT + `).

local CaptureDebug = {}

function CaptureDebug.log(message)
    print("[read_later] " .. message)
end

-- The game's interface names that look like documents': holding one of these words and none of the excluded ones
-- (DOCSCAN, to bring src/data/document_windows.lua up to date after a game update). A name taken off that list on
-- purpose goes in DOCUMENT_EXCLUDE, so it isn't reported again.
local DOCUMENT_WORDS = { "BOOK", "SCROLL", "PARCHMENT", "LETTER", "JOURNAL", "DIARY", "TOME" }
-- (ARCH_JOURNAL, the archaeology journal, and FMC_JOURNAL_..., are game menus rather than books)
local DOCUMENT_EXCLUDE = { "ABILITY_BOOK", "SPELLBOOK", "TOPLEVEL", "DROPDOWN", "TOOLTIP", "BOOKCASE", "SCROLLBAR",
    "ARCH_JOURNAL", "FMC_JOURNAL" }

local function containsAny(name, words)
    for _, word in ipairs(words) do
        if name:find(word, 1, true) then return true end
    end
    return false
end

-- Those not watched (watched: name -> true), as "NAME (id)", sorted. (The game's id table is the boundary: iterating
-- id.Interface yields number -> name, though indexing it by name gives the number.)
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

-- TEMPORARY: every component of a document window, as it shows the second server tick after it opens (once its
-- text has come), so windows read wrongly can get a layout of their own: "DOCLAYOUT|<window> <static> <name>
-- <type> <shown or hidden> x,y wxh '<raw text>'", dynamic children as "<static>.<dynamic>". Once per opening.
local TEXT_SHOWN = 120
local layoutPolls = {} -- interfaceID -> server ticks since it opened
-- TEMPORARY (Native +): each part's sprite, font, colour and head camera, read where the part has them, with the
-- game's name for the sprite or font if it has one: " sprite 8124=NAME font 494=NAME rgba E3D7CFFF head 2150".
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
