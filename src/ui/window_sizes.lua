-- The windows' smallest sizes. With the game's box replaced in the reader ("In the reader"), the window the dialogue is
-- picked in (the reader, or the separate dialogue window) is kept as big as the game's box laid under it and the
-- dialogue need (minHeightFor, dialogueMinWidth); the other windows (and in the other modes) go back to their own.
-- Worked out only when what they depend on changes: a setting in WindowSizes.KEYS (Reader.settingsChanged) or the
-- windows they're set on (made again). PrettyUI keeps a window to its minimum as it's resized (window.minWidth and its
-- resize handle's, given when it's made); it has no call to change it after, so WindowSizes.keep sets both, and makes a
-- window already smaller than its new minimum that big.

local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")
local PAD = State.PAD
local PANEL_PAD = State.PANEL_PAD
local SCROLLBAR_RESERVE = State.SCROLLBAR_RESERVE
local TABS_TOP = State.TABS_TOP
local TAB_ROW = State.TAB_ROW
local TITLE_BAR = State.TITLE_BAR
local WINDOW_BORDER = WindowStyle.BORDER

local WindowSizes = {}

-- The reader's smallest height: its title bar, the tab row (TABS_TOP down, TAB_ROW high), its bottom
-- border, and at least WindowStyle.MIN_CONTENT of the tab's contents.
WindowSizes.READER_MIN_HEIGHT = TITLE_BAR + TABS_TOP + TAB_ROW + WINDOW_BORDER + WindowStyle.MIN_CONTENT

-- The smallest a window can be made: default, or, for the window the game's dialogue box is laid under
-- (the game's box replaced: the one the dialogue is picked in, by its key), DIALOGUE_BOX_HEIGHT from
-- its top to its bottom border. Shorter than its own chat area, the game squeezes the box into it, its
-- options' rows closing up (measured: a 40 header, 18 high buttons, 28 apart with room, closer as it
-- shrinks); each option is matched to the button under the middle of its label, which holds while the
-- rows are more than half a button apart. 113 leaves a five-option box's rows about 10 apart.
local DIALOGUE_BOX_HEIGHT = 113

function WindowSizes.minHeightFor(key, default)
    if key == State.replaceTarget() then
        -- (the reader: as much again below its tab row, so the Dialogue tab has the room the box needs)
        local tabs = key == "reader" and TABS_TOP + TAB_ROW or 0
        return math.max(default, DIALOGUE_BOX_HEIGHT + WINDOW_BORDER + tabs)
    end
    return default
end

-- The narrowest a window showing the dialogue in progress can be: a character of its text (its size
-- across) beside the room kept for a scrollbar, inside its borders and the page's and panel's padding. (The continue
-- arrow takes none: it's behind the text.)
function WindowSizes.dialogueMinWidth()
    return math.max(WindowStyle.MIN_WIDTH, Settings.values.size
        + SCROLLBAR_RESERVE + PAD * 2 + PANEL_PAD * 2 + WINDOW_BORDER * 2)
end

-- The narrowest the window made with this key can be: dialogueMinWidth for the one the game's box is laid under.
function WindowSizes.minWidthFor(key)
    return key == State.replaceTarget() and WindowSizes.dialogueMinWidth() or WindowStyle.MIN_WIDTH
end

-- A window's smallest size set (width, height; nil: left as it is), and it made at least that big if
-- it's smaller (as when the setting calling for it was just turned on).
function WindowSizes.keep(window, minimumWidth, minimumHeight)
    if window == nil then return end
    if minimumWidth ~= nil and window.minWidth ~= minimumWidth then
        window.minWidth = minimumWidth
        window.resize.minWidth = minimumWidth
    end
    if minimumHeight ~= nil and window.minHeight ~= minimumHeight then
        window.minHeight = minimumHeight
        window.resize.minHeight = minimumHeight
    end
    local width, height = window.root.width, window.root.height
    if (minimumWidth ~= nil and width < minimumWidth) or (minimumHeight ~= nil and height < minimumHeight) then
        window:SetSize(width, height) -- (PrettyUI's SetSize raises it to the smallest size)
    end
end

-- The settings they depend on.
WindowSizes.KEYS = { size = true, dialogueMode = true,
    fullScreenDialogue = true, separateDialogue = true, readDialogueBoxes = true }

-- The windows the dialogue can be picked in with the game's box under it, and the smallest height each has of its
-- own. (The separate Books window never has the box under it, and the current dialogue's window keeps its own
-- smallest size as its title changes: src/ui/active_window.lua.)
local OWN_MIN_HEIGHT = { reader = WindowSizes.READER_MIN_HEIGHT, ["separate:dialogue"] = WindowStyle.MIN_HEIGHT }

-- Every window's smallest size set for the settings now.
function WindowSizes.apply()
    for key, ownHeight in pairs(OWN_MIN_HEIGHT) do
        local window = State.windowOf(key)
        if window ~= nil then
            WindowSizes.keep(window, WindowSizes.minWidthFor(key), WindowSizes.minHeightFor(key, ownHeight))
        end
    end
end

return WindowSizes
