-- Reads the chat heads a dialogue box shows, so the chat head panels can draw them. It also works out the speakers'
-- names for boxes that only identify who is talking by their heads.

local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local OptionButtons = require("src/game/option_buttons")
local InterfaceText = require("src/game/interface_text")

local DialogueHeads = {}

local get = InterfaceText.get
local playerName = GamePlayer.name
local NPC_HEAD, PLAYER_HEAD = ui.ModelType.NPC_HEAD, ui.ModelType.PLAYER_HEAD

-- Returns the heads shown in a speech box as plain values for the chat head panels.
-- Copying the game's own objects onto the plugin's models crashed the game, so only plain values are passed on.
function DialogueHeads.read(spec)
    local heads = {}
    for _, staticID in ipairs(spec.headIDs) do
        local control = get(spec.interfaceID, staticID)
        local hiddenHere = control ~= nil and OptionButtons.hidesHead(spec.interfaceID, staticID)
        if control ~= nil and (control.visibleGlobal == true or hiddenHere) then
            local modelType = control.modelType
            local kind = modelType == PLAYER_HEAD and "player" or modelType == NPC_HEAD and "npc" or nil
            if kind ~= nil then
                local modelID = control.modelID1
                heads[#heads + 1] = { kind = kind, npcID = modelID, values = { modelType = modelType,
                    id = kind == "player" and -1 or modelID, anim = control.animID, view = control.viewDistance,
                    ortho = control.orthographic == true } }
            end
        end
    end
    return heads
end

-- Splits the heads between the NPC panel and the player panel, so two NPCs talking together face each other.
function DialogueHeads.sortForPanels(heads, panels)
    local hasPlayer = false
    for _, head in ipairs(heads) do
        if head.kind == "player" then hasPlayer = true end
    end
    local npcs = 0
    for _, head in ipairs(heads) do
        local panel = head.kind
        if panel == "npc" then
            npcs = npcs + 1
            if npcs == 2 and not hasPlayer then panel = "player" end
        end
        local list = panels[panel] or {}
        panels[panel] = list
        list[#list + 1] = head.values
    end
end

local function readNpcName(npcID)
    return config.NPC.FromID(npcID).name
end

-- An NPC's display name, looked up once per NPC, or nil.
-- Some NPCs have the placeholder name "null", so that is treated as having no name.
local npcNames = {}
local function npcName(npcID)
    local known = npcNames[npcID]
    if known ~= nil then return known or nil end
    local ok, name = pcall(readNpcName, npcID)
    name = ok and TextClean.plain(name) or ""
    if name == "" or name:lower() == "null" then name = false end
    npcNames[npcID] = name
    return name or nil
end

-- Works out who is speaking in a box that shows no name, from the names of its heads.
function DialogueHeads.speaker(heads)
    local names, onlyPlayer = {}, #heads > 0
    for _, head in ipairs(heads) do
        local name = head.kind == "player" and playerName() or npcName(head.npcID)
        if name ~= nil and name ~= "" then names[#names + 1] = name end
        if head.kind ~= "player" then onlyPlayer = false end
    end
    if #names == 0 then return nil end
    local speaker = #names == 1 and names[1]
        or table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
    return speaker, onlyPlayer and "player" or "npc", names
end

-- Tells whether the heads for the panels have changed since the last check, so the panels only update on a change.
local headsSignature = nil
local function headsPart(parts, list)
    for _, head in ipairs(list or {}) do
        parts[#parts + 1] = ("%s,%s,%s,%s,%s"):format(tostring(head.modelType), tostring(head.id),
            tostring(head.anim), tostring(head.view), tostring(head.ortho))
    end
end
function DialogueHeads.changed(panels, dialogueShowing)
    local parts = { tostring(dialogueShowing), "npc" }
    headsPart(parts, panels.npc)
    parts[#parts + 1] = "player"
    headsPart(parts, panels.player)
    local signature = table.concat(parts, ";")
    if signature == headsSignature then return false end
    headsSignature = signature
    return true
end

return DialogueHeads
