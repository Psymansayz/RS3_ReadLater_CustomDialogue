-- The continue arrow: the game's own (its full-screen dialogue box's) beside the dialogue waiting to be continued
-- in one of our windows, where the game's continue button is laid under it (PassThrough.placeContinueButton). Half
-- see-through and drawn behind the text, which takes the panel's whole width.

local Dev = require("src/dev")
local History = require("src/data/history")
local OptionButtons = require("src/game/option_buttons")
local GameIDs = require("src/game/game_ids")
local Settings = require("src/data/settings")
local State = require("src/ui/reader_state")

local ContinueArrow = {}

-- Its size and place: LINES lines of text tall at the most (and as wide: the game's sprite is square), GAP in from
-- the box's edge, SPACE clear of the panel's top and bottom, at ALPHA of full opacity.
local LINES, GAP, SPACE, ALPHA = 3, 10, 8, 0.5
local SMALLEST = 8

local spriteID = nil -- (looked up on first use: false if the game doesn't know it)
local logged = nil -- (dev: the last sprite and size logged)

local function largest(lineHeight)
    return math.floor(lineHeight * LINES)
end

local function sprite()
    if spriteID == nil then
        spriteID = GameIDs.sprite("BUTTON_ARROW_DIALOGUE_NEXT") or false
        if not spriteID and Dev.log then -- TEMPORARY (ARROWSPRITE)
            Dev.log("ARROWSPRITE|BUTTON_ARROW_DIALOGUE_NEXT unknown to the game: no continue arrow")
        end
    end
    return spriteID
end

-- Whether a conversation's panel on flow gets the arrow (the panel shown expanded, its dialogue going on): while
-- the game shows a box to continue, with its box replaced, there. inBox: the panel is the current dialogue's own
-- window, which has the arrow unless Native + shows the game's own continue button there (native_plus.lua).
function ContinueArrow.wanted(flow, conversation, inBox)
    return sprite() and Settings.replacing() and not Settings.values.hideContinueArrow
        and not (inBox and Settings.nativePlus()) and OptionButtons.continueShowing()
        and flow == select(2, State.liveTarget()) and (inBox or conversation == History.currentConversation())
end

-- The arrow made on flow (before the panel's text, so it's drawn behind it), to be placed (ContinueArrow.place) once
-- the panel's height is known. Clicks go through it to the game's continue button laid under it. Like the panel's
-- icons, it's cut off where the page scrolls out of view.
function ContinueArrow.add(flow, x, y)
    local arrow = flow:Sprite(sprite(), x, y, 0)
    arrow.alpha = ALPHA
    return arrow
end

-- The arrow placed in a panel from top, height high on flow: its right side GAP in from edge, as tall as LINES lines
-- of text or the panel leaves with SPACE above and below; at the panel's bottom (its top with "newest at the top"),
-- or centred down it. It keeps to the page's right edge (Flow:KeepRight), so it moves with it as the window is
-- resized, before the page is laid out again.
function ContinueArrow.place(flow, arrow, top, height, edge, lineHeight, centred)
    local size = math.max(SMALLEST, math.min(largest(lineHeight), height - SPACE * 2))
    local y = Settings.values.newestOnTop and top + SPACE or top + height - SPACE - size
    if centred then y = math.floor(top + (height - size) / 2) end
    arrow:SetSize(size, size)
    flow:KeepRight(arrow, edge - GAP - size, y)
    if Dev.log and logged ~= spriteID .. "x" .. size then -- TEMPORARY (ARROWSPRITE): the sprite found, its size
        logged = spriteID .. "x" .. size
        Dev.log(("ARROWSPRITE|BUTTON_ARROW_DIALOGUE_NEXT=%s|size %dx%d|alpha %s"):format(
            tostring(spriteID), size, size, tostring(arrow.alpha)))
    end
end

return ContinueArrow
