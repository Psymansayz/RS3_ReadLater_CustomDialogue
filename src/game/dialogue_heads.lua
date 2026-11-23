-- The chat heads a dialogue box shows, read from its head models for the chat head panels and Native + (as plain
-- values), and the names of a box that names its speakers only by its heads.

local GamePlayer = require("src/game/player")
local TextClean = require("src/data/text_clean")
local OptionButtons = require("src/game/option_buttons")
local InterfaceText = require("src/game/interface_text")

local DialogueHeads = {}

local get = InterfaceText.get
local playerName = GamePlayer.name
local NPC_HEAD, PLAYER_HEAD = ui.ModelType.NPC_HEAD, ui.ModelType.PLAYER_HEAD

-- The heads shown in a speech box (counting those hidden under the reader, OptionButtons.hidesHead), as
-- { kind = "npc" / "player", values }: each model's plain values, for the chat head panels.
-- Workaround: copying the game's engine objects onto the plugin's models crashed the game; so only plain values
-- are passed on, never the game's own objects.
function DialogueHeads.read(spec)
    local heads = {}
    for _, staticID in ipairs(spec.headIDs) do
        local control = get(spec.interfaceID, staticID)
        local hiddenHere = control ~= nil and OptionButtons.hidesHead(spec.interfaceID, staticID)
        if control ~= nil and (control.visibleGlobal == true or hiddenHere) then
            local values = { modelType = control.modelType, id = control.modelID1, anim = control.animID,
                view = control.viewDistance, ortho = control.orthographic == true }
            if values.modelType == PLAYER_HEAD then
                heads[#heads + 1] = { kind = "player", values = values }
            elseif values.modelType == NPC_HEAD then
                heads[#heads + 1] = { kind = "npc", values = values }
            end
        end
    end
    return heads
end

-- Every head in the box (DialogueHeads.read) added to panels, by the chat head panel it goes to ({ npc, player }:
-- lists of the models' plain values). Which panel each head goes to: by its type, except that in a box of NPCs only
-- (two talking at once, CHAT_V2_PAIR) the second goes to the player's panel, so the two face each other; any more
-- stay with the first.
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
        -- (the player's own head: the local player, -1; the box's id is an index into the box's players)
        local values = head.values
        list[#list + 1] = { modelType = values.modelType, id = values.modelType == PLAYER_HEAD and -1 or values.id,
            anim = values.anim, view = values.view, ortho = values.ortho }
    end
end

local function readNpcName(npcID)
    return config.NPC.FromID(npcID).name
end

-- An NPC's display name from the game's data, or nil. Kept by NPC id once looked up (a display name doesn't change
-- during a session): id -> name, or false for none.
-- Workaround: NPCs without a real name (some quest stand-ins) carry the placeholder "null": no name.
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

-- The speakers of a box that never shows a name (spec.namedByHeads): its heads' names, joined ("Scrambles and
-- Snotgut"), the role (the player only if theirs is the only head) and the names; nil if none has a name.
function DialogueHeads.speaker(heads)
    local names, onlyPlayer = {}, #heads > 0
    for _, head in ipairs(heads) do
        local name = head.kind == "player" and playerName() or npcName(head.values.id)
        if name ~= nil and name ~= "" then names[#names + 1] = name end
        if head.kind ~= "player" then onlyPlayer = false end
    end
    if #names == 0 then return nil end
    local speaker = #names == 1 and names[1]
        or table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
    return speaker, onlyPlayer and "player" or "npc", names
end

-- Whether the heads for the panels (sortForPanels) or whether dialogue shows changed since the chat head panels were
-- last told (DialogueHeads.takeChange, after each frame's read): they're told only then, not on every read. (Until
-- the first read they have nothing to show, as they start.)
local headsSignature, headsChanged = nil, false
local function headsPart(parts, list)
    for _, head in ipairs(list or {}) do
        parts[#parts + 1] = ("%s,%s,%s,%s,%s"):format(tostring(head.modelType), tostring(head.id),
            tostring(head.anim), tostring(head.view), tostring(head.ortho))
    end
end
function DialogueHeads.noteChange(panels, dialogueShowing)
    local heads = panels
    if (heads.npc == nil or #heads.npc == 0) and (heads.player == nil or #heads.player == 0) then
        -- (no heads, as on every read with no box up: no signature to build)
        local signature = dialogueShowing and "true" or "false"
        if signature ~= headsSignature then headsSignature, headsChanged = signature, true end
        return
    end
    local parts = { tostring(dialogueShowing), "npc" }
    headsPart(parts, panels.npc)
    parts[#parts + 1] = "player"
    headsPart(parts, panels.player)
    local signature = table.concat(parts, ";")
    if signature ~= headsSignature then headsSignature, headsChanged = signature, true end
end
function DialogueHeads.takeChange()
    local changed = headsChanged
    headsChanged = false
    return changed
end

return DialogueHeads
