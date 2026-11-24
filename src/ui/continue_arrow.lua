-- The continue arrow shown beside dialogue that is waiting to be continued in one of our windows. It uses the
-- game's own arrow sprite, sits over the game's real continue button so clicks reach it, and is drawn half
-- see-through behind the text so the text can use the panel's full width.

local Dev = require("src/dev")
local History = require("src/data/history")
local OptionButtons = require("src/game/option_buttons")
local GameIDs = require("src/game/game_ids")
local Settings = require("src/data/settings")
local State = require("src/ui/reader_state")

local ContinueArrow = {}

-- The arrow's largest size in lines of text, its gaps from the panel's edges, and its opacity.
local LINES, GAP, SPACE, ALPHA = 3, 10, 8, 0.5
local SMALLEST = 8

local spriteID = nil -- The game's arrow sprite, looked up on first use.

local function largest(lineHeight)
    return math.floor(lineHeight * LINES)
end

local function sprite()
    if spriteID == nil then
        spriteID = GameIDs.sprite("BUTTON_ARROW_DIALOGUE_NEXT") or false
    end
    return spriteID
end

-- Whether a conversation's panel can show the arrow at all, which is when that dialogue is continued in this flow.
function ContinueArrow.possible(flow, conversation, inBox)
    return sprite() and Settings.replacing() and not Settings.values.hideContinueArrow
        and not (inBox and Settings.nativePlus())
        and flow == select(2, State.liveTarget()) and (inBox or conversation == History.currentConversation())
end

-- Whether a conversation's panel should show the arrow, which is when the game is waiting to continue that dialogue.
function ContinueArrow.wanted(flow, conversation, inBox)
    return ContinueArrow.possible(flow, conversation, inBox) and OptionButtons.continueShowing()
end

-- Shows the arrow while the game's continue button is up and hides it otherwise, so a panel that can show it keeps
-- it ready instead of being drawn again each time the button comes and goes.
function ContinueArrow.follow(arrow)
    local hidden = not OptionButtons.continueShowing()
    if arrow.hidden ~= hidden then arrow.hidden = hidden end
end

-- Creates the arrow before the panel's text so it is drawn behind it, to be placed once the panel's size is known.
function ContinueArrow.add(flow, x, y)
    local arrow = flow:Sprite(sprite(), x, y, 0)
    arrow.alpha = ALPHA
    return arrow
end

-- Sizes the arrow to fit its panel and pins it to the panel's right edge so it follows the window as it is resized.
function ContinueArrow.place(flow, arrow, top, height, edge, lineHeight, centred)
    local size = math.max(SMALLEST, math.min(largest(lineHeight), height - SPACE * 2))
    local y = top + height - SPACE - size
    if centred then y = math.floor(top + (height - size) / 2) end
    arrow:SetSize(size, size)
    flow:KeepRight(arrow, edge - GAP - size, y)
end

return ContinueArrow
