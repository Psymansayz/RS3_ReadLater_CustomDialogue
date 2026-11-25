-- Works out the smallest size each window may be resized to. When the game's dialogue box is shown in the reader,
-- the window the player picks dialogue in must stay big enough for that box and the dialogue text; the other
-- windows keep their own minimums. The sizes are recalculated only when a setting they depend on changes or the
-- windows are made again.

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

-- The reader's smallest height, which fits its title bar, tab row and a little of the tab's contents.
WindowSizes.READER_MIN_HEIGHT = TITLE_BAR + TABS_TOP + TAB_ROW + WINDOW_BORDER + WindowStyle.MIN_CONTENT

-- The smallest height that still lets the game's squeezed dialogue box keep its option buttons apart.
local DIALOGUE_BOX_HEIGHT = 113

-- The smallest height for the window with this key, which is taller for the one the game's box sits under.
function WindowSizes.minHeightFor(key, default)
    if key == State.replaceTarget() then
        -- The reader needs that room below its tab row.
        local tabs = key == "reader" and TABS_TOP + TAB_ROW or 0
        return math.max(default, DIALOGUE_BOX_HEIGHT + WINDOW_BORDER + tabs)
    end
    return default
end

-- The narrowest a window showing the dialogue in progress can be while still fitting a character of its text.
function WindowSizes.dialogueMinWidth()
    return math.max(WindowStyle.MIN_WIDTH, Settings.values.size
        + SCROLLBAR_RESERVE + PAD * 2 + PANEL_PAD * 2 + WINDOW_BORDER * 2)
end

-- The narrowest the window with this key can be, which is wider for the one the game's box sits under.
function WindowSizes.minWidthFor(key)
    return key == State.replaceTarget() and WindowSizes.dialogueMinWidth() or WindowStyle.MIN_WIDTH
end

-- PrettyUI has no call to change a window's minimum size, so this sets it directly and grows the window to fit.
function WindowSizes.setMinimumSize(window, minimumWidth, minimumHeight)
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
        window:SetSize(width, height) -- PrettyUI raises the size to the new minimum.
    end
end

-- The settings the smallest sizes depend on.
WindowSizes.DEPENDS_ON_SETTINGS = { size = true, dialogueMode = true,
    fullScreenDialogue = true, separateDialogue = true, readDialogueBoxes = true }

-- The windows the game's dialogue box can sit under, with each one's own smallest height.
local OWN_MIN_HEIGHT = { reader = WindowSizes.READER_MIN_HEIGHT, ["separate:dialogue"] = WindowStyle.MIN_HEIGHT }

-- Applies the smallest sizes for the current settings to every window they concern.
function WindowSizes.applyMinimums()
    for key, ownHeight in pairs(OWN_MIN_HEIGHT) do
        local window = State.windowOf(key)
        if window ~= nil then
            WindowSizes.setMinimumSize(window, WindowSizes.minWidthFor(key), WindowSizes.minHeightFor(key, ownHeight))
        end
    end
end

return WindowSizes
