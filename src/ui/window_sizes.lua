-- Works out the smallest size each window may be resized to. The window the game's dialogue box sits under must
-- stay big enough for that box and the dialogue text; the other windows keep their own minimums.

local Settings = require("src/data/settings")
local WindowStyle = require("src/ui/window_style")
local State = require("src/ui/reader_state")
local TABS_TOP = State.TABS_TOP
local TAB_ROW = State.TAB_ROW
local WINDOW_BORDER = WindowStyle.BORDER

local WindowSizes = {}

-- The reader's smallest height, which fits its title bar, tab row and a little of the tab's contents.
WindowSizes.READER_MIN_HEIGHT = WindowStyle.TITLE_BAR + TABS_TOP + TAB_ROW + WINDOW_BORDER + WindowStyle.MIN_CONTENT

-- The smallest height that still lets the game's squeezed dialogue box keep its option buttons apart.
local DIALOGUE_BOX_HEIGHT = 113

-- The settings the smallest sizes depend on.
WindowSizes.DEPENDS_ON_SETTINGS = { textSize = true, dialogueMode = true,
    fullScreenDialogue = true, separateDialogue = true, captureDialogueBoxes = true }

-- The reader and the separate Dialogue window, with each one's own smallest height. The custom dialogue box sets
-- its own in custom_box.lua, since they follow its title's height.
local OWN_MIN_HEIGHT = {
    reader = WindowSizes.READER_MIN_HEIGHT, [State.separateKey("dialogue")] = WindowStyle.MIN_HEIGHT,
}

-- The smallest height for the window with this key, which is taller for the one the game's box sits under.
function WindowSizes.minHeightFor(key, ownMinimum)
    if key == State.replaceTargetKey() then
        -- The reader needs that room below its tab row.
        local tabs = key == "reader" and TABS_TOP + TAB_ROW or 0
        return math.max(ownMinimum, DIALOGUE_BOX_HEIGHT + WINDOW_BORDER + tabs)
    end
    return ownMinimum
end

-- The narrowest a window showing the dialogue in progress can be while still fitting a character of its text.
function WindowSizes.dialogueMinWidth()
    return math.max(WindowStyle.MIN_WIDTH, Settings.values.textSize
        + State.SCROLLBAR_RESERVE + State.PAD * 2 + State.PANEL_PAD * 2 + WINDOW_BORDER * 2)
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

-- Applies the smallest sizes for the current settings to the reader and the separate Dialogue window. The custom
-- dialogue box sets its own minimums in custom_box.lua (setTitle), on every render.
function WindowSizes.applyMinimums()
    for key, ownHeight in pairs(OWN_MIN_HEIGHT) do
        local window = State.windowOf(key)
        if window ~= nil then
            -- The narrowest it can be is wider for the window the game's box sits under.
            local minWidth = key == State.replaceTargetKey() and WindowSizes.dialogueMinWidth() or WindowStyle.MIN_WIDTH
            WindowSizes.setMinimumSize(window, minWidth, WindowSizes.minHeightFor(key, ownHeight))
        end
    end
end

return WindowSizes
