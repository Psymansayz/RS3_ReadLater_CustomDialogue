-- Draws options as the game's option buttons, with the option's number and its text centred. Every window standing
-- in for the game's box uses it: the custom dialogue box in either of its modes, and the Dialogue tab.

local GameIDs = require("src/game/game_ids")
local State = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local BandedSprite = require("src/ui/banded_sprite")

local StandInOptions = {}

-- The size of the game's option buttons in pixels; taller buttons are drawn banded so only their middle stretches.
-- cap is the width of each end piece, gap is the space above a button, and pad is the least space above and below
-- the text inside one.
local OPTION = { width = 253, height = 20, cap = 35, gap = 7, pad = 3 }

-- The option button pieces for each look.
local function piece(index) return GameIDs.sprite("AIF_NPC_CHAT_SELECTBTN_1_" .. index) end
local optionPieces = { normal = { piece(0), piece(1), piece(2) }, over = { piece(3), piece(4), piece(5) },
    pressed = { piece(6), piece(7), piece(8) } }

-- Shows an option button in the look of the game's button under it.
local function applyOptionLook(button)
    BandedSprite.setSprites(button, optionPieces[button.pressed and "pressed" or button.over and "over" or "normal"])
end

-- Where an option's number sits on its button, matched by eye to the game's, kept clear of its left edge.
local NUMBER_CENTRE = 25
local NUMBER_LEFT = 16
local NUMBER_GAP = 4 -- the least gap between the number and the text

-- Where an option's number starts across its button, and its width.
local function numberPlace(number, font)
    local width = Flow.textWidth(number, font) + 2
    return math.max(NUMBER_LEFT, NUMBER_CENTRE - math.floor(width / 2)), width
end

-- How wide the option buttons need to be to fit the widest text, and the room kept free at each end.
function StandInOptions.buttonWidth(flow, texts, font)
    local widest = 0
    for _, text in ipairs(texts) do widest = math.max(widest, Flow.textWidth(text, font)) end
    -- The ends keep the text centred and clear of the number.
    local numberLeft, numberWidth = numberPlace(#texts .. ".", font)
    local ends = math.max(OPTION.cap, numberLeft + numberWidth + NUMBER_GAP)
    return math.min(flow:width(), math.max(OPTION.width, widest + ends * 2)), ends
end

-- Adds an option to the page as a game-style button with its number and centred text.
-- Returns the text's label, the button and the area the game's own button is laid under.
function StandInOptions.add(flow, number, text, font, colour, width, ends, gap)
    gap = gap or OPTION.gap
    local indent = math.floor((flow:width() - width) / 2)
    local x, y = State.PAD + indent, flow.top + flow.y + gap
    local row = flow:layer(x, y, width, OPTION.height) -- the button is made first so it's drawn under the text
    local pieces = optionPieces.normal
    local button = BandedSprite.new(State.PrettyUI, row, {
        { spriteID = pieces[1], x = 0, width = OPTION.cap },
        { spriteID = pieces[2], x = OPTION.cap, width = -OPTION.cap * 2, widthAnchor = 1.0 },
        { spriteID = pieces[3], x = -OPTION.cap, xAnchor = 1.0, width = OPTION.cap },
    }, OPTION.height)
    local label = flow:add(text, { font = font, colour = colour, gap = gap, indent = indent + ends,
        right = flow:width() - indent - width + ends, align = ui.AlignMode.CENTRE })
    local height = math.max(OPTION.height, label.height + OPTION.pad * 2)
    local textTop = y + math.floor((height - label.height) / 2)
    label:SetPos(label.x, textTop)
    -- Centre the number down the button, since the text may take several lines.
    local numberLeft, numberWidth = numberPlace(number, font)
    local numberLabel = flow:add(number, { font = font, colour = colour, indent = indent + numberLeft,
        right = flow:width() - indent - numberLeft - numberWidth, maxLines = 1, align = ui.AlignMode.CENTRE })
    numberLabel:SetPos(numberLabel.x, y + math.floor((height - numberLabel.height) / 2))
    flow.y = y - flow.top + height
    row:SetSize(width, height)
    BandedSprite.place(button, height)
    -- The banded sprite doubles as the option button's record: applyLook is added here, and NativePlus.setButtonState
    -- adds over and pressed.
    button.applyLook = applyOptionLook
    return label, button, row
end

return StandInOptions
