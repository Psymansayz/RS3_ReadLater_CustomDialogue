-- Reads the chat heads a dialogue box shows, so the chat head panels can draw them. It also works out the speakers'
-- names for boxes that only identify who is talking by their heads.

local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local OptionButtons = require("src/game/option_buttons")
local InterfaceText = require("src/game/interface_text")

local DialogueHeads = {}

local getComponent = InterfaceText.getComponent
local playerName = GamePlayer.name
local NPC_HEAD, PLAYER_HEAD = ui.ModelType.NPC_HEAD, ui.ModelType.PLAYER_HEAD

-- The values kept for each head: its model type, model id, animation, view distance and whether it is orthographic.
local FIELDS_PER_HEAD = 5

-- The heads of the box last read, kept as flat values because the box is read every frame and they rarely change.
local boxHeadCount = 0
local boxKinds, boxNpcIDs, boxHeadValues = {}, {}, {} -- boxHeadValues holds FIELDS_PER_HEAD values per head

-- The heads for each panel read this frame and those at the last change, as flat values (FIELDS_PER_HEAD per head).
local frameHeads, frameCounts = { npc = {}, player = {} }, { npc = 0, player = 0 }
local lastHeads, lastCounts = { npc = {}, player = {} }, { npc = 0, player = 0 }
local lastDialogueShowing = nil
local hasCompared = false -- whether the heads have been checked for a change before

-- Reads the heads shown in a speech box, as plain values for the chat head panels and for naming the speakers.
-- Copying the game's own objects onto the plugin's models crashed the game, so only plain values are passed on.
function DialogueHeads.read(spec)
    boxHeadCount = 0
    for _, staticID in ipairs(spec.headIDs) do
        local control = getComponent(spec.interfaceID, staticID)
        local hiddenHere = control ~= nil and OptionButtons.hidesHead(spec.interfaceID, staticID)
        if control ~= nil and (control.visibleGlobal == true or hiddenHere) then
            local modelType = control.modelType
            local kind = modelType == PLAYER_HEAD and "player" or modelType == NPC_HEAD and "npc" or nil
            if kind ~= nil then
                local modelID = control.modelID1
                boxHeadCount = boxHeadCount + 1
                boxKinds[boxHeadCount], boxNpcIDs[boxHeadCount] = kind, modelID
                local at = (boxHeadCount - 1) * FIELDS_PER_HEAD
                boxHeadValues[at + 1], boxHeadValues[at + 2] = modelType, kind == "player" and -1 or modelID
                boxHeadValues[at + 3], boxHeadValues[at + 4] = control.animID, control.viewDistance
                boxHeadValues[at + 5] = control.orthographic == true
            end
        end
    end
end

-- Starts a frame's heads for the panels, which the boxes read in it then add to.
function DialogueHeads.beginFrame()
    frameCounts.npc, frameCounts.player = 0, 0
end

-- Adds the heads last read to this frame's panels, split so two NPCs talking together face each other.
function DialogueHeads.addToPanels()
    local hasPlayer = false
    for index = 1, boxHeadCount do
        if boxKinds[index] == "player" then hasPlayer = true end
    end
    local npcs = 0
    for index = 1, boxHeadCount do
        local panel = boxKinds[index]
        if panel == "npc" then
            npcs = npcs + 1
            if npcs == 2 and not hasPlayer then panel = "player" end
        end
        local panelValues, toOffset = frameHeads[panel], frameCounts[panel] * FIELDS_PER_HEAD
        local fromOffset = (index - 1) * FIELDS_PER_HEAD
        for field = 1, FIELDS_PER_HEAD do panelValues[toOffset + field] = boxHeadValues[fromOffset + field] end
        frameCounts[panel] = frameCounts[panel] + 1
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

-- Works out who is speaking in the box last read, which shows no name, from the names of its heads.
function DialogueHeads.speaker()
    local names, onlyPlayer = {}, boxHeadCount > 0
    for index = 1, boxHeadCount do
        local player = boxKinds[index] == "player"
        local name = player and playerName or npcName(boxNpcIDs[index])
        if name ~= nil and name ~= "" then names[#names + 1] = name end
        if not player then onlyPlayer = false end
    end
    if #names == 0 then return nil end
    local speaker = #names == 1 and names[1]
        or table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
    return speaker, onlyPlayer and "player" or "npc", names
end

local function samePanel(kind)
    local count = frameCounts[kind]
    if count ~= lastCounts[kind] then return false end
    local now, before = frameHeads[kind], lastHeads[kind]
    for index = 1, count * FIELDS_PER_HEAD do
        if now[index] ~= before[index] then return false end
    end
    return true
end

-- Tells whether this frame's heads, or whether a dialogue box shows, have changed since the last change, so the
-- panels only update on a change.
function DialogueHeads.changed(dialogueShowing)
    if hasCompared and dialogueShowing == lastDialogueShowing and samePanel("npc") and samePanel("player") then
        return false
    end
    hasCompared, lastDialogueShowing = true, dialogueShowing
    frameHeads, lastHeads = lastHeads, frameHeads
    frameCounts, lastCounts = lastCounts, frameCounts
    return true
end

-- The heads at the last change as a list of plain values per panel, leaving out a panel with none.
function DialogueHeads.panels()
    local panels = {}
    for kind, list in pairs(lastHeads) do
        local count = lastCounts[kind]
        if count > 0 then
            local heads = {}
            for index = 1, count do
                local at = (index - 1) * FIELDS_PER_HEAD
                heads[index] = { modelType = list[at + 1], modelID = list[at + 2], animationID = list[at + 3],
                    viewDistance = list[at + 4], orthographic = list[at + 5] }
            end
            panels[kind] = heads
        end
    end
    return panels
end

return DialogueHeads
