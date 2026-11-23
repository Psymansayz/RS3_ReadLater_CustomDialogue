-- Whether a cutscene is playing, read from the game.

local GameIDs = require("src/game/game_ids")
local InterfaceText = require("src/game/interface_text")
local Dev = require("src/dev")

local Cutscene = {}

Cutscene.playing = false
Cutscene.onChanged = nil -- called when a cutscene starts or ends

-- Most cutscenes set flags in one player variable, which is read again whenever it changes. Cutscenes told in still
-- pictures don't, so they count while their interface is open; both ids are looked up only when first needed.
local CUTSCENE_VAR, IMAGE_SEQUENCE, resolved = nil, nil, false
local function resolve()
    if resolved then return end
    resolved = true
    CUTSCENE_VAR, IMAGE_SEQUENCE = GameIDs.variable("CUTSCENE_VAR"), GameIDs.interface("IMAGE_SEQUENCE")
end

local varSet, interfaceOpen = false, false

local function update()
    local playing = varSet or interfaceOpen
    if playing == Cutscene.playing then return end
    Cutscene.playing = playing
    if Cutscene.onChanged then Cutscene.onChanged(playing) end
end

-- Reads the game's cutscene flags to tell whether a cutscene is playing now.
function Cutscene.read()
    local status = GameIDs.playerValue("CUTSCENE_STATUS")
    local hidesInterface = GameIDs.playerValue("CUTSCENE_HIDETOPLEVELFEATURES")
    local keepsInterface = GameIDs.playerValue("CUTSCENE_KEEP_UI")
    varSet = (status == 1 or hidesInterface == 1) and keepsInterface ~= 1
    if Dev.log then
        Dev.log(("cutscene flags: status %s, hides the interface %s, keeps it %s"):format(tostring(status),
            tostring(hidesInterface), tostring(keepsInterface)))
    end
    update()
end

-- Reads the flags again when the game reports that their variable changed.
function Cutscene.onVarTransmit(variableID)
    resolve()
    if variableID == CUTSCENE_VAR then Cutscene.read() end
end

-- Checks once per server tick whether a cutscene told in pictures is open.
function Cutscene.poll()
    resolve()
    local open = IMAGE_SEQUENCE ~= nil and InterfaceText.isLoaded(IMAGE_SEQUENCE)
    if open == interfaceOpen then return end
    interfaceOpen = open
    if Dev.log then Dev.log("cutscene interface " .. (open and "open" or "closed")) end
    update()
end

return Cutscene
