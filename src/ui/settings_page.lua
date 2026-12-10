-- The reader's Settings tab, which lists every setting in categories that open and close. Controls that depend on
-- other settings or on the game keep an update function, and these are rerun whenever something changes.

local Chatbox = require("src/game/chatbox")
local Dev = require("src/dev")
local History = require("src/data/history")
local Settings = require("src/data/settings")
local Fonts = require("src/data/fonts")
local State = require("src/ui/reader_state")
local ChatHeads = require("src/ui/chat_heads")
local Flow = require("src/ui/flow")
local PageControls = require("src/ui/page_controls")
local DialogueTab = require("src/ui/dialogue_tab")
local BooksTab = require("src/ui/books_tab")
local Later = require("src/later")
local Reader = State.Reader

local SettingsPage = {}

-- The two font choices, each with its labels, the settings it saves to, and two functions that return its current
-- family and its current font.
local TEXT_FONT = { label = "Text font", sizeLabel = "Text size: ", familyKey = "textFamily", sizeKey = "textSize",
    family = Settings.textFamily, font = function() return Settings.textFont(false) end }
local NAME_FONT = { label = "Names and headings font", sizeLabel = "Names and headings size: ",
    familyKey = "nameFamily", sizeKey = "nameSize",
    family = Settings.nameFamily, font = Settings.nameFont }

-- The label above a size slider, which also says when the font is really shown at a different size.
local function sizeNote(spec)
    local size = Settings.values[spec.sizeKey]
    local font, family = spec.font(), spec.family()
    local note = spec.sizeLabel .. size
    local low, high = Fonts.sizeRange(family)
    if low == high then
        note = note .. "   (" .. family.label .. " comes in one size)"
    elseif font.size ~= size then
        note = note .. "   (" .. family.label .. " is shown at " .. font.size .. ")"
    end
    return note
end

-- PrettyUI doesn't close its dialogs when the plugin unloads, so the open one is tracked to close with our windows.
local openConfirm = nil

-- Asks the player to confirm before doing something that can't be undone. The confirm button says "Clear" unless
-- another label is given, since most of the callers clear something.
local function confirm(title, body, onConfirm, confirmLabel)
    State.makeWindow("confirmation \"" .. title .. "\"", function()
        openConfirm = State.PrettyUI.Confirm.new(State.windowOf("reader").parent, {
            categoryID = "auto",
            title = title, body = body, confirmLabel = confirmLabel or "Clear",
            onConfirm = function()
                openConfirm = nil
                return onConfirm()
            end,
            onCancel = function() openConfirm = nil end,
        })
    end)
end

-- Closes any confirmation still open, for when the reader's windows are destroyed.
function SettingsPage.closeConfirm()
    if openConfirm ~= nil then openConfirm:Destroy() end
    openConfirm = nil
end

-- Notes explaining why a setting is unavailable.
local FULL_SCREEN_NOTE = "Not available while the game's \"Use full screen dialogue boxes\" setting is enabled."
local NEEDS_BOXES = "Needs Dialogue boxes (Transcribed text) enabled."
-- Added to the explanation of a setting that only works while the game's dialogue box is replaced.
local NEEDS_REPLACE = "<br>Only available while the game's dialogue box is replaced (Dialogue box, in Plugin "
    .. "behaviour)."

-- Reruns one list of the Settings page's update functions, if the page exists. State.settingsUpdates holds two
-- lists: updates (every update function) and lockUpdates (those that also follow the dialogue box lock).
local function rerun(list)
    local updateLists = State.settingsUpdates
    if updateLists == nil then return end
    for _, update in ipairs(updateLists[list]) do update() end
end

-- Brings every control that depends on other settings or the game up to date after something changes.
function SettingsPage.refresh() rerun("updates") end

-- Updates only the controls locked while a dialogue box is up, since that happens often; a hidden tab catches up once
-- it shows.
function SettingsPage.lockChanged()
    if State.tabOnScreen("settings") then rerun("lockUpdates") else State.renderWhenShown.settings = true end
end

-- Registers a control's update function to rerun on changes, and runs it once now. With followsLock it is also rerun
-- when the dialogue box lock changes (State.replaceLocked).
local function track(update, followsLock)
    local updateLists = State.settingsUpdates
    updateLists.updates[#updateLists.updates + 1] = update
    if followsLock then updateLists.lockUpdates[#updateLists.lockUpdates + 1] = update end
    update()
end

-- PrettyUI's slider has no way to change its range, so its limits are set directly and it is redrawn.
local function setSizeRange(slider, family, value)
    local low, high = Fonts.sizeRange(family)
    slider.min, slider.max = low, math.max(high, low + 1)
    slider:SetDisabled(high <= low)
    slider:SetValue(value, false)
    slider:Refresh()
end

-- The options for a tooltip of the page's usual width.
local function tooltip(text)
    return { text = text, maxWidth = State.TOOLTIP_WIDTH }
end

local INFO_SIZE, INFO_ROOM = 20, 28 -- The information icon's size, and the room it takes with its gap.

-- Adds an information icon at the category's right edge so all the icons line up.
local function addInfoIcon(owner, text)
    return owner:AddSpriteButton("INFO", nil, { inline = true, size = INFO_SIZE, offsetY = 1,
        x = -(owner._flowLayout.paddingRight + INFO_SIZE), xAnchor = 1.0, tooltip = tooltip(text) })
end

-- Makes a control as wide as its category while leaving room for an information icon.
local function leaveInfoRoom(owner, options)
    local layout = owner._flowLayout
    options.width = -(layout.paddingLeft + layout.paddingRight + INFO_ROOM)
    options.widthAnchor = 1.0
    return options
end

-- Adds checkboxes for on-off settings, each given as { label, setting key }, greyed out whenever they can't apply
-- or can't be changed right now.
-- The conditions, all optional: info (a fixed explanation, shown on an information icon); infoNow() (an explanation
-- that changes, used when there is no info); unavailable() (whether the settings can't apply now, which greys them
-- out and shows them unticked); locked() (whether they can't be changed now, which greys them out as they are, and
-- is checked again when the dialogue box lock changes); confirmOn (the title, body and confirmLabel of a
-- confirmation asked before a setting is turned on). The explanation from infoNow is only brought up to date
-- along with unavailable or locked, and it must return text when the checkboxes are made, as that makes the icon.
local function settingCheckboxes(owner, settings, conditions)
    local items = {}
    for index, setting in ipairs(settings) do
        local label, key = setting[1], setting[2]
        items[index] = { text = label, value = key, selected = Settings.values[key] }
    end
    -- Adds the checkboxes with an optional information icon. A setting that asks first stays unticked until the
    -- player confirms.
    local ask = conditions.confirmOn
    local options = { maxLines = Flow.TITLE_LINES, onChange = function(control, _, key, on)
        if not (on and ask) then return Settings.set(key, on) end
        control:SetSelected(key, false, false)
        confirm(ask.title, ask.body, function()
            Settings.set(key, true)
            control:SetSelected(key, true, false)
        end, ask.confirmLabel)
    end }
    local explanation = conditions.info or (conditions.infoNow and conditions.infoNow())
    if explanation ~= nil then leaveInfoRoom(owner, options) end
    local control = owner:AddCheckboxButton(items, options)
    local icon = explanation ~= nil and addInfoIcon(owner, explanation) or nil
    if conditions.unavailable or conditions.locked then
        track(function()
            local unavailable = conditions.unavailable ~= nil and conditions.unavailable()
            control:SetDisabled(unavailable or (conditions.locked ~= nil and conditions.locked()))
            for _, setting in ipairs(settings) do
                local key = setting[2]
                control:SetSelected(key, Settings.values[key] and not unavailable, false)
            end
            if conditions.infoNow then icon:SetTooltip(tooltip(conditions.infoNow())) end
        end, conditions.locked ~= nil) -- A control with a lock condition also follows the dialogue box lock.
    end
end

-- Adds one such checkbox.
local function settingCheckbox(owner, text, key, conditions)
    settingCheckboxes(owner, { { text, key } }, conditions)
end

-- The grey used for a setting that can't apply right now.
local GREY = 0x8B8882FF

-- Returns a function that greys a text out or gives it back its own colour.
local function greyWith(text)
    local ownColour = text.rgba
    return function(unavailable) text.rgba = unavailable and GREY or ownColour end
end

-- An explanation that adds a note when the setting needs the game's dialogue box to be replaced.
local function withReplaceNote(text)
    return function() return text .. (Settings.replacing() and "" or NEEDS_REPLACE) end
end

-- Whether the game's dialogue box isn't replaced, which makes the settings that need it unavailable.
local function notReplacing() return not Settings.replacing() end

-- Adds a font menu with a size slider limited to the sizes that font comes in.
local function fontPicker(owner, spec)
    -- currentFamily is the spec's function returning the family chosen now.
    local familyKey, sizeKey, currentFamily = spec.familyKey, spec.sizeKey, spec.family
    local note, slider
    owner:AddText(spec.label)
    -- The font menu lists each font with its range of sizes.
    local entries = {}
    for _, listedFamily in ipairs(Fonts.FAMILIES) do
        -- If the game has none of a family's fonts, leave it out of the menu.
        if Fonts.usable(listedFamily) then
            local low, high = Fonts.sizeRange(listedFamily)
            local range = low == high and tostring(low) or (low .. "-" .. high)
            entries[#entries + 1] = { label = listedFamily.label .. " (" .. range .. ")", id = listedFamily.id }
        end
    end
    owner:AddComboBox({
        entries = entries,
        selectedID = Settings.values[familyKey],
        onChange = function(_, entryID, _, eventType)
            if eventType ~= ui.SelectionChangeEvent.SELECTED or entryID == Settings.values[familyKey] then
                return
            end
            -- Snap the size to one the new font has, saving the font and size as a single change.
            Settings.values[familyKey] = entryID
            -- The slider hasn't moved, so the size is given as both where it is and where it was, and counted as a
            -- drag, which takes it to the nearest size the new font has.
            local current = Settings.values[sizeKey]
            local dragging = true
            Settings.set(sizeKey, Fonts.snapSize(currentFamily(), current, current, dragging))
            setSizeRange(slider, currentFamily(), Settings.values[sizeKey])
            PageControls.relabel(owner, note, sizeNote(spec))
        end,
    })
    note = owner:AddText(sizeNote(spec))
    slider = owner:AddSlider({
        min = 0, max = 1, step = 1, -- The real range is set below.
        -- Only sizes the font comes in can be chosen.
        onChange = function(control, value)
            local dragging = control.dragStart ~= nil
            local size = Fonts.snapSize(currentFamily(), value, Settings.values[sizeKey], dragging)
            if size ~= value then control:SetValue(size, false) end
            if size == Settings.values[sizeKey] then return end
            Settings.set(sizeKey, size)
            -- Only lay the section out again when the note's bracketed part comes or goes.
            local text = sizeNote(spec)
            local keepLayout = (text:find("(", 1, true) == nil) == (note.content:find("(", 1, true) == nil)
            PageControls.relabel(owner, note, text, keepLayout)
        end,
    })
    setSizeRange(slider, currentFamily(), Settings.values[sizeKey])
end

-- Builds the Text category: the two fonts and their sizes, the paragraph spacing, how names and the game's
-- formatting are shown, and the colours.
local function buildText(owner)
    local values = Settings.values
    fontPicker(owner, TEXT_FONT)
    fontPicker(owner, NAME_FONT)
    local gapLabel = owner:AddText("Paragraph spacing: " .. values.paragraphGap)
    owner:AddSlider({
        min = 0,
        max = 24,
        step = 1,
        value = values.paragraphGap,
        onChange = function(_, value)
            Settings.set("paragraphGap", value)
            gapLabel.content = "Paragraph spacing: " .. value
        end,
    })
    settingCheckbox(owner, "Centre names in the reader", "centreNamesReader", {})
    settingCheckbox(owner, "Keep the game's text formatting", "gameColours", {
        info = "Text the game displays in a unique colour retains that colour (usually warnings or important "
            .. "phrases), and its underlines, strikethroughs and other formatting are kept.",
    })
    owner:AddTitle("Colours")
    -- Each colour's row. An entry's fields: key (the setting); label, or labelNow() for a label that changes with
    -- other settings; unavailable() (optional, whether the colour can't apply now); info (the explanation on the
    -- row's information icon, which an entry with unavailable must have and no other entry shows); after()
    -- (optional, adds controls straight after the row). labelNow is only followed on an entry with no unavailable.
    local colours = {
        { key = "textColour", label = "Text" },
        -- The accent colour's label leaves out NPC names when they each have their own colour.
        { key = "accentColour", labelNow = function()
            return Settings.values.npcNameColours and "Headings and book titles"
                or "NPC names, headings, and book titles"
        end },
        { key = "playerColour", label = "Your name" },
        { key = "messageColour", label = "Game message and narration titles" },
        -- The rest, except search matches, only apply while the game's dialogue box is replaced.
        { key = "optionColour", label = "Options you can pick now", unavailable = notReplacing,
            info = "The options in the dialogue you can click to pick, in the window where you pick them.",
            after = function()
                settingCheckbox(owner, "Show options on the game's buttons", "optionButtons", {
                    infoNow = withReplaceNote("The options you can pick drawn on the game's own option buttons."),
                    unavailable = notReplacing,
                })
            end },
        { key = "searchColour", label = "Search matches" },
        { key = "boxTextColour", label = "Dialogue box text", unavailable = notReplacing,
            info = "The dialogue in progress, where it stands in for the game's dialogue box." },
        { key = "boxBackgroundColour", label = "Dialogue box background",
            unavailable = function() return notReplacing() or Settings.values.gameBackground end,
            info = "Behind the dialogue in progress, where it stands in for the game's dialogue box." },
    }
    local layout = owner._flowLayout
    for _, entry in ipairs(colours) do
        local label = entry.labelNow and entry.labelNow() or entry.label
        local picker = owner:AddColourPicker({
            value = values[entry.key],
            windowTitle = label,
            onChange = function(_, colour) Settings.set(entry.key, colour) end,
        })
        -- The picker's label fills the rest of the row, leaving room for an information icon.
        local x = picker.root.x + picker.root.width + layout.columnGap
        local text = owner:AddText({ text = label, inline = true, x = x,
            width = -(x + layout.paddingRight + INFO_ROOM), widthAnchor = 1.0, maxLines = Flow.TITLE_LINES })
        if entry.unavailable then
            -- A colour that can't always apply gets an information icon, and while it can't apply its picker is
            -- disabled, its label greyed out and its explanation given the note on replacing the game's box.
            local icon, grey, infoNow = addInfoIcon(owner, entry.info), greyWith(text), withReplaceNote(entry.info)
            track(function()
                local unavailable = entry.unavailable()
                picker:SetDisabled(unavailable)
                grey(unavailable)
                icon:SetTooltip(tooltip(infoNow()))
            end)
        elseif entry.labelNow then
            -- A label that depends on other settings is written again when they change.
            track(function() PageControls.relabel(owner, text, entry.labelNow()) end)
        end
        -- Controls that belong with a colour are added straight after its row.
        if entry.after then entry.after() end
    end
    settingCheckbox(owner, "Use the game's dialogue background", "gameBackground", {
        infoNow = withReplaceNote("The game's own dialogue box background picture behind the dialogue, in "
            .. "place of the colour above, wherever the game's dialogue box is replaced."),
        unavailable = notReplacing,
    })
    settingCheckbox(owner, "Give each NPC's name a unique colour", "npcNameColours", {
        info = "Derived from the NPC's name, so the same NPC always has the same colour.",
    })
end

local HEADS_OFF = "<br>Only available while chat heads are shown (Show chat heads during dialogue)."
-- Builds the chat head settings, which are greyed out whenever the plugin's chat heads can't be shown.
local function buildHeads(owner)
    local values = Settings.values
    -- Why the chat heads can't be shown right now.
    local function unavailableReason()
        if Settings.fullScreenDialogue then
            return "Not available while the game uses its full screen dialogue boxes, which show their own chat "
                .. "heads."
        elseif Settings.nativePlus() then
            return "Not available with the Native + dialogue box, which shows the chat heads in the box."
        elseif not values.captureDialogueBoxes then
            return NEEDS_BOXES
        end
        return nil
    end
    settingCheckbox(owner, "Show chat heads during dialogue", "chatHeadPanels", {
        infoNow = function()
            return unavailableReason()
                or "The NPC's and your chat heads, each in a panel of its own, while a dialogue box is up."
        end,
        unavailable = function() return unavailableReason() ~= nil end,
    })
    local headsUnavailable = function() return not Settings.chatHeadsOn() end
    local alwaysInfo = "Shown even with nobody talking, so you can move and resize the panels where you want them. "
        .. "Closing a panel with its X disables this setting."
    settingCheckboxes(owner, {
        { "Always show the NPC chat head panel", "chatHeadsAlwaysNpc" },
        { "Always show your chat head panel", "chatHeadsAlwaysPlayer" },
    }, {
        infoNow = function() return alwaysInfo .. (headsUnavailable() and HEADS_OFF or "") end,
        unavailable = headsUnavailable,
    })
    local transparencyText = function(value)
        return "Chat head panel transparency: " .. value .. "%"
            .. (value >= 100 and " (hides panel borders, unless always shown)" or "")
    end
    local transparencyLabel = owner:AddText(transparencyText(values.chatHeadTransparency))
    local slider = owner:AddSlider({
        min = 0,
        max = 100,
        step = 5,
        value = values.chatHeadTransparency,
        onChange = function(_, value)
            local wasFull = Settings.values.chatHeadTransparency >= 100
            Settings.set("chatHeadTransparency", value)
            -- Only lay the section out again when the label's extra note comes or goes.
            PageControls.relabel(owner, transparencyLabel, transparencyText(value), (value >= 100) == wasFull)
        end,
    })
    local grey = greyWith(transparencyLabel)
    track(function()
        local unavailable = headsUnavailable()
        grey(unavailable)
        slider:SetDisabled(unavailable)
    end)
    settingCheckbox(owner, "Chat heads always look towards the centre of the screen", "chatHeadsFollow",
        { unavailable = headsUnavailable })
end

-- Builds the Interfaces category: the continue arrow, and which tabs get a separate window.
local function buildInterfaces(owner)
    -- Why the continue arrow isn't used right now.
    local function arrowUnusedReason()
        if not Settings.replacing() then return NEEDS_REPLACE end
        if Settings.nativePlus() then
            return "<br>Not used with Native +, which shows the game's own continue button."
        end
        return nil
    end
    settingCheckbox(owner, "Hide continue arrow", "hideContinueArrow", {
        infoNow = function()
            return "With the game's dialogue box replaced, the arrow beside the dialogue in progress when you can "
                .. "click it to continue." .. (arrowUnusedReason() or "")
        end,
        unavailable = function() return arrowUnusedReason() ~= nil end,
    })
    owner:AddTitle("Windows")
    settingCheckboxes(owner, {
        { "Separate dialogue window", "separateDialogue" },
        { "Separate books window", "separateBooks" },
    }, { info = "Each a window of its own instead of a tab here. Closing one closes it until the reader is opened "
        .. "again (\"Open reader\" in the Plugins window)." })
end

-- Builds the Transcribed text category: what is read from the game, which kinds of conversation the Dialogue tab
-- shows, and how much history is kept or cleared.
local function buildCaptured(owner)
    -- Reading dialogue boxes can't be switched while one is open, because other features depend on it.
    settingCheckbox(owner, "Dialogue boxes", "captureDialogueBoxes", {
        info = "What NPCs and your character say in the game's dialogue boxes, the options you're offered (and "
            .. "which one you picked), game messages and narration, saved as conversations on the Dialogue tab "
            .. "(\"Shown on the Dialogue tab\" picks which kinds it shows).<br>Replacing the game's dialogue box "
            .. "(Dialogue box, in Plugin behaviour) and chat heads rely on it, so they're off while it is.<br>Cannot "
            .. "be changed while a dialogue box is open.",
        locked = function() return State.replaceLocked end,
    })
    settingCheckbox(owner, "Books", "captureBooks", {
        info = "Books, scrolls, letters and notes you open in game: every page you turn to is saved on the Books tab.",
    })
    -- Chatbox dialogue needs the chat access permission, so it stays greyed out until that is granted.
    local chatboxInfo = "NPCs talking in the chatbox instead of a dialogue box, and your character's scripted lines "
        .. "there."
    settingCheckbox(owner, "Chatbox dialogue", "captureChatbox", {
        infoNow = function()
            return chatboxInfo .. (Chatbox.hasAccess and "" or "<br>Requires the optional chat access permission: "
                .. "to enable it, open the client's plugin list, select Read Later and grant it chat access.")
        end,
        unavailable = function() return not Chatbox.hasAccess end,
    })
    owner:AddTitle("Shown on the Dialogue tab")
    settingCheckboxes(owner, {
        { "Game messages", "showMessages" },
        { "Narration", "showNarration" },
        { "Chatbox dialogue", "showChatbox" },
    }, { info = "Which kinds of saved conversation the Dialogue tab shows. Hidden ones are still saved, and "
        .. "searching finds them." })
    owner:AddTitle("History")
    settingCheckbox(owner, "This session's dialogue only", "sessionOnlyDialogue", {
        info = "Shows only the conversations since the plugin started (it starts again when you log in or hop "
            .. "worlds), and saves none of them. Turning it on deletes the dialogue saved before. Turned off, this "
            .. "session's conversations are saved from then on. Books are saved either way.",
        confirmOn = {
            title = "This session's dialogue only",
            body = "Delete all saved dialogue for this character? This session's conversations stay until you log "
                .. "out or hop worlds, and none are saved while this is on. Books are kept.",
            confirmLabel = "Turn on",
        },
    })
    -- How many finished conversations to keep, applied only once the player finishes typing so that a half-typed
    -- number never deletes conversations.
    local inputResult = ui.InputFieldActionResult
    owner:AddText("Old conversations to keep")
    owner:AddTextField({
        width = 64, height = 26, maxLength = 3,
        text = tostring(Settings.values.conversationsKept),
        filterMode = ui.InputFieldFilterMode.NUMERIC,
        onChange = function(field, reason, text)
            local number = tonumber(text)
            if number ~= nil and (number > Settings.KEEP_MAX or number < 0) then
                number = math.max(0, math.min(number, Settings.KEEP_MAX))
                field:SetText(tostring(number))
            end
            -- Escape, or leaving the box empty, puts the saved number back.
            if reason == inputResult.SUBMIT_ON_ESCAPE or (number == nil and reason ~= inputResult.CONTENT_CHANGE) then
                field:SetText(tostring(Settings.values.conversationsKept))
                return
            end
            if reason ~= inputResult.SUBMIT and reason ~= inputResult.SUBMIT_ON_FOCUS_LOSS then return end
            if number == Settings.values.conversationsKept then return end
            local wasSingle = DialogueTab.singleConversation()
            Settings.set("conversationsKept", number)
            -- Redraw the tab if it switches between showing one conversation and several.
            if DialogueTab.singleConversation() ~= wasSingle then State.renderSoon("dialogue") end
        end,
    })
    addInfoIcon(owner, "0 deletes each conversation when it ends; at most " .. Settings.KEEP_MAX
        .. ", after which the oldest goes. Saved separately for each character.")
    owner:AddSimpleButton("Clear dialogue", function()
        confirm("Clear dialogue", "Delete all saved dialogue for this character? (Any conversation still going "
            .. "on is kept.)", function()
            History.clearDialogue(State.notEnded)
            State.renderSoon("dialogue")
        end)
    end)
    owner:AddSimpleButton("Clear books", function()
        confirm("Clear books", "Delete all saved books for this character?", function()
            History.clearBooks()
            State.selectedBookKey = nil
            BooksTab.forgetScrollPositions()
            State.renderSoon("books")
        end)
    end, { inline = true, columnGap = 8 })
end

-- The dialogue box menu's entries, and which one is in use now.
local function modeEntries()
    local entries, current = {}, nil
    for index, entry in ipairs(Settings.DIALOGUE_MODES) do
        entries[index] = { label = entry.label, id = index }
        if entry.mode == Settings.dialogueMode() then current = index end
    end
    return entries, current
end

-- Builds the Plugin behaviour category: what replaces the game's dialogue box, and the settings that go with that.
local function buildBehaviour(owner)
    owner:AddTitle("Dialogue box")
    -- Creates the menu choosing what replaces the game's dialogue box.
    local function makeMenu()
        local entries, current = modeEntries()
        return owner:AddComboBox(leaveInfoRoom(owner, {
            entries = entries,
            selectedID = current,
            onChange = function(_, entryID, _, eventType)
                local entry = Settings.DIALOGUE_MODES[entryID]
                if eventType ~= ui.SelectionChangeEvent.SELECTED or entry.mode == Settings.values.dialogueMode then
                    return
                end
                Settings.set("dialogueMode", entry.mode)
            end,
        }))
    end
    local menu = makeMenu()
    local modesInfo = "Game's own: the game's dialogue box, left as it is.<br>In the reader: the game's box is hidden, "
        .. "and you pick options and continue conversations by clicking them in the reader.<br>Custom dialogue box: "
        .. "the same, in a window of its own titled with who is speaking.<br>Native +: that window laid out like "
        .. "the game's box, with the chat heads in it.<br>Number keys and the space bar still "
        .. "work.<br>Cannot be changed while a dialogue box is open."
    local menuInfo, shownInfo = addInfoIcon(owner, modesInfo), modesInfo
    track(function()
        -- A closed menu doesn't show a selection made by code, so it is made again when the mode changes.
        local _, current = modeEntries()
        if menu:GetSelectedID() ~= current then menu = PageControls.replace(owner, menu, makeMenu) end
        -- The menu is greyed out while a dialogue box is up, and for the reasons the explanation adds.
        local disabledReason = Settings.fullScreenDialogue and FULL_SCREEN_NOTE
            or not Settings.values.captureDialogueBoxes and NEEDS_BOXES or nil
        menu:SetDisabled(State.replaceLocked or disabledReason ~= nil)
        local text = disabledReason and (modesInfo .. "<br>" .. disabledReason) or modesInfo
        if text ~= shownInfo then
            shownInfo = text
            menuInfo:SetTooltip(tooltip(text))
        end
    end, true) -- The menu also follows the dialogue box lock.
    settingCheckbox(owner, "Always show dialogue box", "customBoxAlways", {
        info = "Keeps the dialogue box window up with no dialogue going on, so you can move and resize it. Only with "
            .. "\"Custom dialogue box\" and \"Native +\".",
        unavailable = function() return not Settings.customBoxOn() end,
    })
    settingCheckbox(owner, "Show Quest Helper highlights", "showQuestHelper", {
        infoNow = withReplaceNote("The option Quest Helper highlights for your quest, highlighted on the options you "
            .. "pick from in place of the game's box, in Quest Helper's colour.<br>Requires the Quest Helper plugin, "
            .. "with its dialogue highlighting on."),
        unavailable = notReplacing,
    })
    if Dev.reader then Dev.reader.settings(owner) end
end

local keptScroll = nil -- Where the page was scrolled to, kept while the windows are made again.

-- Which categories are open, remembered while the plugin runs.
local openSections = {}

-- PrettyUI's category headers are shorter than the menus around them, so they are made HEADER_HEIGHT tall here.
-- CONTENT_GAP is the space between a header and its settings, and SECTION_BOTTOM the space under an open category.
local HEADER_HEIGHT, CONTENT_GAP, SECTION_BOTTOM = 30, 8, 12

-- Builds the Settings page and scrolls it back to where it was if the windows were made again.
function SettingsPage.build(page)
    -- The page's entry in State.flows. It isn't a Flow: it holds only the page and, when one is asked for, a pending
    -- scroll.
    local pageState = { page = page }
    State.flows.settings = pageState
    State.settingsUpdates = { updates = {}, lockUpdates = {} }
    -- Each category's settings are made once and shown or hidden as it opens and closes.
    for _, category in ipairs({
        { "text", "Text", buildText },
        { "heads", "Chat heads", buildHeads },
        { "interfaces", "Interfaces", buildInterfaces },
        { "captured", "Transcribed text", buildCaptured },
        { "behaviour", "Plugin behaviour", buildBehaviour },
    }) do
        local key, title, build = category[1], category[2], category[3]
        local header = page:AddCollapseButton(title, {
            expanded = openSections[key] == true,
            indent = 0,
            onToggle = function(_, expanded) openSections[key] = expanded end,
        })
        -- Makes the header as tall as the menus around it.
        header.left:SetSize(HEADER_HEIGHT, HEADER_HEIGHT)
        header.middle:SetPos(HEADER_HEIGHT, 0)
        header.middle:SetSize(-HEADER_HEIGHT * 2, HEADER_HEIGHT, 1.0)
        -- A tiled picture also repeats downwards when made taller, so it is stretched instead.
        header.middle.isTiling = false
        header.right:SetPos(-HEADER_HEIGHT, 0, 1.0)
        header.right:SetSize(HEADER_HEIGHT, HEADER_HEIGHT)
        header.label:SetSize(-12 - HEADER_HEIGHT, HEADER_HEIGHT, 1.0)
        header.content:SetPos(header.indent, HEADER_HEIGHT + CONTENT_GAP)
        header._ExpandedHeight = function(self)
            if not self.expanded or self.contentHeight == 0 then return HEADER_HEIGHT end
            return HEADER_HEIGHT + CONTENT_GAP + self.contentHeight + SECTION_BOTTOM
        end
        header:_Resize()
        build(header)
    end
    -- Restores every setting to its default after asking, keeping saved dialogue and books.
    -- The windows are rebuilt on the next frame rather than inside this click.
    page:AddSimpleButton("Restore default settings", function()
        confirm("Restore default settings", "Put every setting back to its default? Saved dialogue and books are kept.",
            function()
                -- The dialogue box settings are kept while a box is up, as they can't be changed then.
                local keepDialogueBox = State.replaceLocked
                Settings.restoreDefaults(keepDialogueBox)
                Later.schedule("rebuild all", 0, function()
                    Reader.rebuild()
                    ChatHeads.rebuild()
                end)
            end, "Restore")
    end)
    if keptScroll ~= nil and keptScroll > 0 then Flow.scrollNextFrame(pageState, keptScroll) end
    keptScroll = nil
end

-- Remembers where the page was scrolled to once it is gone.
function SettingsPage.forget()
    keptScroll = State.flows.settings.page._scroll.scrollY
    State.flows.settings = nil
end

return SettingsPage
