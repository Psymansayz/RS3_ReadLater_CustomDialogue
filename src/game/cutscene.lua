-- Whether a cutscene is playing, read from the game.

local GameIDs = require("src/game/game_ids")
local Dev = require("src/dev")

local Cutscene = {}

Cutscene.playing = false
Cutscene.onChanged = nil -- called when a cutscene starts or ends

-- Most cutscenes set flags in one player variable, which is read again whenever it changes. Cutscenes told in still
-- pictures don't, so they count while their interface is open.
local CUTSCENE_VAR, IMAGE_SEQUENCE = GameIDs.variable("CUTSCENE_VAR"), GameIDs.interface("IMAGE_SEQUENCE")

local flaggedByVariable, pictureSceneOpen = false, false

local function setPlaying()
    local playing = flaggedByVariable or pictureSceneOpen
    if playing == Cutscene.playing then return end
    Cutscene.playing = playing
    Cutscene.onChanged()
end

-- Reads the game's cutscene flags to tell whether a cutscene is playing now.
function Cutscene.read()
    local status = GameIDs.playerValue("CUTSCENE_STATUS")
    local hidesInterface = GameIDs.playerValue("CUTSCENE_HIDETOPLEVELFEATURES")
    local keepsInterface = GameIDs.playerValue("CUTSCENE_KEEP_UI")
    -- If a flag's variable is missing, it counts as unset.
    flaggedByVariable = (status == 1 or hidesInterface == 1) and keepsInterface ~= 1
    if Dev.log then
        Dev.log(("cutscene flags: status %s, hides the interface %s, keeps it %s"):format(tostring(status),
            tostring(hidesInterface), tostring(keepsInterface)))
    end
    setPlaying()
end

-- Reads the flags again when the game reports that their variable changed.
function Cutscene.onVarTransmit(variableID)
    -- If the game has no cutscene variable, the flags are read only at load.
    if variableID == CUTSCENE_VAR then Cutscene.read() end
end

-- Checks once per server tick whether a cutscene told in pictures is open.
function Cutscene.onServerTick()
    -- If the game has no picture cutscene interface, never count one as open.
    local open = IMAGE_SEQUENCE ~= nil and ui.Interfaces:GetInterface(IMAGE_SEQUENCE) ~= nil
    if open == pictureSceneOpen then return end
    pictureSceneOpen = open
    if Dev.log then Dev.log("cutscene interface " .. (open and "open" or "closed")) end
    setPlaying()
end

return Cutscene
