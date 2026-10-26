-- The Settings tab (or page): every setting, in categories that open and close.

local History = require("src/data/history")
local NumberField = require("src/ui/number_field")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local S = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local DialogueTab = require("src/ui/dialogue_tab")
local Reader = S.Reader
local TOOLTIP_WIDTH = S.TOOLTIP_WIDTH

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
-- shows tags as text), so the sizes are pushed right with spaces, measured in the menu's font.
local MENU_FONT = "MUSEO_SANS_15PT_REGULAR" -- PrettyUI's combo box font
local MENU_INSIDE = 16 + 28 + 24 -- the menu's text margins, its arrow, and its open list's scrollbar (with a gap)

local function menuEntry(label, family, width)
    local range = rangeText(family)
    local measure = nil
    pcall(function()
        local font = config.Font.FromID(id.Font[MENU_FONT])
        measure = function(text) return font:GetStringWidth(text, false) end
    end)
    local spaces = 2
    if measure ~= nil and type(width) == "number" then
        local ok, gap, space = pcall(function()
            return width - MENU_INSIDE - measure(label) - measure(range), measure(" ")
        end)
        if ok and type(gap) == "number" and type(space) == "number" and space > 0 then
            spaces = math.max(2, math.floor(gap / space))
        end
    end
    return label .. string.rep(" ", spaces) .. range
end
Reader.menuEntry = menuEntry -- for tests

-- Workaround: a slider's range set after it's made (PrettyUI's sliders take theirs only when made). A font with
-- one size gets a slider that can't be moved.
local function setSliderRange(slider, low, high, value)
    pcall(function()
        slider.min, slider.max = low, math.max(high, low + 1) -- (a slider needs some range)
        slider._valueLaidOut = false
        slider:SetValue(value, false)
        slider:SetDisabled(high <= low)
    end)
end

-- confirmLabel: the confirming button's ("Clear" if nil).
local function confirm(title, body, onConfirm, confirmLabel)
    local ok = pcall(function()
        S.PrettyUI.Confirm.new(S.window.parent, { title = title, body = body, confirmLabel = confirmLabel or "Clear",
            onConfirm = onConfirm })
    end)
    if not ok then onConfirm() end
end

local function isSelected(eventType)
    local ok, selected = pcall(function() return eventType == ui.SelectionChangeEvent.SELECTED end)
    return not ok or selected or eventType == nil
end

-- Shown under "Replace native dialogue UI" while the game uses full-screen dialogue boxes.
local FULL_SCREEN_NOTE = "Not available while the game's \"Use full screen dialogue boxes\" setting is on (in the "
    .. "game's settings). Turn that off to use it; this unlocks once a dialogue box shows in the game's other style."

-- The Settings tab's categories (see buildSettings).
local sections = { open = {}, pending = false } -- open: key -> true (open); pending: to be made again

-- The "replace native dialogue UI" checkbox as the game's dialogue style allows: locked (and unticked)
-- with full-screen boxes, its note there only then (the page made again when that changes: an emptied
-- note would still take its lines' space).
local function refreshReplaceOption()
    if S.settingsControls == nil or S.settingsControls.replace == nil then return end
    local locked = Settings.values.gameFullScreenDialogue == true
    pcall(function()
        S.settingsControls.replace:SetDisabled(locked)
        if locked then S.settingsControls.replace:SetSelected("pickOptionsInReader", false, false) end
    end)
    if (S.settingsControls.replaceNote ~= nil) ~= locked then sections.pending = true end
end

-- The Settings tab's categories, each opened and closed by its header like the Dialogue tab's
-- conversations (all closed to start; kept while the plugin runs). Clicking a header makes the page
-- again on the next frame (not inside its click), with the open ones' settings (rebuildSettings).

-- Workaround: the categories' headers as tall as the font menus (PrettyUI's combo box, 30): PrettyUI makes them 20,
-- so their three pieces of artwork and their label are made taller, and the height the page lays out
-- for them with it.
local function sizeSectionHeader(header)
    local h = 30
    pcall(function()
        header.left:SetSize(h, h)
        header.middle:SetPos(h, 0)
        header.middle:SetSize(-h * 2, h, 1.0)
        -- Stretched, not tiled (PrettyUI tiles it, to repeat across): tiled, its picture repeated
        -- downwards too, so its bottom edge stayed 20 down with a cut-off copy below it.
        header.middle.isTiling = false
        header.right:SetPos(-h, 0, 1.0)
        header.right:SetSize(h, h)
        header.label:SetSize(-12 - h, h, 1.0)
        header._ExpandedHeight = function() return h end -- (it never holds anything itself)
        header:_Resize()
    end)
end

local function buildSettings(page)
    local v = Settings.values
    S.settingsControls = {}
    -- An "i" after the last thing added (on its row): its explanation shown while the mouse is over it.
    local function info(text)
        local ok, err = pcall(function()
            page:AddSpriteButton("INFO", nil, { inline = true, size = 20, offsetY = 1,
                tooltip = { text = text, maxWidth = TOOLTIP_WIDTH } })
        end)
        if not ok then print("[read_later] settings info icon: " .. tostring(err)) end
    end
    -- Workaround: PrettyUI's checkbox rows are one line (22 high), cut off when the page is narrow: each row is made
    -- as tall as its label wrapped to the room there is, measured in the checkbox's font.
    local ROW, LABEL_X, INFO_ROOM = 22, 22, 28 -- (PrettyUI's row and label inset; the "i" and its gap)
    local checkFont = nil
    pcall(function() checkFont = { config = config.Font.FromID(id.Font.MUSEO_SANS_15PT_REGULAR), size = 15 } end)
    local function room()
        local layout = page._flowLayout
        local width = page.contentWidth or page.root.width
        return width - ((layout and layout.paddingLeft) or 14) - ((layout and layout.paddingRight) or 14)
    end
    local function rowHeights(items, width)
        local heights, total = {}, 0
        for index, item in ipairs(items) do
            local height = ROW
            if checkFont ~= nil and checkFont.config ~= nil then
                local ok, measured = pcall(Flow.Measure, item.text, checkFont, math.max(1, width - LABEL_X))
                if ok and type(measured) == "number" then height = math.max(ROW, measured) end
            end
            heights[index], total = height, total + height
        end
        return heights, total
    end
    -- A checkbox (or group of them), its labels wrapped to fit; with an explanation, only as wide as its
    -- labels (and the room left for the "i"), an "i" just after it.
    local function checkbox(items, options, explanation)
        local okRoom, available = pcall(room)
        available = okRoom and type(available) == "number" and available > 0 and available or nil
        if explanation ~= nil and options.width == nil then
            pcall(function() options.width = S.PrettyUI.CheckboxButton.getSize(items) end)
            if available ~= nil and options.width ~= nil then options.width = math.min(options.width, available - INFO_ROOM) end
        end
        local heights, total = nil, nil
        if available ~= nil then
            heights, total = rowHeights(items, options.width or available)
            options.height = total -- (the room the page leaves for it)
        end
        local control = page:AddCheckboxButton(items, options)
        if heights ~= nil then
            pcall(function()
                local y = 0
                for index, item in ipairs(control.items) do
                    item.row:SetPos(0, y)
                    item.row:SetHeight(heights[index])
                    item.label:SetHeight(heights[index])
                    item.label.maxLines = 0
                    y = y + heights[index]
                end
                control.root:SetHeight(total)
            end)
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
                sections.open[key] = expanded == true
                sections.pending = true
            end,
        })
        sizeSectionHeader(header)
        previousOpen = open
        return open
    end

    if section("text", "Text") then
        -- Two fonts, each with its own size: the text's, and the names and headings' (by default the game's
        -- dialogue box's: Noto Sans, and Cinzel). Each size slider goes from the smallest to the biggest size its
        -- font comes in, and each menu lists every font's sizes.
        local pickers = {}
        local function entries(picker)
            local width = nil
            pcall(function() width = picker.combo.root.width end)
            local list = {}
            for _, family in ipairs(Settings.FAMILIES) do
                list[#list + 1] = { label = menuEntry(family.label, family, width), id = family.id }
            end
            return list
        end
        -- After a font change: the sizes kept inside the new fonts' ranges, the sliders and notes set
        -- to match, and the menus relabelled.
        local function refreshSizes()
            for _, picker in ipairs(pickers) do
                local family = picker.names and Settings.nameFamily() or Settings.family()
                local low, high = Settings.sizeRange(family)
                local current = Settings.values[picker.sizeKey]
                local size = Settings.snapSize(family, current, current, true)
                if size ~= Settings.values[picker.sizeKey] then Settings.set(picker.sizeKey, size) end
                setSliderRange(picker.slider, low, high, size)
                picker.note.content = sizeNote(picker.names)
                pcall(function() picker.combo:SetEntries(entries(picker), Settings.values[picker.key]) end)
            end
        end
        S.settingsControls.refreshFonts = refreshSizes
        local function fontPicker(label, key, sizeKey, names)
            local picker = { key = key, sizeKey = sizeKey, names = names }
            pickers[#pickers + 1] = picker
            page:AddText(label)
            picker.combo = page:AddComboBox({
                entries = {},
                onChange = function(_, entryID, _, eventType)
                    if not isSelected(eventType) or entryID == Settings.values[key] then return end
                    Settings.set(key, entryID)
                    refreshSizes()
                    S.requestRenderAll()
                end,
            })
            picker.note = page:AddText(sizeNote(names))
            local family = names and Settings.nameFamily() or Settings.family()
            local low, high = Settings.sizeRange(family)
            picker.slider = page:AddSlider({
                min = low,
                max = math.max(high, low + 1),
                step = 1,
                value = v[sizeKey],
                -- Only sizes the font has: + and - go to the next one, a click or drag to the nearest.
                onChange = function(slider, value)
                    local family = names and Settings.nameFamily() or Settings.family()
                    local dragging = slider ~= nil and slider.dragStart ~= nil
                    local size = Settings.snapSize(family, math.floor(value + 0.5), Settings.values[sizeKey], dragging)
                    if size ~= value then pcall(function() slider:SetValue(size, false) end) end
                    if size == Settings.values[sizeKey] then return end
                    Settings.set(sizeKey, size)
                    picker.note.content = sizeNote(names)
                    S.requestRenderAll()
                end,
            })
        end
        fontPicker("Text font", "family", "size", false)
        fontPicker("Names and headings font", "nameFamily", "nameSize", true)
        refreshSizes()
        S.settingsControls.gap = page:AddText("Paragraph spacing: " .. v.paragraphGap)
        page:AddSlider({
            min = 0,
            max = 24,
            step = 1,
            value = v.paragraphGap,
            onChange = function(_, value)
                Settings.set("paragraphGap", math.floor(value + 0.5))
                S.settingsControls.gap.content = "Paragraph spacing: " .. Settings.values.paragraphGap
                S.requestRenderAll()
            end,
        })
        checkbox({
            { text = "Centre names in the reader", value = "centreNamesReader", selected = v.centreNamesReader == true },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected == true)
                S.requestRenderAll()
            end,
        })
        checkbox({ { text = "Keep the game's colours on specially coloured words", value = "gameColours", selected = v.gameColours ~= false } }, {
            onChange = function(_, _, _, selected)
                Settings.set("gameColours", selected == true)
                S.requestRenderAll()
            end,
        }, "Text the game displays in a unique colour retains that colour (usually warnings or important phrases).")
        page:AddTitle("Colours")
        local colours = {
            { key = "textColour", label = "Text" },
            -- (With each NPC's name in a colour of its own, this colour is only for the headings and titles.)
            { key = "accentColour", label = v.npcNameColours == true and "Headings and book titles" or "NPC names, headings, and book titles" },
            { key = "playerColour", label = "Your name" },
            { key = "messageColour", label = "Game message and narration titles" },
            -- (Only with "replace native dialogue UI": greyed out without it, its "i" saying so.)
            { key = "optionColour", label = "Options you can pick now", needsReplace = true,
                info = "The options in the dialogue you can click to pick, in the window where you pick them." },
            { key = "searchColour", label = "Search matches" },
            { key = "activeTextColour", label = "Current dialogue window text" },
            { key = "activeBackground", label = "Current dialogue window background" },
        }
        local replacing = v.pickOptionsInReader == true and v.gameFullScreenDialogue ~= true
        for _, entry in ipairs(colours) do
            local off = entry.needsReplace and not replacing
            page:AddColourPicker({
                value = v[entry.key],
                windowTitle = entry.label,
                disabled = off,
                onChange = function(_, colour)
                    Settings.set(entry.key, colour)
                    S.requestRenderAll()
                end,
            })
            page:AddText({ text = entry.label, inline = true, colour = off and 0x8B8882FF or nil }) -- (greyed out)
            if entry.info ~= nil then
                info(entry.info .. (off and "<br>Only available with Replace native dialogue UI enabled "
                    .. "(Plugin behaviour)." or ""))
            end
        end

        checkbox({ { text = "Give each NPC's name a unique colour", value = "npcNameColours", selected = v.npcNameColours == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("npcNameColours", selected == true)
                S.requestRenderAll()
                sections.pending = true -- the page made again, the colour above relabelled (on the next frame)
            end,
        }, "Derived from the NPC's name, so the same NPC always has the same colour.")
    end
    local headsOpen = section("heads", "Chat heads")
    if headsOpen then
        checkbox({ { text = "Show chat heads during dialogue", value = "chatHeadPanels", selected = v.chatHeadPanels ~= false } }, {
            onChange = function(_, _, _, selected)
                Settings.set("chatHeadPanels", selected == true)
                sections.pending = true -- the page made again: the rest shown only with this on (next frame)
            end,
        })
    end
    -- The rest of the chat head settings only matter with the heads shown.
    if headsOpen and v.chatHeadPanels ~= false then
        S.settingsControls.headsAlways = checkbox({
            { text = "Always show the NPC chat head panel", value = "chatHeadsAlwaysNpc", selected = v.chatHeadsAlwaysNpc == true },
            { text = "Always show your chat head panel", value = "chatHeadsAlwaysPlayer", selected = v.chatHeadsAlwaysPlayer == true },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected == true)
            end,
        }, "Shown even with nobody talking, so you can move and resize the panels where you want them. "
            .. "Closing a panel with its X disables this setting.")
        checkbox({ { text = "Transparent chat head panels", value = "chatHeadsOnly", selected = v.chatHeadsOnly == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("chatHeadsOnly", selected == true)
            end,
        }, "Makes the chat head panels invisible and click-through so only the chat heads show.")
        checkbox({ { text = "Chat heads always look towards the centre of the screen", value = "chatHeadsFollow", selected = v.chatHeadsFollow == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("chatHeadsFollow", selected == true)
            end,
        })
    end
    if section("interfaces", "Interfaces") then
        checkbox({ { text = "Hide title bars", value = "hideTitleBars", selected = v.hideTitleBars == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("hideTitleBars", selected == true)
                S.titleBarsChanged = true -- the windows made again, with or without them, on the next frame
                -- (not from inside this checkbox's own click)
            end,
        })
        checkbox({ { text = "Hide continue arrow", value = "hideContinueArrow", selected = v.hideContinueArrow == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("hideContinueArrow", selected == true)
                OptionButtons.onContinueChanged() -- (the dialogue in progress drawn again, with or without it)
            end,
        }, "With Replace native dialogue UI on, the arrow beside the dialogue in progress when you can click it to continue.")
        page:AddTitle("Windows")
        checkbox({
            { text = "Separate dialogue window", value = "separateDialogue", selected = v.separateDialogue == true },
            { text = "Separate books window", value = "separateBooks", selected = v.separateBooks == true },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected == true)
                S.layoutPending = true -- the windows made again on the next frame (not inside this click)
            end,
        }, "Each a window of its own instead of a tab here. Closing one closes it until the reader is opened again "
            .. "(\"Open reader\" in the Plugins window).")
        checkbox({ { text = "Let clicks through the reader", value = "readerClickThrough", selected = S.readerClickThrough() } }, {
            onChange = function(_, _, _, selected)
                Settings.set("readerClickThrough", selected == true)
                Settings.set("readerClickThroughChosen", true)
                Reader.clickThroughChanged()
            end,
        }, "Clicks on the reader reach the game. Will not work on screens with scroll bars due to implementation limitations.")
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
                info = "Books, scrolls, letters and notes you open in game: every page you turn to is saved on the Books tab." },
            { text = "Chatbox dialogue", value = "captureChatbox",
                info = "NPCs talking in the chatbox instead of a dialogue box, and your character's scripted lines there." },
        }
        -- Dialogue, game messages and narration can't be turned off while "replace native dialogue UI" is on:
        -- what the game's dialogue box shows is picked and continued from them (greyed out and ticked, the
        -- "i" saying why). Chatbox dialogue
        -- can't be read without the chat access permission: greyed out and unticked until it's granted (the
        -- setting itself kept), its "i" saying how.
        local replacing = v.pickOptionsInReader == true and v.gameFullScreenDialogue ~= true
        local okPermission, granted = pcall(function() return Plugin.HasPermission(PluginPermissions.chatAccess) end)
        local noChatAccess = not (okPermission and granted)
        for _, kind in ipairs(captured) do
            local selected = v[kind.value]
            if kind.value == "captureChatbox" then selected = selected ~= false end
            local explanation = kind.info
            local locked = false
            local needed = { captureDialogue = "Dialogue", captureMessages = "Game message", captureNarration = "Narration" }
            if needed[kind.value] ~= nil and replacing then
                locked, selected = true, true
                explanation = needed[kind.value] .. " capture cannot be disabled when Replace native dialogue UI is enabled."
            elseif kind.value == "captureChatbox" and noChatAccess then
                locked, selected = true, false
                explanation = kind.info .. "<br>Requires the optional chat access permission: to enable it, open the "
                    .. "client's plugin list, select Read Later and grant it chat access."
            end
            checkbox({ { text = kind.text, value = kind.value, selected = selected } }, {
                disabled = locked,
                onChange = function(_, _, changedValue, on)
                    if locked then return end
                    Settings.set(changedValue, on == true)
                    S.requestRenderAll()
                end,
            }, explanation)
        end
        page:AddTitle("History")
        checkbox({ { text = "Newest at the top", value = "newestOnTop", selected = v.newestOnTop == true } }, {
            onChange = function(_, _, _, selected)
                Settings.set("newestOnTop", selected == true)
                S.firstDialogueRender = true -- jump to where the new things now are
                S.requestRenderAll()
            end,
        }, "Reverses the order of the saved dialogue transcripts: the newest conversations (and lines) at the top instead of the bottom.")
        -- How many finished conversations are kept: 0 to 200 (as many as the history holds).
        page:AddText("Old conversations to keep")
        -- The bingo plugin's number box, over a text field the page places.
        local KEEP_WIDTH, KEEP_HEIGHT = 64, 26
        local keepField = page:AddTextField({ width = KEEP_WIDTH, height = KEEP_HEIGHT })
        local okKeep, keepErr = pcall(function() S.settingsControls.keep = NumberField.wrap(keepField, {
            width = KEEP_WIDTH, height = KEEP_HEIGHT,
            value = math.floor(tonumber(Settings.values.conversationsKept) or Settings.KEEP_MAX),
            min = 0, max = Settings.KEEP_MAX, maxLength = 3,
            onChange = function(number)
                if number ~= Settings.values.conversationsKept then
                    local wasSingle = DialogueTab.singleConversation()
                    Settings.set("conversationsKept", number)
                    if DialogueTab.singleConversation() ~= wasSingle then S.renderSoon("dialogue") end -- filling the tab or not
                end
            end,
        }) end)
        if not okKeep then print("[read_later] number box: " .. tostring(keepErr)) end
        info("0 deletes each conversation when it ends; at most " .. Settings.KEEP_MAX .. ", after which the oldest "
            .. "goes. Saved separately for each character.")
        page:AddSimpleButton("Clear dialogue", function()
            confirm("Clear dialogue", "Delete all saved dialogue for this character?", function()
                History.clearDialogue()
                S.requestRenderAll()
            end)
        end)
        page:AddSimpleButton("Clear books", function()
            confirm("Clear books", "Delete all saved books for this character?", function()
                History.clearBooks()
                S.selectedBook = nil
                S.requestRenderAll()
            end)
        end, { inline = true, columnGap = 8 })
    end
    if section("behaviour", "Plugin behaviour") then
        page:AddTitle("Dialogue box")
        -- Not with the game's full-screen dialogue boxes (they can't be laid under the reader): turned off
        -- and locked while the game shows those (refreshReplaceOption).
        S.settingsControls.replace = checkbox({
            { text = "Replace native dialogue UI", value = "pickOptionsInReader",
                selected = v.pickOptionsInReader == true and v.gameFullScreenDialogue ~= true },
        }, {
            disabled = v.gameFullScreenDialogue == true,
            onChange = function(_, _, changedValue, selected)
                if Settings.values.gameFullScreenDialogue == true then return end
                Settings.set(changedValue, selected == true)
                OptionButtons.enabled = selected == true
                -- Turned on: dialogue, game messages and narration captured too (they can't be off meanwhile;
                -- their checkboxes greyed out).
                if selected == true then
                    for _, key in ipairs({ "captureDialogue", "captureMessages", "captureNarration" }) do
                        if Settings.values[key] ~= true then Settings.set(key, true) end
                    end
                end
                sections.pending = true -- the page made again (on the next frame), Dialogue locked or not
                S.requestRenderAll()
            end,
        }, "Hides the game's dialogue box: pick options and continue conversations by clicking them in the reader "
            .. "instead. Number keys and the space bar still work.")
        if v.gameFullScreenDialogue == true then S.settingsControls.replaceNote = page:AddText(FULL_SCREEN_NOTE) end
        refreshReplaceOption()
        checkbox({
            { text = "Show the current dialogue in its own window", value = "activeDialogueWindow", selected = v.activeDialogueWindow == true },
            { text = "Always show that window", value = "activeWindowAlways", selected = v.activeWindowAlways == true },
        }, {
            onChange = function(_, _, changedValue, selected)
                Settings.set(changedValue, selected == true)
                S.requestRenderAll()
            end,
        }, "Shows the dialogue box's current line in a window of its own, titled with who is speaking, while a "
            .. "dialogue is going on. With Replace native dialogue UI on, pick options and continue in that window "
            .. "instead. \"Always show that window\" keeps it up with no dialogue, so you can move and resize it.")
        if Reader.debug then Reader.debug.settings(page) end
    end
    -- Every setting back to how it starts, after asking (as clearing the history does); saved dialogue and
    -- books kept. The windows are made again from them (as for "hide title bars"), on the next frame.
    page:AddSimpleButton("Restore default settings", function()
        confirm("Restore default settings", "Put every setting back to its default? Saved dialogue and books are kept.",
            function()
                Settings.restoreDefaults()
                S.titleBarsChanged = true
            end, "Restore")
    end)
end

-- The Settings page made again (a category opened or closed), at the same scroll position: what's on
-- it destroyed, as PrettyUI does for a page (its layout's managed components, the flow started over),
-- and the number box's arrows, which aren't in the layout.
local function rebuildSettings()
    local page = S.pages.settings
    if page == nil then return end
    local scrollY = page._scroll and page._scroll.scrollY or 0
    pcall(function()
        if S.settingsControls and S.settingsControls.keep then
            S.settingsControls.keep.up.destroy()
            S.settingsControls.keep.down.destroy()
        end
    end)
    local ok, err = pcall(function()
        local entries = page._managedFlowEntries or {}
        page._destroyingManagedFlow = true
        for index = #entries, 1, -1 do pcall(function() entries[index].component:Destroy() end) end
        page._destroyingManagedFlow = nil
        page._managedFlowEntries = {}
        local layout = page._flowLayout
        if layout ~= nil then
            layout.nextY, layout.row, layout.hasItems = layout.startY, nil, false
            page:SetContentHeight(layout.minimumContentHeight or 0)
        end
    end)
    if not ok then print("[read_later] settings not cleared: " .. tostring(err)) end
    buildSettings(page)
    S.refreshScroll(page)
    pcall(function() page:SetScrollPosition(scrollY) end)
end

SettingsPage.buildSettings = buildSettings
SettingsPage.isSelected = isSelected
SettingsPage.rebuildSettings = rebuildSettings
SettingsPage.refreshReplaceOption = refreshReplaceOption
SettingsPage.sections = sections

return SettingsPage
