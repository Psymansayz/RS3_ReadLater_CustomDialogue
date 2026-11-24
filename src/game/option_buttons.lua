-- Replaces the game's dialogue box by moving the game's own buttons under the reader's lines, so a click on an option
-- or continue line is really a click on the game's button. The plugin never sends anything to the game itself.
--
-- While a dialogue box shows, the chat area holding it is made invisible and given the reader window's place and
-- size. The containers inside it stretch to fill it, and each option's button is fitted to its line in the reader,
-- or the continue button to whatever continues the dialogue. Everything is put back when the box closes, the reader
-- stops showing it, or the setting is turned off.
--
-- A component only takes clicks inside its containers, so buttons can't go above the box's header. The game can lay
-- its boxes out again at any time, so moved components are checked every frame and placed again.

local Rects = require("src/game/rects")
local TextClean = require("src/data/text_clean")
local InterfaceText = require("src/game/interface_text")
local BoxState = require("src/game/box_state")
local GameIDs = require("src/game/game_ids")
local OptionPrompts = require("src/data/option_prompts")
local Dev = require("src/dev")

local OptionButtons = {}

OptionButtons.enabled = false
-- Set by the reader to learn when the mouse enters, leaves, presses or releases a button laid under it.
OptionButtons.onHover = nil
OptionButtons.onPress = nil
-- Set by the reader so the scroll wheel over a button laid under it still scrolls the reader.
OptionButtons.onWheel = nil

local HOVER_HOOK = "read_later_option_hover"
local WHEEL_HOOK = "read_later_option_wheel"

local MAX_BUTTON_HEIGHT = 48
local MAX_OPTIONS = OptionPrompts.MAX_OPTIONS
-- The game's label type, looked up when first needed because the tests load this module before setting up ui.
local LABEL = nil

-- The box whose buttons are being laid under the reader, with everything moved and how to put it back.
local session = nil

-- Whether debug builds leave the moved chat area visible, to see where the game draws it.
local function showMoved()
    return Dev.optionButtons ~= nil and Dev.optionButtons.showMoved == true
end

local component, partsOf = InterfaceText.get, InterfaceText.partsOf

local function globalRect(control)
    local position = control.xyGlobal
    return { x = position.x, y = position.y, width = control.width, height = control.height }
end

-- Components anchored to their parent's centre or far edge would shift as the parent is resized, so they are placed
-- by plain offsets from its top-left.
local function place(control, x, y, width, height)
    control:SetPos(x, y, 0, 0, 0, 0)
    if width ~= nil then control:SetSize(width, height, 0, 0) end
end

-- The game can call two different components equal, so components are compared by their ids instead.
local function dynamicOf(control)
    local dynamicID = control.dynamicID
    return (dynamicID ~= nil and dynamicID >= 0) and dynamicID or -1
end
local function sameIds(a, b)
    return a.interfaceID == b.interfaceID and a.staticID == b.staticID and dynamicOf(a) == dynamicOf(b)
end
local function sameComponent(a, b)
    local ok, same = pcall(sameIds, a, b)
    return ok and same
end

-- Whether one component sits somewhere inside another.
local function isInside(control, container)
    local parent = control.parent
    while parent ~= nil do
        if sameIds(parent, container) then return true end
        parent = parent.parent
    end
    return false
end

local function hasNamedOp(control)
    local ops = control.opConfig
    if ops == nil then return false end
    for index = 1, ops.numOpNames do
        local name = ops:GetOpName(index)
        if name ~= nil and name ~= "" then return true end
    end
    return false
end

-- The static ids of a box's option buttons, which the game names after the box (CHOICE_V2__OPTION_1, ...), or nil
-- for a box without them.
local function namedButtonIDs(interfaceID)
    local ok, prefix = pcall(function() return id.Interface.FromID(interfaceID) .. "__OPTION_" end)
    if not ok then return nil end
    local statics, found = GameIDs.numberedStatics(prefix, "", MAX_OPTIONS)
    return found == MAX_OPTIONS and statics or nil
end

-- Finds each option's named button, or nil unless every option has one. An option's number is that of the text
-- label reading it, as labels that say nothing are left out of the options.
local function namedButtons(interfaceID, options, textIDs, buttonIDs)
    local handle = ui.Interfaces:GetInterface(interfaceID)
    if handle == nil then return nil end
    local buttons, index = {}, 1
    for number, textID in ipairs(textIDs) do
        if options[index] == nil then break end
        local text = handle:GetComponent(textID)
        local label = text and InterfaceText.labelEntry(text, textID)
        if label ~= nil and label.text == options[index] then
            buttons[index] = handle:GetComponent(buttonIDs[number])
            if buttons[index] == nil then return nil end
            index = index + 1
        end
    end
    return options[index] == nil and buttons or nil
end

-- Finds the game's button under each option's label, or nil unless every option has one.
local function matchButtons(interfaceID, options)
    LABEL = LABEL or ui.ComponentType.LABEL
    local labels, candidates = {}, {}
    for _, staticID in ipairs(partsOf(interfaceID)) do
        local control = component(interfaceID, staticID)
        if control ~= nil and control.visibleGlobal == true then
            local position = control.xyGlobal
            local entry = { control = control, staticID = staticID, y = position.y, height = control.height }
            if control.type == LABEL then
                entry.text = TextClean.plain(control.content)
                labels[#labels + 1] = entry
            elseif control.height <= MAX_BUTTON_HEIGHT then
                entry.named = hasNamedOp(control)
                candidates[#candidates + 1] = entry
            end
        end
    end
    local buttons = {}
    for index, option in ipairs(options) do
        for _, label in ipairs(labels) do
            if label.text == option then
                local middle = label.y + label.height / 2
                local under = {}
                for _, candidate in ipairs(candidates) do
                    if middle >= candidate.y and middle <= candidate.y + candidate.height then
                        under[#under + 1] = candidate
                    end
                end
                local function heldByAnother(candidate)
                    for _, other in ipairs(under) do
                        if other ~= candidate and isInside(candidate.control, other.control) then return true end
                    end
                    return false
                end
                local best, bestRank = nil, nil
                for _, candidate in ipairs(under) do
                    local rank = (candidate.named and 0 or 100000) + (heldByAnother(candidate) and 10000 or 0)
                        + candidate.staticID
                    if bestRank == nil or rank < bestRank then best, bestRank = candidate, rank end
                end
                if best then
                    buttons[index] = best.control
                elseif Dev.log then
                    Dev.log("option buttons: option " .. index .. " has no button under it")
                end
                break
            end
        end
    end
    for index in ipairs(options) do
        if buttons[index] == nil then return nil end
    end
    return buttons
end

-- Matches each option to its button in the game's box, by name where the box names them. Otherwise several
-- look-alike components sit under each option and none is marked as the button, so the one holding the others is
-- preferred.
local function discover()
    if session.continue then return end -- a continue box's button is found elsewhere
    local interfaceID, options = session.interfaceID, session.line.options
    local ok, buttons
    if session.buttonIDs ~= nil then
        ok, buttons = pcall(namedButtons, interfaceID, options, session.optionIDs, session.buttonIDs)
    else
        ok, buttons = pcall(matchButtons, interfaceID, options)
    end
    if not ok or buttons == nil then return end
    session.buttons = buttons
    -- TEMPORARY (BUTTONIDS): compares the buttons found by name with those the layout match picks, once per box.
    if Dev.optionButtons and not session.idsLogged then
        session.idsLogged = true
        local okLayout, layout = pcall(matchButtons, interfaceID, options)
        Dev.optionButtons.buttonIDs(interfaceID, session.buttonIDs and buttons, okLayout and layout or nil)
    end
end

-- The chat area laid under the reader, with how to put it back.
local cover = nil

-- The containers from a button out to its chat area, which is the first one sitting on a screen-sized parent. While
-- a chat area is laid under the reader the chain always goes out to it, because inner containers lag a frame behind.
local function walkChain(button, screen, top)
    local chain, screenLevel = {}, nil
    local control = button.parent
    while control ~= nil do
        chain[#chain + 1] = control
        if top ~= nil and sameIds(control, top) then
            screenLevel = #chain
            break
        end
        local parent = control.parent
        if screenLevel == nil and (parent == nil or Rects.isScreenSized(parent, screen)) then
            screenLevel = #chain
            if top == nil then break end
        end
        control = parent
    end
    if screenLevel == nil then return nil end
    for index = #chain, screenLevel + 1, -1 do chain[index] = nil end
    -- A box that isn't really laid out has no parent above its chat area, so it can't be moved.
    local parent = chain[screenLevel].parent
    if parent == nil or parent.xyGlobal == nil then return nil end
    return chain
end

local function findChain(button)
    local screen = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
    if screen == nil then return nil end
    local ok, chain = pcall(walkChain, button, screen, cover and cover.host)
    if not ok or chain == nil then return nil end
    return chain
end

local function snapshotOf(control)
    return {
        position = ui.Pos.new(control.position),
        size = ui.Size.new(control.size),
        alpha = control.alpha,
        interfaceID = control.interfaceID,
    }
end

local function remember(control)
    if session.saved[control] == nil then session.saved[control] = snapshotOf(control) end
end

-- Puts a changed component back while its box is still loaded.
local function putBack(control, snapshot)
    pcall(function()
        if ui.Interfaces:GetInterface(snapshot.interfaceID) == nil then return end
        control.position = snapshot.position
        control.size = snapshot.size
        control.alpha = snapshot.alpha
    end)
end

local function restore(control)
    local snapshot = session.saved[control]
    if snapshot == nil then return end
    session.saved[control] = nil
    putBack(control, snapshot)
end

-- Passes the scroll wheel to whichever handler the reader has set now.
local function onWheel(...)
    if OptionButtons.onWheel then return OptionButtons.onWheel(...) end
    return true
end

-- Hooks a button laid under the reader so the reader learns about the mouse over it and its wheel scrolls the reader.
local function hook(index, button)
    if session.hooked[button] then return end
    session.hooked[button] = index
    local target = session.continue and "continue" or index
    local function hover(over)
        if OptionButtons.onHover then OptionButtons.onHover(target, over) end
        return true
    end
    local function press(pressed)
        if OptionButtons.onPress then OptionButtons.onPress(target, pressed) end
        return true
    end
    pcall(function()
        button:Subscribe(ui.Hook.ONMOUSEOVER, HOVER_HOOK, function() return hover(true) end)
        button:Subscribe(ui.Hook.ONMOUSELEAVE, HOVER_HOOK, function()
            press(false)
            return hover(false)
        end)
        button:Subscribe(ui.Hook.ONCLICK, HOVER_HOOK, function() return press(true) end)
        button:Subscribe(ui.Hook.ONRELEASE, HOVER_HOOK, function() return press(false) end)
    end)
    pcall(function() button:Subscribe(ui.Hook.ONSCROLLWHEEL, WHEEL_HOOK, onWheel) end)
end

local function unhook(button)
    local index = session.hooked[button]
    if index == nil then return end
    session.hooked[button] = nil
    pcall(function() button:Unsubscribe(ui.Hook.ONSCROLLWHEEL, WHEEL_HOOK) end)
    pcall(function()
        for _, kind in ipairs({ ui.Hook.ONMOUSEOVER, ui.Hook.ONMOUSELEAVE, ui.Hook.ONCLICK, ui.Hook.ONRELEASE }) do
            button:Unsubscribe(kind, HOVER_HOOK)
        end
    end)
    -- An option stays shown pressed after its pick, but the continue button is let go for the next box.
    if session.continue and OptionButtons.onPress then OptionButtons.onPress("continue", false) end
    if OptionButtons.onHover then OptionButtons.onHover(session.continue and "continue" or index, false) end
end

-- Puts back everything moved inside the chat area.
local function restoreAll()
    if session == nil then return end
    for button in pairs(session.hooked) do unhook(button) end
    for control in pairs(session.saved) do restore(control) end
    session.chain, session.original, session.placedBounds, session.placedRects = nil, nil, nil, nil
    session.set = {}
    -- An options box's buttons can be found again, but a continue box's button is kept.
    if not session.continue then session.buttons = nil end
end

-- Ends a continue box's session so the next box's button is looked for afresh.
local function endContinue()
    if session ~= nil and session.continue then OptionButtons.finish() end
end

-- The dialogue box capture last saw, whether it is continued rather than picked from, and what it says.
local showingInterface = nil
local showingContinue = false
local showingKey = nil

-- The chat area holding an interface, or nil if it can't be found.
local function hostOf(interfaceID)
    for _, staticID in ipairs(partsOf(interfaceID)) do
        local control = component(interfaceID, staticID)
        if control ~= nil then
            local chain = findChain(control)
            if chain ~= nil then return chain[#chain] end
        end
    end
    return nil
end

-- Boxes that can't be laid under the reader, which are left alone until capture reads a new box or line in them.
local unmovable = {}
local loggedUnmovable = nil -- the last box logged as unmovable, so a box read every frame is logged once

local function markUnmovable(interfaceID, reason)
    unmovable[interfaceID] = true
    if Dev.log and loggedUnmovable ~= interfaceID then
        loggedUnmovable = interfaceID
        Dev.log("option buttons: dialogue interface " .. tostring(interfaceID) .. " stays in its place: " .. reason)
    end
end

-- Each dialogue box's chat head parts, as capture reports them.
local headParts = {}
local NONE = {}
function OptionButtons.setHeadParts(interfaceID, statics)
    headParts[interfaceID] = statics
end

-- Head models drawn in two places make each other flicker, so the box under the reader has its heads hidden.
local hiddenHeads = {}

-- Hides a box's chat heads every frame, because the game sometimes shows them again.
local function hideHeads(interfaceID)
    for _, staticID in ipairs(headParts[interfaceID] or NONE) do
        local control = component(interfaceID, staticID)
        if control ~= nil and control.hidden == false then
            control.hidden = true
            hiddenHeads[interfaceID << 16 | staticID] = control
        end
    end
end

local function showHeads()
    for key, control in pairs(hiddenHeads) do
        pcall(function() control.hidden = false end)
        hiddenHeads[key] = nil
    end
end

-- Whether a head model is hidden here, so capture still reads it as shown.
function OptionButtons.hidesHead(interfaceID, staticID)
    return hiddenHeads[interfaceID << 16 | staticID] ~= nil
end

-- Puts the chat area back where the game had it.
local function uncover()
    endContinue()
    showHeads()
    if cover == nil then return end
    restoreAll()
    putBack(cover.host, cover.saved)
    if Dev.log then Dev.log("option buttons: dialogue box back in its own place") end
    cover = nil
end

-- Each box's continue button and pressed layer, as capture reports them, since nothing on the button identifies it.
local KNOWN_CONTINUE, KNOWN_PRESSED = {}, {}
function OptionButtons.setContinuePart(interfaceID, staticID, pressedID)
    KNOWN_CONTINUE[interfaceID], KNOWN_PRESSED[interfaceID] = staticID, pressedID
end

-- Some boxes show before their text can be read, so the box on screen is laid under the reader early for a while.
local EARLY_FRAMES = 300
local unreadScreen, unreadFrames = nil, 0

-- Whether the box on screen is unread yet still new enough to lay under the reader.
local function earlyBox()
    return showingInterface == nil and BoxState.onScreen ~= nil and unreadFrames <= EARLY_FRAMES
end

-- Records the dialogue box capture read, whether it is continued, and what it says.
function OptionButtons.showing(interfaceID, continue, key)
    local wasContinue = showingContinue
    local changed = interfaceID ~= showingInterface or key ~= showingKey
    showingInterface, showingContinue, showingKey = interfaceID, interfaceID ~= nil and continue, key
    if showingContinue ~= wasContinue and OptionButtons.onContinueChanged then OptionButtons.onContinueChanged() end
    local onScreen = BoxState.onScreen
    if onScreen ~= unreadScreen then unreadScreen, unreadFrames = onScreen, 0 end
    if interfaceID ~= nil then
        unreadFrames = 0
        -- A new box gets one more try, while one read again keeps the mark so it isn't looked for every frame.
        if changed then unmovable[interfaceID] = nil end
    elseif onScreen ~= nil then
        unreadFrames = unreadFrames + 1
    else
        endContinue()
    end
end

-- Whether the box on screen is one to continue, with a callback for when that changes.
OptionButtons.onContinueChanged = nil
function OptionButtons.continueShowing()
    return showingContinue
end

local function hostInPlace(host, set)
    return Rects.same(host, set) and (showMoved() or host.alpha == 0)
end

local function layHost(host, bounds)
    local parent = host.parent.xyGlobal
    place(host, bounds.x - parent.x, bounds.y - parent.y, bounds.width, bounds.height)
    if not showMoved() then host.alpha = 0 end
    cover.set = { bounds = Rects.copyOne(bounds), x = host.x, y = host.y, width = bounds.width,
        height = bounds.height }
end

-- Lays the chat area of the box on screen invisibly under the reader window, at the window's place and size.
function OptionButtons.cover(bounds)
    local interfaceID = showingInterface
    if earlyBox() then interfaceID = BoxState.onScreen end
    if not (OptionButtons.enabled and interfaceID ~= nil and bounds ~= nil) then
        uncover()
        return
    end
    if cover == nil or cover.interfaceID ~= interfaceID then
        -- The new box's chat area is found first, so one that can't be moved never leaves the reader uncovered.
        local host = nil
        if not unmovable[interfaceID] then
            host = hostOf(interfaceID)
            if host == nil then markUnmovable(interfaceID, "no chat area found") end
        end
        if host == nil then
            if cover == nil then return end
            interfaceID = cover.interfaceID
        elseif cover ~= nil and sameComponent(host, cover.host) then
            showHeads()
            cover.interfaceID = interfaceID -- the same chat area stays where it is
            cover.settled = false
        else
            uncover()
            cover = { interfaceID = interfaceID, host = host, saved = snapshotOf(host) }
        end
    end
    hideHeads(interfaceID)
    local host, set = cover.host, cover.set
    -- The game only changes its box after a server tick, so while the reader stays put the chat area is checked
    -- only then.
    if set ~= nil and Rects.same(set.bounds, bounds) then
        if cover.settled and not BoxState.nearTick() then return end
        local okNow, inPlace = pcall(hostInPlace, host, set)
        cover.settled = okNow and inPlace
        if cover.settled then return end
    end
    cover.settled = false
    local ok, err = pcall(layHost, host, bounds)
    if not ok then
        uncover()
        markUnmovable(interfaceID, "could not lay it under the reader: " .. tostring(err))
    end
end

-- Whether a dialogue box is laid under the reader now.
function OptionButtons.covering()
    return cover ~= nil
end

-- Starts a session for an options box that capture has just read.
function OptionButtons.begin(interfaceID, line, optionIDs)
    OptionButtons.finish()
    session = { interfaceID = interfaceID, line = line, optionIDs = optionIDs, saved = {}, hooked = {}, set = {} }
    if optionIDs ~= nil then session.buttonIDs = namedButtonIDs(interfaceID) end
end

-- Puts everything back and forgets the options box, and on shutdown the chat area too.
function OptionButtons.finish(all)
    if session ~= nil then
        restoreAll()
        session = nil
    end
    if all then
        showingInterface, showingContinue = nil, false
        uncover()
    end
end

-- Whether a line is the open options box and the setting is on.
function OptionButtons.isOpen(line)
    return OptionButtons.enabled and session ~= nil and not session.continue and session.line == line
end

-- Whether an options box's buttons can still be moved, which stops once an option is picked so the game can move on.
function OptionButtons.isLive(line)
    return OptionButtons.isOpen(line) and not session.picked
end

function OptionButtons.optionsOpen()
    return session ~= nil and not session.continue
end

-- The interface and option text ids of an options box still waiting for a pick, or nil.
function OptionButtons.liveInterface(line)
    if not OptionButtons.isLive(line) then return nil end
    return session.interfaceID, session.optionIDs
end

-- Whether every moved component is still where it was put.
local function allInPlace(set)
    for control, goal in pairs(set) do
        if not Rects.same(control, goal) then return false end
    end
    return true
end

-- Whether the game has replaced any moved component with a new one, which it does when it rebuilds an open box.
local function anyReplaced(set)
    local handles = {}
    for control in pairs(set) do
        if dynamicOf(control) < 0 then
            local interfaceID = control.interfaceID
            local handle = handles[interfaceID] or ui.Interfaces:GetInterface(interfaceID)
            if handle == nil then return true end
            handles[interfaceID] = handle
            local now = handle:GetComponent(control.staticID)
            if now == nil or not Rects.same(now, control) then return true end
        end
    end
    return false
end

-- Whether the game rebuilt the open options box since its buttons were laid out.
function OptionButtons.rebuilt(line)
    if not OptionButtons.isOpen(line) or session.set == nil then return false end
    local ok, replaced = pcall(anyReplaced, session.set)
    return ok and replaced
end

-- Lays the game's buttons under the reader's option lines inside the chat area, returning true if they are in place.
-- It does nothing while everything is still where it was put, and redoes the work if the game rebuilt the box.
function OptionButtons.placeAll(rects, bounds)
    if session == nil or unmovable[session.interfaceID] or cover == nil then return false end
    if session.buttons == nil then discover() end
    if session.buttons == nil then return false end
    local host = cover.host
    -- The box may have moved to another chat area, so everything is put back and found again.
    if session.chain ~= nil and not sameComponent(session.chain[#session.chain], host) then
        restoreAll()
        if session.buttons == nil then discover() end
        if session.buttons == nil then return false end
    end
    if session.chain == nil then
        -- The layout is worked out from where everything is before anything moves.
        local any = nil
        for _, button in pairs(session.buttons) do any = button break end
        session.chain = findChain(any)
        if session.chain == nil or not sameComponent(session.chain[#session.chain], host) then
            session.chain, session.buttons = nil, nil
            markUnmovable(session.interfaceID, "its buttons aren't in its chat area")
            return false
        end
        session.original = {}
        for _, container in ipairs(session.chain) do session.original[container] = globalRect(container) end
    end
    local chain, original = session.chain, session.original

    -- Nothing needs doing while everything is where it was put. The game moves and rebuilds boxes only after a server
    -- tick, so that is only checked for then, and once after each placement.
    local nearTick = BoxState.nearTick()
    local sameRects = Rects.sameSet(rects, session.placedRects)
    if sameRects and session.placedBounds ~= nil and Rects.same(session.placedBounds, bounds) then
        if session.settled and not (nearTick or session.recheck) then return true end
        local ok, inPlace = pcall(allInPlace, session.set)
        session.settled = ok and inPlace
        if ok and inPlace then
            if not (nearTick or session.recheck) then return true end
            session.recheck = nearTick
            local okFresh, replaced = pcall(anyReplaced, session.set)
            if not (okFresh and replaced) then return true end
            -- The box was rebuilt, so the old components are let go and the new ones laid out.
            if Dev.log then
                Dev.log("option buttons: the game rebuilt dialogue box " .. tostring(session.interfaceID)
                    .. "; laying out its new components")
            end
            restoreAll()
            if session.continue then
                session = nil
                return false
            end
            return OptionButtons.placeAll(rects, bounds)
        end
    end

    if nearTick then session.recheck = true end
    session.settled = false
    -- The chat area fills the reader window, and each container inside keeps its offset and stretches to the far edges.
    local target = { [chain[#chain]] = { x = bounds.x, y = bounds.y, width = bounds.width, height = bounds.height } }
    for index = #chain - 1, 1, -1 do
        local container, parentContainer = chain[index], chain[index + 1]
        local was, parentWas, parent = original[container], original[parentContainer], target[parentContainer]
        local x = parent.x + (was.x - parentWas.x)
        local y = parent.y + (was.y - parentWas.y)
        target[container] = {
            x = x, y = y,
            width = math.max(1, parent.x + parent.width - x),
            height = math.max(1, parent.y + parent.height - y),
        }
    end

    local ok, err = pcall(function()
        -- Positions are relative to each parent's target, so they hold before the game lays the moved parts out.
        for index = #chain - 1, 1, -1 do
            local container, parent = chain[index], target[chain[index + 1]]
            local goal = target[container]
            remember(container)
            place(container, goal.x - parent.x, goal.y - parent.y, goal.width, goal.height)
            session.set[container] = Rects.copyOne(container)
        end
        session.placedBounds = Rects.copyOne(bounds)
        local holder = target[chain[1]]
        for index, button in pairs(session.buttons) do
            local rect = rects[index]
            if rect ~= nil then
                remember(button)
                place(button, rect.x - holder.x, rect.y - holder.y, rect.width, rect.height)
                session.set[button] = {
                    x = rect.x - holder.x, y = rect.y - holder.y, width = rect.width, height = rect.height,
                }
                hook(index, button)
            else
                -- A button whose line is scrolled out of view is shrunk to nothing so it can't catch a stray click.
                unhook(button)
                remember(button)
                place(button, 0, 0, 0, 0)
                session.set[button] = { x = 0, y = 0, width = 0, height = 0 }
            end
        end
    end)
    if not ok then
        if Dev.log then Dev.log("option buttons: could not place the buttons: " .. tostring(err)) end
        restoreAll()
        return false
    end
    if not sameRects then session.placedRects = Rects.copy(rects) end
    return true
end

-- Puts everything back while the options stay open in the game's box.
function OptionButtons.clear()
    if session ~= nil and next(session.saved) ~= nil then restoreAll() end
end

-- Puts everything back as soon as an option is picked and leaves the box to the game.
function OptionButtons.picked(line)
    if session == nil or session.line ~= line or session.picked then return end
    session.picked = true
    restoreAll()
end

-- The box to continue and what it says, counting a new box before its text can be read so a quick click isn't lost.
local function continueBox()
    if showingContinue then return showingInterface, showingKey end
    if earlyBox() and KNOWN_CONTINUE[BoxState.onScreen] ~= nil then return BoxState.onScreen, "unread" end
    return nil
end

-- Whether the game shows the continue button pressed.
function OptionButtons.continuePressed()
    local interfaceID = continueBox()
    local pressedID = interfaceID and KNOWN_PRESSED[interfaceID]
    local layer = pressedID and component(interfaceID, pressedID)
    return layer ~= nil and InterfaceText.childShown(layer)
end

local continueRects = {} -- reused for each placement of the continue button

-- Lays the continue box's button under the given panel, or puts it back, returning true if it is in place.
function OptionButtons.placeContinue(rect, bounds)
    local interfaceID, boxKey = continueBox()
    if not (OptionButtons.enabled and interfaceID ~= nil and KNOWN_CONTINUE[interfaceID] ~= nil and rect ~= nil
            and bounds ~= nil) then
        endContinue()
        return false
    end
    if session ~= nil and not session.continue then
        -- A continue box takes over only once the options box before it has been answered.
        if not (session.picked and interfaceID ~= session.interfaceID) then return false end
        session = nil
    end
    if session == nil or session.interfaceID ~= interfaceID or session.boxKey ~= boxKey then
        -- A new box may have new components, so its button is looked for again.
        endContinue()
        session = { interfaceID = interfaceID, continue = true, boxKey = boxKey, saved = {}, hooked = {}, set = {} }
    end
    if session.buttons == nil then
        local button = InterfaceText.shows(interfaceID, KNOWN_CONTINUE[interfaceID])
        if button == nil then return false end
        session.buttons = { [1] = button }
    end
    continueRects[1] = rect
    return OptionButtons.placeAll(continueRects, bounds)
end

-- The option number of a button laid under the reader, or nil.
function OptionButtons.indexOf(control)
    if session == nil or session.buttons == nil or session.continue then return nil end
    for index, button in pairs(session.buttons) do
        if session.hooked[button] and sameComponent(button, control) then return index end
    end
    return nil
end

return OptionButtons
