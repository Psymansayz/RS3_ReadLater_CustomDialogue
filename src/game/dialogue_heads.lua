-- Reads the chat heads a dialogue box shows, so the chat head panels can draw them. It also works out the speakers'
-- names for boxes that only identify who is talking by their heads.

local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local OptionButtons = require("src/game/option_buttons")

local DialogueHeads = {}

local NPC_HEAD, PLAYER_HEAD = ui.ModelType.NPC_HEAD, ui.ModelType.PLAYER_HEAD

-- The values kept for each head: its model type, model id, animation, view distance and whether it is orthographic.
local FIELDS_PER_HEAD = 5

-- The heads of the box last read, kept as flat values because the box is read every frame and they rarely change.
local boxHeadCount, boxNpcCount = 0, 0
local boxHeadValues = {} -- FIELDS_PER_HEAD values per head, the first telling the player's head from an NPC's

-- The heads for each side read this frame and those at the last change, as flat values (FIELDS_PER_HEAD per head).
local frameHeads, frameCounts = { npc = {}, player = {} }, { npc = 0, player = 0 }
local lastHeads, lastCounts = { npc = {}, player = {} }, { npc = 0, player = 0 }
local lastBoxRead = nil -- whether a box was read at the last change

-- Reads the heads shown in a speech box, as plain values for the chat head panels and for naming the speakers.
-- Copying the game's own objects onto the plugin's models crashed the game, so only plain values are passed on.
function DialogueHeads.read(spec)
    boxHeadCount, boxNpcCount = 0, 0
    for _, staticID in ipairs(spec.headIDs) do
        local component = ui.Interfaces:GetComponent(spec.interfaceID, staticID)
        -- If a head part is missing, skip it.
        if component ~= nil
            and (component.visibleGlobal == true or OptionButtons.hidesHead(spec.interfaceID, staticID)) then
            local modelType = component.modelType
            if modelType == PLAYER_HEAD or modelType == NPC_HEAD then
                boxHeadCount = boxHeadCount + 1
                if modelType == NPC_HEAD then boxNpcCount = boxNpcCount + 1 end
                local at = (boxHeadCount - 1) * FIELDS_PER_HEAD
                boxHeadValues[at + 1] = modelType
                -- A player head's model id means nothing.
                boxHeadValues[at + 2] = modelType == PLAYER_HEAD and -1 or component.modelID1
                boxHeadValues[at + 3], boxHeadValues[at + 4] = component.animID, component.viewDistance
                boxHeadValues[at + 5] = component.orthographic == true
            end
        end
    end
end

-- Clears the heads read for each side this frame, before the boxes add theirs.
function DialogueHeads.beginFrame()
    frameCounts.npc, frameCounts.player = 0, 0
end

-- Adds the heads last read to this frame's sides, split so two NPCs talking together face each other.
function DialogueHeads.addToSides()
    local npcs = 0
    for index = 1, boxHeadCount do
        local side = boxHeadValues[(index - 1) * FIELDS_PER_HEAD + 1] == PLAYER_HEAD and "player" or "npc"
        if side == "npc" then
            npcs = npcs + 1
            if npcs == 2 and boxNpcCount == boxHeadCount then side = "player" end
        end
        local sideValues, toOffset = frameHeads[side], frameCounts[side] * FIELDS_PER_HEAD
        local fromOffset = (index - 1) * FIELDS_PER_HEAD
        for field = 1, FIELDS_PER_HEAD do sideValues[toOffset + field] = boxHeadValues[fromOffset + field] end
        frameCounts[side] = frameCounts[side] + 1
    end
end

-- An NPC's display name, looked up once per NPC.
local npcNames = {}
local function npcName(npcID)
    local known = npcNames[npcID]
    if known ~= nil then return known or nil end
    local npc = config.NPC.FromID(npcID)
    -- If the game can't give the NPC's config, or names it "null", it has no name.
    local name = TextClean.plain(npc and npc.name)
    if name == "" or name:lower() == "null" then name = false end
    npcNames[npcID] = name
    return name or nil
end

-- Works out who is speaking in the box last read, which shows no name, from the names of its heads.
function DialogueHeads.speaker()
    local names = {}
    for index = 1, boxHeadCount do
        local at = (index - 1) * FIELDS_PER_HEAD
        local player = boxHeadValues[at + 1] == PLAYER_HEAD
        local name = player and GamePlayer.name or npcName(boxHeadValues[at + 2])
        if name ~= nil then names[#names + 1] = name end
    end
    if #names == 0 then return nil end
    local speaker = #names == 1 and names[1]
        or table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
    return speaker, boxNpcCount == 0 and "player" or "npc", names
end

local function sameSide(side)
    local count = frameCounts[side]
    if count ~= lastCounts[side] then return false end
    local now, before = frameHeads[side], lastHeads[side]
    for index = 1, count * FIELDS_PER_HEAD do
        if now[index] ~= before[index] then return false end
    end
    return true
end

-- Whether the heads, or whether a box was read, changed since the last change, which this frame then becomes.
function DialogueHeads.changed(boxRead)
    if boxRead == lastBoxRead and sameSide("npc") and sameSide("player") then
        return false
    end
    lastBoxRead = boxRead
    frameHeads, lastHeads = lastHeads, frameHeads
    frameCounts, lastCounts = lastCounts, frameCounts
    return true
end

-- The heads at the last change as a list of plain values per side, leaving out a side with none.
function DialogueHeads.sides()
    local sides = {}
    for side, list in pairs(lastHeads) do
        local count = lastCounts[side]
        if count > 0 then
            local heads = {}
            for index = 1, count do
                local at = (index - 1) * FIELDS_PER_HEAD
                heads[index] = { modelType = list[at + 1], modelID = list[at + 2], animationID = list[at + 3],
                    viewDistance = list[at + 4], orthographic = list[at + 5] }
            end
            sides[side] = heads
        end
    end
    return sides
end

return DialogueHeads
