-- The plugin's settings, such as fonts, colours, what is captured and where windows sit, saved for each character.
-- main.lua loads them for the character as the plugin starts, before anything reads them.

local Fonts = require("src/data/fonts")
local Later = require("src/later")
local Rects = require("src/game/rects")
local GameIDs = require("src/game/game_ids")
local Dev = require("src/dev")

local Settings = {}

-- The most conversations the history can keep.
Settings.KEEP_MAX = 200

local KEY_PREFIX = "settings:"
local saveKey = nil -- The current character's save key.
local SAVE_DELAY = 3.0 -- Seconds to wait after the last change before saving.

-- The ways the game's dialogue box can be shown or replaced, in the order the Settings menu lists them.
Settings.DIALOGUE_MODES = {
    { mode = "native", label = "Game's own" },      -- The game's box, left as it is.
    { mode = "reader", label = "In the reader" },   -- Dialogue is picked and continued in the reader.
    { mode = "custom", label = "Custom dialogue box" }, -- Dialogue gets a window of its own.
    { mode = "nativePlus", label = "Native +" },    -- That window, laid out like the game's box.
}
-- The overall colour of the game's dialogue box background, used as the default background colour.
Settings.GAME_BACKGROUND_TONE = 0xCCBA9AFF

local DEFAULTS = {
    textFamily = 1,             -- The dialogue text's font, Noto Sans.
    nameFamily = 7,             -- The font for names and headings, Cinzel.
    textSize = 20,               -- The dialogue text's size.
    nameSize = 18,              -- The size of names and headings.
    paragraphGap = 3,
    chatHeadPanels = true,      -- Whether panels show the heads of whoever is talking.
    chatHeadsAlwaysNpc = true,  -- Whether the NPC's panel stays up when nobody is talking.
    chatHeadsAlwaysPlayer = true, -- Whether the player's panel stays up when nobody is talking.
    chatHeadTransparency = 100, -- How transparent the head panels are, from 0 to 100.
    chatHeadsFollow = true,     -- Whether the heads turn according to where their panel is on screen.
    gameColours = true,         -- Whether text keeps the colours the game gave it.
    welcomeDismissed = false,   -- Whether the "nothing here yet" panel has been closed for good.
    chatIcon = false,           -- Whether this character's typed chat has an icon, so lines without one are scripted.
    hideContinueArrow = false,  -- Whether to hide the arrow beside dialogue waiting to be continued.
    centreNamesReader = false,  -- Whether speakers' names are centred on the Dialogue tab.
    -- The head panels have no position until moved, so they start beside the reader.
    npcHeadPanel = { width = 180, height = 200 },
    playerHeadPanel = { width = 180, height = 200 },
    textColour = 0xFFFF00FF,
    accentColour = 0xFF00FFFF,  -- The colour of NPC names, headings and book titles.
    playerColour = 0xCC66FFFF,  -- The colour of the player's name.
    -- The colour of message and narration titles and of options boxes' questions, matching the game's gold titles.
    messageColour = 0xF0BE79FF,
    optionColour = 0xFFFFFFFF,  -- The colour of options that can be picked now.
    optionButtons = true,       -- Whether options in place of the game's box go on its button pictures.
    searchColour = 0xFF3333FF,  -- The colour of search matches.
    boxBackgroundColour = Settings.GAME_BACKGROUND_TONE, -- The dialogue box's background colour.
    gameBackground = true,      -- Whether to use the game's own background picture instead of a plain colour.
    boxTextColour = 0x000000FF, -- The colour of the text where it stands in for the game's box.
    npcNameColours = true,      -- Whether each NPC's name gets a colour of its own.
    captureDialogueBoxes = true,   -- Whether the game's dialogue boxes are read, which most dialogue features need.
    captureBooks = true,
    captureChatbox = true,      -- Whether NPC dialogue in the chatbox is captured.
    showMessages = true,        -- Whether game messages are shown on the Dialogue tab.
    showNarration = true,       -- Whether narration is shown on the Dialogue tab.
    showChatbox = true,         -- Whether chatbox scenes are shown on the Dialogue tab.
    conversationsKept = Settings.KEEP_MAX, -- How many finished conversations to keep.
    sessionOnlyDialogue = false, -- Whether dialogue is kept for this session only, never saved or loaded.
    dialogueMode = "nativePlus", -- How the game's dialogue box is shown or replaced.
    customBoxAlways = false, -- Whether the custom dialogue box stays up even when there is no dialogue.
    showQuestHelper = true,     -- Whether Quest Helper's highlighted options are shown on ours.
    customBoxWindow = { x = 300, y = 560, width = 520, height = 200 },
    readerOpen = true,
    readerWindow = { width = 440, height = 520 }, -- The reader has no position until moved, so it starts centred.
    separateDialogue = false,   -- Whether the Dialogue tab has a window of its own.
    separateBooks = false,      -- Whether the Books tab has a window of its own.
    -- Where the separate Dialogue and Books windows first appear.
    separateDialogueWindow = { x = 540, y = 80, width = 440, height = 520 },
    separateBooksWindow = { x = 1000, y = 80, width = 440, height = 520 },
}

-- Values that aren't really settings, so restoring the defaults leaves them alone. The learnt chat icon isn't among
-- them, so restoring the defaults is the way to forget it if the character's icon ever changes.
local KEPT_ON_RESTORE = { readerOpen = true, welcomeDismissed = true }

local COLOUR_KEYS = { textColour = true, accentColour = true, playerColour = true, messageColour = true,
    optionColour = true, searchColour = true, boxBackgroundColour = true, boxTextColour = true }

local function deepCopy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = deepCopy(v) end
    return result
end

-- The defaults until the character's settings load.
Settings.values = deepCopy(DEFAULTS)

-- The dialogue box mode in effect, which falls back to the game's own box when the chosen one can't be used.
function Settings.dialogueMode()
    local values = Settings.values
    if not values.captureDialogueBoxes or Settings.fullScreenDialogue then return "native" end
    return values.dialogueMode
end

function Settings.replacing()
    return Settings.dialogueMode() ~= "native"
end

function Settings.customBoxOn()
    local mode = Settings.dialogueMode()
    return mode == "custom" or mode == "nativePlus"
end

-- Whether the custom dialogue box is laid out like the game's box, with the chat heads inside it.
function Settings.nativePlus()
    return Settings.dialogueMode() == "nativePlus"
end

function Settings.chatHeadsOn()
    local values = Settings.values
    -- Native + shows the heads inside the box instead.
    return values.captureDialogueBoxes and values.chatHeadPanels and not Settings.fullScreenDialogue
        and not Settings.nativePlus()
end

-- Called after a setting changes.
Settings.onChanged = nil

-- Whether the game's own full-screen dialogue option is on, which is read from the game rather than saved.
Settings.fullScreenDialogue = false
-- The game keeps that option in one bit of a player variable, whose changes main.lua passes on by its id.
Settings.FULL_SCREEN_VARIABLE = GameIDs.variable("OPTION_TOGGLE3")
local FULL_SCREEN_BIT = 1 << 23

-- Reads the game's full-screen dialogue option and passes on a change.
function Settings.checkFullScreen()
    local value = GameIDs.playerValue("OPTION_TOGGLE3")
    -- If the game has no such variable, treat full-screen dialogue as off.
    local on = value ~= nil and value & FULL_SCREEN_BIT ~= 0
    if on == Settings.fullScreenDialogue then return end
    Settings.fullScreenDialogue = on
    if Dev.log then Dev.log("the game's full-screen dialogue boxes are " .. (on and "on" or "off")) end
    Settings.onChanged("fullScreenDialogue")
end

-- Loading and saving

-- Snaps each font size to one its font has, for saved and default values alike.
local function snapFonts(values)
    for familyKey, sizeKey in pairs({ textFamily = "textSize", nameFamily = "nameSize" }) do
        local family = Fonts.familyByID[values[familyKey]]
        -- If the game no longer has the font, use the first font it has.
        if family == nil or not Fonts.usable(family) then
            for _, offered in ipairs(Fonts.FAMILIES) do
                if Fonts.usable(offered) then family = offered break end
            end
            values[familyKey] = family.id
        end
        values[sizeKey] = Fonts.snapSize(family, values[sizeKey], values[sizeKey], true)
    end
end

-- Loads a character's saved settings on top of the defaults.
function Settings.load(characterName)
    saveKey = KEY_PREFIX .. characterName
    local stored = PersistentDB:GetStructuredData(saveKey)
    local values = deepCopy(DEFAULTS)
    Settings.values = values
    -- Colours are read back from the hex strings they are saved as.
    for k, v in pairs(stored or {}) do
        if DEFAULTS[k] ~= nil then
            values[k] = COLOUR_KEYS[k] and tonumber(v, 16) or deepCopy(v)
        end
    end
    snapFonts(values)
    -- If the saved dialogue box mode is no longer offered, use the default.
    local offered = false
    for _, entry in ipairs(Settings.DIALOGUE_MODES) do offered = offered or entry.mode == values.dialogueMode end
    if not offered then values.dialogueMode = DEFAULTS.dialogueMode end
end

-- Settings are saved a moment after the last change instead of on every change, so dragging a slider or a window
-- doesn't write to disk every frame.
local SAVE_JOB = "settings save"

-- Saves now, in place of a save waiting to happen.
function Settings.flush()
    Later.cancel(SAVE_JOB)
    local savedValues = deepCopy(Settings.values)
    -- Saved numbers lose precision and colours come back transparent, so colours are saved as hex strings.
    for key in pairs(COLOUR_KEYS) do savedValues[key] = string.format("%08X", Settings.values[key]) end
    local ok, err = pcall(function() PersistentDB:SetStructuredData(saveKey, savedValues) end)
    -- If the game fails to write the save, print why; the next change tries again.
    if not ok then print("[read_later] could not save settings: " .. tostring(err)) end
end

-- Puts every setting back to its default and saves at once, optionally keeping the two dialogue box settings.
function Settings.restoreDefaults(keepDialogueBox)
    local kept = {}
    for key in pairs(KEPT_ON_RESTORE) do kept[key] = Settings.values[key] end
    if keepDialogueBox then
        kept.dialogueMode = Settings.values.dialogueMode
        kept.captureDialogueBoxes = Settings.values.captureDialogueBoxes
    end
    Settings.values = deepCopy(DEFAULTS)
    for key, value in pairs(kept) do Settings.values[key] = value end
    snapFonts(Settings.values)
    Settings.flush()
    Settings.onChanged()
end

-- Changes a setting, saves it a moment later and tells whoever is listening.
function Settings.set(key, value)
    Settings.values[key] = value
    Later.schedule(SAVE_JOB, SAVE_DELAY, Settings.flush)
    Settings.onChanged(key)
end

-- Where windows start, and where they are left

-- Keeps a window's position and size on the screen, allowing it to go past each edge by a given amount.
local NO_EDGES = { left = 0, top = 0, right = 0, bottom = 0 }
function Settings.fitToScreen(x, y, width, height, screenWidth, screenHeight, edges)
    edges = edges or NO_EDGES
    width = math.min(width, screenWidth + edges.left + edges.right)
    height = math.min(height, screenHeight + edges.top + edges.bottom)
    x = math.max(-edges.left, math.min(x, screenWidth - width + edges.right))
    y = math.max(-edges.top, math.min(y, screenHeight - height + edges.bottom))
    return x, y, width, height
end

-- Remembers where a window was moved or resized to.
function Settings.trackWindow(key, root)
    if Rects.same(root, Settings.values[key]) then return end
    -- No other module copies window positions, so listeners aren't told.
    Settings.values[key] = Rects.copyOne(root)
    Later.schedule(SAVE_JOB, SAVE_DELAY, Settings.flush)
end

-- Where the reader goes, which is where it was left or else the middle of the screen.
function Settings.readerRect(screenWidth, screenHeight)
    local saved = Settings.values.readerWindow
    local width, height = saved.width, saved.height
    local x = saved.x or math.floor((screenWidth - width) / 2)
    local y = saved.y or math.floor((screenHeight - height) / 2)
    return x, y, width, height
end

-- Where a chat head panel goes, which is where it was left or else beside the reader.
local HEAD_GAP = 8
function Settings.headRect(setting, screenWidth, screenHeight)
    local saved = Settings.values[setting]
    local x, y, width, height = saved.x, saved.y, saved.width, saved.height
    if x == nil then
        local readerX, readerY, readerWidth, readerHeight = Settings.readerRect(screenWidth, screenHeight)
        x = setting == "npcHeadPanel" and readerX - HEAD_GAP - width or readerX + readerWidth + HEAD_GAP
        y = readerY + math.floor((readerHeight - height) / 2)
    end
    return Settings.fitToScreen(x, y, width, height, screenWidth, screenHeight)
end

-- Fonts

-- The dialogue text's font family.
function Settings.textFamily()
    return Fonts.familyByID[Settings.values.textFamily]
end

-- The font family for names and headings.
function Settings.nameFamily()
    return Fonts.familyByID[Settings.values.nameFamily]
end

-- The dialogue text's font, in bold for an option under the mouse.
function Settings.font(bold)
    return Fonts.inFamily(Settings.textFamily(), bold, Settings.values.textSize)
end

-- The font for names and headings, in bold where the family has one.
function Settings.nameFont()
    return Fonts.inFamily(Settings.nameFamily(), true, Settings.values.nameSize)
end

return Settings
