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
local Flow = require("src/ui/flow")
local BandedSprite = require("src/ui/banded_sprite")

local NativePlus = {}

-- The ring's size and inset, and the gap before the text, taken from the game's box.
local RING_SIZE = 134
local RING_INSET = 2
local TEXT_GAP = 2
-- The least room kept above a ring that reaches up over the title bar.
local RING_TOP_MARGIN = 12
local HEAD_SCALE = 1.25 -- how much bigger a head's box is than its ring
-- The player's head is framed more closely than an NPC's, so it is shrunk and nudged right to sit as the game's does.
local PLAYER_HEAD_SCALE = 1 / 1.35
local PLAYER_SHIFT = 0.12
local MAX_RING_SHARE = 0.25
-- The size and position of the game's continue button, which never scales.
local CONTINUE = { width = 80, height = 19, bottom = 2, gap = 2 }
-- The room the text leaves free for the continue button at the foot of the box.
NativePlus.CONTINUE_ROOM = CONTINUE.height + CONTINUE.bottom + CONTINUE.gap

local SIDES = { "npc", "player" } -- the order of the sides, from left to right

-- Which look a button should show, matching what the game's button underneath it is doing.
local function buttonState(button, pressed)
    return (pressed or button.pressed) and "pressed" or button.over and "over" or "normal"
end

-- The continue button's sprites for each look, looked up on first use.
local continueSprites = nil

-- Shows the continue button in the right look, including when the player continues with the keyboard.
local function showContinue(continueButton)
    if continueSprites == nil then
        continueSprites = { normal = GameIDs.sprite("RS3_BTN_GAME_DIALOGUE_CONTINUE_0"),
            over = GameIDs.sprite("RS3_BTN_GAME_DIALOGUE_CONTINUE_1"),
            pressed = GameIDs.sprite("RS3_BTN_GAME_DIALOGUE_CONTINUE_2") }
    end
    local spriteID = continueSprites[buttonState(continueButton, OptionButtons.continuePressed())]
    local sprite = continueButton.sprite
    if spriteID ~= nil and sprite.spriteID ~= spriteID then sprite.spriteID = spriteID end
end

-- The ring's image, loaded on first use, or false if it couldn't be loaded.
local ringImage = nil
local function headRing()
    if ringImage == nil then
        -- The client only finds a resources folder when it starts, so a new one is missing until a restart.
        local resource = Plugin.resources.head_ring
        if resource ~= nil then resource:Load() end
        ringImage = resource ~= nil and resource.loaded and resource or false
        if not ringImage then print("[read_later] could not load the head ring image (resources/head_ring.png)") end
    end
    return ringImage or nil
end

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

-- Makes one side's ring with a head drawn over it.
local function makeSide(window)
    local layer = newLayer(window)
    local sidePart = { layer = layer }
    sidePart.ring = newSprite(layer)
    local image = headRing()
    if image ~= nil then sidePart.ring.sprite = image end
    sidePart.head = HeadView.newSlot(State.PrettyUI, layer)
    return sidePart
end

-- Places a side's ring and its head, and returns whether the head's camera needs placing again.
-- The head's box is stretched up to the window's top and down to the box's foot, so the head is only cut off there.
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
    local above, below = headTop, math.max(0, bottom - (y + size))
    return HeadView.place(sidePart.head, headX, 0, headSize, above + headSize + below, (below - above) / 2)
end

local function setShown(group, shown)
    if group.layer.hidden ~= not shown then group.layer.hidden = not shown end
end

-- Shows the continue button centred at the foot of the given area while the box can be continued, or hides it.
local function placeContinue(native, window, x, y, width, height, continueShown)
    local continueButton = native.continue
    if not continueShown then
        if continueButton ~= nil then
            -- A new box starts with the mouse off the button.
            continueButton.over, continueButton.pressed = false, false
            setShown(continueButton, false)
        end
        return
    end
    if continueButton == nil then
        local layer = newLayer(window)
        continueButton = { layer = layer, sprite = newSprite(layer), show = showContinue }
        continueButton.sprite:SetSize(CONTINUE.width, CONTINUE.height)
        native.continue = continueButton
    end
    showContinue(continueButton)
    local left = x + math.floor((width - CONTINUE.width) / 2)
    local top = y + height - CONTINUE.bottom - CONTINUE.height
    local sprite = continueButton.sprite
    if sprite.x ~= left or sprite.y ~= top then sprite:SetPos(left, top) end
    setShown(continueButton, true)
end

-- The continue button, or nil before it has been made.
function NativePlus.continueButton()
    local native = State.active.native
    return native and native.continue
end

-- Updates one of our buttons when the mouse moves over, presses or releases the game's button laid under it.
function NativePlus.setButtonState(button, state, on)
    button[state] = on
    button.show(button)
end

-- Keeps the continue button looking pressed while the game shows its own pressed, since no event reports that.
function NativePlus.followContinuePress()
    local continueButton = NativePlus.continueButton()
    if continueButton ~= nil and not continueButton.layer.hidden then showContinue(continueButton) end
end

-- Where the continue button is on screen, or nil while it is hidden, so the game's own button can be laid under it.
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
    local native = State.active.native
    if not Settings.nativePlus() then
        if native ~= nil then
            for _, sidePart in pairs(native.sides) do setShown(sidePart, false) end
            if native.continue ~= nil then setShown(native.continue, false) end
        end
        return 0, 0, 0
    end
    if native == nil then
        native = { sides = {} }
        State.active.native = native
    end
    placeContinue(native, window, x, y, width, height, continueShown)
    local heads = State.nativeHeads or {}
    -- Make the ring as big as the area allows, centred below the title bar if it fits or reaching up over it if not.
    local bottom = y + height
    local size = math.floor(math.min(bottom - RING_TOP_MARGIN, width * MAX_RING_SHARE))
    local inset = math.floor(RING_INSET * size / RING_SIZE)
    local top = size <= height and y + math.floor((height - size) / 2) or bottom - size
    local room = { npc = 0, player = 0 }
    for _, side in ipairs(SIDES) do
        local headModel = heads[side] and heads[side][1] or nil -- the game's box shows one head per side
        local sidePart = native.sides[side]
        if headModel ~= nil and size > 0 then
            if sidePart == nil then
                sidePart = makeSide(window)
                native.sides[side] = sidePart
            end
            -- The player's head is drawn smaller and further right, whichever side it is on.
            local isPlayer = headModel.modelType == ui.ModelType.PLAYER_HEAD
            local scale = isPlayer and PLAYER_HEAD_SCALE or 1
            local yaw = isPlayer and HeadView.CAMERAS.npc.yaw or nil
            -- Update the head and its box first, then move the camera once if anything changed.
            local turned = sidePart.head.scale ~= scale or sidePart.head.yaw ~= yaw
            sidePart.head.scale, sidePart.head.yaw = scale, yaw
            local changed = HeadView.show(sidePart.head, headModel, side)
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

-- Option buttons, used by every box standing in for the game's.

-- The size of the game's option buttons; taller buttons are drawn banded so only their middle stretches.
local OPTION = { width = 253, height = 20, cap = 35, gap = 7, pad = 3 }

-- The option button pieces for each look, looked up on first use.
local optionPieces = nil
local function optionSprites(state)
    if optionPieces == nil then
        local function piece(index) return GameIDs.sprite("AIF_NPC_CHAT_SELECTBTN_1_" .. index) end
        optionPieces = { normal = { piece(0), piece(1), piece(2) }, over = { piece(3), piece(4), piece(5) },
            pressed = { piece(6), piece(7), piece(8) } }
    end
    return optionPieces[state]
end

local function showOption(button)
    BandedSprite.setSprites(button, optionSprites(buttonState(button)))
end
-- Where an option's number sits on its button, matched by eye to the game's, kept clear of the end piece.
local NUMBER_CENTRE = 25
local NUMBER_LEFT = 16
local NUMBER_GAP = 4 -- the least gap between the number and the text

-- Where an option's number starts across its button, and its width.
local function numberPlace(number, font)
    local width = Flow.TextWidth(number, font) + 2
    return math.max(NUMBER_LEFT, NUMBER_CENTRE - math.floor(width / 2)), width
end

-- The room kept free at each end of a button, so the text stays centred and clear of the number.
local function endRoom(number, font)
    local left, width = numberPlace(number, font)
    return math.max(OPTION.cap, left + width + NUMBER_GAP)
end

-- How wide the option buttons need to be to fit the widest text, and the room kept free at each end.
function NativePlus.optionWidth(flow, texts, font)
    local widest = 0
    for _, text in ipairs(texts) do widest = math.max(widest, Flow.TextWidth(text, font)) end
    local ends = endRoom(#texts .. ".", font)
    return math.min(flow:Width(), math.max(OPTION.width, widest + ends * 2)), ends
end

-- Adds an option to the page as a game-style button with its number and centred text.
-- Returns the text's label, the button and the area the game's own button is laid under.
function NativePlus.addOption(flow, number, text, font, colour, width, ends, gap)
    gap = gap or OPTION.gap
    local indent = math.floor((flow:Width() - width) / 2)
    local x, y = State.PAD + indent, flow.top + flow.y + gap
    local row = flow:Layer(x, y, width, OPTION.height) -- the button is made first so it's drawn under the text
    local pieces = optionSprites("normal")
    local button = BandedSprite.new(State.PrettyUI, row, {
        { spriteID = pieces[1], x = 0, width = OPTION.cap },
        { spriteID = pieces[2], x = OPTION.cap, width = -OPTION.cap * 2, widthAnchor = 1.0 },
        { spriteID = pieces[3], x = -OPTION.cap, xAnchor = 1.0, width = OPTION.cap },
    }, OPTION.height)
    local label = flow:Add(text, { font = font, colour = colour, gap = gap, indent = indent + ends,
        right = flow:Width() - indent - width + ends, align = ui.AlignMode.CENTRE })
    local height = math.max(OPTION.height, label.height + OPTION.pad * 2)
    local textTop = y + math.floor((height - label.height) / 2)
    label:SetPos(label.x, textTop)
    -- Centre the number down the button, since the text may take several lines.
    local numberLeft, numberWidth = numberPlace(number, font)
    local numberLabel = flow:Add(number, { font = font, colour = colour, indent = indent + numberLeft,
        right = flow:Width() - indent - numberLeft - numberWidth, maxLines = 1, align = ui.AlignMode.CENTRE })
    numberLabel:SetPos(numberLabel.x, y + math.floor((height - numberLabel.height) / 2))
    flow.y = y - flow.top + height
    row:SetSize(width, height)
    BandedSprite.place(button, height)
    button.show = showOption
    return label, button, row
end

return NativePlus
