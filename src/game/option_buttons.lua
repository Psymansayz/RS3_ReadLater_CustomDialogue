-- Replaces the game's dialogue box by moving the game's own buttons under the lines of our window, so a click on an
-- option or continue line is really a click on the game's button. The plugin never sends anything to the game itself.
--
-- While a dialogue box shows, the chat area holding it is made invisible and given our window's place and size. The
-- containers inside it stretch to fill it, and each option's button is fitted to its line in our window, or the
-- continue button to whatever continues the dialogue. Everything is put back when the box closes, our window stops
-- showing it, or the setting is turned off.
--
-- A component only takes clicks inside its containers, so buttons can't go above the box's header. The game can lay
-- its boxes out again after a server tick, so moved components are checked then and placed again.
--
-- "Our window" is whichever window the dialogue is picked in: the reader, the separate Dialogue window or the
-- custom dialogue box. This module is only given its place and the places of its lines.

local Rects = require("src/game/rects")
local InterfaceText = require("src/game/interface_text")
local BoxState = require("src/game/box_state")
local DialogueBoxes = require("src/game/dialogue_boxes")
local Dev = require("src/dev")
local Settings = require("src/data/settings")

local OptionButtons = {}

local BOXES = DialogueBoxes.byInterface -- each dialogue box's parts, by interface id
-- Set by PassThrough to learn when the mouse enters, leaves, presses or releases a button laid under it.
OptionButtons.onHover = nil
OptionButtons.onPress = nil
-- Set by PassThrough so the scroll wheel over a button laid under it still scrolls our window.
OptionButtons.onWheel = nil

local MOUSE_HOOK = "read_later_option_hover"
local WHEEL_HOOK = "read_later_option_wheel"

-- How many seconds an options box's buttons are looked for before the box is left in its own place.
local FIND_SECONDS = 3

-- The box whose buttons are being laid under our window, with everything moved and how to put it back.
local session = nil

-- Moving components and putting them back

-- Components anchored to their parent's centre or far edge would shift as the parent is resized, so they are placed
-- by plain offsets from its top-left.
local function place(component, x, y, width, height)
    component:SetPos(x, y, 0, 0, 0, 0)
    component:SetSize(width, height, 0, 0)
end

-- The game can call two different components equal, so components are compared by their ids instead.
local function sameIds(a, b)
    return a.interfaceID == b.interfaceID and a.staticID == b.staticID and a.dynamicID == b.dynamicID
end

-- Finds each option's named button, as long as each option's label still reads it. The game fills options from the top.
local function namedButtons(interfaceID, options, textIDs, buttonIDs)
    local handle = ui.Interfaces:GetInterface(interfaceID)
    local buttons = {}
    for index, option in ipairs(options) do
        local text = handle:GetComponent(textIDs[index])
        local label = text and InterfaceText.labelEntry(text, textIDs[index])
        if label == nil or label.text ~= option then return nil end
        buttons[index] = handle:GetComponent(buttonIDs[index])
    end
    return buttons
end

-- The chat area laid under our window, with how to put it back.
local coveredArea = nil

-- The containers from a button out to its chat area, which is the first one sitting on a screen-sized parent. While
-- a chat area is laid under our window the chain always goes out to it, because inner containers lag a frame behind.
local function walkChain(button, screen, top)
    local chain, screenLevel = {}, nil
    local component = button.parent
    while component ~= nil do
        chain[#chain + 1] = component
        if top ~= nil and sameIds(component, top) then
            screenLevel = #chain
            break
        end
        local parent = component.parent
        if screenLevel == nil and (parent == nil or Rects.isScreenSized(parent, screen)) then
            screenLevel = #chain
            if top == nil then break end
        end
        component = parent
    end
    for index = #chain, screenLevel + 1, -1 do chain[index] = nil end
    -- If the chat area has no laid-out parent, the box isn't really laid out, so give up on moving it.
    local parent = chain[screenLevel].parent
    if parent == nil or parent.xyGlobal == nil then return nil end
    return chain
end

local function findChain(button)
    local screen = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
    -- If the game's components can't be walked, take the box as having no chat area.
    local ok, chain = pcall(walkChain, button, screen, coveredArea and coveredArea.chatArea)
    return ok and chain or nil
end

local function snapshotOf(component)
    return {
        position = ui.Pos.new(component.position),
        size = ui.Size.new(component.size),
        alpha = component.alpha,
        interfaceID = component.interfaceID,
    }
end

-- Puts a changed component back while its box is still loaded.
local function putBack(component, snapshot)
    -- If the game refuses the change, leave the component as it is.
    pcall(function()
        if ui.Interfaces:GetInterface(snapshot.interfaceID) == nil then return end
        component.position = snapshot.position
        component.size = snapshot.size
        component.alpha = snapshot.alpha
    end)
end

-- Passes the scroll wheel to whichever handler the reader has set now.
local function onWheel(...)
    if OptionButtons.onWheel then return OptionButtons.onWheel(...) end
    return true
end

-- Hooks a button laid under our window so our window learns about the mouse over it and its wheel scrolls our window.
local function hook(index, button)
    if session.hooked[button] then return end
    session.hooked[button] = index
    local target = session.continue and "continue" or index
    -- If the game won't hook the button, the reader just doesn't follow the mouse over it.
    pcall(function()
        button:Subscribe(ui.Hook.ONSCROLLWHEEL, WHEEL_HOOK, onWheel)
        button:Subscribe(ui.Hook.ONMOUSEOVER, MOUSE_HOOK, function()
            OptionButtons.onHover(target, true)
            return true
        end)
        button:Subscribe(ui.Hook.ONMOUSELEAVE, MOUSE_HOOK, function()
            OptionButtons.onPress(target, false)
            OptionButtons.onHover(target, false)
            return true
        end)
        button:Subscribe(ui.Hook.ONCLICK, MOUSE_HOOK, function() OptionButtons.onPress(target, true) return true end)
        button:Subscribe(ui.Hook.ONRELEASE, MOUSE_HOOK, function()
            OptionButtons.onPress(target, false)
            return true
        end)
    end)
end

local function unhook(button)
    local index = session.hooked[button]
    if index == nil then return end
    session.hooked[button] = nil
    -- If the game won't unhook the button, carry on without it.
    pcall(function()
        button:Unsubscribe(ui.Hook.ONSCROLLWHEEL, WHEEL_HOOK)
        for _, kind in ipairs({ ui.Hook.ONMOUSEOVER, ui.Hook.ONMOUSELEAVE, ui.Hook.ONCLICK, ui.Hook.ONRELEASE }) do
            button:Unsubscribe(kind, MOUSE_HOOK)
        end
    end)
    -- An option stays shown pressed after its pick, but the continue button is let go for the next box.
    if session.continue then OptionButtons.onPress("continue", false) end
    OptionButtons.onHover(session.continue and "continue" or index, false)
end

-- Puts back everything moved inside the chat area.
local function restoreAll()
    if session == nil then return end
    for button in pairs(session.hooked) do unhook(button) end
    for component, snapshot in pairs(session.saved) do
        session.saved[component] = nil
        putBack(component, snapshot)
    end
    session.chain, session.original, session.placedBounds, session.placedRects = nil, nil, nil, nil
    session.goals = {}
    -- An options box's buttons can be found again, but a continue box's button is kept.
    if not session.continue then session.buttons = nil end
end

-- Ends a continue box's session so the next box's button is looked for afresh.
local function endContinue()
    if session ~= nil and session.continue then OptionButtons.finish() end
end

-- The chat area

-- The chat area holding an interface.
local function chatAreaOf(interfaceID)
    for _, staticID in ipairs(InterfaceText.partsOf(interfaceID)) do
        local component = ui.Interfaces:GetComponent(interfaceID, staticID)
        if component ~= nil then
            local chain = findChain(component)
            if chain ~= nil then return chain[#chain] end
        end
    end
    return nil
end

-- Boxes that can't be laid under our window, each with the read it was found so at (BoxState.readVersion). A box
-- is left alone until capture reads a new box or line, which gives it one more try.
local unmovable = {}
local loggedUnmovable = nil -- the last box logged as unmovable, so a box read every frame is logged once

local function markUnmovable(interfaceID, reason)
    unmovable[interfaceID] = BoxState.readVersion
    if Dev.log and loggedUnmovable ~= interfaceID then
        loggedUnmovable = interfaceID
        Dev.log("option buttons: dialogue interface " .. tostring(interfaceID) .. " stays in its place: " .. reason)
    end
end

-- Head models drawn in two places make each other flicker, so the box under our window has its heads hidden.
local hiddenHeads = {}

local function showHeads()
    for key, component in pairs(hiddenHeads) do
        -- If the game won't show a head again, forget it anyway.
        pcall(function() component.hidden = false end)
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
    if coveredArea == nil then return end
    restoreAll()
    putBack(coveredArea.chatArea, coveredArea.saved)
    if Dev.log then Dev.log("option buttons: dialogue box back in its own place") end
    coveredArea = nil
end

local function chatAreaInPlace(chatArea, laid)
    return Rects.same(chatArea, laid)
        and ((Dev.optionButtons ~= nil and Dev.optionButtons.showMoved) or chatArea.alpha == 0)
end

local function layChatArea(chatArea, bounds)
    local parent = chatArea.parent.xyGlobal
    place(chatArea, bounds.x - parent.x, bounds.y - parent.y, bounds.width, bounds.height)
    -- Debug builds can leave the moved chat area visible, to see where the game draws it.
    if not (Dev.optionButtons ~= nil and Dev.optionButtons.showMoved) then chatArea.alpha = 0 end
    coveredArea.laid = { bounds = Rects.copyOne(bounds), x = chatArea.x, y = chatArea.y, width = bounds.width,
        height = bounds.height }
end

-- Lays the chat area of the box on screen invisibly under our window, at the window's place and size.
function OptionButtons.cover(bounds)
    -- A box on screen that is unread yet still new enough is laid under our window early.
    local interfaceID = BoxState.readInterface or (BoxState.newlyUp() and BoxState.onScreen) or nil
    if not (Settings.replacing() and interfaceID ~= nil and bounds ~= nil) then
        uncover()
        return
    end
    if coveredArea == nil or coveredArea.interfaceID ~= interfaceID then
        -- The new box's chat area is found first, so one that can't be moved never leaves the reader uncovered.
        local chatArea = nil
        if unmovable[interfaceID] ~= BoxState.readVersion then
            chatArea = chatAreaOf(interfaceID)
            if chatArea == nil then markUnmovable(interfaceID, "no chat area found") end
        end
        -- If the new box can't be laid out, keep the last chat area covered, or leave the box alone.
        if chatArea == nil then
            if coveredArea == nil then return end
            interfaceID = coveredArea.interfaceID
        elseif coveredArea ~= nil and sameIds(chatArea, coveredArea.chatArea) then
            showHeads()
            coveredArea.interfaceID = interfaceID -- the same chat area stays where it is
            coveredArea.settled = false
        else
            uncover()
            coveredArea = { interfaceID = interfaceID, chatArea = chatArea, saved = snapshotOf(chatArea) }
        end
    end
    -- Hides the box's chat heads every frame, because the game sometimes shows them again.
    for _, staticID in ipairs(BOXES[interfaceID].headIDs) do
        local component = ui.Interfaces:GetComponent(interfaceID, staticID)
        if component ~= nil and component.hidden == false then
            component.hidden = true
            hiddenHeads[interfaceID << 16 | staticID] = component
        end
    end
    local chatArea, laid = coveredArea.chatArea, coveredArea.laid
    -- The game only changes its box after a server tick, so while our window stays put the chat area is checked
    -- only then.
    if laid ~= nil and Rects.same(laid.bounds, bounds) then
        if coveredArea.settled and not BoxState.nearTick() then return end
        -- If the chat area can't be read, lay it out again.
        local okNow, inPlace = pcall(chatAreaInPlace, chatArea, laid)
        coveredArea.settled = okNow and inPlace
        if coveredArea.settled then return end
    end
    coveredArea.settled = false
    local ok, err = pcall(layChatArea, chatArea, bounds)
    -- If the game won't move or hide the chat area, put it back and leave this box in its place.
    if not ok then
        uncover()
        markUnmovable(interfaceID, "could not lay it under our window: " .. tostring(err))
    end
end

-- Whether a dialogue box is laid under our window now.
function OptionButtons.covering()
    return coveredArea ~= nil
end

-- Options boxes

-- Starts a session for an options box that capture has just read. Its buttons are found by its option labels, so
-- without the labels' ids the buttons' aren't used.
function OptionButtons.begin(interfaceID, line)
    OptionButtons.finish()
    local spec = BOXES[interfaceID]
    session = { interfaceID = interfaceID, line = line, optionIDs = spec.optionIDs,
        buttonIDs = spec.optionIDs and spec.buttonIDs, saved = {}, hooked = {}, goals = {} }
end

-- Puts everything back and forgets the session's box, and on shutdown the chat area too.
function OptionButtons.finish(shuttingDown)
    restoreAll()
    session = nil
    if shuttingDown then uncover() end
end

-- Whether a line is the open options box and the setting is on.
function OptionButtons.isOpenAndEnabled(line)
    return Settings.replacing() and session ~= nil and not session.continue and session.line == line
end

-- Whether an options box's buttons can still be moved, which stops once an option is picked so the game can move on.
function OptionButtons.isPickable(line)
    return OptionButtons.isOpenAndEnabled(line) and not session.picked
end

function OptionButtons.optionsOpen()
    return session ~= nil and not session.continue
end

-- The interface and option text ids of an options box still waiting for a pick.
function OptionButtons.pickableInterface(line)
    if OptionButtons.isPickable(line) then return session.interfaceID, session.optionIDs end
end

-- Whether every moved component is still where it was put.
local function allInPlace(goals)
    for component, goal in pairs(goals) do
        if not Rects.same(component, goal) then return false end
    end
    return true
end

-- Whether the game has replaced any moved component with a new one, which it does when it rebuilds an open box.
local function anyReplaced(goals)
    local handles = {}
    for component in pairs(goals) do
        if component.dynamicID < 0 then
            local interfaceID = component.interfaceID
            local handle = handles[interfaceID] or ui.Interfaces:GetInterface(interfaceID)
            -- If the box's interface or a part is gone, count the box as rebuilt.
            if handle == nil then return true end
            handles[interfaceID] = handle
            local now = handle:GetComponent(component.staticID)
            if now == nil or not Rects.same(now, component) then return true end
        end
    end
    return false
end

-- Whether the game rebuilt the open options box since its buttons were laid out.
function OptionButtons.rebuilt()
    -- If the components can't be read, take the box as not rebuilt.
    local ok, replaced = pcall(anyReplaced, session.goals)
    return ok and replaced
end

-- Lays the session's buttons under the given areas inside the chat area, returning true if they are in place.
-- It does nothing while everything is still where it was put, and redoes the work if the game rebuilt the box.
function OptionButtons.placeAll(rects, bounds)
    if session == nil or unmovable[session.interfaceID] == BoxState.readVersion or coveredArea == nil then
        return false
    end
    if session.buttons == nil and not session.continue then
        if session.buttonIDs ~= nil then
            local found, buttons = pcall(namedButtons, session.interfaceID, session.line.options, session.optionIDs,
                session.buttonIDs)
            if found then session.buttons = buttons end
        end
        -- If the buttons aren't found within FIND_SECONDS, or the game names none, give the box back to the game.
        if session.buttons == nil then
            session.searchSince = session.searchSince or BoxState.seconds
            if session.buttonIDs == nil or BoxState.seconds - session.searchSince > FIND_SECONDS then
                markUnmovable(session.interfaceID, "its option buttons can't be found")
                uncover()
            end
            return false
        end
    end
    -- Measures the containers from the buttons out to the chat area, once, before anything moves.
    local chatArea = coveredArea.chatArea
    if session.chain == nil then
        session.chain = findChain(session.buttons[1])
        -- If the buttons aren't inside the chat area found for the box, give the box back to the game.
        if session.chain == nil or not sameIds(session.chain[#session.chain], chatArea) then
            session.chain, session.buttons = nil, nil
            markUnmovable(session.interfaceID, "its buttons aren't in its chat area")
            uncover()
            return false
        end
        session.original = {}
        for _, container in ipairs(session.chain) do
            local position = container.xyGlobal
            session.original[container] = { x = position.x, y = position.y, width = container.width,
                height = container.height }
        end
    end
    local chain, original = session.chain, session.original

    -- Nothing needs doing while everything is where it was put, unless the game rebuilt the box. The game moves and
    -- rebuilds boxes only after a server tick, so that is checked only near one, and once more just after it.
    local nearTick = BoxState.nearTick()
    local sameRects = Rects.sameSet(rects, session.placedRects)
    if sameRects and session.placedBounds ~= nil and Rects.same(session.placedBounds, bounds) then
        if session.settled and not (nearTick or session.recheck) then return true end
        -- If the components can't be read, place them again.
        local ok, inPlace = pcall(allInPlace, session.goals)
        session.settled = ok and inPlace
        if session.settled then
            if not (nearTick or session.recheck) then return true end
            session.recheck = nearTick
            if not OptionButtons.rebuilt() then return true end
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
    -- The chat area fills our window, and each container inside keeps its offset and stretches to the far edges.
    local targetRects = { [chain[#chain]] = Rects.copyOne(bounds) }

    -- Places the containers at their targets, then each button under its line in the reader.
    local ok, err = pcall(function()
        -- Positions are relative to each parent's target, so they hold before the game lays the moved parts out.
        for index = #chain - 1, 1, -1 do
            local container, parentContainer = chain[index], chain[index + 1]
            local was, parentWas, parent = original[container], original[parentContainer], targetRects[parentContainer]
            local x = parent.x + (was.x - parentWas.x)
            local y = parent.y + (was.y - parentWas.y)
            local goal = { x = x, y = y, width = math.max(1, parent.x + parent.width - x),
                height = math.max(1, parent.y + parent.height - y) }
            targetRects[container] = goal
            if session.saved[container] == nil then session.saved[container] = snapshotOf(container) end
            place(container, x - parent.x, y - parent.y, goal.width, goal.height)
            session.goals[container] = Rects.copyOne(container)
        end
        session.placedBounds = Rects.copyOne(bounds)
        local buttonParentRect = targetRects[chain[1]]
        for index, button in pairs(session.buttons) do
            -- A button whose line is scrolled out of view is shrunk to nothing so it can't catch a stray click.
            local rect = rects[index]
            local goal = rect and { x = rect.x - buttonParentRect.x, y = rect.y - buttonParentRect.y,
                width = rect.width, height = rect.height } or { x = 0, y = 0, width = 0, height = 0 }
            if session.saved[button] == nil then session.saved[button] = snapshotOf(button) end
            place(button, goal.x, goal.y, goal.width, goal.height)
            session.goals[button] = goal
            if rect then hook(index, button) else unhook(button) end
        end
    end)
    -- If the game won't move a container or button, put everything back to try again next frame.
    if not ok then
        if Dev.log then Dev.log("option buttons: could not place the buttons: " .. tostring(err)) end
        restoreAll()
        return false
    end
    if not sameRects then session.placedRects = Rects.copySet(rects) end
    return true
end

-- Puts everything back while the options stay open in the game's box.
function OptionButtons.clear()
    if session ~= nil and next(session.saved) ~= nil then restoreAll() end
end

-- Puts everything back as soon as an option is picked and leaves the box to the game.
function OptionButtons.optionPicked(line)
    if session == nil or session.line ~= line or session.picked then return end
    session.picked = true
    restoreAll()
end

-- Boxes to continue

-- The box to continue and what it says, counting a new box before its text can be read so a quick click isn't lost.
local function continueBox()
    if BoxState.readContinue then return BoxState.readInterface, BoxState.readSignature end
    if BoxState.readInterface == nil and BoxState.onScreen ~= nil and BoxState.newlyUp()
        and BOXES[BoxState.onScreen].continueClickID ~= nil then
        return BoxState.onScreen, "unread"
    end
    return nil
end

-- Whether the game shows the continue button pressed.
function OptionButtons.continuePressed()
    local interfaceID = continueBox()
    local pressedID = interfaceID and BOXES[interfaceID].continuePressedID
    local layer = pressedID and ui.Interfaces:GetComponent(interfaceID, pressedID)
    return layer ~= nil and InterfaceText.childShown(layer)
end

local continueRects = {} -- reused for each placement of the continue button

-- Lays the continue box's button under the given area, or puts it back, returning true if it is in place.
function OptionButtons.placeContinue(rect, bounds)
    local interfaceID, signature = continueBox()
    if not (Settings.replacing() and interfaceID ~= nil and BOXES[interfaceID].continueClickID ~= nil and rect ~= nil
            and bounds ~= nil) then
        endContinue()
        return false
    end
    if session ~= nil and not session.continue then
        -- A continue box takes over only once the options box before it has been answered.
        if not (session.picked and interfaceID ~= session.interfaceID) then return false end
        session = nil
    end
    if session == nil or session.interfaceID ~= interfaceID or session.signature ~= signature then
        -- A new box may have new components, so its button is looked for again.
        endContinue()
        session = { interfaceID = interfaceID, continue = true, signature = signature, saved = {}, hooked = {},
            goals = {} }
    end
    if session.buttons == nil then
        local button = InterfaceText.shownComponent(interfaceID, BOXES[interfaceID].continueClickID)
        -- If the button isn't shown yet, try again next frame.
        if button == nil then return false end
        session.buttons = { [1] = button }
    end
    continueRects[1] = rect
    return OptionButtons.placeAll(continueRects, bounds)
end

return OptionButtons
