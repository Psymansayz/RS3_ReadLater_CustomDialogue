-- Whether a cutscene is playing, read from the game.

local GameIDs = require("src/game/game_ids")
local Dev = require("src/dev")

local Cutscene = {}

Cutscene.playing = false -- Whether a cutscene is playing now.
Cutscene.onChanged = nil -- Set by main.lua, and called when a cutscene starts or ends.

-- A cutscene is known in two ways. Cutscene.read looks at three of the game's player values, and it is run again
-- whenever the game reports that the player variable named CUTSCENE_VAR changed. Cutscenes told in still pictures
-- aren't found that way, so one also counts while the IMAGE_SEQUENCE interface is open.
local CUTSCENE_VAR = GameIDs.variable("CUTSCENE_VAR")
local IMAGE_SEQUENCE = GameIDs.interface("IMAGE_SEQUENCE")

local flaggedByVariable = false -- whether the player values read last said a cutscene is playing
local pictureSceneOpen = false -- whether the picture cutscene interface was open at the last server tick

-- Works out whether a cutscene is playing from both signs and reports a change.
local function updatePlaying()
    local playing = flaggedByVariable or pictureSceneOpen
    if playing == Cutscene.playing then return end
    Cutscene.playing = playing
    Cutscene.onChanged()
end

-- Reads the game's cutscene flags to tell whether a cutscene is playing now. One is playing when its status is set
-- or it hides the interface, unless it is one that keeps the interface.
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
    updatePlaying()
end

-- Reads the flags again when the game reports that the cutscene variable changed.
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
    updatePlaying()
end

return Cutscene
