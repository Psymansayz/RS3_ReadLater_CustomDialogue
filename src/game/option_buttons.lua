-- Replacing the game's box: the game's own dialogue buttons moved under the reader's lines, so a
-- click on an option or continue line is a click on the game's button. The plugin sends nothing to the
-- game itself.
--
-- While a dialogue box shows, the chat area holding it takes the reader window's place and size,
-- invisible (alpha 0) under it (OptionButtons.cover). Every container inside it down to the buttons
-- keeps its offset from its parent and stretches to its parent's far edges; each option's button is
-- fitted to its line (OptionButtons.placeAll). A continue box's button is laid under what continues it instead
-- (OptionButtons.placeContinue, given that place by src/ui/pass_through.lua). Everything is put back when the box
-- closes, the reader stops showing it, or the setting is turned off.
--
-- Limitations: a component only shows and takes clicks inside its containers, so buttons can't go
-- above or left of the box's header (under the reader's title bar). The game lays boxes out again
-- whenever it likes; moved components are checked every frame and placed again.

local Rects = require("src/game/rects")
local TextClean = require("src/data/text_clean")
local InterfaceText = require("src/game/interface_text")
local BoxState = require("src/game/box_state")
local Dev = require("src/dev")

local OptionButtons = {}

OptionButtons.enabled = false
-- Set by the reader: function(target, over) as the mouse enters (true) or leaves a laid-out button, and
-- function(target, pressed) as it's pressed (true) or let go. target is the option's index, or "continue" for the
-- continue button.
OptionButtons.onHover = nil
OptionButtons.onPress = nil
-- Set by the reader: its Dialogue tab's scroll wheel handler, so the wheel over a laid-out button
-- scrolls the reader (the button, not the reader, is under the mouse there).
OptionButtons.onWheel = nil

local HOVER_HOOK = "read_later_option_hover"
local WHEEL_HOOK = "read_later_option_wheel"

local MAX_BUTTON_HEIGHT = 48
-- ui.ComponentType.LABEL, read when first needed (test_logic loads this module before it sets up ui).
local LABEL = nil

-- { interfaceID, line (an options box's), optionIDs (its option texts' static ids, or nil), continue, boxKey (a
--   continue box's: what it says, as continueBox gives it), buttons = { option index -> control } or nil (a
--   continue box's until its button shows),
--   saved = { control -> snapshot }, chain = containers from the buttons' out to host (the chat area's
--   outermost), placedRects = { option index -> rect } last applied, placedBounds (the window's, last applied),
--   set = { container or button -> the place and size set on it }, hooked = { button -> option index }
--   for the buttons laid under a line }
local session = nil

-- Whether the moved chat area is left visible (debug builds, to see where the game draws it).
local function showMoved()
    return Dev.optionButtons ~= nil and Dev.optionButtons.showMoved == true
end

-- A box's part (nil if it's missing, or the box isn't loaded: seen in game), and the parts it has (looked up once
-- per opening: InterfaceText.partsOf).
local component, partsOf = InterfaceText.get, InterfaceText.partsOf

-- Rectangles in absolute interface units.
local function globalRect(control)
    local position = control.xyGlobal
    return { x = position.x, y = position.y, width = control.width, height = control.height }
end

-- Workaround: a component the game anchored to its parent's centre or far edge would shift as the
-- (resized) parent changes; so placement uses plain offsets from the parent's top-left (SetPos/SetSize
-- with explicit zero anchors). The saved state keeps the original anchors for the restore.
local function place(control, x, y, width, height)
    control:SetPos(x, y, 0, 0, 0, 0)
    if width ~= nil then control:SetSize(width, height, 0, 0) end
end

-- Workaround: the game's == on components can't be trusted (in game it called two different components equal),
-- so components are compared by their ids. Read unguarded: callers guard the game's components.
-- (a static component's dynamic id can read -1 or nil: both mean none)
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

-- Whether `control` sits somewhere inside `container`. Both fetched in the caller's scan (no pcall here).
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

-- The scan behind discover (one pcall round all of it): options -> { option index -> button }, with a
-- button for every option, or nil.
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
                -- (each candidate's rank worked out once)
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

-- Matches each option to the game's button whose rows hold the middle of the option's label.
-- Workaround: under each option of CHOICE_V2 sit five same-sized components (8-12, 13-17, ...): the
-- button and its artwork, all reporting clickthrough, and a dialogue option's "Continue" is a
-- pause-button action, not a named op. So neither flag finds it: the button is the one holding the
-- others (or else the lowest id), preferring ones with named ops where an interface has them.
-- Workaround: the box is laid out again after its text arrives, so a match made too early can be
-- incomplete: only a match with a button for every option counts (else it's tried again the next time it's placed).
local function discover()
    if session.continue then return end -- (its one button is placeContinue's to find)
    local ok, buttons = pcall(matchButtons, session.interfaceID, session.line.options)
    if ok and buttons ~= nil then session.buttons = buttons end
end

-- The dialogue's chat area while it is laid under the reader (see OptionButtons.cover):
-- { interfaceID, host, saved = snapshot, set = what was applied } or { interfaceID, failed = true }.
local cover = nil

-- The containers to lay over the reader, from the button's own out to the chat area's outermost:
-- the first whose parent covers (nearly) the whole screen, so it can go anywhere uncut.
-- Workaround: a container inside the chat area is placed from its parent's position, which lags a frame
-- behind the chat area's move (the box showed outside the reader for that frame); so while the chat area
-- is laid under the reader, the chain always goes out to it.
-- One walk out from the button (findChain's, guarded there). top: the chat area under the reader, or nil.
-- Stops at top if the button is inside it, else keeps the chain up to the first container on a (nearly)
-- screen-sized parent.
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
            if top == nil then break end -- (else on, to see whether top holds the button)
        end
        control = parent
    end
    if screenLevel == nil then return nil end
    for index = #chain, screenLevel + 1, -1 do chain[index] = nil end
    -- Workaround: a box that isn't really laid out (0x0, its chat area outside the interface tree)
    -- can't be moved: an outermost container with no parent is no chat area.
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

-- Puts a changed component back, while its box is still loaded. (A component the game has replaced since, the box
-- rebuilt while open, gets the old place back on the old component, which no longer shows: harmless.)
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

-- The reader's wheel handler as it is when the wheel turns (it changes with the window shown).
local function onWheel(...)
    if OptionButtons.onWheel then return OptionButtons.onWheel(...) end
    return true
end

-- Hover hooks on a laid-out option button tell the reader which option the mouse is over; the
-- wheel over any laid-out button scrolls the reader.
local function hook(index, button)
    if session.hooked[button] then return end
    session.hooked[button] = index
    -- The mouse over it and pressing it told (Native + lights its own button up to match).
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
    -- The mouse taken off it. An option's button isn't let go: picking it unhooks it straight away, and the press
    -- is kept showing until the box changes, as the game's does. The continue button is: it's unhooked as the next
    -- box comes, and Native + keeps showing its own continue button for that one (a press held till then would show
    -- on it).
    if session.continue and OptionButtons.onPress then OptionButtons.onPress("continue", false) end
    if OptionButtons.onHover then OptionButtons.onHover(session.continue and "continue" or index, false) end
end

-- Everything back (the chat area itself is the cover's: put back after, by uncover).
local function restoreAll()
    if session == nil then return end
    for button in pairs(session.hooked) do unhook(button) end
    for control in pairs(session.saved) do restore(control) end
    session.chain, session.original, session.placedBounds, session.placedRects = nil, nil, nil, nil
    session.set = {}
    -- An options box's buttons are found again; a continue box's one button can't be (it has no options).
    if not session.continue then session.buttons = nil end
end

-- A continue box's session ended: its button put back, and looked for afresh for the next box. (A box opened again
-- has new components, even with the same text, the same NPC greeting again, so the old button is no longer the one
-- on screen.)
local function endContinue()
    if session ~= nil and session.continue then OptionButtons.finish() end
end

-- The dialogue box shown now, as capture last saw it: its interface id, or nil for none; whether
-- it is one to continue (not an options box); and what it says (a new one has new buttons).
local showingInterface = nil
local showingContinue = false
local showingKey = nil

-- The chat area holding an interface's components: the outermost container of the first one found.
-- A host with no parent (an interface's own top) can't be placed.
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

-- Workaround: boxes whose chat area can't be found (a box the game opens without showing): left alone,
-- and the box already under the reader stays there, until capture reads one of them as a real box.
local unmovable = {} -- interfaceID -> true

-- Each dialogue box's chat head parts (their static ids), told by capture as it loads (OptionButtons.setHeadParts).
local headParts = {}
local NONE = {}
function OptionButtons.setHeadParts(interfaceID, statics)
    headParts[interfaceID] = statics
end

-- Workaround: head models drawn in two places in the interface tree make each other flicker, so the box
-- under the reader has its own head models hidden; the chat head panels show the heads instead.
-- { [interfaceID << 16 | staticID] = control } for each one hidden here.
local hiddenHeads = {}

-- Every frame while a box is under the reader: its shown head models hidden (again: seen in game, the game
-- sometimes shows a hidden head again). One the game hid itself is left alone.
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

-- The chat area back where the game had it (the options box's own changes first).
local function uncover()
    endContinue()
    showHeads()
    if cover == nil then return end
    if cover.host ~= nil then
        restoreAll()
        putBack(cover.host, cover.saved)
        if Dev.log then Dev.log("option buttons: dialogue box back in its own place") end
    end
    cover = nil
end

-- Continue boxes' buttons: each box's CLICK_CONTINUE part, the plain layer that takes the click, told by capture as
-- it loads (OptionButtons.setContinuePart). (interface id -> the button's static id)
-- Workaround: the speech boxes' button has no text or op names a plugin can read, so nothing else finds it. A box
-- without one (the overlays drawn over a full-screen scene) isn't clicked to continue.
-- pressedID: the static id of the box's CLICK_CONTINUE_BUTTON_HIT layer, or nil (KNOWN_PRESSED). Seen in game
-- (CHAT_V2_LEFT): it holds the pressed button's sprite (RS3_BTN_GAME_DIALOGUE_CONTINUE_2), hidden until the button
-- is pressed, as an option's HIT layer does.
local KNOWN_CONTINUE, KNOWN_PRESSED = {}, {}
function OptionButtons.setContinuePart(interfaceID, staticID, pressedID)
    KNOWN_CONTINUE[interfaceID], KNOWN_PRESSED[interfaceID] = staticID, pressedID
end

-- Workaround: some boxes show their frame a moment before their text, and change without text for a
-- moment, so the box on screen (BoxState.onScreen) is laid under the reader at once, before capture has read it.
-- Only for EARLY_FRAMES frames: a box that stays up without readable text is left alone.
-- unreadFrames: the reads in a row that found the box on screen (unreadScreen) unreadable, counted from 0 again when
-- that box changes or capture reads it.
local EARLY_FRAMES = 300
local unreadScreen, unreadFrames = nil, 0

-- Whether the box on screen is one capture hasn't read yet, and still young enough to lay under the reader.
local function earlyBox()
    return showingInterface == nil and BoxState.onScreen ~= nil and unreadFrames <= EARLY_FRAMES
end

-- Called by capture every read (every frame while a box is on screen, and once after it goes): the dialogue box
-- shown (its interface id), or nil when none is; continue: it is continued (speech or a message, not options); key:
-- what it says.
function OptionButtons.showing(interfaceID, continue, key)
    local wasContinue = showingContinue
    showingInterface, showingContinue, showingKey = interfaceID, interfaceID ~= nil and continue, key
    if showingContinue ~= wasContinue and OptionButtons.onContinueChanged then OptionButtons.onContinueChanged() end
    local onScreen = BoxState.onScreen
    if onScreen ~= unreadScreen then unreadScreen, unreadFrames = onScreen, 0 end
    if interfaceID ~= nil then
        -- Read: the while a box may stay covered unread counts again from now (a box read for long, then
        -- briefly unread as it changes, stays covered).
        unreadFrames = 0
        unmovable[interfaceID] = nil -- a real box: tried again
    elseif onScreen ~= nil then
        unreadFrames = unreadFrames + 1
    else
        endContinue() -- no box: the next one's button is looked for afresh
    end
    if Dev.optionButtons and showingContinue then
        Dev.optionButtons.continueState(interfaceID, KNOWN_PRESSED[interfaceID], OptionButtons.continuePressed())
    end
end

-- Whether the box on screen is one to continue (not options, not none). OptionButtons.onContinueChanged,
-- if set, is called when that changes.
OptionButtons.onContinueChanged = nil
function OptionButtons.continueShowing()
    return showingContinue
end

-- Called by the reader every frame with its window's place and size (absolute interface units), or
-- nil while it isn't shown: while the setting is on and a dialogue box shows, the chat area holding
-- it takes exactly that place and size, invisible under the reader (it still takes clicks there, as
-- the option buttons need). Laid there again if the game moves it back.
function OptionButtons.cover(bounds)
    -- The box capture read, or one just come on screen whose text capture hasn't read yet.
    local interfaceID = showingInterface
    if earlyBox() then interfaceID = BoxState.onScreen end
    if not (OptionButtons.enabled and interfaceID ~= nil and bounds ~= nil) then
        uncover()
        return
    end
    local found = nil -- the new box's chat area, when looked for below
    if cover ~= nil and cover.interfaceID ~= interfaceID then
        -- Another box: its chat area found before the one under the reader is let go, so a box that
        -- can't be moved never leaves the screen uncovered.
        if not unmovable[interfaceID] then
            found = hostOf(interfaceID)
            if found == nil then
                unmovable[interfaceID] = true
                if Dev.log then
                    Dev.log("option buttons: no chat area found for dialogue interface " .. tostring(interfaceID)
                        .. "; the box under the reader stays")
                end
            end
        end
        if found == nil then
            interfaceID = cover.interfaceID
        elseif sameComponent(found, cover.host) then
            showHeads() -- (the old box's)
            cover.interfaceID = interfaceID -- the same chat area: it stays where it is
        else
            uncover()
        end
    end
    if cover == nil then
        if unmovable[interfaceID] then return end
        local host = found or hostOf(interfaceID)
        if host == nil then
            if Dev.log then
                Dev.log("option buttons: no chat area found for dialogue interface " .. tostring(interfaceID))
            end
            unmovable[interfaceID] = true -- not looked for again until capture reads it
            return
        end
        local ok, saved = pcall(snapshotOf, host)
        if not ok then
            cover = { interfaceID = interfaceID, failed = true }
            return
        end
        cover = { interfaceID = interfaceID, host = host, saved = saved }
    end
    if cover.failed then return end
    hideHeads(interfaceID)
    -- set: the reader's bounds the box was last laid at, and the offset that gave the box.
    local host, set = cover.host, cover.set
    local sameBounds = set ~= nil and Rects.same(set.bounds, bounds)
    local okNow, inPlace = pcall(function()
        return sameBounds and Rects.same(host, set) and (showMoved() or host.alpha == 0)
    end)
    if okNow and inPlace then return end -- (otherwise the reader moved, or the game laid the box out again)
    local ok, err = pcall(function()
        local parent = host.parent.xyGlobal
        place(host, bounds.x - parent.x, bounds.y - parent.y, bounds.width, bounds.height)
        if not showMoved() then host.alpha = 0 end
        cover.set = { bounds = Rects.copyOne(bounds), x = host.x, y = host.y, width = bounds.width,
            height = bounds.height }
    end)
    if not ok then
        if Dev.log then
            Dev.log("option buttons: could not lay the dialogue box under the reader: " .. tostring(err))
        end
        showHeads()
        putBack(host, cover.saved)
        cover = { interfaceID = interfaceID, failed = true }
    end
end

-- Whether a dialogue box is laid under the reader now.
function OptionButtons.covering()
    return cover ~= nil and cover.host ~= nil
end

-- Called by capture when an options box with `line` opens on interfaceID (optionIDs: its option texts' static ids,
-- top first, or nil).
function OptionButtons.begin(interfaceID, line, optionIDs)
    OptionButtons.finish()
    session = { interfaceID = interfaceID, line = line, optionIDs = optionIDs, saved = {}, hooked = {}, set = {} }
end

-- Puts everything back and forgets the options box. all: the dialogue box under the reader too
-- (on shutdown).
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

-- Whether `line` is the open options box and the setting is on.
function OptionButtons.isOpen(line)
    return OptionButtons.enabled and session ~= nil and not session.continue and session.line == line
end

-- Whether its buttons can be moved now: not once an option is picked. From then on the box is the
-- game's, which must be free to close it and carry on with the dialogue.
function OptionButtons.isLive(line)
    return OptionButtons.isOpen(line) and not session.picked
end

-- Whether an options box is open (OptionButtons.begin, until finish).
function OptionButtons.optionsOpen()
    return session ~= nil and not session.continue
end

-- The game's options box line's options are picked from (live: open, not yet picked), or nil; and its option texts'
-- static ids (or nil), as QuestHelper.highlights takes them.
function OptionButtons.liveInterface(line)
    if not OptionButtons.isLive(line) then return nil end
    return session.interfaceID, session.optionIDs
end

-- Whether each control is still where it was put: set = { control -> { x, y, width, height } }.
local function allInPlace(set)
    for control, goal in pairs(set) do
        if not Rects.same(control, goal) then return false end
    end
    return true
end

-- Whether the game has replaced one of the laid-out components with a new one: a fresh read of the same part
-- disagrees with the one held. Seen in game: talking to the NPC again while its options box is up rebuilds the
-- box, still open, with new components in the game's own layout, while the old ones keep reading where they were
-- put. (Static parts only: they're read again by their ids, through each interface looked up once.)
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

-- Whether the game rebuilt the open options box since its buttons were laid out (anyReplaced): its labels then
-- show the new box's options in the game's own layout, not the old ones moved about by the reader.
function OptionButtons.rebuilt(line)
    if not OptionButtons.isOpen(line) or session.set == nil then return false end
    local ok, replaced = pcall(anyReplaced, session.set) -- (the game's components are the boundary)
    return ok and replaced
end

-- Lays the game's buttons under the reader's option lines: rects = { option index -> rect } in
-- absolute interface units, at least one; bounds = the reader window, whose place and size the chat
-- area takes (laid there by OptionButtons.cover, first). Returns true if they are in place.
function OptionButtons.placeAll(rects, bounds)
    if session == nil or session.unplaceable or not OptionButtons.covering() then return false end
    if session.buttons == nil then discover() end
    if session.buttons == nil then return false end -- the box isn't laid out yet
    local host = cover.host
    -- The box laid under the reader in another chat area since (the cover follows the box on screen): everything
    -- put back, and the chain found again out to the new one.
    if session.chain ~= nil and not sameComponent(session.chain[#session.chain], host) then
        restoreAll()
        if session.buttons == nil then discover() end
        if session.buttons == nil then return false end
    end
    if session.chain == nil then
        -- Where everything is before anything moves: the layout is worked out from these.
        local any = nil
        for _, button in pairs(session.buttons) do any = button break end
        session.chain = findChain(any)
        if session.chain == nil or not sameComponent(session.chain[#session.chain], host) then
            -- (a box that isn't really laid out, or buttons outside the chat area: left alone, the game's own box)
            if Dev.log then
                Dev.log("option buttons: no chat area found for the buttons of dialogue interface "
                    .. tostring(session.interfaceID) .. "; its buttons stay")
            end
            session.chain, session.buttons = nil, nil
            session.unplaceable = true
            return false
        end
        session.original = {}
        for _, container in ipairs(session.chain) do session.original[container] = globalRect(container) end
    end
    local chain, original = session.chain, session.original

    -- Nothing to do while the window and lines are as they were and every container and button is still where it
    -- was put (seen in game: the game can put a container back to its own size while the chat area stays where the
    -- cover laid it, and lay the box out again just after it opens). Compared by the offset and size set on each,
    -- which (unlike screen positions) are current at once.
    -- The game rebuilds a box only as the server tells it to, so whether it did (anyReplaced) is looked at in the
    -- frames after a server tick (BoxState.nearTick), once more after them, and on the first frame that can if one of
    -- them couldn't (session.recheck).
    local nearTick = BoxState.nearTick()
    local sameRects = Rects.sameSet(rects, session.placedRects)
    if sameRects and session.placedBounds ~= nil and Rects.same(session.placedBounds, bounds) then
        local ok, inPlace = pcall(allInPlace, session.set) -- (the game's components are the boundary)
        if ok and inPlace then
            if not (nearTick or session.recheck) then return true end
            session.recheck = nearTick
            local okFresh, replaced = pcall(anyReplaced, session.set)
            if not (okFresh and replaced) then return true end
            -- The box rebuilt under us: the old components let go of, and the new ones found and laid out. (A
            -- continue box's button is looked for again on its next placement.)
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
    -- The chat area is the reader window. Each container inside: its old offset from its parent, out to the
    -- parent's far edges.
    -- (keyed by the chain's own top: the cover's chat area, by its ids, but another object)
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
        -- The containers in the chat area. Positions are set relative to each parent's target, so they hold even
        -- before the game lays out the moved components, and anchors (kept in the saved state) can't shift them.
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
                -- Workaround: its line is out of view (scrolled off): shrunk to nothing. Left where the
                -- game has it, it would be in the box laid under the reader, maybe under another
                -- option's line, and a click there would pick it.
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

-- Puts everything back (the options stay open in the game's box as usual).
function OptionButtons.clear()
    if session ~= nil and next(session.saved) ~= nil then restoreAll() end
end

-- Called by capture when an option of the open box is picked: everything goes back at once and the
-- box is left alone (see isLive).
function OptionButtons.picked(line)
    if session == nil or session.line ~= line or session.picked then return end
    session.picked = true
    restoreAll() -- everything back to the game's own layout, at once
end

-- The box to continue: the one capture read, or a new one already on screen that it hasn't read yet (earlyBox).
-- Returns its id and what it says (unread: "unread"), or nil.
-- Workaround: the game shows the next box up to a server tick before its text can be read. A known
-- continue box come up unread has its button laid under the panel at once, so a click
-- just after the box changes isn't lost on the button's own small place.
local function continueBox()
    if showingContinue then return showingInterface, showingKey end
    if earlyBox() and KNOWN_CONTINUE[BoxState.onScreen] ~= nil then return BoxState.onScreen, "unread" end
    return nil
end

-- Whether the game shows the continue button of the box to continue (continueBox) pressed: its
-- CLICK_CONTINUE_BUTTON_HIT layer's sprite showing (KNOWN_PRESSED), as it does for a click, and maybe for the space
-- bar (CONTPRESS, the dev log, tells).
function OptionButtons.continuePressed()
    local interfaceID = continueBox()
    local pressedID = interfaceID and KNOWN_PRESSED[interfaceID]
    local layer = pressedID and component(interfaceID, pressedID)
    return layer ~= nil and InterfaceText.childShown(layer)
end

local continueRects = {} -- { [1] = rect } for placeAll, reused (placeAll keeps a copy of what it laid out)

-- Called by the reader every frame while the setting is on and nothing else is laid under it: lays
-- the shown continue box's button under rect (the conversation's panel, absolute interface units),
-- bounds being the reader window as for placeAll. nil rect: the button goes back. True if in place.
function OptionButtons.placeContinue(rect, bounds)
    local interfaceID, boxKey = continueBox()
    -- (a box with no button, an overlay, isn't clicked to continue)
    if not (OptionButtons.enabled and interfaceID ~= nil and KNOWN_CONTINUE[interfaceID] ~= nil and rect ~= nil
            and bounds ~= nil) then
        endContinue()
        return false
    end
    if session ~= nil and not session.continue then
        -- An options box's. Once answered (its buttons already back) and followed by a continue box,
        -- that box takes over.
        if not (session.picked and interfaceID ~= session.interfaceID) then return false end
        session = nil
    end
    if session == nil or session.interfaceID ~= interfaceID or session.boxKey ~= boxKey then
        -- A new box: its button looked for again (the game may have made new components).
        endContinue()
        session = { interfaceID = interfaceID, continue = true, boxKey = boxKey, saved = {}, hooked = {}, set = {} }
    end
    if session.buttons == nil then
        -- (looked for each time it's placed until it shows: one component read)
        local button = InterfaceText.shows(interfaceID, KNOWN_CONTINUE[interfaceID])
        if button == nil then return false end
        session.buttons = { [1] = button }
    end
    continueRects[1] = rect
    return OptionButtons.placeAll(continueRects, bounds)
end

-- The option index of a button laid under the reader, if `control` is one.
function OptionButtons.indexOf(control)
    if session == nil or session.buttons == nil or session.continue then return nil end
    for index, button in pairs(session.buttons) do
        if session.hooked[button] and sameComponent(button, control) then return index end
    end
    return nil
end

return OptionButtons
