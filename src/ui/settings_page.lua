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
local ViewLayout = require("src/ui/view_layout")
local DialogueTab = require("src/ui/dialogue_tab")
local BooksTab = require("src/ui/books_tab")
local Later = require("src/later")
local Reader = State.Reader
local TOOLTIP_WIDTH = State.TOOLTIP_WIDTH

local SettingsPage = {}

-- The two font choices, each with its labels, the settings it saves to, and its current family and font.
local TEXT_FONT = { label = "Text font", sizeLabel = "Text size: ", familyKey = "family", sizeKey = "size",
    family = Settings.textFamily, font = function() return Settings.font(false) end }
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

-- The range of sizes a font comes in, as shown in the font menus.
local function rangeText(family)
    local low, high = Fonts.sizeRange(family)
    return low == high and tostring(low) or (low .. "-" .. high)
end


-- The font menu's entries, listing each usable font with its sizes.
local function fontMenuEntries()
    local list = {}
    for _, family in ipairs(Fonts.FAMILIES) do
        if Fonts.usable(family) then
            list[#list + 1] = { label = family.label .. " (" .. rangeText(family) .. ")", id = family.id }
        end
    end
    return list
end

-- Asks the player to confirm before doing something that can't be undone, and does nothing if it can't ask.
-- PrettyUI doesn't close its dialogs when the plugin unloads, so the open one is tracked to close with our windows.
local openConfirm = nil
local function confirm(title, body, onConfirm, confirmLabel)
    local ok, err = pcall(function()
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
    if not ok then print("[read_later] could not ask \"" .. title .. "\": " .. tostring(err)) end
end

-- Closes any confirmation still open, for when the reader's windows are destroyed.
function SettingsPage.closeConfirm()
    local window = openConfirm
    openConfirm = nil
    if window ~= nil then window:Destroy() end
end

local isSelected = State.isSelected

-- Notes explaining why a setting is unavailable.
local FULL_SCREEN_NOTE = "Not available while the game's \"Use full screen dialogue boxes\" setting is enabled."
local NEEDS_BOXES = "Needs Dialogue boxes (Transcribed text) enabled."
-- Added to the explanation of a setting that only works while the game's dialogue box is replaced.
local NEEDS_REPLACE = "<br>Only available while the game's dialogue box is replaced (Dialogue box, in Plugin "
    .. "behaviour)."

-- Which categories are open, remembered while the plugin runs.
local openSections = {}

-- The grey used for a setting that can't apply right now.
local GREY = 0x8B8882FF

-- Brings every control that depends on other settings or the game up to date after something changes.
local function refresh()
    local controls = State.settingsUpdates
    if controls == nil then return end
    for _, update in ipairs(controls.updates) do update() end
end
SettingsPage.refresh = refresh

-- Updates only the controls locked while a dialogue box is up, since that happens often, and only while the tab shows.
local function refreshLocked()
    local controls = State.settingsUpdates
    if controls == nil then return end
    for _, update in ipairs(controls.lockUpdates) do update() end
end
function SettingsPage.lockChanged()
    if State.openTabKey == "settings" then refreshLocked() end
end
SettingsPage.onOpened = refreshLocked

-- Registers a control's update function to rerun on changes, and runs it once now.
local function track(update, locked)
    local controls = State.settingsUpdates
    controls.updates[#controls.updates + 1] = update
    if locked then controls.lockUpdates[#controls.lockUpdates + 1] = update end
    update()
end

local replace, relabel = ViewLayout.replace, ViewLayout.relabel

-- PrettyUI's slider has no way to change its range, so its limits are set directly and it is redrawn.
local function setSizeRange(slider, family, value)
    local low, high = Fonts.sizeRange(family)
    slider.min, slider.max = low, math.max(high, low + 1)
    slider:SetDisabled(high <= low)
    slider:SetValue(value, false)
    slider:Refresh()
end

-- PrettyUI's category headers are shorter than the menus around them, so they are made taller here.
local HEADER_HEIGHT, CONTENT_GAP, SECTION_BOTTOM = 30, 8, 12

local function sizeSectionHeader(header)
    local height = HEADER_HEIGHT
    header.left:SetSize(height, height)
    header.middle:SetPos(height, 0)
    header.middle:SetSize(-height * 2, height, 1.0)
    -- A tiled picture also repeats downwards when made taller, so it is stretched instead.
    header.middle.isTiling = false
    header.right:SetPos(-height, 0, 1.0)
    header.right:SetSize(height, height)
    header.label:SetSize(-12 - height, height, 1.0)
    header.content:SetPos(header.indent, height + CONTENT_GAP)
    header._ExpandedHeight = function(self)
        if not self.expanded or self.contentHeight == 0 then return height end
        return height + CONTENT_GAP + self.contentHeight + SECTION_BOTTOM
    end
    header:_Resize()
end

-- The accent colour's label, which leaves out NPC names when they each have their own colour.
local function accentLabel(npcColours)
    return npcColours and "Headings and book titles" or "NPC names, headings, and book titles"
end

local function tooltip(text)
    return { text = text, maxWidth = TOOLTIP_WIDTH }
end

-- Adds an information icon at the category's right edge so all the icons line up.
local INFO_SIZE, INFO_ROOM = 20, 28 -- The icon's size, and the room it takes with its gap.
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
-- Adds one or more checkboxes with an optional information icon, and returns both.
local function checkbox(owner, items, options, explanation)
    options.maxLines = Flow.TITLE_LINES
    if explanation ~= nil then leaveInfoRoom(owner, options) end
    local control = owner:AddCheckboxButton(items, options)
    return control, explanation ~= nil and addInfoIcon(owner, explanation) or nil
end
-- Adds checkboxes for on-off settings, greyed out whenever they can't apply or can't be changed right now.
-- Returns the checkboxes and their information icon.
local function settingCheckboxes(owner, settings, conditions)
    local items = {}
    for index, setting in ipairs(settings) do
        items[index] = { text = setting[1], value = setting[2], selected = Settings.values[setting[2]] }
    end
    local control, icon = checkbox(owner, items, {
        onChange = function(_, _, key, on) Settings.set(key, on) end,
    }, conditions.info or (conditions.infoNow and conditions.infoNow()))
    if conditions.off or conditions.locked then
        track(function()
            local off = conditions.off ~= nil and conditions.off()
            control:SetDisabled(off or (conditions.locked ~= nil and conditions.locked()))
            for _, setting in ipairs(settings) do
                control:SetSelected(setting[2], Settings.values[setting[2]] and not off, false)
            end
            if conditions.infoNow then icon:SetTooltip(tooltip(conditions.infoNow())) end
        end, conditions.locked ~= nil)
    end
    return control, icon
end
local function settingCheckbox(owner, text, key, conditions)
    return settingCheckboxes(owner, { { text, key } }, conditions)
end
-- Returns a function that greys a text out or gives it back its own colour.
local function greyWith(text)
    local ownColour = text.rgba
    return function(off) text.rgba = off and GREY or ownColour end
end
-- An explanation that adds a note when the setting needs the game's dialogue box to be replaced.
local function withReplaceNote(text)
    return function() return text .. (Settings.replacing() and "" or NEEDS_REPLACE) end
end
local function notReplacing() return not Settings.replacing() end

-- Adds a font menu with a size slider limited to the sizes that font comes in.
local function fontPicker(owner, spec)
    local familyKey, sizeKey, family = spec.familyKey, spec.sizeKey, spec.family
    local note, slider
    owner:AddText(spec.label)
    owner:AddComboBox({
        entries = fontMenuEntries(),
        selectedID = Settings.values[familyKey],
        onChange = function(_, entryID, _, eventType)
            if not isSelected(eventType) or entryID == Settings.values[familyKey] then return end
            -- Snap the size to one the new font has, saving the font and size as a single change.
            Settings.values[familyKey] = entryID
            local current = Settings.values[sizeKey]
            Settings.set(sizeKey, Fonts.snapSize(family(), current, current, true))
            setSizeRange(slider, family(), Settings.values[sizeKey])
            relabel(owner, note, sizeNote(spec))
        end,
    })
    note = owner:AddText(sizeNote(spec))
    slider = owner:AddSlider({
        min = 0, max = 1, step = 1, -- The real range is set below.
        -- Only sizes the font comes in can be chosen.
        onChange = function(control, value)
            local size = Fonts.snapSize(family(), value, Settings.values[sizeKey], control.dragStart ~= nil)
            if size ~= value then control:SetValue(size, false) end
            if size == Settings.values[sizeKey] then return end
            Settings.set(sizeKey, size)
            -- Only lay the section out again when the note's bracketed part comes or goes.
            local text = sizeNote(spec)
            if (text:find("(", 1, true) == nil) ~= (note.content:find("(", 1, true) == nil) then
                relabel(owner, note, text)
            else
                note.content = text
            end
        end,
    })
    setSizeRange(slider, family(), Settings.values[sizeKey])
end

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
    local colours = {
        { key = "textColour", label = "Text" },
        { key = "accentColour", labelNow = function() return accentLabel(Settings.values.npcNameColours) end },
        { key = "playerColour", label = "Your name" },
        { key = "messageColour", label = "Game message and narration titles" },
        -- The rest, except search matches, only apply while the game's dialogue box is replaced.
        { key = "optionColour", label = "Options you can pick now", off = notReplacing,
            info = "The options in the dialogue you can click to pick, in the window where you pick them.",
            after = function()
                settingCheckbox(owner, "Show options on the game's buttons", "optionButtons", {
                    infoNow = withReplaceNote("The options you can pick drawn on the game's own option buttons."),
                    off = notReplacing,
                })
            end },
        { key = "searchColour", label = "Search matches" },
        { key = "activeTextColour", label = "Current Dialogue text color", off = notReplacing,
            info = "The dialogue in progress, where it stands in for the game's dialogue box." },
        { key = "activeBackground", label = "Dialogue box background",
            off = function() return notReplacing() or Settings.values.gameBackground end,
            info = "Behind the dialogue in progress, where it stands in for the game's dialogue box." },
    }
    local layout = owner._flowLayout
    for _, entry in ipairs(colours) do
        local label = entry.labelNow and entry.labelNow() or entry.label
        local picker = owner:AddColourPicker({
            value = values[entry.key],
            windowTitle = label,
            onChange = function(_, colour)
                Settings.set(entry.key, colour)
            end,
        })
        -- The picker's label fills the rest of the row and is greyed out when the colour can't apply.
        local x = picker.root.x + picker.root.width + layout.columnGap
        local text = owner:AddText({ text = label, inline = true, x = x,
            width = -(x + layout.paddingRight + INFO_ROOM), widthAnchor = 1.0, maxLines = Flow.TITLE_LINES })
        if entry.off then
            local icon, grey, infoNow = addInfoIcon(owner, entry.info), greyWith(text), withReplaceNote(entry.info)
            track(function()
                local off = entry.off()
                picker:SetDisabled(off)
                grey(off)
                icon:SetTooltip(tooltip(infoNow()))
            end)
        elseif entry.labelNow then
            track(function() relabel(owner, text, entry.labelNow()) end)
        end
        if entry.after then entry.after() end
    end
    settingCheckbox(owner, "Use the game's dialogue background", "gameBackground", {
        infoNow = withReplaceNote("The game's own dialogue box background picture behind the dialogue, in "
            .. "place of the colour above, wherever the game's dialogue box is replaced."),
        off = notReplacing,
    })
    settingCheckbox(owner, "Give each NPC's name a unique colour", "npcNameColours", {
        info = "Derived from the NPC's name, so the same NPC always has the same colour.",
    })
end

-- Builds the chat head settings, which are greyed out whenever the plugin's chat heads can't be shown.
local HEADS_OFF = "<br>Only available while chat heads are shown (Show chat heads during dialogue)."
local function buildHeads(owner)
    local values = Settings.values
    -- Why the chat heads can't be shown right now, or nil if they can.
    local function unavailableReason()
        if Settings.fullScreenDialogue then
            return "Not available while the game uses its full screen dialogue boxes, which show their own chat "
                .. "heads."
        elseif Settings.nativePlus() then
            return "Not available with the Native + dialogue box, which shows the chat heads in the box."
        elseif not values.readDialogueBoxes then
            return NEEDS_BOXES
        end
        return nil
    end
    settingCheckbox(owner, "Show chat heads during dialogue", "chatHeadPanels", {
        infoNow = function()
            return unavailableReason()
                or "The NPC's and your chat heads, each in a panel of its own, while a dialogue box is up."
        end,
        off = function() return unavailableReason() ~= nil end,
    })
    local headsOff = function() return not Settings.chatHeadsOn() end
    local ALWAYS = "Shown even with nobody talking, so you can move and resize the panels where you want them. "
        .. "Closing a panel with its X disables this setting."
    settingCheckboxes(owner, {
        { "Always show the NPC chat head panel", "chatHeadsAlwaysNpc" },
        { "Always show your chat head panel", "chatHeadsAlwaysPlayer" },
    }, { infoNow = function() return ALWAYS .. (headsOff() and HEADS_OFF or "") end, off = headsOff })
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
            if (value >= 100) ~= wasFull then
                relabel(owner, transparencyLabel, transparencyText(value))
            else
                transparencyLabel.content = transparencyText(value)
            end
        end,
    })
    local grey = greyWith(transparencyLabel)
    track(function()
        local off = headsOff()
        grey(off)
        slider:SetDisabled(off)
    end)
    settingCheckbox(owner, "Chat heads always look towards the centre of the screen", "chatHeadsFollow",
        { off = headsOff })
end

local function buildInterfaces(owner)
    -- Why the continue arrow isn't used right now, or nil if it is.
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
        off = function() return arrowUnusedReason() ~= nil end,
    })
    owner:AddTitle("Windows")
    settingCheckboxes(owner, {
        { "Separate dialogue window", "separateDialogue" },
        { "Separate books window", "separateBooks" },
    }, { info = "Each a window of its own instead of a tab here. Closing one closes it until the reader is opened "
        .. "again (\"Open reader\" in the Plugins window)." })
end

local function buildCaptured(owner)
    -- Reading dialogue boxes can't be switched while one is open, because other features depend on it.
    settingCheckbox(owner, "Dialogue boxes", "readDialogueBoxes", {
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
    local CHATBOX = "NPCs talking in the chatbox instead of a dialogue box, and your character's scripted lines there."
    settingCheckbox(owner, "Chatbox dialogue", "captureChatbox", {
        infoNow = function()
            return CHATBOX .. (Chatbox.hasAccess and "" or "<br>Requires the optional chat access permission: "
                .. "to enable it, open the client's plugin list, select Read Later and grant it chat access.")
        end,
        off = function() return not Chatbox.hasAccess end,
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
            .. "worlds), and saves none of them. Dialogue saved before is kept and comes back when this is turned "
            .. "off, along with this session's. Books are saved either way.",
    })
    -- How many finished conversations to keep, applied only once the player finishes typing so that a half-typed
    -- number never deletes conversations.
    local INPUT = ui.InputFieldActionResult
    owner:AddText("Old conversations to keep")
    owner:AddTextField({
        width = 64, height = 26, maxLength = 3,
        text = tostring(Settings.values.conversationsKept),
        filterMode = ui.InputFieldFilterMode.NUMERIC,
        onChange = function(field, reason, text)
            local number = tonumber(text)
            if number ~= nil and number > Settings.KEEP_MAX then
                number = Settings.KEEP_MAX
                field:SetText(tostring(number))
            end
            if reason == INPUT.SUBMIT_ON_ESCAPE or (number == nil and reason ~= INPUT.CONTENT_CHANGE) then
                field:SetText(tostring(Settings.values.conversationsKept))
                return
            end
            if reason ~= INPUT.SUBMIT and reason ~= INPUT.SUBMIT_ON_FOCUS_LOSS then return end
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
            History.clearDialogue(State.stillGoing)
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
                if not isSelected(eventType) or entry == nil or entry.mode == Settings.values.dialogueMode then
                    return
                end
                Settings.set("dialogueMode", entry.mode)
            end,
        }))
    end
    local menu = makeMenu()
    local MENU_INFO = "Game's own: the game's dialogue box, left as it is.<br>In the reader: the game's box is hidden, "
        .. "and you pick options and continue conversations by clicking them in the reader.<br>Custom dialogue box: "
        .. "the same, in a window of its own titled with who is speaking.<br>Native +: that window laid out like "
        .. "the game's box, with the chat heads in it.<br>Number keys and the space bar still "
        .. "work.<br>Cannot be changed while a dialogue box is open."
    local menuInfo, shownInfo = addInfoIcon(owner, MENU_INFO), MENU_INFO
    track(function()
        -- A closed menu doesn't show a selection made by code, so it is made again when the mode changes.
        local _, current = modeEntries()
        if menu:GetSelectedID() ~= current then menu = replace(owner, menu, makeMenu) end
        -- The menu is greyed out while a dialogue box is up, and for the reasons the explanation adds.
        local disabledReason = Settings.fullScreenDialogue and FULL_SCREEN_NOTE
            or not Settings.values.readDialogueBoxes and NEEDS_BOXES or nil
        menu:SetDisabled(State.replaceLocked or disabledReason ~= nil)
        local text = disabledReason and (MENU_INFO .. "<br>" .. disabledReason) or MENU_INFO
        if text ~= shownInfo then
            shownInfo = text
            menuInfo:SetTooltip(tooltip(text))
        end
    end, true)
    settingCheckbox(owner, "Always show dialogue box", "activeWindowAlways", {
        info = "Keeps the dialogue box window up with no dialogue going on, so you can move and resize it. Only with "
            .. "\"Custom dialogue box\" and \"Native +\".",
        off = function() return not Settings.activeWindowOn() end,
    })
    settingCheckbox(owner, "Show Quest Helper highlights", "showQuestHelper", {
        infoNow = withReplaceNote("The option Quest Helper highlights for your quest, highlighted on the options you "
            .. "pick from in place of the game's box, in Quest Helper's colour.<br>Requires the Quest Helper plugin, "
            .. "with its dialogue highlighting on."),
        off = notReplacing,
    })
    if Dev.reader then Dev.reader.settings(owner) end
end

local keptScroll = nil -- Where the page was scrolled to, kept while the windows are made again.

-- Builds the Settings page and scrolls it back to where it was if the windows were made again.
function SettingsPage.build(page)
    local scroll = { page = page }
    State.flows.settings = scroll
    State.settingsUpdates = { updates = {}, lockUpdates = {} }
    -- Each category's settings are made once and shown or hidden as it opens and closes.
    for _, category in ipairs({
        { "text", "Text", buildText },
        { "heads", "Chat heads", buildHeads },
        { "interfaces", "Interfaces", buildInterfaces },
        { "captured", "Transcribed text", buildCaptured },
        { "behaviour", "Plugin behaviour", buildBehaviour },
    }) do
        local key = category[1]
        local header = page:AddCollapseButton(category[2], {
            expanded = openSections[key] == true,
            indent = 0,
            onToggle = function(_, expanded) openSections[key] = expanded end,
        })
        sizeSectionHeader(header)
        category[3](header)
    end
    -- Restores every setting to its default after asking, keeping saved dialogue and books.
    -- The windows are rebuilt on the next frame rather than inside this click.
    page:AddSimpleButton("Restore default settings", function()
        confirm("Restore default settings", "Put every setting back to its default? Saved dialogue and books are kept.",
            function()
                Settings.restoreDefaults(State.replaceLocked)
                Later.schedule("rebuild all", 0, function()
                    Reader.rebuild()
                    ChatHeads.rebuild()
                end)
            end, "Restore")
    end)
    if keptScroll ~= nil and keptScroll > 0 then Flow.scrollNextFrame(scroll, keptScroll) end
    keptScroll = nil
end

-- Remembers where the page was scrolled to once it is gone.
function SettingsPage.forget()
    local scroll = State.flows.settings
    if scroll ~= nil then keptScroll = scroll.page._scroll.scrollY end
    State.flows.settings = nil
end

return SettingsPage
