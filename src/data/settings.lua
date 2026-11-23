-- The plugin's settings (fonts, colours, spacing, what's captured, window places and sizes), saved in
-- PersistentDB for each character. Until a character is known they're the defaults, and nothing is saved.

local DelayedSave = require("src/data/delayed_save")
local Fonts = require("src/data/fonts")

local Settings = {}

-- The most conversations kept: the history holds no more, and the "conversations kept" setting offers no
-- more. (Set here only; src/data/history.lua reads it.)
Settings.KEEP_MAX = 200

local KEY_PREFIX = "settings:"
local key = nil -- the current character's (KEY_PREFIX .. name), or nil while none is known
local SAVE_DELAY = 3.0 -- seconds after the last change

-- What stands in for the game's dialogue box ("Dialogue box" on the Settings page), in the menu's order. The menu
-- picks by position (its entry ids are numbers); the setting keeps the mode's name.
Settings.DIALOGUE_MODES = {
    { mode = "native", label = "Game's own" },      -- the game's box, left as it is
    { mode = "reader", label = "In the reader" },   -- picked and continued in the reader
    { mode = "window", label = "Custom dialogue box" }, -- ... in a window of its own (the current dialogue window)
    { mode = "nativePlus", label = "Native +" },    -- ... that window laid out as the game's box is (native_plus.lua)
}
-- The overall colour of the game's dialogue box background (its sprite, RS3_UI_DIALOGUE_BACKGROUND): the
-- background colour's default, and what text on that sprite is shadowed against.
Settings.GAME_BACKGROUND_TONE = 0xCCBA9AFF

local modeKnown = {}
for _, entry in ipairs(Settings.DIALOGUE_MODES) do modeKnown[entry.mode] = true end

local DEFAULTS = {
    family = 1,                 -- the text's font: Noto Sans (the game's dialogue box text)
    nameFamily = 7,             -- names' and headings' font: Cinzel (the game's dialogue box speaker)
    size = 20,                  -- the text's size
    nameSize = 18,              -- names' and headings' size
    paragraphGap = 3,
    chatHeadPanels = true,      -- panels showing the heads of who is talking (src/ui/chat_heads.lua)
    chatHeadsAlwaysNpc = true,  -- ... the NPC's shown even with nobody talking (off once its X closes it)
    chatHeadsAlwaysPlayer = true, -- ... and the player's
    chatHeadTransparency = 0,   -- ... the panels' own transparency, 0 to 100 (100: invisible, only the heads show)
    chatHeadsFollow = true,     -- ... the heads turned by where their panel is on screen
    gameColours = true,         -- text the game colours keeps its colours
    welcomeDismissed = false,   -- the "nothing here yet" panel closed for good
    hideContinueArrow = false,  -- no continue arrow beside the dialogue waiting to be continued
    newestOnTop = false,        -- newest conversations (and lines) at the top
    centreNamesReader = false,  -- speakers' names centred on the Dialogue tab
    -- (no x, y until moved: they start beside the reader, Settings.headRect)
    npcHeadWindow = { width = 180, height = 200 },
    playerHeadWindow = { width = 180, height = 200 },
    textColour = 0xFFFF00FF,
    accentColour = 0xFF00FFFF,  -- NPC names, headings, book titles
    playerColour = 0xCC66FFFF,  -- the player's name
    -- "Game message" and "Narration" panel titles, and options boxes' questions: the gold of the game's box titles
    messageColour = 0xF0BE79FF,
    optionColour = 0xFFFFFFFF,  -- options that can be picked now (white)
    searchColour = 0xFF3333FF,  -- search matches
    activeBackground = Settings.GAME_BACKGROUND_TONE, -- the dialogue box's background colour
    gameBackground = true,      -- ... the game's own background picture instead (its sprite), where it's shown
    activeTextColour = 0x000000FF, -- the current dialogue's text, there and in the reader (black, as the game's box)
    npcNameColours = true,      -- each NPC's name in a colour of its own
    readDialogueBoxes = true,   -- the game's dialogue boxes read (what replace, the current dialogue window and the
                                -- chat head panels need)
    captureBooks = true,
    captureChatbox = true,      -- NPC dialogue in the chatbox (needs the chatAccess permission)
    showMessages = true,        -- game messages shown on the Dialogue tab (hidden ones still saved and searched)
    showNarration = true,       -- ... narration
    showChatbox = true,         -- ... chatbox scenes
    conversationsKept = Settings.KEEP_MAX, -- finished conversations kept (0 to KEEP_MAX)
    dialogueMode = "nativePlus", -- what stands in for the game's dialogue box (Settings.DIALOGUE_MODES)
    activeWindowAlways = false, -- "Always show dialogue box": the current dialogue window up even with no dialogue
    showQuestHelper = true,     -- Quest Helper's highlighted options shown on ours (src/game/quest_helper.lua)
    activeWindow = { x = 300, y = 560, width = 520, height = 200 },
    windowOpen = true,
    window = { width = 440, height = 520 }, -- (no x, y until moved: it starts in the middle of the screen)
    separateDialogue = false,   -- the Dialogue tab in a window of its own
    separateBooks = false,      -- the Books tab in a window of its own
    -- The separate Dialogue and Books panels' first places (PrettyUI keeps them from then on).
    dialogueWindow = { x = 540, y = 80, width = 440, height = 520 },
    booksWindow = { x = 1000, y = 80, width = 440, height = 520 },
}

-- Not settings, so kept by Settings.restoreDefaults: whether the reader is open, the "nothing here yet" panel closed.
local KEPT_ON_RESTORE = { windowOpen = true, welcomeDismissed = true }

local COLOUR_KEYS = { "textColour", "accentColour", "playerColour", "messageColour", "optionColour", "searchColour",
    "activeBackground", "activeTextColour" }

Settings.values = {}

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k, v in pairs(value) do result[k] = copy(v) end
    return result
end

-- Workarounds

-- Workaround: PersistentDB keeps numbers as 32-bit floats, which hold only 24 bits exactly, so a stored
-- 0xE7D7B0FF comes back as 0xE7D7B100: its alpha lost, and it draws transparent. Colours are saved as
-- "RRGGBBAA" strings.
local function storedColour(value)
    return type(value) == "string" and tonumber(value, 16) or nil
end

local function colourForSaving(colour)
    return string.format("%08X", colour)
end

-- Loading and saving

local function save()
    if key == nil then return end
    local data = copy(Settings.values)
    for _, key in ipairs(COLOUR_KEYS) do data[key] = colourForSaving(Settings.values[key]) end
    local ok, err = pcall(function() PersistentDB:SetStructuredData(key, data) end)
    if not ok then print("[read_later] could not save settings: " .. tostring(err)) end
end

-- The features that rely on reading the game's dialogue boxes, as the settings allow: off while the boxes aren't
-- read ("Dialogue boxes"), and with the game's full-screen boxes too (they can't be laid under ours, and show
-- their own big heads). The settings themselves are kept, so each comes back as it was once what it relies on does.

-- The dialogue box mode in effect: the one chosen, or "native" while it can't be.
function Settings.dialogueMode()
    local values = Settings.values
    if not values.readDialogueBoxes or Settings.fullScreenDialogue then return "native" end
    return values.dialogueMode
end

function Settings.replacing()
    return Settings.dialogueMode() ~= "native"
end

function Settings.activeWindowOn()
    local mode = Settings.dialogueMode()
    return mode == "window" or mode == "nativePlus"
end

-- The current dialogue window laid out as the game's box is, its chat heads inside it.
function Settings.nativePlus()
    return Settings.dialogueMode() == "nativePlus"
end

function Settings.chatHeadsOn()
    local values = Settings.values
    -- (not with Native +, which shows the heads in the box)
    return values.readDialogueBoxes and values.chatHeadPanels and not Settings.fullScreenDialogue
        and not Settings.nativePlus()
end

-- Called after any setting changes (Settings.set, restoring the defaults), for whatever copies settings into
-- other modules (main.lua): function(key), key being the setting changed, or nil when they all may have.
Settings.onChanged = nil

local saver -- (below: it saves with save)

-- The game's own "use full screen dialogue boxes", as the game reports it (main.lua: on entering the game and
-- whenever its variable changes). Not a setting of ours, so not saved: the game is asked again each session.
Settings.fullScreenDialogue = false

function Settings.setFullScreenDialogue(on)
    Settings.fullScreenDialogue = on
    if Settings.onChanged then Settings.onChanged("fullScreenDialogue") end
end

-- A character's settings (what's saved for them, over the defaults; a saved value of the wrong type ignored), the
-- last character's saved first. characterName: nil for the defaults alone, before a character is known.
function Settings.load(characterName)
    if saver ~= nil then saver.flush() end
    key = characterName and KEY_PREFIX .. characterName or nil
    local stored = nil
    if key ~= nil then pcall(function() stored = PersistentDB:GetStructuredData(key) end) end
    local values = copy(DEFAULTS)
    Settings.values = values
    if type(stored) == "table" then
        for k, v in pairs(stored) do
            if DEFAULTS[k] ~= nil and type(v) == type(DEFAULTS[k]) then
                values[k] = copy(v)
            end
        end
        for _, key in ipairs(COLOUR_KEYS) do
            values[key] = storedColour(stored[key]) or DEFAULTS[key]
        end
    end
    if not modeKnown[values.dialogueMode] then values.dialogueMode = DEFAULTS.dialogueMode end
    -- A font no longer offered goes back to the default.
    local function offered(familyID)
        local family = Fonts.familyByID[familyID]
        return family ~= nil and Fonts.usable(family)
    end
    if not offered(values.family) then values.family = DEFAULTS.family end
    if not offered(values.nameFamily) then values.nameFamily = DEFAULTS.nameFamily end
    -- Each size one its font comes in (the nearest), once here rather than wherever it's shown.
    values.size = Fonts.snapSize(Settings.family(), values.size, values.size, true)
    values.nameSize = Fonts.snapSize(Settings.nameFamily(), values.nameSize, values.nameSize, true)
end

saver = DelayedSave.new("settings save", save, SAVE_DELAY)
Settings.flush = saver.flush

-- Every setting back to its default (windows' places and sizes too), saved at once.
-- keepReplace: the dialogue box mode, and reading the boxes it relies on, kept as they are (a dialogue box is up,
-- so they can't change now).
function Settings.restoreDefaults(keepReplace)
    local kept = {}
    for key in pairs(KEPT_ON_RESTORE) do kept[key] = Settings.values[key] end
    if keepReplace then
        kept.dialogueMode = Settings.values.dialogueMode
        kept.readDialogueBoxes = Settings.values.readDialogueBoxes
    end
    Settings.values = copy(DEFAULTS)
    for key, value in pairs(kept) do Settings.values[key] = value end
    saver.mark()
    saver.flush()
    if Settings.onChanged then Settings.onChanged() end
end

-- A change, saved a moment later (DelayedSave), and given to whatever copies settings (Settings.onChanged).
function Settings.set(key, value)
    Settings.values[key] = value
    saver.mark()
    if Settings.onChanged then Settings.onChanged(key) end
end

-- Where windows start, and where they are left

-- A window's place and size kept on a screenWidth x screenHeight screen: no bigger than it, and inside it. edges: how
-- far the window may go past each edge ({ left, top, right, bottom }; none if nil), as a PrettyUI window can, its
-- border's transparent strip outside the screen (WindowStyle.TITLED_EDGES). Returns x, y, width, height.
local NO_EDGES = { left = 0, top = 0, right = 0, bottom = 0 }
function Settings.fitToScreen(x, y, width, height, screenWidth, screenHeight, edges)
    edges = edges or NO_EDGES
    width = math.min(width, screenWidth + edges.left + edges.right)
    height = math.min(height, screenHeight + edges.top + edges.bottom)
    x = math.max(-edges.left, math.min(x, screenWidth - width + edges.right))
    y = math.max(-edges.top, math.min(y, screenHeight - height + edges.bottom))
    return x, y, width, height
end

-- Remembers where a window (its root component) was moved or resized to, in the setting `key` (a
-- { x, y, width, height } table), when that differs from what's saved.
function Settings.trackWindow(key, root)
    local saved = Settings.values[key]
    if root.x == saved.x and root.y == saved.y and root.width == saved.width and root.height == saved.height then
        return
    end
    -- (saved, but not given to the other modules: none of them copies a window's place)
    Settings.values[key] = { x = root.x, y = root.y, width = root.width, height = root.height }
    saver.mark()
end

-- The reader: where it was left, or (never moved) in the middle of a screenWidth x screenHeight screen.
-- Returns x, y, width, height.
function Settings.readerRect(screenWidth, screenHeight)
    local saved = Settings.values.window
    local width, height = saved.width, saved.height
    local x = saved.x or math.floor((screenWidth - width) / 2)
    local y = saved.y or math.floor((screenHeight - height) / 2)
    return x, y, width, height
end

-- A chat head panel (setting: npcHeadWindow or playerHeadWindow): where it was left, or (never moved)
-- beside the reader, half way down it: the NPC's on its left, the player's on its right. Either way kept
-- on the screen. Returns x, y, width, height.
local HEAD_GAP = 8
function Settings.headRect(setting, screenWidth, screenHeight)
    local saved = Settings.values[setting]
    local x, y, width, height = saved.x, saved.y, saved.width, saved.height
    if x == nil or y == nil then
        local readerX, readerY, readerWidth, readerHeight = Settings.readerRect(screenWidth, screenHeight)
        x = setting == "npcHeadWindow" and readerX - HEAD_GAP - width or readerX + readerWidth + HEAD_GAP
        y = readerY + math.floor((readerHeight - height) / 2)
    end
    return Settings.fitToScreen(x, y, width, height, screenWidth, screenHeight)
end

-- Fonts

-- The text's font family.
function Settings.family()
    return Fonts.familyByID[Settings.values.family]
end

-- The names' and headings' font family.
function Settings.nameFamily()
    return Fonts.familyByID[Settings.values.nameFamily]
end

-- The text's font (bold: for an option under the mouse).
function Settings.font(bold)
    return Fonts.inFamily(Settings.family(), bold, Settings.values.size)
end

-- The names' and headings' font: bold where the family has one, at their size.
function Settings.nameFont()
    return Fonts.inFamily(Settings.nameFamily(), true, Settings.values.nameSize)
end

return Settings
