-- The game's dialogue boxes: the boxes someone speaks in, message and item boxes, options boxes and a cutscene's
-- subtitles. Boxes and their parts are known by the game's names for them and turned into ids once, here. Capture
-- reads each box by these parts, and OptionButtons lays the box and its buttons under our window by them.
--
-- A box's spec ends up with: name, interfaceID and kind (speech, message or options); headIDs; for a speech box,
-- speakerID and textID (nil when it is read generically), role, namedByHeads, fullScreen, subtitles; for a speech or
-- message box, continueButtonID, continueClickID and continuePressedID; for an options box, noContinue, promptID,
-- skipIDs, optionIDs (its option labels), buttonIDs (its option buttons) and pressedIDs (their pressed layers).

local GameIDs = require("src/game/game_ids")
local InterfaceText = require("src/game/interface_text")

local DialogueBoxes = {}

local partID = InterfaceText.partID

-- The boxes in which someone speaks, with the parts that hold the speaker, the text and the chat heads.
local SPEECH_BOXES = {
    { name = "CHAT_V2_LEFT", role = "npc", speaker = "TITLE_TEXT", text = "CHAT_TEXT", heads = { "CHATHEAD_1" } },
    { name = "CHAT_V2_RIGHT", role = "player", speaker = "TITLE_TEXT", text = "CHAT_TEXT", heads = { "CHATHEAD_1" } },
    { name = "CHAT_V2_LEFT_OVERLAY", role = "npc", speaker = "TITLE_TEXT", text = "CHAT_TEXT",
        heads = { "CHATHEAD_1" } },
    { name = "CHAT_V2_RIGHT_OVERLAY", role = "player", speaker = "TITLE_TEXT", text = "CHAT_TEXT",
        heads = { "CHATHEAD_1" } },
    -- Two speakers at once, whose title is always empty, so they are named from their chat heads.
    { name = "CHAT_V2_PAIR", speaker = "TITLE_TEXT", text = "CHAT_TEXT", heads = { "CHATHEAD_LEFT", "CHATHEAD_RIGHT" },
        namedByHeads = true },
    -- The game's full-screen dialogue boxes.
    { name = "CHAT_V3", heads = { "CHATHEAD_L", "CHATHEAD_R" }, fullScreen = true },
    { name = "CHAT_V3_OVERLAY", heads = { "CHATHEAD_L", "CHATHEAD_R" }, fullScreen = true },
    -- A cutscene's subtitles, which are read like a dialogue box but move on by themselves.
    { name = "CUTSCENE_SUBTITLE_PANEL", text = "TEXT", noContinue = true, subtitles = true },
}

-- Message and item boxes, which have no speaker, so all of their visible text is read.
local MESSAGE_BOXES = {
    { name = "MESBOX_V2" },
    { name = "OBJBOX_V2" },
    { name = "OBJBOX_OVERLAY_V2" },
}

-- The options boxes, with the part that holds each one's prompt and any other parts that aren't options.
local OPTIONS_BOXES = {
    { name = "CHOICE_V2", prompt = "BORDER" },
    { name = "CHOICE_V2_OVERLAY", prompt = "BORDER" },
    { name = "CHOICE_V2_FREM", prompt = "BORDER" },
    -- The full-screen options box stays shown all through a full-screen conversation, so it counts only with options.
    { name = "CHAT_V3_CHOICE", prompt = "TITLE_TEXT", skip = { "CHAT_RIGHT_NAME_TEXT" }, fullScreen = true },
    { name = "MULTICHOICE" },
}
local MAX_OPTIONS = 5 -- the most options the game's options box can show at once
DialogueBoxes.MAX_OPTIONS = MAX_OPTIONS

DialogueBoxes.all = {} -- Every box the game knows: speech, then message boxes, then options.
DialogueBoxes.byInterface = {} -- Each box by its interface id.
DialogueBoxes.subtitleBox = nil -- The subtitle panel, which is looked at only during a cutscene.

-- Turns each listed box into its spec, by looking up its interface and its parts' ids.
for _, group in ipairs({
    { kind = "speech", boxes = SPEECH_BOXES }, { kind = "message", boxes = MESSAGE_BOXES },
    { kind = "options", boxes = OPTIONS_BOXES },
}) do
    local kind = group.kind
    -- If the game doesn't know a box's interface, the box is left out.
    for _, spec in ipairs(GameIDs.withInterfaces(group.boxes)) do
        spec.kind = kind
        -- The chat head parts, which are hidden when the box is laid under our window.
        spec.headIDs = {}
        for _, part in ipairs(spec.heads or {}) do
            local staticID = partID(spec, part)
            -- If a head part is unknown, leave it out.
            if staticID ~= nil then spec.headIDs[#spec.headIDs + 1] = staticID end
        end
        if kind == "speech" then
            local speakerID, textID = partID(spec, spec.speaker), partID(spec, spec.text)
            -- If the text part, or a speaker part the box should have, is unknown, the box is read generically.
            if textID ~= nil and (speakerID ~= nil or spec.speaker == nil) then
                spec.speakerID, spec.textID = speakerID, textID
            end
        end
        if kind == "options" then
            -- Options are picked, not continued. The box's pressed layers, option labels and option buttons (laid
            -- under our window) are numbered, and its other labels start with its prompt.
            spec.noContinue = true
            -- If no pressed layer is known, picks come from clicks and keys; if any option label or button is
            -- unknown, that list is dropped.
            local pressedIDs, pressedFound = GameIDs.numberedStaticIDs(spec.name .. "__OPTION_", "_HIT", MAX_OPTIONS)
            spec.pressedIDs = pressedFound > 0 and pressedIDs or nil
            local optionIDs, optionsFound = GameIDs.numberedStaticIDs(spec.name .. "__OPTION_TEXT_", "", MAX_OPTIONS)
            spec.optionIDs = optionsFound == MAX_OPTIONS and optionIDs or nil
            local buttonIDs, buttonsFound = GameIDs.numberedStaticIDs(spec.name .. "__OPTION_", "", MAX_OPTIONS)
            spec.buttonIDs = buttonsFound == MAX_OPTIONS and buttonIDs or nil
            spec.promptID = partID(spec, spec.prompt)
            -- If the prompt part is unknown, no part is skipped and the prompt is left empty.
            if spec.promptID ~= nil then
                spec.skipIDs = { [spec.promptID] = true }
                for _, part in ipairs(spec.skip or {}) do
                    local staticID = partID(spec, part)
                    -- If a part to skip is unknown, it is read like any other.
                    if staticID ~= nil then spec.skipIDs[staticID] = true end
                end
            end
        else
            -- The continue button shows only while the box waits for the player; if it is unknown, the box counts
            -- as always waiting to be continued.
            spec.continueButtonID = GameIDs.staticID(spec.name .. "__CLICK_CONTINUE_BUTTON")
            -- The click layer is what is laid under our window, and its pressed layer shows while it is pressed. If
            -- the click layer is unknown, the box's continue button isn't laid under our window.
            spec.continueClickID = GameIDs.staticID(spec.name .. "__CLICK_CONTINUE")
            spec.continuePressedID = spec.continueClickID
                and GameIDs.staticID(spec.name .. "__CLICK_CONTINUE_BUTTON_HIT")
        end
        DialogueBoxes.all[#DialogueBoxes.all + 1] = spec
        DialogueBoxes.byInterface[spec.interfaceID] = spec
        if spec.subtitles then DialogueBoxes.subtitleBox = spec end
    end
end

return DialogueBoxes
