-- The Settings tab (or page): every setting, in categories that open and close.

local History = require("src/data/history")
local OptionButtons = require("src/game/option_buttons")
local Settings = require("src/data/settings")
local State = require("src/ui/reader_state")
local Flow = require("src/ui/flow")
local DialogueTab = require("src/ui/dialogue_tab")
local Later = require("src/later")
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


-- Every font's menu entry: its name, then its sizes ("Noto Sans (9-50)").
local function menuEntries()
    local list = {}
    for _, family in ipairs(Settings.FAMILIES) do
        list[#list + 1] = { label = family.label .. " (" .. rangeText(family) .. ")", id = family.id }
    end
    return list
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

-- Shown under the Dialogue box menu while the game uses full-screen dialogue boxes.
local FULL_SCREEN_NOTE = "Not available while the game's \"Use full screen dialogue boxes\" setting is enabled"
local NEEDS_BOXES = "Needs Dialogue boxes (Transcribed text) enabled."
-- Added to the "i" of a setting greyed out while the game's dialogue box isn't replaced (it has no effect then).
local NEEDS_REPLACE = "<br>Only available while the game's dialogue box is replaced (Dialogue box, in Plugin "
    .. "behaviour)."

-- The Settings tab's categories: which are open, kept while the plugin runs (all closed to start).
local sections = { open = {} }

-- The grey of a setting that can't apply now. (A text greyed out goes back to the colour PrettyUI gave it.)
local GREY = 0x8B8882FF

-- Everything on the page that depends on other settings or on the game (greyed out, ticked, its "i", shown or
-- not) is put as things are now by its update, each kept in State.settingsControls.updates; refresh runs them all,
-- straight after whatever changed. (None destroys a control the player can be clicking: the Dialogue box menu is
-- only made again when something else changed its mode.)
local function refresh()
    local controls = State.settingsControls
    if controls == nil then return end -- (the page went with its window)
    for _, update in ipairs(controls.updates) do update() end
end
SettingsPage.refresh = refresh

-- A dialogue box coming and going locks and frees what can't change while one is up (the Dialogue box mode, and
-- reading the boxes: Reader.setReplaceLocked). That happens with every dialogue, so only those updates run, and only
-- while the Settings tab is shown; opening it runs them (SettingsPage.shown).
local function refreshLocked()
    local controls = State.settingsControls
    if controls == nil then return end
    for _, update in ipairs(controls.lockUpdates) do update() end
end
function SettingsPage.lockChanged()
    if State.openTabKey == "settings" then refreshLocked() end
end
SettingsPage.shown = refreshLocked

-- An update kept for refresh (and for refreshLocked too if it follows the dialogue lock: locked), and run once now
-- to put its controls as things start.
local function track(update, locked)
    local controls = State.settingsControls
    controls.updates[#controls.updates + 1] = update
    if locked then controls.lockUpdates[#controls.lockUpdates + 1] = update end
    update()
end

-- PrettyUI adds a control only at the end of the flow it's in, so a control added later is moved to follow
-- `after` in its list of what it lays out, and the flow is laid out again.
local function placeAfter(owner, after)
    local entries = owner._managedFlowEntries
    local entry = table.remove(entries) -- (the one just added)
    for index, other in ipairs(entries) do
        if other.component == after then
            table.insert(entries, index + 1, entry)
            break
        end
    end
    owner:RefreshLayout()
end

-- A text taken off the page. PrettyUI takes only its own controls out of its flow as they're destroyed, not a text
-- (a game component), so its entry goes first and the flow is laid out again.
local function removeText(owner, text)
    local entries = owner._managedFlowEntries
    for index = #entries, 1, -1 do
        if entries[index].component == text then table.remove(entries, index) end
    end
    text:Destroy()
    owner:RefreshLayout()
end

-- A control made again (by make) where the old one was, the old one destroyed.
local function replace(owner, old, make)
    local new = make()
    placeAfter(owner, old)
    old:Destroy() -- (taken out of the flow, which is laid out again)
    return new
end

-- A text's words changed in place: PrettyUI re-wraps it and moves what's below to fit.
local function relabel(owner, text, words)
    if text.content == words then return end
    text.content = words
    owner:RefreshLayout()
end

-- PrettyUI's slider takes its range when it's made and has no call to change it, but keeps it in its min and max,
-- which it reads as it's drawn: so they're set and it's drawn again. A font in one size gets a slider greyed out
-- (a slider needs some range).
local function setSizeRange(slider, family, value)
    local low, high = Settings.sizeRange(family)
    slider.min, slider.max = low, math.max(high, low + 1)
    slider:SetDisabled(high <= low)
    slider:SetValue(value, false)
    slider:Refresh()
end

-- Workaround: PrettyUI makes a category's header 20 high, shorter than the font menus (its combo box, 30)
-- it sits among; so its three pieces of artwork and its label are made 30 high, its settings start below that,
-- and the height the page lays out for it counts it (with a gap below an open one's settings).
local HEADER_HEIGHT, CONTENT_GAP, SECTION_BOTTOM = 30, 8, 12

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
    header.content:SetPos(header.indent, height + CONTENT_GAP)
    header._ExpandedHeight = function(self)
        if not self.expanded or self.contentHeight == 0 then return height end
        return height + CONTENT_GAP + self.contentHeight + SECTION_BOTTOM
    end
    header:_Resize()
end

-- The accent colour's label: with each NPC's name in a colour of its own, it's only for headings and titles.
local function accentLabel(npcColours)
    return npcColours and "Headings and book titles" or "NPC names, headings, and book titles"
end

-- A group of checkboxes' change: the setting it names set, and everything drawn again.
local function setAndRender(_, _, changedValue, on)
    Settings.set(changedValue, on)
    State.requestRenderAll()
end

local function tooltip(text)
    return { text = text, maxWidth = TOOLTIP_WIDTH }
end

-- Every "i" sits at its category's right edge, level with the first line of what it explains, so they line up
-- whatever the width; the controls they explain stop short of them (beside). owner: the category the control is
-- in.
local INFO_SIZE, INFO_ROOM = 20, 28 -- (the "i", and it with its gap)
local function info(owner, text)
    return owner:AddSpriteButton("INFO", nil, { inline = true, size = INFO_SIZE, offsetY = 1,
        x = -(owner._flowLayout.paddingRight + INFO_SIZE), xAnchor = 1.0, tooltip = tooltip(text) })
end
-- Options for a control as wide as its category, less the room for an "i".
local function beside(owner, options)
    local layout = owner._flowLayout
    options.width = -(layout.paddingLeft + layout.paddingRight + INFO_ROOM)
    options.widthAnchor = 1.0
    return options
end
-- A checkbox (or group of them), its labels wrapped to the page's width (by PrettyUI, as it resizes) and cut
-- short past Flow.TITLE_LINES lines; with an explanation, an "i" beside it. Returns it and its "i".
local function checkbox(owner, items, options, explanation)
    options.maxLines = Flow.TITLE_LINES
    if explanation ~= nil then beside(owner, options) end
    local control = owner:AddCheckboxButton(items, options)
    return control, explanation ~= nil and info(owner, explanation) or nil
end
-- A checkbox for one boolean setting. how (all optional): info, its "i"'s text, or infoNow, a function giving it
-- as things are now; after(on), run once it's saved; off, a function true while it can't apply now: greyed out and
-- shown unticked (the setting itself kept); locked, one true while it can't be changed: greyed out as it is.
-- Returns it and its "i".
local function settingCheckbox(owner, text, key, how)
    local control, icon = checkbox(owner, { { text = text, value = key, selected = Settings.values[key] } }, {
        onChange = function(_, _, _, on)
            Settings.set(key, on)
            if how.after then how.after(on) end
        end,
    }, how.info or (how.infoNow and how.infoNow()))
    if how.off or how.locked then
        track(function()
            local off = how.off ~= nil and how.off()
            control:SetDisabled(off or (how.locked ~= nil and how.locked()))
            control:SetSelected(key, Settings.values[key] and not off, false)
            if how.infoNow then icon:SetTooltip(tooltip(how.infoNow())) end
        end, how.locked ~= nil)
    end
    return control, icon
end
-- An explanation with NEEDS_REPLACE added while the game's dialogue box isn't replaced.
local function unlessReplacing(text)
    return function() return text .. (Settings.replacing() and "" or NEEDS_REPLACE) end
end
local function notReplacing() return not Settings.replacing() end

-- Two fonts, each with its own size: the text's, and the names and headings' (by default the game's dialogue
-- box's: Noto Sans, and Cinzel). Each size slider goes from the smallest to the biggest size its font comes in,
-- and each menu lists every font's sizes.
local function fontPicker(owner, label, key, sizeKey, names)
    local family = names and Settings.nameFamily or Settings.family
    local note, slider
    owner:AddText(label)
    owner:AddComboBox({
        entries = menuEntries(),
        selectedID = Settings.values[key],
        onChange = function(_, entryID, _, eventType)
            if not isSelected(eventType) or entryID == Settings.values[key] then return end
            -- Its size kept to one the new font has, and the slider given the new font's range. (The font and its
            -- size one change: saved and told together, by the size's Settings.set.)
            Settings.values[key] = entryID
            local current = Settings.values[sizeKey]
            Settings.set(sizeKey, Settings.snapSize(family(), current, current, true))
            setSizeRange(slider, family(), Settings.values[sizeKey])
            relabel(owner, note, sizeNote(names))
            State.requestRenderAll()
        end,
    })
    note = owner:AddText(sizeNote(names))
    slider = owner:AddSlider({
        min = 0, max = 1, step = 1, -- (its range set below, as a new font sets it)
        -- Only sizes the font has: + and - go to the next one, a click or drag to the nearest.
        onChange = function(control, value)
            local size = Settings.snapSize(family(), value, Settings.values[sizeKey], control.dragStart ~= nil)
            if size ~= value then control:SetValue(size, false) end
            if size == Settings.values[sizeKey] then return end
            Settings.set(sizeKey, size)
            note.content = sizeNote(names) -- (only its number changes)
            State.requestRenderAll()
        end,
    })
    setSizeRange(slider, family(), Settings.values[sizeKey])
end

local function buildText(owner)
    local values = Settings.values
    fontPicker(owner, "Text font", "family", "size", false)
    fontPicker(owner, "Names and headings font", "nameFamily", "nameSize", true)
    local gap = owner:AddText("Paragraph spacing: " .. values.paragraphGap)
    owner:AddSlider({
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
    settingCheckbox(owner, "Centre names in the reader", "centreNamesReader", { after = State.requestRenderAll })
    settingCheckbox(owner, "Keep the game's colours on specially coloured words", "gameColours", {
        info = "Text the game displays in a unique colour retains that colour (usually warnings or important "
            .. "phrases).",
        after = State.requestRenderAll,
    })
    owner:AddTitle("Colours")
    local colours = {
        { key = "textColour", label = "Text" },
        -- (With each NPC's name in a colour of its own, this colour is only for the headings and titles.)
        { key = "accentColour", label = accentLabel(values.npcNameColours) },
        { key = "playerColour", label = "Your name" },
        { key = "messageColour", label = "Game message and narration titles" },
        -- (These only while the game's box is replaced, as they colour what stands in for it: greyed out
        -- otherwise, their "i" saying so.)
        { key = "optionColour", label = "Options you can pick now", needsReplace = true,
            info = "The options in the dialogue you can click to pick, in the window where you pick them." },
        { key = "searchColour", label = "Search matches" },
        { key = "activeTextColour", label = "Current Dialogue text color", needsReplace = true,
            info = "The dialogue in progress, where it stands in for the game's dialogue box." },
        { key = "activeBackground", label = "Dialogue box background", needsReplace = true,
            info = "Behind the dialogue in progress, where it stands in for the game's dialogue box." },
    }
    local layout = owner._flowLayout
    for _, entry in ipairs(colours) do
        local picker = owner:AddColourPicker({
            value = values[entry.key],
            windowTitle = entry.label,
            onChange = function(_, colour)
                Settings.set(entry.key, colour)
                State.requestRenderAll()
            end,
        })
        -- Its label fills the rest of the row, up to the "i"s, wrapped by PrettyUI as the page resizes and cut
        -- short past Flow.TITLE_LINES lines; greyed out when off.
        local x = picker.root.x + picker.root.width + layout.columnGap
        local text = owner:AddText({ text = entry.label, inline = true, x = x,
            width = -(x + layout.paddingRight + INFO_ROOM), widthAnchor = 1.0, maxLines = Flow.TITLE_LINES })
        local icon = entry.info ~= nil and info(owner, entry.info) or nil
        local ownColour = text.rgba
        if entry.needsReplace or entry.key == "accentColour" then
            track(function()
                local replacing = Settings.replacing()
                -- (the background colour greyed out while the game's picture is used instead)
                local off = (entry.needsReplace and not replacing)
                    or (entry.key == "activeBackground" and Settings.values.gameBackground)
                picker:SetDisabled(off)
                text.rgba = off and GREY or ownColour
                if icon then icon:SetTooltip(tooltip(entry.info .. (replacing and "" or NEEDS_REPLACE))) end
                if entry.key == "accentColour" then
                    relabel(owner, text, accentLabel(Settings.values.npcNameColours))
                end
            end)
        end
        if entry.key == "activeBackground" then
            settingCheckbox(owner, "Use the game's dialogue background", "gameBackground", {
                infoNow = unlessReplacing("The game's own dialogue box background picture behind the dialogue, in "
                    .. "place of the colour above, wherever the game's dialogue box is replaced."),
                after = function()
                    refresh() -- (the colour greyed out or not)
                    State.requestRenderAll()
                end,
                off = notReplacing,
            })
        end
    end
    settingCheckbox(owner, "Give each NPC's name a unique colour", "npcNameColours", {
        info = "Derived from the NPC's name, so the same NPC always has the same colour.",
        after = function()
            State.requestRenderAll()
            refresh() -- (the accent colour's label changes)
        end,
    })
end

-- Not with the game's full-screen dialogue boxes, which show their own chat heads, nor with Native +, which shows
-- them in its box, nor with the boxes not read: greyed out and unticked meanwhile (the setting itself kept), and the
-- rest of the chat head settings with it (they only matter with the heads shown).
local HEADS_OFF = "<br>Only available while chat heads are shown (Show chat heads during dialogue)."
local function buildHeads(owner)
    local values = Settings.values
    local function why()
        if values.gameFullScreenDialogue then
            return "Not available while the game uses its full screen dialogue boxes, which show their own chat "
                .. "heads."
        elseif Settings.nativePlus() then
            return "Not available with the Native + dialogue box, which shows the chat heads in the box."
        elseif not values.readDialogueBoxes then
            return NEEDS_BOXES
        end
        return "The NPC's and your chat heads, each in a panel of its own, while a dialogue box is up."
    end
    settingCheckbox(owner, "Show chat heads during dialogue", "chatHeadPanels", {
        infoNow = why,
        after = refresh, -- (the rest greyed out or not with it)
        off = function()
            return values.gameFullScreenDialogue or Settings.nativePlus() or not values.readDialogueBoxes
        end,
    })
    local headsOff = function() return not Settings.chatHeadsOn() end
    local ALWAYS = "Shown even with nobody talking, so you can move and resize the panels where you want them. "
        .. "Closing a panel with its X disables this setting."
    local always, icon = checkbox(owner, {
        { text = "Always show the NPC chat head panel", value = "chatHeadsAlwaysNpc" },
        { text = "Always show your chat head panel", value = "chatHeadsAlwaysPlayer" },
    }, {
        onChange = function(_, _, changedValue, selected)
            Settings.set(changedValue, selected)
        end,
    }, ALWAYS)
    State.settingsControls.headsAlways = always
    -- (The panels follow it as it's dragged: each step is a setting change, ChatHeads.settingsChanged.)
    local transparencyText = function(value)
        return "Chat head panel transparency: " .. value .. "%"
            .. (value >= 100 and " (only the heads show, unless always shown)" or "")
    end
    local transparency = owner:AddText(transparencyText(values.chatHeadTransparency))
    local slider = owner:AddSlider({
        min = 0,
        max = 100,
        step = 5,
        value = values.chatHeadTransparency,
        onChange = function(_, value)
            Settings.set("chatHeadTransparency", value)
            relabel(owner, transparency, transparencyText(value))
        end,
    })
    local ownColour = transparency.rgba
    track(function()
        local off = headsOff()
        always:SetDisabled(off)
        always:SetSelected("chatHeadsAlwaysNpc", values.chatHeadsAlwaysNpc and not off, false)
        always:SetSelected("chatHeadsAlwaysPlayer", values.chatHeadsAlwaysPlayer and not off, false)
        icon:SetTooltip(tooltip(ALWAYS .. (off and HEADS_OFF or "")))
        transparency.rgba = off and GREY or ownColour
        slider:SetDisabled(off)
    end)
    settingCheckbox(owner, "Chat heads always look towards the centre of the screen", "chatHeadsFollow",
        { off = headsOff })
end

local function buildInterfaces(owner)
    -- (greyed out with the game's box not replaced, when there's no arrow, and with Native +, which shows the
    -- game's own continue button instead; either way the dialogue in progress is drawn again, with or without it)
    settingCheckbox(owner, "Hide continue arrow", "hideContinueArrow", {
        infoNow = function()
            return "With the game's dialogue box replaced, the arrow beside the dialogue in progress when you can "
                .. "click it to continue." .. (not Settings.replacing() and NEEDS_REPLACE
                or Settings.nativePlus() and "<br>Not used with Native +, which shows the game's own continue "
                .. "button." or "")
        end,
        after = function() OptionButtons.onContinueChanged() end,
        off = function() return Settings.nativePlus() or not Settings.replacing() end,
    })
    owner:AddTitle("Windows")
    checkbox(owner, {
        { text = "Separate dialogue window", value = "separateDialogue", selected = Settings.values.separateDialogue },
        { text = "Separate books window", value = "separateBooks", selected = Settings.values.separateBooks },
    }, {
        onChange = function(_, _, changedValue, selected)
            Settings.set(changedValue, selected)
            Reader.rebuildSoon() -- the windows made again on the next frame (not inside this click)
        end,
    }, "Each a window of its own instead of a tab here. Closing one closes it until the reader is opened again "
        .. "(\"Open reader\" in the Plugins window).")
end

local function buildCaptured(owner)
    local values = Settings.values
    -- Reading the dialogue boxes is locked while one is up, as replacing them is (Reader.setReplaceLocked); what
    -- relies on it is turned on or off with it (the windows, and this page's settings that need it).
    settingCheckbox(owner, "Dialogue boxes", "readDialogueBoxes", {
        info = "What NPCs and your character say in the game's dialogue boxes, the options you're offered (and "
            .. "which one you picked), game messages and narration, saved as conversations on the Dialogue tab "
            .. "(\"Shown on the Dialogue tab\" picks which kinds it shows).<br>Replacing the game's dialogue box "
            .. "(Dialogue box, in Plugin behaviour) and chat heads rely on it, so they're off while it is.<br>Cannot "
            .. "be changed while a dialogue box is open.",
        after = function()
            Reader.targetChanged()
            refresh()
            State.requestRenderAll()
        end,
        locked = function() return State.replaceLocked end,
    })
    settingCheckbox(owner, "Books", "captureBooks", {
        info = "Books, scrolls, letters and notes you open in game: every page you turn to is saved on the Books tab.",
        after = State.requestRenderAll,
    })
    -- Chatbox dialogue can't be read without the chat access permission: greyed out and unticked until it's granted
    -- (the setting itself kept), its "i" saying how.
    local CHATBOX = "NPCs talking in the chatbox instead of a dialogue box, and your character's scripted lines there."
    settingCheckbox(owner, "Chatbox dialogue", "captureChatbox", {
        infoNow = function()
            return CHATBOX .. (Reader.hasChatAccess() and "" or "<br>Requires the optional chat access permission: "
                .. "to enable it, open the client's plugin list, select Read Later and grant it chat access.")
        end,
        after = State.requestRenderAll,
        off = function() return not Reader.hasChatAccess() end,
    })
    owner:AddTitle("Shown on the Dialogue tab")
    checkbox(owner, {
        { text = "Game messages", value = "showMessages", selected = values.showMessages },
        { text = "Narration", value = "showNarration", selected = values.showNarration },
        { text = "Chatbox dialogue", value = "showChatbox", selected = values.showChatbox },
    }, {
        onChange = setAndRender,
    }, "Which kinds of saved conversation the Dialogue tab shows. Hidden ones are still saved, and searching "
        .. "finds them.")
    owner:AddTitle("History")
    settingCheckbox(owner, "Newest at the top", "newestOnTop", {
        info = "Reverses the order of the saved dialogue transcripts: the newest conversations (and lines) at the "
            .. "top instead of the bottom.",
        after = function()
            State.pendingView = { stick = true } -- jump to where the new things now are
            State.requestRenderAll()
        end,
    })
    -- How many finished conversations are kept: 0 to 200 (as many as the history holds), typed in a text
    -- field that takes only digits (the game's own input filter); past 200 it's pulled back to 200. Applied
    -- only once the field is done with (Enter, or clicked away from), so a number half typed ("1" on the way
    -- to "150") never deletes conversations; Escape puts the saved number back.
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
    info(owner, "0 deletes each conversation when it ends; at most " .. Settings.KEEP_MAX
        .. ", after which the oldest goes. Saved separately for each character.")
    owner:AddSimpleButton("Clear dialogue", function()
        confirm("Clear dialogue", "Delete all saved dialogue for this character? (Any conversation still going "
            .. "on is kept.)", function()
            History.clearDialogue(Reader.stillGoing)
            State.requestRenderAll()
        end)
    end)
    owner:AddSimpleButton("Clear books", function()
        confirm("Clear books", "Delete all saved books for this character?", function()
            History.clearBooks()
            State.selectedBook = nil
            State.requestRenderAll()
        end)
    end, { inline = true, columnGap = 8 })
end

-- What stands in for the game's dialogue box: the menu's entries, and the index of the one in use now.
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
    -- What stands in for the game's dialogue box. Only the game's own with its full-screen dialogue boxes (they
    -- can't be laid under ours) or the boxes not read: showing "Game's own" and greyed out meanwhile (the
    -- choice itself kept, for when it can again). Also locked while a dialogue box is up
    -- (Reader.setReplaceLocked).
    local function makeMenu()
        local entries, current = modeEntries()
        return owner:AddComboBox(beside(owner, {
            entries = entries,
            selectedID = current,
            onChange = function(_, entryID, _, eventType)
                local entry = Settings.DIALOGUE_MODES[entryID]
                if not isSelected(eventType) or entry == nil or entry.mode == Settings.values.dialogueMode then
                    return
                end
                Settings.set("dialogueMode", entry.mode)
                Reader.targetChanged()
                refresh() -- (what depends on it)
                State.requestRenderAll()
            end,
        }))
    end
    local menu = makeMenu()
    info(owner, "Game's own: the game's dialogue box, left as it is.<br>In the reader: the game's box is hidden, and "
        .. "you pick options and continue conversations by clicking them in the reader.<br>Custom dialogue box: "
        .. "the same, in a window of its own titled with who is speaking.<br>Native +: that window laid out like "
        .. "the game's box, with the chat heads in it.<br>Number keys and the space bar still "
        .. "work.<br>Cannot be changed while a dialogue box is open.")
    track(function()
        -- A closed combo box doesn't redraw its text after a selection made by code, so one showing another mode
        -- than the one in use (the boxes no longer read, or read again) is made again.
        local _, current = modeEntries()
        if menu:GetSelectedID() ~= current then menu = replace(owner, menu, makeMenu) end
        menu:SetDisabled(State.dialogueMenuDisabled())
    end, true)
    settingCheckbox(owner, "Always show dialogue box", "activeWindowAlways", {
        info = "Keeps the dialogue box window up with no dialogue going on, so you can move and resize it. Only with "
            .. "\"Custom dialogue box\" and \"Native +\".",
        after = State.requestRenderAll,
        off = function() return not Settings.activeWindowOn() end,
    })
    -- (greyed out with the game's own box, where Quest Helper draws its highlights itself)
    local _, questHelperInfo = settingCheckbox(owner, "Show Quest Helper highlights", "showQuestHelper", {
        infoNow = unlessReplacing("The option Quest Helper highlights for your quest, highlighted on the options you "
            .. "pick from in place of the game's box, in Quest Helper's colour.<br>Requires the Quest Helper plugin, "
            .. "with its dialogue highlighting on."),
        off = notReplacing,
    })
    -- Why the menu is greyed out, below these, while it is (added there, and taken off once it isn't).
    local note
    track(function()
        local values = Settings.values
        local words = values.gameFullScreenDialogue and FULL_SCREEN_NOTE
            or not values.readDialogueBoxes and NEEDS_BOXES or nil
        if words ~= nil and note == nil then
            note = owner:AddText(words)
            placeAfter(owner, questHelperInfo)
        elseif words ~= nil then
            relabel(owner, note, words)
        elseif note ~= nil then
            removeText(owner, note)
            note = nil
        end
    end)
    if Reader.debug then Reader.debug.settings(owner) end
end

local function buildSettings(page)
    State.settingsControls = { updates = {}, lockUpdates = {} }
    -- Each category's settings in its header, made once: opening and closing it shows and hides them.
    for _, category in ipairs({
        { "text", "Text", buildText },
        { "heads", "Chat heads", buildHeads },
        { "interfaces", "Interfaces", buildInterfaces },
        { "captured", "Transcribed text", buildCaptured },
        { "behaviour", "Plugin behaviour", buildBehaviour },
    }) do
        local key = category[1]
        local header = page:AddCollapseButton(category[2], {
            expanded = sections.open[key] == true,
            indent = 0,
            onToggle = function(_, expanded) sections.open[key] = expanded end,
        })
        sizeSectionHeader(header)
        category[3](header)
    end
    -- Every setting back to how it starts, after asking (as clearing the history does), and the remembered chat
    -- icon forgotten; saved dialogue and books kept. The windows are made again from them, on the next frame (not
    -- inside this click).
    page:AddSimpleButton("Restore default settings", function()
        confirm("Restore default settings", "Put every setting back to its default? Saved dialogue and books are kept.",
            function()
                Settings.restoreDefaults(State.replaceLocked)
                Reader.onDefaultsRestored()
                Later.run("rebuild all", 0, Reader.onRebuildAll)
            end, "Restore")
    end)
end

SettingsPage.buildSettings = buildSettings
SettingsPage.isSelected = isSelected

return SettingsPage
