-- The Settings tab (or page): every setting, in categories that open and close.

local History = require("src/data/history")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local State = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local DialogueTab = require("src/ui/dialogue_tab")
local Reader = State.Reader
local TOOLTIP_WIDTH = State.TOOLTIP_WIDTH

local SettingsPage = {}

-- "Text size: 16", and the size it's really shown at if the font doesn't come in that one.
local function sizeNote(names)
    local label = names and "Names and headings size: " or "Text size: "
    local size = names and Settings.values.nameSize or Settings.values.size
    local font = names and Settings.nameFont() or Settings.font(false)
    local family = names and Settings.nameFamily() or Settings.family()
    local note = label .. size
    local low, high = Settings.sizeRange(family)
    if low == high then
        note = note .. "   (" .. family.label .. " comes in one size)"
    elseif font.size ~= size then
        note = note .. "   (" .. family.label .. " is shown at " .. font.size .. ")"
    end
    return note
end

-- A font's sizes, as listed in the font menus: "9-50", or "15" for one size.
local function rangeText(family)
    local low, high = Settings.sizeRange(family)
    return low == high and tostring(low) or (low .. "-" .. high)
end

-- A font menu entry: the font's name, then its sizes over at the right.
-- Workaround: the game's menu draws each entry as one line of plain text in one font (the closed menu
-- shows tags as text); so the sizes are pushed right with spaces, measured in the menu's font.
local MENU_FONT = "MUSEO_SANS_15PT_REGULAR" -- PrettyUI's combo box font
local MENU_INSIDE = 16 + 28 + 24 -- the menu's text margins, its arrow, and its open list's scrollbar (with a gap)

-- font: the menu's (Settings.gameFont(MENU_FONT)); space: the width of a space in it.
local function menuEntry(label, family, width, font, space)
    local range = rangeText(family)
    local spaces = 2
    if font ~= nil then
        local gap = width - MENU_INSIDE - Flow.TextWidth(label, font) - Flow.TextWidth(range, font)
        spaces = math.max(2, math.floor(gap / space))
    end
    return label .. string.rep(" ", spaces) .. range
end

-- Every font's menu entry, for a menu `width` wide.
local function menuEntries(width)
    local font = Settings.gameFont(MENU_FONT)
    local space = font and Flow.TextWidth(" ", font)
    local list = {}
    for _, family in ipairs(Settings.FAMILIES) do
        list[#list + 1] = { label = menuEntry(family.label, family, width, font, space), id = family.id }
    end
    return list
end

Reader.menuEntry = function(label, family, width) -- for tests
    local font = Settings.gameFont(MENU_FONT)
    return menuEntry(label, family, width, font, font and Flow.TextWidth(" ", font))
end

-- Workaround: PrettyUI's sliders take their range only when made; so a slider's range is set on its parts
-- after it's made. A font with one size gets a slider that can't be moved.
local function setSliderRange(slider, low, high, value)
    slider.min, slider.max = low, math.max(high, low + 1) -- (a slider needs some range)
    slider._valueLaidOut = false
    slider:SetValue(value, false)
    slider:SetDisabled(high <= low)
end

-- A confirmation (PrettyUI's Confirm window) before onConfirm runs; confirmLabel: the confirming button's
-- ("Clear" if nil). Making a PrettyUI window is a boundary: if it can't be made, nothing is done, as
-- what it asks about can't be undone.
local function confirm(title, body, onConfirm, confirmLabel)
    local ok, err = pcall(function()
        State.PrettyUI.Confirm.new(State.window.parent, {
            categoryID = "auto",
            title = title, body = body, confirmLabel = confirmLabel or "Clear", onConfirm = onConfirm,
        })
    end)
    if not ok then print("[read_later] could not ask \"" .. title .. "\": " .. tostring(err)) end
end

-- Whether a combo box's change event is a selection.
local function isSelected(eventType)
    return eventType == ui.SelectionChangeEvent.SELECTED
end

-- Shown under "Replace native dialogue UI" while the game uses full-screen dialogue boxes.
local FULL_SCREEN_NOTE = "Not available while the game's \"Use full screen dialogue boxes\" setting is enabled"

-- The Settings tab's categories (see buildSettings).
local sections = { open = {}, pending = false } -- open: key -> true (open); pending: to be made again

-- The Settings tab's categories, each opened and closed by its header like the Dialogue tab's
-- conversations (all closed to start; kept while the plugin runs). Clicking a header makes the page
-- again on the next frame (not inside its click), with the open ones' settings (rebuildSettings).

-- Workaround: PrettyUI makes a category's header 20 high, shorter than the font menus (its combo box, 30)
-- it sits among; so its three pieces of artwork and its label are made 30 high, and the height the page
-- lays out for it with them.
local HEADER_HEIGHT = 30

local function sizeSectionHeader(header)
    local height = HEADER_HEIGHT
    header.left:SetSize(height, height)
    header.middle:SetPos(height, 0)
    header.middle:SetSize(-height * 2, height, 1.0)
    -- Tiled (as PrettyUI has it, to repeat across), its picture repeated downwards too, so its bottom edge
    -- stayed 20 down with a cut-off copy below it; so it is stretched instead.
    header.middle.isTiling = false
    header.right:SetPos(-height, 0, 1.0)
    header.right:SetSize(height, height)
    header.label:SetSize(-12 - height, height, 1.0)
    header._ExpandedHeight = function() return height end -- (it never holds anything itself)
    header:_Resize()
end

-- The accent colour's label: with each NPC's name in a colour of its own, it's only for headings and titles.
local function accentLabel(npcColours)
    return npcColours and "Headings and book titles" or "NPC names, headings, and book titles"
end

-- A line of text on the page given new words, as wide as they need (the game's font measure is the boundary).
local function relabel(text, words)
    text.content = words
    local ok, width = pcall(function() return config.Font.FromID(text.font):GetStringWidth(words, false) end)
    if ok and width ~= nil then text:SetWidth(width + 4) end -- (PrettyUI's own margin for a line's width)
end

local function buildSettings(page)
    local values = Settings.values
    State.settingsControls = {}
    -- An "i" after the last thing added (on its row): its explanation shown while the mouse is over it.
    local function info(text)
        page:AddSpriteButton("INFO", nil, { inline = true, size = 20, offsetY = 1,
            tooltip = { text = text, maxWidth = TOOLTIP_WIDTH } })
    end
    -- Workaround: PrettyUI's checkbox rows are one line (22 high), cut off when the page is narrow; so
    -- each row is made as tall as its label wrapped to the room there is, measured in the checkbox's font.
    local ROW, LABEL_X, INFO_ROOM = 22, 22, 28 -- (PrettyUI's row and label inset; the "i" and its gap)
    local museo = Settings.gameFont("MUSEO_SANS_15PT_REGULAR")
    local checkFont = museo and { id = museo.id, config = museo.config, size = 15 }
    local function room()
        local layout = page._flowLayout
        local width = page.contentWidth or page.root.width
        return width - ((layout and layout.paddingLeft) or 14) - ((layout and layout.paddingRight) or 14)
    end
    local function rowHeights(items, width)
        local heights, total = {}, 0
        for index, item in ipairs(items) do
            local height = ROW
            if checkFont ~= nil then
                height = math.max(ROW, Flow.Measure(item.text, checkFont, math.max(1, width - LABEL_X)))
            end
            heights[index], total = height, total + height
        end
        return heights, total
    end
    -- A checkbox (or group of them), its labels wrapped to fit; with an explanation, only as wide as its
    -- labels (and the room left for the "i"), an "i" just after it.
    local function checkbox(items, options, explanation)
        local available = room()
        if available <= 0 then available = nil end
        if explanation ~= nil then
            options.width = State.PrettyUI.CheckboxButton.getSize(items)
            if available ~= nil then options.width = math.min(options.width, available - INFO_ROOM) end
        end
        local heights, total = nil, nil
        if available ~= nil then
            heights, total = rowHeights(items, options.width or available)
            options.height = total -- (the room the page leaves for it)
        end
        local control = page:AddCheckboxButton(items, options)
        if heights ~= nil then
            local y = 0
            for index, item in ipairs(control.items) do
                item.row:SetPos(0, y)
                item.row:SetHeight(heights[index])
                item.label:SetHeight(heights[index])
                item.label.maxLines = 0
                y = y + heights[index]
            end
            control.root:SetHeight(total)
        end
        if explanation ~= nil then info(explanation) end
        return control
    end
    -- A category's header; true if it's open (as it was when the page was made: a click changes it for
    -- the next time).
    -- After an open category's last setting, a line's space before the next header.
    local previousOpen = false
    local function section(key, title)
        local open = sections.open[key] == true
        local header = page:AddCollapseButton(title, {
            expanded = open,
            marginTop = previousOpen and 20 or nil,
            onToggle = function(_, expanded)
                sections.open[key] = expanded
                sections.pending = true
            end,
        })
        sizeSectionHeader(header)
        previousOpen = open
        return open
    end
    -- A checkbox for one boolean setting, with an explanation (or nil); `after` runs after it's saved.
    local function settingCheckbox(text, key, selected, explanation, after)
        return checkbox({ { text = text, value = key, selected = selected } }, {
            onChange = function(_, _, _, on)
                Settings.set(key, on)
                if after then after(on) end
            end,
        }, explanation)
    end

    if section("text", "Text") then
        -- Two fonts, each with its own size: the text's, and the names and headings' (by default the game's
        -- dialogue box's: Noto Sans, and Cinzel). Each size slider goes from the smallest to the biggest size its
        -- font comes in, and each menu lists every font's sizes.
        local pickers = {}
        -- After a font change: its size kept inside the new font's range, its slider and note set to match.
        -- (A saved size is already one its font has: Settings.load.)
        local function refreshSize(picker)
            local family = picker.family()
            local low, high = Settings.sizeRange(family)
            local current = Settings.values[picker.sizeKey]
            local size = Settings.snapSize(family, current, current, true)
            if size ~= current then Settings.set(picker.sizeKey, size) end
            setSliderRange(picker.slider, low, high, size)
            picker.note.content = sizeNote(picker.names)
        end
        -- The menus' entries, their sizes pushed right to fit the menus' width.
        local function relabelMenus()
            for _, picker in ipairs(pickers) do
                picker.combo:SetEntries(menuEntries(picker.combo.root.width), Settings.values[picker.key])
            end
        end
        State.settingsControls.refreshFonts = relabelMenus
        local function fontPicker(label, key, sizeKey, names)
            local picker = { key = key, sizeKey = sizeKey, names = names,
                family = names and Settings.nameFamily or Settings.family }
            pickers[#pickers + 1] = picker
            page:AddText(label)
            picker.combo = page:AddComboBox({
                entries = {},
                onChange = function(_, entryID, _, eventType)
                    if not isSelected(eventType) or entryID == Settings.values[key] then return end
                    Settings.set(key, entryID)
                    refreshSize(picker)
                    State.requestRenderAll()
                end,
            })
            picker.note = page:AddText(sizeNote(names))
            local low, high = Settings.sizeRange(picker.family())
            picker.slider = page:AddSlider({
                min = low,
                max = math.max(high, low + 1),
                step = 1,
                value = values[sizeKey],
                -- Only sizes the font has: + and - go to the next one, a click or drag to the nearest.
                onChange = function(slider, value)
                    local size = Settings.snapSize(picker.family(), value, Settings.values[sizeKey],
                        slider.dragStart ~= nil)
                    if size ~= value then slider:SetValue(size, false) end
                    if size == Settings.values[sizeKey] then return end
                    Settings.set(sizeKey, size)
                    picker.note.content = sizeNote(names)
                    State.requestRenderAll()
                end,
            })
        end
        fontPicker("Text font", "family", "size", false)
        fontPicker("Names and headings font", "nameFamily", "nameSize", true)
        relabelMenus()
        local gap = page:AddText("Paragraph spacing: " .. values.paragraphGap)
        page:AddSlider({
            min = 0,
            max = 24,
            step = 1,
            value = values.paragraphGap,
            onChange = function(_, value)
                Settings.set("paragraphGap", value)
                gap.content = "Paragraph spacing: " .. value
                State.requestRenderAll()
            end,
        })
        settingCheckbox("Centre names in the reader", "centreNamesReader", values.centreNamesReader, nil,
            State.requestRenderAll)
        settingCheckbox("Keep the game's colours on specially coloured words", "gameColours",
            values.gameColours,
            "Text the game displays in a unique colour retains that colour (usually warnings or important phrases).",
            State.requestRenderAll)
        page:AddTitle("Colours")
        local colours = {
            { key = "textColour", label = "Text" },
            -- (With each NPC's name in a colour of its own, this colour is only for the headings and titles.)
            { key = "accentColour", label = accentLabel(values.npcNameColours) },
            { key = "playerColour", label = "Your name" },
            { key = "messageColour", label = "Game message and narration titles" },
            -- (Only with "replace native dialogue UI": greyed out without it, its "i" saying so.)
            { key = "optionColour", label = "Options you can pick now", needsReplace = true,
                info = "The options in the dialogue you can click to pick, in the window where you pick them." },
            { key = "searchColour", label = "Search matches" },
            -- (also the dialogue in progress picked in the reader, standing in for the game's box)
            { key = "activeTextColour", label = "Current Dialogue text color" },
            { key = "activeBackground", label = "Current dialogue window background" },
        }
        local replacing = values.pickOptionsInReader
        local accentText = nil -- (the accent colour's label, relabelled as NPC colours are turned on or off)
        for _, entry in ipairs(colours) do
            local off = entry.needsReplace and not replacing
            page:AddColourPicker({
                value = values[entry.key],
                windowTitle = entry.label,
                disabled = off,
                onChange = function(_, colour)
                    Settings.set(entry.key, colour)
                    State.requestRenderAll()
                end,
            })
            -- (greyed out when off)
            local text = page:AddText({ text = entry.label, inline = true, colour = off and 0x8B8882FF or nil })
            if entry.key == "accentColour" then accentText = text end
            if entry.info ~= nil then
                info(entry.info .. (off and "<br>Only available with Replace native dialogue UI enabled "
                    .. "(Plugin behaviour)." or ""))
            end
        end

        settingCheckbox("Give each NPC's name a unique colour", "npcNameColours", values.npcNameColours,
            "Derived from the NPC's name, so the same NPC always has the same colour.", function(on)
                State.requestRenderAll()
                relabel(accentText, accentLabel(on))
            end)
    end
    local headsOpen = section("heads", "Chat heads")
    -- Not with the game's full-screen dialogue boxes, which show their own chat heads: greyed out and unticked
    -- meanwhile (the setting itself kept), the rest hidden.
    local fullScreen = values.gameFullScreenDialogue
    if headsOpen then
        checkbox({ { text = "Show chat heads during dialogue", value = "chatHeadPanels",
            selected = values.chatHeadPanels and not fullScreen } }, {
            disabled = fullScreen,
            onChange = function(_, _, _, on)
                Settings.set("chatHeadPanels", on)
                sections.pending = true -- the page made again: the rest shown only with this on
            end,
        }, fullScreen and "Not available while the game uses its full screen dialogue boxes, which show their "
            .. "own chat heads." or nil)
    end
    -- The rest of the chat head settings only matter with the heads shown.
    if headsOpen and values.chatHeadPanels and not fullScreen then
        State.settingsControls.headsAlways = checkbox({
            { text = "Always show the NPC chat head panel", value = "chatHeadsAlwaysNpc",
                selected = values.chatHeadsAlwaysNpc },
            { text = "Always show your chat head panel", value = "chatHeadsAlwaysPlayer",
                selected = values.chatHeadsAlwaysPlayer },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected)
            end,
        }, "Shown even with nobody talking, so you can move and resize the panels where you want them. "
            .. "Closing a panel with its X disables this setting.")
        -- (The panels follow it as it's dragged: ChatHeads reads it each frame.)
        local transparencyText = function(value)
            return "Chat head panel transparency: " .. value .. "%"
                .. (value >= 100 and " (only the heads show, unless always shown)" or "")
        end
        local transparency = page:AddText(transparencyText(values.chatHeadTransparency))
        page:AddSlider({
            min = 0,
            max = 100,
            step = 5,
            value = values.chatHeadTransparency,
            onChange = function(_, value)
                Settings.set("chatHeadTransparency", value)
                transparency.content = transparencyText(value)
            end,
        })
        settingCheckbox("Chat heads always look towards the centre of the screen", "chatHeadsFollow",
            values.chatHeadsFollow)
    end
    if section("interfaces", "Interfaces") then
        settingCheckbox("Hide continue arrow", "hideContinueArrow", values.hideContinueArrow,
            "With Replace native dialogue UI on, the arrow beside the dialogue in progress when you can click it "
            .. "to continue.",
            OptionButtons.onContinueChanged) -- (the dialogue in progress drawn again, with or without it)
        page:AddTitle("Windows")
        checkbox({
            { text = "Separate dialogue window", value = "separateDialogue",
                selected = values.separateDialogue },
            { text = "Separate books window", value = "separateBooks", selected = values.separateBooks },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected)
                State.layoutPending = true -- the windows made again on the next frame (not inside this click)
            end,
        }, "Each a window of its own instead of a tab here. Closing one closes it until the reader is opened again "
            .. "(\"Open reader\" in the Plugins window).")
        checkbox({
            { text = "Show the current dialogue in its own window", value = "activeDialogueWindow",
                selected = values.activeDialogueWindow },
            { text = "Always show that window", value = "activeWindowAlways",
                selected = values.activeWindowAlways },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected)
                Reader.targetChanged()
                State.requestRenderAll()
            end,
        }, "Shows the dialogue box's current line in a window of its own, titled with who is speaking, while a "
            .. "dialogue is going on. With Replace native dialogue UI on, pick options and continue in that window "
            .. "instead. \"Always show that window\" keeps it up with no dialogue, so you can move and resize it.")
    end
    if section("captured", "Transcribed text") then
        -- Each kind of text, with what it captures in its "i".
        local captured = {
            { text = "Dialogue", value = "captureDialogue",
                info = "What NPCs and your character say in the game's dialogue boxes, and the options you're offered "
                    .. "(and which one you picked), saved as conversations on the Dialogue tab." },
            -- Outside a conversation only; saved ones are hidden while off. (Dialogue, game messages and
            -- narration together: all three are shown in the game's dialogue box.)
            { text = "Game messages", value = "captureMessages",
                info = "Messages the game shows in its dialogue boxes outside a conversation." },
            { text = "Narration", value = "captureNarration",
                info = "Text in the dialogue box with nobody named speaking, outside a conversation (a scene being "
                    .. "described)." },
            { text = "Books", value = "captureBooks",
                info = "Books, scrolls, letters and notes you open in game: every page you turn to is saved on the "
                    .. "Books tab." },
            { text = "Chatbox dialogue", value = "captureChatbox",
                info = "NPCs talking in the chatbox instead of a dialogue box, and your character's scripted lines "
                    .. "there." },
        }
        -- Dialogue, game messages and narration can't be turned off while "replace native dialogue UI" is on:
        -- what the game's dialogue box shows is picked and continued from them (greyed out and ticked, the
        -- "i" saying why). Chatbox dialogue can't be read without the chat access permission: greyed out and
        -- unticked until it's granted (the setting itself kept), its "i" saying how.
        local replacing = values.pickOptionsInReader
        local noChatAccess = not Reader.hasChatAccess()
        local needed = {
            captureDialogue = "Dialogue", captureMessages = "Game message", captureNarration = "Narration",
        }
        for _, kind in ipairs(captured) do
            local selected = values[kind.value]
            local explanation = kind.info
            local locked = false
            if needed[kind.value] ~= nil and replacing then
                locked, selected = true, true
                explanation = needed[kind.value] .. " capture cannot be disabled when Replace native dialogue UI is "
                    .. "enabled."
            elseif kind.value == "captureChatbox" and noChatAccess then
                locked, selected = true, false
                explanation = kind.info .. "<br>Requires the optional chat access permission: to enable it, open the "
                    .. "client's plugin list, select Read Later and grant it chat access."
            end
            checkbox({ { text = kind.text, value = kind.value, selected = selected } }, {
                disabled = locked,
                onChange = function(_, _, changedValue, on)
                    Settings.set(changedValue, on)
                    State.requestRenderAll()
                end,
            }, explanation)
        end
        page:AddTitle("Shown on the Dialogue tab")
        checkbox({
            { text = "Game messages", value = "showMessages", selected = values.showMessages },
            { text = "Narration", value = "showNarration", selected = values.showNarration },
            { text = "Chatbox dialogue", value = "showChatbox", selected = values.showChatbox },
        }, {
            onChange = function(_, _, changedValue, on)
                Settings.set(changedValue, on)
                State.requestRenderAll()
            end,
        }, "Which kinds of saved conversation the Dialogue tab shows. Hidden ones are still saved, and searching "
            .. "finds them.")
        page:AddTitle("History")
        settingCheckbox("Newest at the top", "newestOnTop", values.newestOnTop,
            "Reverses the order of the saved dialogue transcripts: the newest conversations (and lines) at the top "
            .. "instead of the bottom.", function()
                State.firstDialogueRender = true -- jump to where the new things now are
                State.requestRenderAll()
            end)
        -- How many finished conversations are kept: 0 to 200 (as many as the history holds), typed in a text
        -- field that takes only digits (the game's own input filter); past 200 it's pulled back to 200. Applied
        -- only once the field is done with (Enter, or clicked away from), so a number half typed ("1" on the way
        -- to "150") never deletes conversations; Escape puts the saved number back.
        local INPUT = ui.InputFieldActionResult
        page:AddText("Old conversations to keep")
        page:AddTextField({
            width = 64, height = 26, maxLength = 3,
            text = tostring(Settings.values.conversationsKept),
            filterMode = ui.InputFieldFilterMode.NUMERIC,
            onChange = function(field, reason, text)
                local number = tonumber(text)
                if number ~= nil and number > Settings.KEEP_MAX then
                    number = Settings.KEEP_MAX
                    field:SetText(tostring(number)) -- (SetText doesn't call onChange)
                end
                if reason == INPUT.SUBMIT_ON_ESCAPE or (number == nil and reason ~= INPUT.CONTENT_CHANGE) then
                    field:SetText(tostring(Settings.values.conversationsKept)) -- (left empty, or Escape)
                    return
                end
                if reason ~= INPUT.SUBMIT and reason ~= INPUT.SUBMIT_ON_FOCUS_LOSS then return end
                if number == Settings.values.conversationsKept then return end
                local wasSingle = DialogueTab.singleConversation()
                Settings.set("conversationsKept", number)
                -- (filling the tab or not)
                if DialogueTab.singleConversation() ~= wasSingle then State.renderSoon("dialogue") end
            end,
        })
        info("0 deletes each conversation when it ends; at most " .. Settings.KEEP_MAX
            .. ", after which the oldest goes. Saved separately for each character.")
        page:AddSimpleButton("Clear dialogue", function()
            confirm("Clear dialogue", "Delete all saved dialogue for this character?", function()
                History.clearDialogue()
                State.requestRenderAll()
            end)
        end)
        page:AddSimpleButton("Clear books", function()
            confirm("Clear books", "Delete all saved books for this character?", function()
                History.clearBooks()
                State.selectedBook = nil
                State.requestRenderAll()
            end)
        end, { inline = true, columnGap = 8 })
    end
    if section("behaviour", "Plugin behaviour") then
        page:AddTitle("Dialogue box")
        -- Not with the game's full-screen dialogue boxes (they can't be laid under the reader): turned off
        -- and locked while the game shows those (the windows are made again when that changes). Also
        -- locked while a dialogue box is up (Reader.setReplaceLocked).
        State.settingsControls.replaceNative = checkbox({
            { text = "Replace native dialogue UI", value = "pickOptionsInReader",
                selected = values.pickOptionsInReader },
        }, {
            disabled = values.gameFullScreenDialogue or State.replaceLocked,
            onChange = function(_, _, changedValue, selected)
                -- (turned on: dialogue, game messages and narration captured too, by the settings' rules; their
                -- checkboxes greyed out meanwhile)
                Settings.set(changedValue, selected)
                Reader.targetChanged()
                sections.pending = true -- the page made again (on the next frame), Dialogue locked or not
                State.requestRenderAll()
            end,
        }, "Hides the game's dialogue box: pick options and continue conversations by clicking them in the reader "
            .. "instead. Number keys and the space bar still work.<br>Cannot be changed while a dialogue box is "
            .. "open.")
        if values.gameFullScreenDialogue then page:AddText(FULL_SCREEN_NOTE) end
        if Reader.debug then Reader.debug.settings(page) end
    end
    -- Every setting back to how it starts, after asking (as clearing the history does); saved dialogue and
    -- books kept. The windows are made again from them, on the next frame (not inside this click).
    page:AddSimpleButton("Restore default settings", function()
        confirm("Restore default settings", "Put every setting back to its default? Saved dialogue and books are kept.",
            function()
                Settings.restoreDefaults(State.replaceLocked)
                State.rebuildAllPending = true
            end, "Restore")
    end)
end

-- The Settings page made again (a category opened or closed), at the same scroll position: what's on
-- it destroyed, as PrettyUI does for a page (its layout's managed components, the flow started over).
local function rebuildSettings()
    local page = State.pages.settings
    if page == nil then return end
    local scrollY = page.scrollY
    local entries = page._managedFlowEntries or {}
    page._destroyingManagedFlow = true
    for index = #entries, 1, -1 do entries[index].component:Destroy() end
    page._destroyingManagedFlow = nil
    page._managedFlowEntries = {}
    local layout = page._flowLayout
    if layout ~= nil then
        layout.nextY, layout.row, layout.hasItems = layout.startY, nil, false
        page:SetContentHeight(layout.minimumContentHeight or 0)
    end
    buildSettings(page)
    State.refreshScroll(page)
    page:SetScrollPosition(scrollY)
end

SettingsPage.buildSettings = buildSettings
SettingsPage.isSelected = isSelected
SettingsPage.rebuildSettings = rebuildSettings
SettingsPage.sections = sections

return SettingsPage
