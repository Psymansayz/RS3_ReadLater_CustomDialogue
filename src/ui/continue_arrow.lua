-- The continue arrow shown beside dialogue that is waiting to be continued in one of our windows. It uses the
-- game's own arrow sprite, sits over the game's real continue button so clicks reach it, and is drawn half
-- see-through behind the text so the text can use the panel's full width.

local History = require("src/data/history")
local BoxState = require("src/game/box_state")
local GameIDs = require("src/game/game_ids")
local Settings = require("src/data/settings")
local State = require("src/ui/reader_state")

local ContinueArrow = {}

local MAX_LINES = 3 -- The arrow's largest size, in lines of text.
local MIN_SIZE = 8 -- The arrow's smallest size.
local RIGHT_GAP = 10 -- The gap between the arrow and the right edge it is pinned to.
local EDGE_GAP = 8 -- The gap kept above and below the arrow inside its panel.
local ALPHA = 0.5 -- The arrow's opacity.

local ARROW_SPRITE = GameIDs.sprite("BUTTON_ARROW_DIALOGUE_NEXT") -- The game's arrow sprite.

-- Whether a conversation's panel can show the arrow at all, which is when that dialogue is continued in this flow.
-- inBox is true for the custom dialogue box, which only shows the newest line of the dialogue in progress, so the
-- conversation isn't checked there.
function ContinueArrow.canShow(flow, conversation, inBox)
    -- If the game has no arrow sprite, the arrow is never shown.
    return ARROW_SPRITE ~= nil and Settings.replacing() and not Settings.values.hideContinueArrow
        -- Native + draws a continue button of its own in the custom dialogue box, so it gets no arrow.
        and not (inBox and Settings.nativePlus())
        and flow == State.targetFlow() and (inBox or conversation == History.currentConversation())
end

-- Shows the arrow while the game's continue button is up and hides it otherwise, so a panel that can show it keeps
-- it ready instead of being drawn again each time the button comes and goes.
function ContinueArrow.matchContinueButton(arrow)
    local hidden = not BoxState.continueShowing()
    if arrow.hidden ~= hidden then arrow.hidden = hidden end
end

-- Creates the arrow before the panel's text so it is drawn behind it, to be placed once the panel's size is known.
function ContinueArrow.add(flow, x, y)
    local arrow = flow:sprite(ARROW_SPRITE, x, y, 0)
    arrow.alpha = ALPHA
    ContinueArrow.matchContinueButton(arrow)
    return arrow
end

-- Sizes the arrow to fit its panel and pins it to the panel's right edge so it follows the window as it is resized.
-- top and rightEdge are positions on the page. The arrow is centred in the panel's height when asked, and otherwise
-- sits at its foot.
function ContinueArrow.place(flow, arrow, top, height, rightEdge, lineHeight, centred)
    local size = math.max(MIN_SIZE, math.min(math.floor(lineHeight * MAX_LINES), height - EDGE_GAP * 2))
    local y = centred and math.floor(top + (height - size) / 2) or top + height - EDGE_GAP - size
    arrow:SetSize(size, size)
    flow:keepRight(arrow, rightEdge - RIGHT_GAP - size, y)
end

return ContinueArrow
