-- Whether a cutscene is playing, read from the game.

local GameIDs = require("src/game/game_ids")
local InterfaceText = require("src/game/interface_text")

local Cutscene = {}

Cutscene.playing = false
Cutscene.onChanged = nil -- function(playing): a cutscene started or ended (set by main.lua)
Cutscene.log = nil -- function(message): debug builds' log (set by src/debug/debug.lua)

-- A cutscene plays while the game holds one of these flags in CUTSCENE_VAR: CUTSCENE_STATUS (set by full cutscenes) or
-- CUTSCENE_HIDETOPLEVELFEATURES (the game hiding its own interfaces: seen in every cutscene so far, and alone with
-- CUTSCENE_AID_OLD in one told in dialogue boxes that left STATUS unset), unless CUTSCENE_KEEP_UI asks for the
-- interface to stay (not seen set yet). The game transmits the whole CUTSCENE_VAR, so a change of it is when the flags
-- are read (Cutscene.onVarTransmit).
-- Cutscenes that don't set CUTSCENE_VAR: one told in still pictures (IMAGE_SEQUENCE, seen in game replaying
-- "Opening cutscene"). One counts while its interface is open, checked once per server tick (Cutscene.poll).
-- (Both looked up when first needed, so the windows can read Cutscene.playing without it.)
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

-- Whether a cutscene is playing now, read from the game's flags (unknown counts as none).
function Cutscene.read()
    local status = GameIDs.playerValue("CUTSCENE_STATUS")
    local hidesInterface = GameIDs.playerValue("CUTSCENE_HIDETOPLEVELFEATURES")
    local keepsInterface = GameIDs.playerValue("CUTSCENE_KEEP_UI")
    varSet = (status == 1 or hidesInterface == 1) and keepsInterface ~= 1
    if Cutscene.log then
        Cutscene.log(("cutscene flags: status %s, hides the interface %s, keeps it %s"):format(tostring(status),
            tostring(hidesInterface), tostring(keepsInterface)))
    end
    update()
end

-- Event.VarTransmit's variable id: the flags read again when they changed.
function Cutscene.onVarTransmit(variableID)
    resolve()
    if variableID == CUTSCENE_VAR then Cutscene.read() end
end

-- Once per server tick: whether a cutscene told in pictures is open.
function Cutscene.poll()
    resolve()
    local open = IMAGE_SEQUENCE ~= nil and InterfaceText.isLoaded(IMAGE_SEQUENCE)
    if open == interfaceOpen then return end
    interfaceOpen = open
    if Cutscene.log then Cutscene.log("cutscene interface " .. (open and "open" or "closed")) end
    update()
end

return Cutscene
