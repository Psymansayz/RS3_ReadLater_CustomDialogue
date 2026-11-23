-- "Native +": the custom dialogue box laid out as the game's own box is. The speakers' chat heads sit inside it, each
-- in a head ring (the NPC's on the left, the player's on the right, both for a box of two), and the text takes the
-- room between them. Each ring is as big as the box allows, at most MAX_SHARE of its width: centred under the title bar
-- if it fits there, or reaching up over the title bar (as the game's do). Text keeps the reader's font settings.
--
-- The head is bigger than its ring, as the game's are: it fills a box rising HEAD_SCALE times the ring's size from the
-- ring's foot, so it can come up over the top of the ring. It's cut off only at the window's top and the box's foot
-- (placeSide), not at its ring: a ring smaller than the box (held to MAX_SHARE of its width) has its head go on below
-- it.
--
-- Workaround: the game's own ring (two small half-ring sprites and a mask with a background of its own) doesn't
-- scale well, so the ring is the plugin's own copy of it: one large image (resources/head_ring.png, drawn by
-- tools/make_head_ring.py) behind the head.

local GameIDs = require("src/game/game_ids")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local HeadView = require("src/ui/head_view")
local State = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local BandedSprite = require("src/ui/banded_sprite")

local NativePlus = {}

-- From the game's box (CHAT_V2_LEFT, CHAT_V2_RIGHT, CHAT_V2_PAIR): each ring is RING across and RING_INSET in from the
-- box's side; the text starts TEXT_GAP past it. (Both scaled with the ring.)
local RING = 134
local RING_INSET = 2
-- The least room above a ring reaching up over the title bar: the game's leaves 14 above its edge, and the image has
-- a shadow round the ring.
local RING_TOP = 12
local HEAD_SCALE = 1.25 -- the head's box, as a share of its ring's size
-- The player's head: the chat head panels' camera frames it more closely than an NPC's, so in the ring it's drawn
-- PLAYER_SCALE times as big, and moved PLAYER_SHIFT of the ring's size to the right, to sit as the game's does. It's
-- turned as far as an NPC's is (the other way), as the game's boxes mirror each other.
local PLAYER_SCALE = 1 / 1.35
local PLAYER_SHIFT = 0.12
local TEXT_GAP = 2
local MAX_SHARE = 0.25
-- The game's continue button: always its own size (not scaled), centred across the box, BOTTOM above its foot.
-- The text stops GAP above it.
local CONTINUE = { width = 80, height = 19, bottom = 2, gap = 2 }
-- The room the text leaves at the foot of the box for it.
NativePlus.CONTINUE_ROOM = CONTINUE.height + CONTINUE.bottom + CONTINUE.gap

local SIDES = { "npc", "player" } -- the NPC's on the left, the player's on the right

-- Which look a button of the game's shows ("normal", "over" or "pressed"): pressed while it's held down (or pressed
-- is given), lit while the mouse is over it, as the game's buttons laid under ours tell (NativePlus.setButton).
local function buttonState(button, pressed)
    return (pressed or button.pressed) and "pressed" or button.over and "over" or "normal"
end

-- The game's continue button's sprites (by their id.Sprite names), looked up on first use: look -> sprite.
local continueSprites = nil

-- The continue button in the look the game's has: pressed also while the game shows its own pressed (the player
-- continuing with the keyboard: OptionButtons.continuePressed).
local function showContinue(part)
    if continueSprites == nil then
        continueSprites = { normal = GameIDs.sprite("RS3_BTN_GAME_DIALOGUE_CONTINUE_0"),
            over = GameIDs.sprite("RS3_BTN_GAME_DIALOGUE_CONTINUE_1"),
            pressed = GameIDs.sprite("RS3_BTN_GAME_DIALOGUE_CONTINUE_2") }
    end
    local spriteID = continueSprites[buttonState(part, OptionButtons.continuePressed())]
    if spriteID ~= nil and part.sprite.spriteID ~= spriteID then part.sprite.spriteID = spriteID end
end

-- The ring's image (Plugin.resources.head_ring), loaded on first use; false if it can't be (reported once).
local ringImage = nil
local function headRing()
    if ringImage == nil then
        -- (the client finds a plugin's resources/ folder only when it starts: one added later is missing until then)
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

-- A layer over the whole window (a layer clips what's inside it).
local function newLayer(window)
    local layer = State.PrettyUI.NewComponent(ui.Layer, window.root)
    layer.clickthrough = true
    layer:SetPos(0, 0)
    layer:SetSize(0, 0, 1.0, 1.0)
    return layer
end

-- A side's ring: a layer on the window holding the ring and, over it, the head.
local function makeSide(window)
    local layer = newLayer(window)
    local part = { layer = layer }
    part.ring = newSprite(layer)
    local image = headRing()
    if image ~= nil then part.ring.sprite = image end
    part.head = HeadView.newSlot(State.PrettyUI, layer)
    return part
end

-- A side's ring placed at x, y on the window, size across, with its head's box over it (up from the ring's foot, moved
-- shift of the ring's size to the right); only when that changed (returns whether it was: the caller places the
-- head's camera then). The head is cut off only at the window's top and at
-- bottom (the box's foot), not at its box: the box is made taller up to the one and down to the other, the head lifted
-- to stay where it was. It may reach past the window's sides: its layer cuts it off there, and the box is wider than
-- the head in it.
local function placeSide(part, x, y, size, shift, bottom)
    if part.x == x and part.y == y and part.size == size and part.shift == shift and part.bottom == bottom then
        return false
    end
    part.x, part.y, part.size, part.shift, part.bottom = x, y, size, shift, bottom
    part.ring:SetPos(x, y)
    part.ring:SetSize(size, size)
    local headSize = math.min(math.floor(size * HEAD_SCALE), y + size)
    local headX = x - math.floor((headSize - size) / 2) + math.floor(size * shift)
    local headTop = y + size - headSize
    local above, below = headTop, math.max(0, bottom - (y + size)) -- (the window's top is at 0)
    HeadView.place(part.head, headX, 0, headSize, above + headSize + below, (below - above) / 2, true)
    return true
end

local function setShown(part, shown)
    if part.layer.hidden ~= not shown then part.layer.hidden = not shown end
end

-- The game's continue button, centred at the foot of the area x, y, width, height on the window while a box to
-- continue is up (continueShown), or hidden.
local function placeContinue(native, window, x, y, width, height, continueShown)
    local part = native.continue
    if not continueShown then
        if part ~= nil then
            part.over, part.pressed = false, false -- (a new box starts with the mouse off it, until told)
            setShown(part, false)
        end
        return
    end
    if part == nil then
        local layer = newLayer(window)
        part = { layer = layer, sprite = newSprite(layer), show = showContinue }
        part.sprite:SetSize(CONTINUE.width, CONTINUE.height)
        native.continue = part
    end
    showContinue(part)
    local left = x + math.floor((width - CONTINUE.width) / 2)
    local top = y + height - CONTINUE.bottom - CONTINUE.height
    if part.sprite.x ~= left or part.sprite.y ~= top then part.sprite:SetPos(left, top) end
    setShown(part, true)
end

-- The continue button, or nil before it's made.
function NativePlus.continueButton()
    local native = State.active.native
    return native and native.continue
end

-- The mouse moved onto or off the game's button laid under one of ours (the continue button, or an option's), or
-- pressed or let go of it (key: "over" or "pressed"): ours shown to match, as the game's own is.
function NativePlus.setButton(button, key, value)
    button[key] = value
    button.show(button)
end

-- Every frame while the window is up: the continue button shown pressed while the game shows its own pressed,
-- which the player can do with the keyboard (no event tells it).
function NativePlus.followContinuePress()
    local part = NativePlus.continueButton()
    if part ~= nil and not part.layer.hidden then showContinue(part) end
end

-- Where the game's continue button is drawn on screen ({ x, y, width, height }), or nil while it isn't shown: the
-- game's own continue button is laid under it (src/ui/pass_through.lua: placeContinueButton).
function NativePlus.continueRect()
    local part = NativePlus.continueButton()
    if part == nil or part.layer.hidden then return nil end
    local sprite = part.sprite
    local at = sprite.xyGlobal
    return { x = math.floor(at.x), y = math.floor(at.y), width = sprite.width, height = sprite.height }
end

-- Lays the window out for the heads now (State.nativeHeads: Capture.heads) in the area under its title bar (x, y,
-- width, height on the window): the rings, and the game's continue button while a box to continue is up
-- (continueShown). Returns the room the rings take on the left and on the right, and the continue button at the
-- foot, which the text leaves free. Not Native +: all of it hidden, and no room taken.
function NativePlus.layout(window, x, y, width, height, continueShown)
    local native = State.active.native
    if not Settings.nativePlus() then
        if native ~= nil then
            for _, part in pairs(native.sides) do setShown(part, false) end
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
    -- As big as from just under the window's top to the foot of the area, at most MAX_SHARE of its width: centred
    -- under the title bar if it fits there, or up over it from the foot.
    local bottom = y + height
    local size = math.floor(math.min(bottom - RING_TOP, width * MAX_SHARE))
    local inset = math.floor(RING_INSET * size / RING)
    local top = size <= height and y + math.floor((height - size) / 2) or bottom - size
    local room = { npc = 0, player = 0 }
    for _, side in ipairs(SIDES) do
        local head = heads[side] and heads[side][1] or nil -- (one head a side, as the game's box shows)
        local part = native.sides[side]
        if head ~= nil and size > 0 then
            if part == nil then
                part = makeSide(window)
                native.sides[side] = part
            end
            -- (the player's head smaller and further right, whichever side it's on)
            local isPlayer = head.modelType == ui.ModelType.PLAYER_HEAD
            local scale = isPlayer and PLAYER_SCALE or 1
            local yaw = isPlayer and HeadView.CAMERAS.npc.yaw or nil
            -- (the head and its box set first, then its camera placed once if any of it changed)
            local turned = part.head.scale ~= scale or part.head.yaw ~= yaw
            part.head.scale, part.head.yaw = scale, yaw
            local changed = HeadView.show(part.head, head, side, true)
            local moved = placeSide(part, side == "npc" and x + inset or x + width - inset - size, top, size,
                isPlayer and PLAYER_SHIFT or 0, bottom)
            if turned or changed or moved then HeadView.placeCamera(part.head) end
            setShown(part, true)
            room[side] = inset + size + math.floor(TEXT_GAP * size / RING)
        elseif part ~= nil then
            setShown(part, false)
        end
    end
    return room.npc, room.player, continueShown and NativePlus.CONTINUE_ROOM or 0
end

-- Options

-- The game's options box (CHOICE_V2): each option on a button WIDTH across and HEIGHT high, its two end pieces CAP
-- across, and GAP between buttons; all as wide as the widest needs. A button taller than that (a bigger font, or text
-- on more lines, PAD above and below it) is drawn banded (src/ui/banded_sprite.lua): its edges as thick as the
-- game's, its end pieces as wide, only its middle rows stretched.
local OPTION = { width = 253, height = 20, cap = 35, gap = 7, pad = 3 }

-- The game's option button pieces (by their id.Sprite names), looked up on first use: look (buttonState) -> { left,
-- middle, right }.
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
-- The option's number: centred NUMBER_CENTRE from the button's left end (matched by eye to the game's), and down the
-- button; but never starting nearer than NUMBER_LEFT to that end, so a bigger font's number stays clear of the end
-- piece's edge, further right.
local NUMBER_CENTRE = 25
local NUMBER_LEFT = 16
local NUMBER_GAP = 4 -- (at least, between the number and the text)

-- Where an option's number starts across its button, and how wide it is.
local function numberPlace(number, font)
    local width = Flow.TextWidth(number, font) + 2
    return math.max(NUMBER_LEFT, NUMBER_CENTRE - math.floor(width / 2)), width
end

-- The room kept free at each end of a button: its end piece, or more if its number ("1.") reaches past that (the text
-- kept clear of it, at both ends so it stays centred).
local function endRoom(number, font)
    local left, width = numberPlace(number, font)
    return math.max(OPTION.cap, left + width + NUMBER_GAP)
end

-- How wide the buttons for these options' texts are on flow's page (each as wide as the widest needs), and the room
-- kept at each of their ends (the widest number's: the same for every button, so their texts line up).
function NativePlus.optionWidth(flow, texts, font)
    local widest = 0
    for _, text in ipairs(texts) do widest = math.max(widest, Flow.TextWidth(text, font)) end
    local ends = endRoom(#texts .. ".", font)
    return math.min(flow:Width(), math.max(OPTION.width, widest + ends * 2)), ends
end

-- An option on the game's button, width across (ends kept free at each end: NativePlus.optionWidth), centred on
-- flow's page, gap below what's above it (nil: the game's gap); its number ("1.") at the button's left end and its
-- text centred on it (both centred down it), in font and colour. Returns the text's label, the button (banded: lit on
-- hover and pressed, NativePlus.setButton; button.number its number's label) and the area the game's button is laid
-- under (all of it).
function NativePlus.addOption(flow, number, text, font, colour, width, ends, gap)
    gap = gap or OPTION.gap
    local indent = math.floor((flow:Width() - width) / 2)
    local x, y = State.PAD + indent, flow.top + flow.y + gap
    local row = flow:Layer(x, y, width, OPTION.height) -- (the button in it, made before the text: drawn under it)
    local pieces = optionSprites("normal")
    local button = BandedSprite.new(State.PrettyUI, row, {
        { spriteID = pieces[1], x = 0, width = OPTION.cap },
        { spriteID = pieces[2], x = OPTION.cap, width = -OPTION.cap * 2, widthAnchor = 1.0 },
        { spriteID = pieces[3], x = -OPTION.cap, xAnchor = 1.0, width = OPTION.cap },
    }, OPTION.height)
    -- The text over it, wrapped between its ends.
    local label = flow:Add(text, { font = font, colour = colour, gap = gap, indent = indent + ends,
        right = flow:Width() - indent - width + ends, align = ui.AlignMode.CENTRE })
    local height = math.max(OPTION.height, label.height + OPTION.pad * 2)
    local textTop = y + math.floor((height - label.height) / 2)
    label:SetPos(label.x, textTop)
    -- Its number at the left end, centred across its place and down the button (the text may take more lines).
    local numberLeft, numberWidth = numberPlace(number, font)
    local numberLabel = flow:Add(number, { font = font, colour = colour, indent = indent + numberLeft,
        right = flow:Width() - indent - numberLeft - numberWidth, maxLines = 1, align = ui.AlignMode.CENTRE })
    numberLabel:SetPos(numberLabel.x, y + math.floor((height - numberLabel.height) / 2))
    flow.y = y - flow.top + height
    row:SetSize(width, height)
    BandedSprite.place(button, height)
    button.number, button.show = numberLabel, showOption
    return label, button, row
end

return NativePlus
