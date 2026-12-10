-- "Native +": the custom dialogue box laid out like the game's own box. Each speaker's chat head sits in a head ring,
-- the NPC's on the left and the player's on the right, and the text fills the room between them while keeping the
-- reader's font settings. Each ring is as big as the box allows, up to a share of its width, and reaches up over the
-- title bar when it doesn't fit below it, as the game's rings do.
--
-- As in the game, each head is bigger than its ring and can rise above it. It is cut off only at the top of the window
-- and the foot of the box.
--
-- The game's own ring is made of small pieces that don't scale well, so the plugin draws its own copy from one large
-- image (resources/head_ring.png) behind the head.

local GameIDs = require("src/game/game_ids")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local HeadView = require("src/ui/head_view")
local State = require("src/ui/reader_state")

local NativePlus = {}

-- The ring's size and inset, and the gap before the text, taken from the game's box.
local RING_SIZE = 134
local RING_INSET = 2
local TEXT_GAP = 2
-- The least room kept above a ring that reaches up over the title bar.
local RING_TOP_MARGIN = 12
local HEAD_SCALE = 1.25 -- how much bigger a head's box is than its ring
-- The player's head is framed more closely than an NPC's, so it is shrunk and nudged right to sit as the game's does.
-- The scale multiplies the head's size, and the shift is a share of the ring's size.
local PLAYER_HEAD_SCALE = 1 / 1.35
local PLAYER_SHIFT = 0.12
local MAX_RING_SHARE = 0.25 -- the most of the box's width one ring may take
-- The size of the game's continue button in pixels, which never scales, with the space under it (bottom) and the
-- space kept between it and the text (gap).
local CONTINUE = { width = 80, height = 19, bottom = 2, gap = 2 }
-- The room the text leaves free for the continue button at the foot of the box.
NativePlus.CONTINUE_ROOM = CONTINUE.height + CONTINUE.bottom + CONTINUE.gap

-- The two sides: the left ring and the right ring. They are named after whose head goes there. The game's box for
-- two speakers can show the player's head on either side, but DialogueHeads.addToSides always puts it on the
-- player's side, and puts the second of two NPCs there too. The player's head is placed by hand to look right, so
-- it is kept on the one side.
local SIDES = { "npc", "player" }

-- The continue button's sprites for each look.
local continueSprites = { normal = GameIDs.sprite("RS3_BTN_GAME_DIALOGUE_CONTINUE_0"),
    over = GameIDs.sprite("RS3_BTN_GAME_DIALOGUE_CONTINUE_1"),
    pressed = GameIDs.sprite("RS3_BTN_GAME_DIALOGUE_CONTINUE_2") }

-- Shows the continue button in the right look, matching the game's button under it, including when the player
-- continues with the keyboard.
local function applyContinueLook(continueButton)
    local look = (OptionButtons.continuePressed() or continueButton.pressed) and "pressed"
        or continueButton.over and "over" or "normal"
    local spriteID = continueSprites[look]
    local sprite = continueButton.sprite
    -- If the game has no sprite for this look, keep the one shown.
    if spriteID ~= nil and sprite.spriteID ~= spriteID then sprite.spriteID = spriteID end
end

-- The ring's image, loaded on first use. It is nil until that is tried, false if loading failed, and otherwise the
-- loaded resource.
local ringImage = nil

local function newSprite(parent)
    local sprite = State.PrettyUI.NewComponent(ui.Sprite, parent)
    sprite.isTiling = false
    sprite.clickthrough = true
    return sprite
end

-- A layer covering the whole window, so whatever is inside it gets clipped to the window.
local function newLayer(window)
    local layer = State.PrettyUI.NewComponent(ui.Layer, window.root)
    layer.clickthrough = true
    layer:SetPos(0, 0)
    layer:SetSize(0, 0, 1.0, 1.0)
    return layer
end

-- Places a side's ring and its head, and returns whether the head's camera needs placing again.
-- The head's box is stretched up to the window's top and down to the box's foot, so the head is only cut off there.
-- The arguments are the ring's place and size in the window, the head's shift right as a share of that size, and the
-- foot of the box.
local function placeSide(sidePart, x, y, size, shift, bottom)
    if sidePart.x == x and sidePart.y == y and sidePart.size == size and sidePart.shift == shift
        and sidePart.bottom == bottom then
        return false
    end
    sidePart.x, sidePart.y, sidePart.size, sidePart.shift, sidePart.bottom = x, y, size, shift, bottom
    sidePart.ring:SetPos(x, y)
    sidePart.ring:SetSize(size, size)
    local headSize = math.min(math.floor(size * HEAD_SCALE), y + size)
    local headX = x - math.floor((headSize - size) / 2) + math.floor(size * shift)
    local headTop = y + size - headSize
    -- The head's box starts at the window's top, so it has this much room above the head's own square and below it.
    local above, below = headTop, math.max(0, bottom - (y + size))
    -- A head is drawn in the middle of its box, so it is lifted by half the difference to sit in its own square.
    local lift = (below - above) / 2
    return HeadView.place(sidePart.head, headX, 0, headSize, above + headSize + below, lift)
end

-- Shows or hides a side's ring and head, or the continue button, each of which is a record with a layer of its own.
local function setShown(layered, shown)
    if layered.layer.hidden ~= not shown then layered.layer.hidden = not shown end
end

-- Returns the continue button's record ({ layer, sprite, applyLook, over, pressed }), or nil before it is made.
function NativePlus.continueButton()
    local native = State.customBox.native
    return native and native.continue
end

-- Updates one of our buttons when the mouse moves over, presses or releases the game's button laid under it.
function NativePlus.setButtonState(button, state, on)
    button[state] = on
    button.applyLook(button)
end

-- Keeps the continue button looking pressed while the game shows its own pressed, since no event reports that.
function NativePlus.followContinuePress()
    local continueButton = NativePlus.continueButton()
    if continueButton ~= nil and not continueButton.layer.hidden then applyContinueLook(continueButton) end
end

-- Where the continue button is on screen, so the game's own button can be laid under it.
function NativePlus.continueRect()
    local continueButton = NativePlus.continueButton()
    if continueButton == nil or continueButton.layer.hidden then return nil end
    local sprite = continueButton.sprite
    local at = sprite.xyGlobal
    return { x = math.floor(at.x), y = math.floor(at.y), width = sprite.width, height = sprite.height }
end

-- Lays out the head rings and continue button in the area under the title bar, when Native + is on.
-- Returns the room taken on the left, on the right and at the foot, which the text must leave free.
function NativePlus.layout(window, x, y, width, height, continueShown)
    local native = State.customBox.native
    if not Settings.nativePlus() then
        if native ~= nil then
            for _, sidePart in pairs(native.sides) do setShown(sidePart, false) end
            if native.continue ~= nil then setShown(native.continue, false) end
        end
        return 0, 0, 0
    end
    -- Native +'s own parts are kept as { sides = { npc, player }, continue }, each made when first needed.
    if native == nil then
        native = { sides = {} }
        State.customBox.native = native
    end
    -- Show the continue button centred at the foot of the area while the box can be continued, or hide it.
    local continueButton = native.continue
    if continueShown then
        if continueButton == nil then
            local layer = newLayer(window)
            continueButton = { layer = layer, sprite = newSprite(layer), applyLook = applyContinueLook }
            continueButton.sprite:SetSize(CONTINUE.width, CONTINUE.height)
            native.continue = continueButton
        end
        applyContinueLook(continueButton)
        local left = x + math.floor((width - CONTINUE.width) / 2)
        local top = y + height - CONTINUE.bottom - CONTINUE.height
        local sprite = continueButton.sprite
        if sprite.x ~= left or sprite.y ~= top then sprite:SetPos(left, top) end
        setShown(continueButton, true)
    elseif continueButton ~= nil then
        -- A new box starts with the mouse off the button.
        continueButton.over, continueButton.pressed = false, false
        setShown(continueButton, false)
    end
    local heads = State.nativeHeads
    -- Make the ring as big as the area allows, centred below the title bar if it fits or reaching up over it if not.
    local bottom = y + height
    local size = math.floor(math.min(bottom - RING_TOP_MARGIN, width * MAX_RING_SHARE))
    local inset = math.floor(RING_INSET * size / RING_SIZE)
    local top = size <= height and y + math.floor((height - size) / 2) or bottom - size
    local room = { npc = 0, player = 0 }
    for _, side in ipairs(SIDES) do
        local head = heads[side] and heads[side][1] -- the game's box shows one head per side
        local sidePart = native.sides[side]
        if head ~= nil and size > 0 then
            if sidePart == nil then
                -- Make the side's ring with a head drawn over it. A side's record is { layer, ring, head }, where
                -- head is a HeadView slot, and placeSide adds what it last placed (x, y, size, shift, bottom).
                local layer = newLayer(window)
                sidePart = { layer = layer }
                sidePart.ring = newSprite(layer)
                if ringImage == nil then
                    -- If the image is missing (the client finds resources only at start) or won't load, say so once
                    -- and leave the ring blank.
                    local resource = Plugin.resources.head_ring
                    if resource ~= nil then resource:Load() end
                    ringImage = resource ~= nil and resource.loaded and resource or false
                    if not ringImage then
                        print("[read_later] could not load the head ring image (resources/head_ring.png)")
                    end
                end
                if ringImage then sidePart.ring.sprite = ringImage end
                sidePart.head = HeadView.newSlot(State.PrettyUI, layer)
                native.sides[side] = sidePart
            end
            -- The player's head is drawn smaller and further right than an NPC's.
            local isPlayer = head.modelType == ui.ModelType.PLAYER_HEAD
            local scale = isPlayer and PLAYER_HEAD_SCALE or 1
            -- A player's head is turned by the NPC camera's yaw in place of the player camera's own.
            local yaw = isPlayer and HeadView.CAMERAS.npc.yaw or nil
            -- Update the head and its box first, then move the camera once if anything changed.
            local turned = sidePart.head.scale ~= scale or sidePart.head.yaw ~= yaw
            sidePart.head.scale, sidePart.head.yaw = scale, yaw
            local changed = HeadView.show(sidePart.head, head, side)
            local moved = placeSide(sidePart, side == "npc" and x + inset or x + width - inset - size, top, size,
                isPlayer and PLAYER_SHIFT or 0, bottom)
            if turned or changed or moved then HeadView.placeCamera(sidePart.head) end
            setShown(sidePart, true)
            room[side] = inset + size + math.floor(TEXT_GAP * size / RING_SIZE)
        elseif sidePart ~= nil then
            setShown(sidePart, false)
        end
    end
    return room.npc, room.player, continueShown and NativePlus.CONTINUE_ROOM or 0
end

return NativePlus
