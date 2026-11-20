-- Replacing the game's box: the game's own dialogue buttons moved under the reader's lines, so a
-- click on an option or continue line is a click on the game's button. The plugin sends nothing to the
-- game itself.
--
-- While a dialogue box shows, the chat area holding it takes the reader window's place and size,
-- invisible (alpha 0) under it (OptionButtons.cover). Every container inside it down to the buttons
-- keeps its offset from its parent and stretches to its parent's far edges; each option's button is
-- fitted to its line (OptionButtons.placeAll). A continue box's button is laid under the whole of the
-- conversation's panel instead (OptionButtons.placeContinue). Everything is put back when the box
-- closes, the reader stops showing it, or the setting is turned off.
--
-- Limitations: a component only shows and takes clicks inside its containers, so buttons can't go
-- above or left of the box's header (under the reader's title bar). The game lays boxes out again
-- whenever it likes; moved components are checked every frame and placed again.

local Rects = require("src/game/rects")
local TextClean = require("src/data/text_clean")

local OptionButtons = {}

OptionButtons.enabled = false
-- Debug hooks (src/debug/option_buttons_debug.lua), set only in debug builds: log(message),
-- showMoved (leave the moved chat area visible).
OptionButtons.debug = nil
-- Set by the reader: function(option index, true / false) as the mouse enters / leaves a button.
OptionButtons.onHover = nil
-- Set by the reader: its Dialogue tab's scroll wheel handler, so the wheel over a laid-out button
-- scrolls the reader (the button, not the reader, is under the mouse there).
OptionButtons.onWheel = nil

local HOVER_HOOK = "read_later_option_hover"
local WHEEL_HOOK = "read_later_option_wheel"

local MAX_SCAN_ID = 80

local MAX_BUTTON_HEIGHT = 48
-- ui.ComponentType.LABEL, read when first needed (test_logic loads this module before it sets up ui).
local LABEL = nil
-- A container whose parent covers this much of the screen can be moved anywhere without being cut off.
local SCREEN_FRACTION = 0.9

-- Counts the box changing as capture reads it (another box, or what it says), and every server tick's read while
-- a box is laid under the reader (the game may have laid it out again): the reader lays the box under its window
-- again only then (OptionButtons.boxRevision), not on every frame's read.
local revision = 0

-- { interfaceID, line (an options box's), continue, buttons = { option index -> control } or nil,
--   saved = { control -> snapshot }, chain = containers from the buttons' out to host (the chat area's
--   outermost), placedRects = { option index -> rect } last applied, placedBounds (the window's, last applied),
--   set = { container or button -> the place and size set on it }, hooked = { button -> option index }
--   for the buttons laid under a line }
local session = nil

local function log(message)
    if OptionButtons.debug then OptionButtons.debug.log(message) end
end

-- Debug builds: a line logged only the first time for its key (the same box's details again would push the rest
-- of the console's last 1000 lines out).
local loggedOnce = {}
local function logOnce(key, message)
    if not OptionButtons.debug or loggedOnce[key] then return end
    loggedOnce[key] = true
    log(message)
end

-- Whether the moved chat area is left visible (debug builds, to see where the game draws it).
local function showMoved()
    return OptionButtons.debug ~= nil and OptionButtons.debug.showMoved == true
end

-- (a missing part, or one of a box that isn't loaded, reads nil: seen in game)
local function component(interfaceID, staticID)
    return ui.Interfaces:GetComponent(interfaceID, staticID)
end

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
    for staticID = 0, MAX_SCAN_ID do
        local control = ui.Interfaces:GetComponent(interfaceID, staticID)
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
                elseif OptionButtons.debug then
                    log("option " .. index .. " has no button under it")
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
    local ok, buttons = pcall(matchButtons, session.interfaceID, session.line.options)
    if ok and buttons ~= nil then
        session.buttons = buttons
    elseif OptionButtons.debug and not session.retryReported then
        session.retryReported = true
        log("not every option has a button yet; trying again" .. (ok and "" or (": " .. tostring(buttons))))
    end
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
    local minWidth, minHeight = screen.width * SCREEN_FRACTION, screen.height * SCREEN_FRACTION
    local chain, screenLevel = {}, nil
    local control = button.parent
    while control ~= nil do
        chain[#chain + 1] = control
        if top ~= nil and sameIds(control, top) then
            screenLevel = #chain
            break
        end
        local parent = control.parent
        if screenLevel == nil and (parent == nil or (parent.width >= minWidth and parent.height >= minHeight)) then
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
    if OptionButtons.debug then
        local names = {}
        for index, control in ipairs(chain) do
            local rect = globalRect(control)
            names[index] = ("%s/%s %s,%s %sx%s"):format(control.interfaceID, control.staticID, rect.x, rect.y,
                rect.width, rect.height)
        end
        logOnce("chain " .. names[1], "containers to lay over the reader: " .. table.concat(names, " > "))
    end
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
    -- The mouse over it and pressing it told (Native + lights its own button up to match): an option's by its index
    -- (OptionButtons.onHover, onPress), the continue button's as its own (onContinueHover, onContinuePress).
    local continue = session.continue
    local function hover(over)
        if continue then
            if OptionButtons.onContinueHover then OptionButtons.onContinueHover(over) end
        elseif OptionButtons.onHover then
            OptionButtons.onHover(index, over)
        end
        return true
    end
    local function press(pressed)
        if continue then
            if OptionButtons.onContinuePress then OptionButtons.onContinuePress(pressed) end
        elseif OptionButtons.onPress then
            OptionButtons.onPress(index, pressed)
        end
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
    if session.continue then
        if OptionButtons.onContinuePress then OptionButtons.onContinuePress(false) end
        if OptionButtons.onContinueHover then OptionButtons.onContinueHover(false) end
    elseif OptionButtons.onHover then
        OptionButtons.onHover(index, false)
    end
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

-- The dialogue box shown now, as capture last saw it: its interface id, or nil for none; whether
-- it is one to continue (not an options box); and what it says (a new one has new buttons).
local showingInterface = nil
local showingContinue = false
local showingKey = nil

-- The chat area holding an interface's components: the outermost container of the first one found.
-- A host with no parent (an interface's own top) can't be placed.
local function hostOf(interfaceID)
    for staticID = 0, MAX_SCAN_ID do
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

-- A continue box's button found (or not) for the box shown: { interfaceID, boxKey (what it says), button }.
-- Forgotten when the box goes: a box opened again has new components, even with the same text (the same NPC
-- greeting again), and the old button is no longer the one on screen.
local continueFound = nil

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
    continueFound = nil
    showHeads()
    if cover == nil then return end
    if cover.host ~= nil then
        restoreAll()
        putBack(cover.host, cover.saved)
        log("dialogue box back in its own place")
    end
    cover = nil
end

-- Called every frame with the dialogue box on screen (Capture.boxOnScreen), or nil.
-- Workaround: some boxes show their frame a moment before their text, and change without text for a
-- moment, so a box is laid under the reader at once, before capture has read it. Only for a while after
-- capture last read one: a box that stays up without readable text is left alone.
local seenInterface, seenFrames = nil, 0
local EARLY_FRAMES = 300
-- The box on screen changed since capture last read one: a new box capture hasn't read yet.
local seenSinceShowing = false

function OptionButtons.seen(interfaceID)
    if interfaceID ~= seenInterface then
        seenFrames = 0
        seenSinceShowing = true
    end
    seenInterface = interfaceID
    seenFrames = interfaceID ~= nil and seenFrames + 1 or 0
end

function OptionButtons.boxRevision()
    return revision
end

-- Called by capture every read: the dialogue box shown (its interface id), or nil when none is;
-- continue: it is continued (speech or a message, not options); key: what it says; serverTick: a server tick's
-- read (not one of the reads every frame).
function OptionButtons.showing(interfaceID, continue, key, serverTick)
    if (serverTick and interfaceID ~= nil and OptionButtons.enabled) or interfaceID ~= showingInterface
        or continue ~= showingContinue or key ~= showingKey then
        revision = revision + 1
    end
    local wasContinue = showingContinue
    showingInterface, showingContinue, showingKey = interfaceID, interfaceID ~= nil and continue, key
    if showingContinue ~= wasContinue and OptionButtons.onContinueChanged then OptionButtons.onContinueChanged() end
    seenSinceShowing = false
    -- Read: the while a box may stay covered unread counts again from now (a box read for long, then
    -- briefly unread as it changes, stays covered).
    if interfaceID ~= nil then
        seenFrames = 0
        unmovable[interfaceID] = nil -- a real box: tried again
    else
        continueFound = nil -- no box: the next one's button is looked for afresh
    end
end

-- Whether the box on screen is one to continue (not options, not none). OptionButtons.onContinueChanged,
-- if set, is called when that changes.
OptionButtons.onContinueChanged = nil
-- function(over): the mouse moved onto (true) or off the game's continue button laid out under the reader.
OptionButtons.onContinueHover = nil
-- function(index, pressed) and function(pressed): an option's button, or the continue button, pressed (true) or let go.
OptionButtons.onPress = nil
OptionButtons.onContinuePress = nil
function OptionButtons.continueShowing()
    return showingContinue
end

-- Continue boxes' buttons: each box's CLICK_CONTINUE part, the plain layer that takes the click, told by capture as
-- it loads (OptionButtons.setContinuePart). (interface id -> the button's static id)
-- Workaround: the speech boxes' button has no text or op names a plugin can read, so nothing else finds it. A box
-- without one (the overlays drawn over a full-screen scene) isn't clicked to continue.
local KNOWN_CONTINUE = {}
function OptionButtons.setContinuePart(interfaceID, staticID)
    KNOWN_CONTINUE[interfaceID] = staticID
end

local function endContinue()
    if session ~= nil and session.continue then OptionButtons.finish() end
end

-- Called by the reader every frame with its window's place and size (absolute interface units), or
-- nil while it isn't shown: while the setting is on and a dialogue box shows, the chat area holding
-- it takes exactly that place and size, invisible under the reader (it still takes clicks there, as
-- the option buttons need). Laid there again if the game moves it back.
function OptionButtons.cover(bounds)
    -- The box capture read, or one just come on screen whose text capture hasn't read yet.
    local interfaceID = showingInterface
    if interfaceID == nil and seenInterface ~= nil and seenFrames <= EARLY_FRAMES then interfaceID = seenInterface end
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
                log("no chat area found for dialogue interface " .. tostring(interfaceID)
                    .. "; the box under the reader stays")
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
            log("no chat area found for dialogue interface " .. tostring(interfaceID))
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
    local sameBounds = set ~= nil and set.boundsX == bounds.x and set.boundsY == bounds.y
        and set.width == bounds.width and set.height == bounds.height
    local okNow, inPlace = pcall(function()
        return sameBounds and host.x == set.x and host.y == set.y
            and host.width == set.width and host.height == set.height
            and (showMoved() or host.alpha == 0)
    end)
    if okNow and inPlace then return end
    -- The reader didn't move, but the box did (or showed again): the game laid it out again. Logged
    -- (a few times per box), to see which boxes the game keeps moving back.
    if sameBounds and OptionButtons.debug then
        cover.movedBack = (cover.movedBack or 0) + 1
        if cover.movedBack <= 5 then
            pcall(function()
                log(("the game moved dialogue box %s back (%d): at %d,%d %dx%d alpha %s, was put at %d,%d %dx%d")
                    :format(tostring(interfaceID), cover.movedBack, host.x, host.y, host.width, host.height,
                        tostring(host.alpha), set.x, set.y, set.width, set.height))
            end)
        end
    end
    local ok, err = pcall(function()
        local parent = host.parent.xyGlobal
        place(host, bounds.x - parent.x, bounds.y - parent.y, bounds.width, bounds.height)
        if not showMoved() then host.alpha = 0 end
        cover.set = { boundsX = bounds.x, boundsY = bounds.y, width = bounds.width, height = bounds.height,
            x = host.x, y = host.y }
    end)
    if not ok then
        log("could not lay the dialogue box under the reader: " .. tostring(err))
        showHeads()
        putBack(host, cover.saved)
        cover = { interfaceID = interfaceID, failed = true }
    elseif set == nil and OptionButtons.debug then
        log(("dialogue box %s laid under the reader at %s,%s %sx%s"):format(tostring(interfaceID), bounds.x,
            bounds.y, bounds.width, bounds.height))
    end
end

-- Whether a dialogue box is laid under the reader now.
function OptionButtons.covering()
    return cover ~= nil and cover.host ~= nil
end

-- Called by capture when an options box with `line` opens on interfaceID.
function OptionButtons.begin(interfaceID, line)
    OptionButtons.finish()
    continueFound = nil
    session = { interfaceID = interfaceID, line = line, saved = {}, hooked = {}, set = {} }
    if OptionButtons.enabled then log("options box opened: " .. #line.options .. " options") end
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
        uncover() -- (forgets continueFound too)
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

-- The game's options box line's options are picked from (live: open, not yet picked), or nil.
function OptionButtons.liveInterface(line)
    return OptionButtons.isLive(line) and session.interfaceID or nil
end

-- Debug builds: the first placement of an options box, and whether some lines can't be clicked.
local function reportFirstPlacement(rects, bounds, holder)
    local block = Rects.bounds(rects)
    log(("chat area laid over the reader at %s,%s %sx%s; buttons can go in %s,%s %sx%s; option lines %s,%s %sx%s")
        :format(bounds.x, bounds.y, bounds.width, bounds.height, holder.x, holder.y, holder.width, holder.height,
            block.x, block.y, block.width, block.height))
    if block.y < holder.y or block.x < holder.x then
        log("some option lines are above or left of where the buttons can go (the box's header): "
            .. "those can't be clicked")
    end
end

-- Whether each control is still where it was put: set = { control -> { x, y, width, height } }.
local function allInPlace(set)
    for control, goal in pairs(set) do
        if control.x ~= goal.x or control.y ~= goal.y or control.width ~= goal.width
            or control.height ~= goal.height then
            return false
        end
    end
    return true
end

-- Whether the game has replaced one of the laid-out components with a new one: a fresh read of the same part
-- disagrees with the one held. Seen in game: talking to the NPC again while its options box is up rebuilds the
-- box, still open, with new components in the game's own layout, while the old ones keep reading where they were
-- put. (Static parts only: they're read again by their ids.)
local function anyReplaced(set)
    for control in pairs(set) do
        if dynamicOf(control) < 0 then
            local now = component(control.interfaceID, control.staticID)
            if now == nil or now.x ~= control.x or now.y ~= control.y or now.width ~= control.width
                or now.height ~= control.height then
                return true
            end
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
            log("no chat area found for the buttons of dialogue interface " .. tostring(session.interfaceID)
                .. "; its buttons stay")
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
    local sameRects = Rects.sameSet(rects, session.placedRects)
    if sameRects and session.placedBounds ~= nil and Rects.same(session.placedBounds, bounds) then
        local ok, inPlace = pcall(allInPlace, session.set) -- (the game's components are the boundary)
        if ok and inPlace then
            local okFresh, replaced = pcall(anyReplaced, session.set)
            if not (okFresh and replaced) then return true end
            -- The box rebuilt under us: the old components let go of, and the new ones found and laid out. (A
            -- continue box's button is looked for again on its next placement.)
            log("the game rebuilt dialogue box " .. tostring(session.interfaceID) .. "; laying out its new components")
            restoreAll()
            if session.continue then
                session, continueFound = nil, nil
                return false
            end
            return OptionButtons.placeAll(rects, bounds)
        end
    end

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
            session.set[container] = { x = container.x, y = container.y, width = container.width,
                height = container.height }
        end
        session.placedBounds = { x = bounds.x, y = bounds.y, width = bounds.width, height = bounds.height }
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
                if OptionButtons.debug and session.placedRects == nil then
                    logOnce("fitted " .. session.interfaceID .. "/" .. index, ("option %d fitted to %dx%d at %d,%d")
                        :format(index, rect.width, rect.height, rect.x, rect.y))
                end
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
        log("could not place the buttons: " .. tostring(err))
        restoreAll()
        return false
    end
    if OptionButtons.debug and session.placedRects == nil and not loggedOnce["first " .. session.interfaceID] then
        loggedOnce["first " .. session.interfaceID] = true
        reportFirstPlacement(rects, bounds, target[chain[1]])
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

-- The box to continue: the one capture read, or a new one already on screen that it hasn't read yet.
-- Returns its id and what it says (unread: "seen"), or nil.
-- Workaround: the game shows the next box up to a server tick before its text can be read. A known
-- continue box come up since the last read has its button laid under the panel at once, so a click
-- just after the box changes isn't lost on the button's own small place.
local function continueBox()
    if seenSinceShowing and seenInterface ~= nil and seenInterface ~= showingInterface
        and KNOWN_CONTINUE[seenInterface] ~= nil and seenFrames <= EARLY_FRAMES then
        return seenInterface, "seen"
    end
    if showingContinue then return showingInterface, showingKey end
    return nil
end

local continueRects = {} -- { [1] = rect } for placeAll, reused (placeAll keeps a copy of what it laid out)

-- Called by the reader every frame while the setting is on and nothing else is laid under it: lays
-- the shown continue box's button under rect (the conversation's panel, absolute interface units),
-- bounds being the reader window as for placeAll. nil rect: the button goes back. True if in place.
function OptionButtons.placeContinue(rect, bounds)
    local interfaceID, boxKey = continueBox()
    if not (OptionButtons.enabled and interfaceID ~= nil and rect ~= nil and bounds ~= nil) then
        endContinue()
        return false
    end
    if session ~= nil and not session.continue then
        -- An options box's. Once answered (its buttons already back) and followed by a continue box,
        -- that box takes over.
        if not (session.picked and interfaceID ~= session.interfaceID) then return false end
        session = nil
    end
    if continueFound == nil or continueFound.interfaceID ~= interfaceID or continueFound.boxKey ~= boxKey then
        -- A new box: its button looked for again (the game may have made new components).
        endContinue()
        continueFound = { interfaceID = interfaceID, boxKey = boxKey }
    end
    if KNOWN_CONTINUE[interfaceID] == nil then return false end -- (an overlay: not clicked to continue)
    if continueFound.button == nil then
        -- (looked for each time it's placed until it shows: one component read)
        local button = component(interfaceID, KNOWN_CONTINUE[interfaceID])
        if button == nil or button.visibleGlobal ~= true then return false end
        continueFound.button = button
        logOnce("continue " .. interfaceID, "continue button: " .. interfaceID .. "/" .. KNOWN_CONTINUE[interfaceID])
        if boxKey == "seen" and OptionButtons.debug then
            logOnce("early " .. tostring(interfaceID),
                "continue button of " .. tostring(interfaceID) .. " laid out before its text was read")
        end
    end
    if session == nil then
        session = { interfaceID = interfaceID, continue = true, saved = {}, hooked = {}, set = {},
            buttons = { [1] = continueFound.button } }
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
