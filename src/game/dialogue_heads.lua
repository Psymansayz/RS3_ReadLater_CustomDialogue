-- Reads the chat heads a dialogue box shows, so the chat head panels can draw them. It also works out the speakers'
-- names for boxes that only identify who is talking by their heads.
--
-- The heads pass through three layers of state, each as flat values. DialogueHeads.read fills the box layer (box*)
-- with the heads of one speech box. DialogueHeads.addToSides copies the box layer into the frame layer (frame*),
-- which gathers the heads of every box read this frame onto the NPC's and the player's side. DialogueHeads.takeChange
-- compares the frame layer with the last layer (last*), the heads as last reported, and makes the frame the last
-- when they differ. DialogueHeads.sides turns the last layer into tables for the chat head panels.

local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local OptionButtons = require("src/game/option_buttons")

local DialogueHeads = {}

local NPC_HEAD, PLAYER_HEAD = ui.ModelType.NPC_HEAD, ui.ModelType.PLAYER_HEAD

-- The values kept for each head: its model type, model id, animation, view distance and whether it is orthographic.
-- Head number n keeps them at (n - 1) * FIELDS_PER_HEAD plus the field's place below.
local FIELDS_PER_HEAD = 5
local MODEL_TYPE = 1 -- which also tells the player's head from an NPC's
local MODEL_ID = 2 -- for an NPC's head the NPC's id, which names it, and -1 for the player's
local ANIMATION = 3
local VIEW_DISTANCE = 4
local ORTHOGRAPHIC = 5

-- The heads of the box last read, kept as flat values because the box is read every frame and they rarely change.
local boxHeadCount, boxNpcCount = 0, 0
local boxHeadValues = {} -- FIELDS_PER_HEAD values per head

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
                boxHeadValues[at + MODEL_TYPE] = modelType
                -- A player head's model id means nothing.
                boxHeadValues[at + MODEL_ID] = modelType == PLAYER_HEAD and -1 or component.modelID1
                boxHeadValues[at + ANIMATION] = component.animID
                boxHeadValues[at + VIEW_DISTANCE] = component.viewDistance
                boxHeadValues[at + ORTHOGRAPHIC] = component.orthographic == true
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
        local fromOffset = (index - 1) * FIELDS_PER_HEAD
        local side = boxHeadValues[fromOffset + MODEL_TYPE] == PLAYER_HEAD and "player" or "npc"
        -- In a box of NPCs only, the second one takes the player's side.
        if side == "npc" then
            npcs = npcs + 1
            if npcs == 2 and boxNpcCount == boxHeadCount then side = "player" end
        end
        -- Copies the head's values to the end of its side.
        local sideValues, toOffset = frameHeads[side], frameCounts[side] * FIELDS_PER_HEAD
        for field = 1, FIELDS_PER_HEAD do sideValues[toOffset + field] = boxHeadValues[fromOffset + field] end
        frameCounts[side] = frameCounts[side] + 1
    end
end

-- Each NPC's display name by its id, looked up once per NPC. An NPC found to have no name is kept as false, so it
-- isn't looked up again.
local npcNames = {}

-- An NPC's display name, or nil if it has none.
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

-- Works out who is speaking in the box last read, which shows no name, from the names of its heads. It returns
-- three values: the speaker's name (several joined as "A, B and C"), the line's role ("player" when no head is an
-- NPC's, otherwise "npc") and the list of the separate names. With no named head it returns nil.
function DialogueHeads.speaker()
    local names = {}
    for index = 1, boxHeadCount do
        local at = (index - 1) * FIELDS_PER_HEAD
        local player = boxHeadValues[at + MODEL_TYPE] == PLAYER_HEAD
        local name = player and GamePlayer.name or npcName(boxHeadValues[at + MODEL_ID])
        if name ~= nil then names[#names + 1] = name end
    end
    if #names == 0 then return nil end
    local speaker = #names == 1 and names[1]
        or table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
    local role = boxNpcCount == 0 and "player" or "npc"
    return speaker, role, names
end

-- Whether a side has the same heads this frame as at the last change.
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
-- It is called every frame a box is read or has just gone, because it also records the frame: this frame's tables
-- become the last change's and the old ones are reused.
function DialogueHeads.takeChange(boxRead)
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
                heads[index] = { modelType = list[at + MODEL_TYPE], modelID = list[at + MODEL_ID],
                    animationID = list[at + ANIMATION], viewDistance = list[at + VIEW_DISTANCE],
                    orthographic = list[at + ORTHOGRAPHIC] }
            end
            sides[side] = heads
        end
    end
    return sides
end

return DialogueHeads
