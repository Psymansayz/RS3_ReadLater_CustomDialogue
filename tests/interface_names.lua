-- The game's interface and component ids by name, as the client's id.Interface and id.Component give them
-- (seen in game: the dev NAMES| log), for the tests' stand-ins: requiring this adds them to the global id
-- tables, keeping what the test's own stand-ins answer for other names, and how they iterate.
local NAMES = {
    CHAT_V2_LEFT = 1184, CHAT_V2_RIGHT = 1191, CHAT_V2_LEFT_OVERLAY = 1192, CHAT_V2_RIGHT_OVERLAY = 1131,
    CHAT_V2_PAIR = 1187, CHAT_V3 = 327, CHAT_V3_OVERLAY = 416,
    MESBOX_V2 = 1186, OBJBOX_V2 = 1189, OBJBOX_OVERLAY_V2 = 1190,
    CHOICE_V2 = 1188, CHOICE_V2_OVERLAY = 580, CHOICE_V2_FREM = 1193, CHAT_V3_CHOICE = 387, MULTICHOICE = 1692,
    BOOK_BIG = 960, MESSAGESCROLL = 220, FT3_DOSSIER = 972, CUTSCENE_SUBTITLE_PANEL = 1372, IMAGE_SEQUENCE = 94,
}
-- Components: interface name, part name, static id.
local PARTS = {
    { "CHAT_V2_LEFT", "TITLE_TEXT", 4 }, { "CHAT_V2_LEFT", "CHAT_TEXT", 10 }, { "CHAT_V2_LEFT", "CLICK_CONTINUE", 15 },
    { "CHAT_V2_LEFT", "CLICK_CONTINUE_BUTTON", 11 },
    { "CHAT_V2_RIGHT", "CLICK_CONTINUE_BUTTON", 11 },
    { "CHAT_V2_RIGHT", "TITLE_TEXT", 4 }, { "CHAT_V2_RIGHT", "CHAT_TEXT", 10 }, { "CHAT_V2_RIGHT", "CLICK_CONTINUE", 15 },
    { "OBJBOX_V2", "CLICK_CONTINUE", 20 }, { "MESBOX_V2", "CLICK_CONTINUE", 8 },
    { "CHAT_V2_LEFT_OVERLAY", "CLICK_CONTINUE", 15 }, { "CHAT_V2_RIGHT_OVERLAY", "CLICK_CONTINUE", 15 },
    { "CHAT_V2_PAIR", "CLICK_CONTINUE", 20 }, { "CHAT_V3", "CLICK_CONTINUE", 6 },
    { "CHOICE_V2", "BORDER", 3 }, { "CHOICE_V2_OVERLAY", "BORDER", 39 }, { "CHOICE_V2_FREM", "BORDER", 33 },
    { "CHAT_V3_CHOICE", "TITLE_TEXT", 8 }, { "CHAT_V3_CHOICE", "CHAT_RIGHT_NAME_TEXT", 19 },
    { "BOOK_BIG", "MAINMODAL_WINDOW_BORDER", 79 }, { "BOOK_BIG", "PAGENUM_RIGHT", 77 }, { "BOOK_BIG", "PAGENUM_LEFT", 78 },
    { "BOOK_BIG", "LINE2A", 30 }, { "BOOK_BIG", "LINE1F", 59 }, { "BOOK_BIG", "RIGHT_ARROW", 75 },
    { "FT3_DOSSIER", "NEXT_LAYER", 2 }, { "CUTSCENE_SUBTITLE_PANEL", "TEXT", 3 },
    { "CHAT_V2_LEFT", "CHATHEAD_1", 8 }, { "CHAT_V2_RIGHT", "CHATHEAD_1", 8 },
    { "CHAT_V2_PAIR", "CHATHEAD_LEFT", 8 }, { "CHAT_V2_PAIR", "CHATHEAD_RIGHT", 13 },
    { "CHAT_V2_PAIR", "TITLE_TEXT", 4 }, { "CHAT_V2_PAIR", "CHAT_TEXT", 15 },
    { "CHAT_V2_LEFT_OVERLAY", "TITLE_TEXT", 4 }, { "CHAT_V2_LEFT_OVERLAY", "CHAT_TEXT", 10 },
    { "CHAT_V2_RIGHT_OVERLAY", "TITLE_TEXT", 4 }, { "CHAT_V2_RIGHT_OVERLAY", "CHAT_TEXT", 10 },
    { "CHAT_V3", "CHATHEAD_L", 15 }, { "CHAT_V3", "CHATHEAD_R", 20 },
}
local COMPONENTS = {}
for _, part in ipairs(PARTS) do COMPONENTS[part[1] .. "__" .. part[2]] = (NAMES[part[1]] << 16) | part[3] end

-- A stand-in table answering these names first, then the test's own (unknown names: -1, as the client).
local function withNames(own, names)
    own = own or {}
    local ownMeta = getmetatable(own)
    return setmetatable({}, {
        __index = function(_, name)
            if names[name] ~= nil then return names[name] end
            local value = own[name]
            if value == nil then return -1 end
            return value
        end,
        __pairs = function()
            if ownMeta ~= nil and ownMeta.__pairs ~= nil then return ownMeta.__pairs(own) end
            return next, own, nil
        end,
    })
end

-- The game's mini menu enumerations (as documented), unless the test has its own.
MiniMenuEntryType = MiniMenuEntryType or { NONE = 0, INTERFACE = 1, OBJ = 2, LOC = 3, NPC = 4, OTHER = 5,
    MINIMENU = 6, PLAYER = 7, SELF = 8, MAP = 9, PLUGIN = 10 }
MiniMenuActionType = MiniMenuActionType or { CANCEL = 1006 }
-- The keys and model types the plugin uses (as the client numbers them), unless the test has its own.
GameKey = GameKey or { _1 = 16, _2 = 17, _3 = 18, _4 = 19, _5 = 20, _6 = 21, _7 = 22, _8 = 23, _9 = 24, SPACE = 83 }
ui = ui or {}
ui.ModelType = ui.ModelType or { NPC_HEAD = 2, PLAYER_HEAD = 3 }

id = id or {}
id.Interface = withNames(id.Interface, NAMES)
id.Component = withNames(id.Component, COMPONENTS)
return NAMES
