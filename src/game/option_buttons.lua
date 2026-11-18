-- "Replace native dialogue UI": the game's own dialogue buttons moved under the reader's lines, so a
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

local GameIDs = require("src/game/game_ids")
local TextClean = require("src/data/text_clean")

local OptionButtons = {}

OptionButtons.enabled = false
-- Debug hooks (src/debug/option_buttons_debug.lua), set only in debug builds: log(message),
-- dump(interfaceID), showMoved (leave the moved chat area visible).
OptionButtons.debug = nil
-- Set by the reader: function(option index, true / false) as the mouse enters / leaves a button.
OptionButtons.onHover = nil
-- Set by the reader: its Dialogue tab's scroll wheel handler, so the wheel over a laid-out button
-- scrolls the reader (the button, not the reader, is under the mouse there).
OptionButtons.onWheel = nil

local HOVER_HOOK = "read_later_option_hover"
local WHEEL_HOOK = "read_later_option_wheel"

-- A continue prompt's text, and the "line" of a continue box's session (never a captured line).
local CONTINUE_TEXTS = {
    ["click here to continue"] = true, ["click to continue"] = true, ["continue"] = true,
    ["press space to continue"] = true,
}

local MAX_SCAN_ID = 80

local MAX_BUTTON_HEIGHT = 48
-- ui.ComponentType.LABEL, read when first needed (test_logic loads this module before it sets up ui).
local LABEL = nil
-- A container whose parent covers this much of the screen can be moved anywhere without being cut off.
local SCREEN_FRACTION = 0.9

-- Capture's polls (OptionButtons.showing calls: one per server tick, or one per frame while it reads a
-- changing box). A search for buttons that failed is tried again once per poll, not every frame.
local polls = 0

-- { interfaceID, line (an options box's), continue, buttons = { option index -> control } or nil,
--   saved = { control -> snapshot }, chain = containers from the buttons' out to host (the chat area's
--   outermost), placedRects = { option index -> rect } last applied, hooked = { button -> option index }
--   for the buttons laid under a line }
local session = nil

local function log(message)
    if OptionButtons.debug then OptionButtons.debug.log(message) end
end

-- Whether the moved chat area is left visible (debug builds, to see where the game draws it).
local function showMoved()
    return OptionButtons.debug ~= nil and OptionButtons.debug.showMoved == true
end

local function component(interfaceID, staticID)
    local ok, control = pcall(function() return ui.Interfaces:GetComponent(interfaceID, staticID) end)
    return ok and control or nil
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

local function setGlobalPos(control, x, y)
    local parent = control.parent.xyGlobal
    place(control, x - parent.x, y - parent.y)
end

local function sameRect(a, b)
    return a.x == b.x and a.y == b.y and a.width == b.width and a.height == b.height
end

-- Whether `control` sits somewhere inside `container`. Both fetched in the caller's scan (no pcall here).
local function isInside(control, container)
    local parent = control.parent
    while parent ~= nil do
        if parent == container then return true end
        parent = parent.parent
    end
    return false
end

-- Components directly inside a button (its artwork), found once per options box. Called inside
-- placeAll's guarded placement, which fetched the button in the same pass.
local function artworkOf(button)
    session.artwork = session.artwork or {}
    local found = session.artwork[button]
    if found ~= nil then return found end
    found = {}
    for staticID = 0, MAX_SCAN_ID do
        local control = ui.Interfaces:GetComponent(session.interfaceID, staticID)
        if control ~= nil and control ~= button and control.parent == button then found[#found + 1] = control end
    end
    button:IterateDynamicComponents(function(child)
        found[#found + 1] = child
        return false
    end)
    session.artwork[button] = found
    return found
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
                local function rank(candidate)
                    return (candidate.named and 0 or 100000) + (heldByAnother(candidate) and 10000 or 0)
                        + candidate.staticID
                end
                local best = nil
                for _, candidate in ipairs(under) do
                    if best == nil or rank(candidate) < rank(best) then best = candidate end
                end
                if best then
                    buttons[index] = best.control
                    if OptionButtons.debug then
                        log("option " .. index .. " -> " .. interfaceID .. "/" .. best.staticID)
                    end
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
-- incomplete: only a match with a button for every option counts (else it's tried on capture's next
-- poll, which comes every frame while the box changes).
local function discover()
    session.discoverPoll = polls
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

local function sameComponent(a, b)
    local ok, same = pcall(function() return a.interfaceID == b.interfaceID and a.staticID == b.staticID end)
    return ok and same
end

-- The containers to lay over the reader, from the button's own out to the chat area's outermost:
-- the first whose parent covers (nearly) the whole screen, so it can go anywhere uncut.
-- Workaround: a container inside the chat area is placed from its parent's position, which lags a frame
-- behind the chat area's move (the box showed outside the reader for that frame); so while the chat area
-- is laid under the reader, the chain always goes out to it.
-- One walk out from the button (findChain's, guarded there). top: the chat area under the reader, by
-- its ids, or nil. Stops at top if the button is inside it, else keeps the chain up to the first
-- container on a (nearly) screen-sized parent.
local function walkChain(button, screen, topInterface, topStatic)
    local minWidth, minHeight = screen.width * SCREEN_FRACTION, screen.height * SCREEN_FRACTION
    local chain, screenLevel = {}, nil
    local control = button.parent
    while control ~= nil do
        chain[#chain + 1] = control
        if topInterface ~= nil and control.interfaceID == topInterface and control.staticID == topStatic then
            screenLevel = #chain
            break
        end
        local parent = control.parent
        if screenLevel == nil and (parent == nil or (parent.width >= minWidth and parent.height >= minHeight)) then
            screenLevel = #chain
            if topInterface == nil then break end -- (else on, to see whether top holds the button)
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
    local topInterface, topStatic = nil, nil
    if cover ~= nil and cover.host ~= nil then
        local ok, interfaceID, staticID = pcall(function() return cover.host.interfaceID, cover.host.staticID end)
        if ok then topInterface, topStatic = interfaceID, staticID end
    end
    local ok, chain = pcall(walkChain, button, screen, topInterface, topStatic)
    if not ok or chain == nil then return nil end
    if OptionButtons.debug then
        local names = {}
        for index, control in ipairs(chain) do
            local rect = globalRect(control)
            names[index] = ("%s/%s %s,%s %sx%s"):format(control.interfaceID, control.staticID, rect.x, rect.y,
                rect.width, rect.height)
        end
        log("containers to lay over the reader: " .. table.concat(names, " < "))
    end
    return chain
end

local function snapshotOf(control)
    return {
        position = ui.Pos.new(control.position),
        size = ui.Size.new(control.size),
        alpha = control.alpha,
        interfaceID = control.interfaceID,
        staticID = control.staticID,
        categoryID = control.categoryID,
        dynamicID = control.dynamicID,
    }
end

local function remember(control)
    if session.saved[control] ~= nil then return end
    -- The chat area laid under the reader: put back by the cover, not by the options box.
    if cover ~= nil and cover.host ~= nil and sameComponent(cover.host, control) then return end
    session.saved[control] = snapshotOf(control)
end

-- The component a snapshot was taken of, as the game has it now.
local function current(snapshot)
    local ok, control = pcall(function()
        if snapshot.categoryID ~= nil and snapshot.categoryID >= 0 and snapshot.dynamicID >= 0 then
            return ui.Interfaces:GetComponent(snapshot.interfaceID, snapshot.staticID, snapshot.categoryID,
                snapshot.dynamicID)
        end
        return ui.Interfaces:GetComponent(snapshot.interfaceID, snapshot.staticID)
    end)
    return ok and control or nil
end

-- Puts a changed component back, unless the game has replaced it since (never restore onto a new one).
-- Limitation: a component the game replaced keeps nothing of ours, but one it reused keeps any change
-- the game didn't make again.
local function putBack(control, snapshot)
    pcall(function()
        if current(snapshot) ~= control then return end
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
    if not session.continue then
        pcall(function()
            button:Subscribe(ui.Hook.ONMOUSEOVER, HOVER_HOOK, function()
                if OptionButtons.onHover then OptionButtons.onHover(index, true) end
                return true
            end)
            button:Subscribe(ui.Hook.ONMOUSELEAVE, HOVER_HOOK, function()
                if OptionButtons.onHover then OptionButtons.onHover(index, false) end
                return true
            end)
        end)
    end
    pcall(function() button:Subscribe(ui.Hook.ONSCROLLWHEEL, WHEEL_HOOK, onWheel) end)
end

local function unhook(button)
    local index = session.hooked[button]
    if index == nil then return end
    session.hooked[button] = nil
    pcall(function() button:Unsubscribe(ui.Hook.ONSCROLLWHEEL, WHEEL_HOOK) end)
    if session.continue then return end
    pcall(function()
        button:Unsubscribe(ui.Hook.ONMOUSEOVER, HOVER_HOOK)
        button:Unsubscribe(ui.Hook.ONMOUSELEAVE, HOVER_HOOK)
    end)
    if OptionButtons.onHover then OptionButtons.onHover(index, false) end
end

-- Everything back; the chat area last, so it never shows with buttons out of place.
local function restoreAll()
    if session == nil then return end
    for button in pairs(session.hooked) do unhook(button) end
    local host = session.host
    for control in pairs(session.saved) do
        if control ~= host then restore(control) end
    end
    if host ~= nil then restore(host) end
    session.host, session.chain, session.original, session.hostSet = nil, nil, nil, nil
    session.placedRects, session.buttonSet = nil, {}
    -- An options box's buttons are found again; a continue box's one button can't be (it has no options).
    if not session.continue then session.buttons, session.discoverPoll = nil, nil end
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

-- A continue box's button found (or not) for the box shown: { interfaceID, boxKey (what it says),
-- button, tries, poll (capture's poll of the last try) }. Forgotten when
-- the box goes: a box opened again has new components, even with the same text (the same NPC
-- greeting again), and the old button is no longer the one on screen.
local continueFound = nil

-- Static ids of an interface's model components (their type doesn't change), found once, as far as
-- capture reads a box's labels.
local MAX_MODEL_ID = 120
local modelStatics = {}

local function readIsModel(control)
    return control ~= nil and control.type == ui.ComponentType.MODEL
end

function OptionButtons.modelsOf(interfaceID)
    local statics = modelStatics[interfaceID]
    if statics == nil then
        statics = {}
        for staticID = 0, MAX_MODEL_ID do
            local ok, isModel = pcall(readIsModel, component(interfaceID, staticID))
            if ok and isModel then statics[#statics + 1] = staticID end
        end
        modelStatics[interfaceID] = statics
    end
    return statics
end

-- Workaround: head models drawn in two places in the interface tree make each other flicker, so the box
-- under the reader has its own head models hidden; the chat head panels show the heads instead.
-- { [interfaceID << 16 | staticID] = control } for each one hidden here.
local hiddenHeads = {}

local function readHidden(control)
    return control.hidden
end

local function hide(control)
    control.hidden = true
end

-- Every frame while a box is under the reader: its shown head models hidden (again, if the game showed
-- them). One the game hid itself is left alone.
local function hideHeads(interfaceID)
    for _, staticID in ipairs(OptionButtons.modelsOf(interfaceID)) do
        local control = component(interfaceID, staticID)
        local ok, hidden = pcall(readHidden, control)
        if ok and hidden == false and pcall(hide, control) then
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
        if session ~= nil and session.host ~= nil and sameComponent(session.host, cover.host) then restoreAll() end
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

-- How many times capture has read the dialogue box (a new read: the box may have changed).
function OptionButtons.pollCount()
    return polls
end

-- Called by capture every poll: the dialogue box shown (its interface id), or nil when none is;
-- continue: it is continued (speech or a message, not options); key: what it says.
function OptionButtons.showing(interfaceID, continue, key)
    polls = polls + 1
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
function OptionButtons.continueShowing()
    return showingContinue
end

-- Continue buttons by interface, seen in game, and any the game's component names call continue buttons
-- (id.Component ..._CONTINUE...), read once on first use (the game's id table is the boundary: guarded).
-- Workaround: the speech boxes' button is a plain 80x20 layer with no text or op names a plugin can
-- read, so nothing else finds it.
-- (by the game's names: interface id -> the button's static id)
local KNOWN_CONTINUE = {}
for _, name in ipairs({ "CHAT_V2_LEFT", "CHAT_V2_RIGHT", "OBJBOX_V2" }) do
    local interfaceID, staticID = GameIDs.interface(name), GameIDs.staticID(name .. "__CLICK_CONTINUE")
    if interfaceID ~= nil and staticID ~= nil then KNOWN_CONTINUE[interfaceID] = staticID end
end
local namedContinue = nil -- interfaceID -> static id

local function continueByName(interfaceID)
    if namedContinue == nil then
        namedContinue = {}
        pcall(function()
            for name, value in pairs(id.Component) do
                if type(name) == "string" and name:find("CONTINUE", 1, true) then
                    pcall(function()
                        local control = ui.Interfaces:GetComponent(value)
                        if control ~= nil and namedContinue[control.interfaceID] == nil then
                            namedContinue[control.interfaceID] = control.staticID
                            log("continue button named " .. name .. ": " .. control.interfaceID .. "/"
                                .. control.staticID)
                        end
                    end)
                end
            end
        end)
    end
    return namedContinue[interfaceID]
end

-- Workaround: a box not listed above has no button a plugin can name; the known boxes' layout finds it:
-- the button is drawn by a layer holding its state layers (normal, hover, pressed), and beside it in the
-- same container, the same size and holding nothing, is the plain layer that takes the click. Returns
-- that layer, if the box has one.
local function continueByLayout(interfaceID)
    local LAYER = 20 -- ui.ComponentType value of a layer (as the boxes' components report)
    -- Components by "interface/static" (the same component can come back as a different object).
    local function key(control) return control.interfaceID .. "/" .. control.staticID end
    local layers, held = {}, {}
    for staticID = 0, MAX_SCAN_ID do
        local control = ui.Interfaces:GetComponent(interfaceID, staticID)
        if control ~= nil then
            local parent = control.parent
            local parentKey = parent ~= nil and key(parent) or nil
            if parentKey ~= nil then held[parentKey] = (held[parentKey] or 0) + 1 end
            if control.type == LAYER then
                layers[#layers + 1] = {
                    control = control, staticID = staticID, key = key(control), parent = parentKey,
                    width = control.width, height = control.height, shown = control.visibleGlobal == true,
                }
            end
        end
    end
    local best = nil
    for _, layer in ipairs(layers) do
        if layer.shown and (held[layer.key] or 0) == 0 and layer.width >= 40 and layer.width <= 160
            and layer.height >= 12 and layer.height <= 40 then
            for _, group in ipairs(layers) do
                if group ~= layer and group.parent == layer.parent and (held[group.key] or 0) >= 2
                    and group.width == layer.width and group.height == layer.height then
                    if best == nil or layer.staticID > best.staticID then best = layer end
                    break
                end
            end
        end
    end
    return best
end

-- A continue box's button: a known one (above), the visible component with a "Continue" op, one
-- laid out like the known ones, or else the one under its "Click here to continue" text (the text
-- itself if nothing else holds it). Called guarded (one pcall round the whole scan).
local function findContinue(interfaceID)
    LABEL = LABEL or ui.ComponentType.LABEL
    local staticID = KNOWN_CONTINUE[interfaceID] or continueByName(interfaceID)
    if staticID ~= nil then
        local control = ui.Interfaces:GetComponent(interfaceID, staticID)
        if control ~= nil and control.visibleGlobal == true then
            if OptionButtons.debug then log("continue button: " .. interfaceID .. "/" .. staticID .. " (known)") end
            return control
        end
    end
    local prompts, candidates = {}, {}
    for staticID = 0, MAX_SCAN_ID do
        local control = ui.Interfaces:GetComponent(interfaceID, staticID)
        if control ~= nil and control.visibleGlobal == true then
            local ops = control.opConfig
            if ops ~= nil then
                for index = 1, ops.numOpNames do
                    local name = ops:GetOpName(index)
                    if type(name) == "string" and TextClean.plain(name):lower():find("continue", 1, true) then
                        if OptionButtons.debug then
                            log("continue button: " .. interfaceID .. "/" .. staticID .. " (its op)")
                        end
                        return control
                    end
                end
            end
            local position = control.xyGlobal
            local entry = { control = control, staticID = staticID, y = position.y, height = control.height }
            if control.type == LABEL then
                if CONTINUE_TEXTS[TextClean.plain(control.content):lower()] then prompts[#prompts + 1] = entry end
            elseif control.height <= MAX_BUTTON_HEIGHT then
                candidates[#candidates + 1] = entry
            end
        end
    end
    local laidOut = continueByLayout(interfaceID)
    if laidOut ~= nil then
        if OptionButtons.debug then
            log("continue button: " .. interfaceID .. "/" .. laidOut.staticID .. " (by its layout)")
        end
        return laidOut.control
    end
    local prompt = prompts[1]
    if prompt == nil then return nil end
    local middle = prompt.y + prompt.height / 2
    local best = nil
    for _, candidate in ipairs(candidates) do
        local holdsPrompt = middle >= candidate.y and middle <= candidate.y + candidate.height
            and isInside(prompt.control, candidate.control)
        if holdsPrompt and (best == nil or candidate.height < best.height) then best = candidate end
    end
    best = best or prompt
    if OptionButtons.debug then
        log("continue button: " .. interfaceID .. "/" .. best.staticID
            .. (best == prompt and " (its text)" or " (under its text)"))
    end
    return best.control
end

-- Debug builds: every component of an interface, to see where a continue button that wasn't found is.
local function dump(interfaceID)
    if OptionButtons.debug then OptionButtons.debug.dump(interfaceID, component) end
end

-- Capture's polls to look for it before giving up on this box (one try per poll): a burst of fast polls
-- while the box changes (30, one per frame), then three server ticks.
local CONTINUE_TRIES = 33

local function endContinue()
    if session ~= nil and session.continue then
        restoreAll()
        session = nil
    end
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
        elseif cover.host ~= nil and sameComponent(found, cover.host) then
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
        setGlobalPos(host, bounds.x, bounds.y)
        host:SetSize(bounds.width, bounds.height, 0, 0)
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
    session = { interfaceID = interfaceID, line = line, saved = {}, hooked = {}, buttonSet = {} }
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

-- Whether rects = { option index -> rect } are the ones last applied (session.placedRects).
local function samePlacedRects(rects)
    local placed = session.placedRects
    if placed == nil then return false end
    local count = 0
    for index, rect in pairs(rects) do
        local was = placed[index]
        if was == nil or not sameRect(rect, was) then return false end
        count = count + 1
    end
    return count == placed.count
end

-- A copy of rects to compare with later (the caller may reuse its tables).
local function copyRects(rects)
    local copy, count = {}, 0
    for index, rect in pairs(rects) do
        copy[index] = { x = rect.x, y = rect.y, width = rect.width, height = rect.height }
        count = count + 1
    end
    copy.count = count
    return copy
end

-- Debug builds: the first placement of an options box, and whether some lines can't be clicked.
local function reportFirstPlacement(rects, bounds, holder)
    local block = nil
    for _, rect in pairs(rects) do
        if block == nil then
            block = { x = rect.x, y = rect.y, right = rect.x + rect.width, bottom = rect.y + rect.height }
        else
            block.x, block.y = math.min(block.x, rect.x), math.min(block.y, rect.y)
            block.right = math.max(block.right, rect.x + rect.width)
            block.bottom = math.max(block.bottom, rect.y + rect.height)
        end
    end
    log(("chat area laid over the reader at %s,%s %sx%s; buttons can go in %s,%s %sx%s; option lines %s,%s %sx%s")
        :format(bounds.x, bounds.y, bounds.width, bounds.height, holder.x, holder.y, holder.width, holder.height,
            block.x, block.y, block.right - block.x, block.bottom - block.y))
    if block.y < holder.y or block.x < holder.x then
        log("some option lines are above or left of where the buttons can go (the box's header): "
            .. "those can't be clicked")
    end
end

-- Lays the game's buttons under the reader's option lines: rects = { option index -> rect } in
-- absolute interface units, at least one; bounds = the reader window, whose place and size the chat
-- area takes. Returns true if they are in place.
function OptionButtons.placeAll(rects, bounds)
    if session == nil or session.unplaceable then return false end
    if session.buttons == nil and session.discoverPoll ~= polls then discover() end
    if session.buttons == nil then return false end -- the box isn't laid out yet
    if session.chain == nil then
        -- Where everything is before anything moves: the layout is worked out from these.
        local any = nil
        for _, button in pairs(session.buttons) do any = button break end
        session.chain = findChain(any)
        if session.chain == nil then
            -- (a box that isn't really laid out: left alone, the game's own box)
            log("no chat area found for the buttons of dialogue interface " .. tostring(session.interfaceID)
                .. "; its buttons stay")
            session.buttons = nil
            session.unplaceable = true
            return false
        end
        session.host = session.chain[#session.chain]
        session.original = {}
        for _, container in ipairs(session.chain) do session.original[container] = globalRect(container) end
    end
    local host, chain, original = session.host, session.chain, session.original

    -- Whether the chat area is still where it was put: compared by the offset and size set on it,
    -- which (unlike its screen position) are current at once.
    local set = session.hostSet
    local sameTarget = set ~= nil and set.targetX == bounds.x and set.targetY == bounds.y
        and set.width == bounds.width and set.height == bounds.height
    local sameRects = samePlacedRects(rects)
    local okNow, inPlace = pcall(function()
        return sameTarget and host.x == set.x and host.y == set.y and host.width == set.width
            and host.height == set.height
    end)
    inPlace = okNow and inPlace
    -- ... and every laid-out button too (the game may lay the box out again just after it opens).
    if inPlace and sameRects then
        for button, set in pairs(session.buttonSet) do
            local okButton, same = pcall(function()
                return button.x == set.x and button.y == set.y
                    and button.width == set.width and button.height == set.height
            end)
            if not (okButton and same) then
                inPlace = false
                break
            end
        end
        if inPlace then return true end
    end

    -- The chat area: the reader window. Each container inside: its old offset from its parent, out to
    -- the parent's far edges.
    local target = { [host] = { x = bounds.x, y = bounds.y, width = bounds.width, height = bounds.height } }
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
    local hostTarget = target[host]

    local ok, err = pcall(function()
        -- Positions are set relative to each parent's target, so they hold even before the game lays
        -- out the moved components, and anchors (kept in the saved state) can't shift them.
        remember(host)
        setGlobalPos(host, hostTarget.x, hostTarget.y)
        host:SetSize(hostTarget.width, hostTarget.height, 0, 0)
        if not showMoved() then host.alpha = 0 end -- still takes clicks; hidden under the reader
        session.hostSet = { x = host.x, y = host.y, width = hostTarget.width, height = hostTarget.height,
            targetX = hostTarget.x, targetY = hostTarget.y }
        for index = #chain - 1, 1, -1 do
            local container, parent = chain[index], target[chain[index + 1]]
            local goal = target[container]
            remember(container)
            place(container, goal.x - parent.x, goal.y - parent.y, goal.width, goal.height)
        end
        local holder = target[chain[1]]
        for index, button in pairs(session.buttons) do
            local rect = rects[index]
            if rect ~= nil then
                remember(button)
                place(button, rect.x - holder.x, rect.y - holder.y, rect.width, rect.height)
                session.buttonSet[button] = {
                    x = rect.x - holder.x, y = rect.y - holder.y, width = rect.width, height = rect.height,
                }
                -- Its artwork has sizes of its own; it fills the button so the two match.
                for _, art in ipairs(artworkOf(button)) do
                    remember(art)
                    place(art, 0, 0, rect.width, rect.height)
                end
                hook(index, button)
                if OptionButtons.debug and session.placedRects == nil then
                    log(("option %d fitted to %dx%d at %d,%d (%d artwork pieces)"):format(index, rect.width,
                        rect.height, rect.x, rect.y, #artworkOf(button)))
                end
            else
                -- Workaround: its line is out of view (scrolled off): shrunk to nothing. Left where the
                -- game has it, it would be in the box laid under the reader, maybe under another
                -- option's line, and a click there would pick it.
                unhook(button)
                remember(button)
                place(button, 0, 0, 0, 0)
                session.buttonSet[button] = { x = 0, y = 0, width = 0, height = 0 }
            end
        end
    end)
    if not ok then
        log("could not place the buttons: " .. tostring(err))
        restoreAll()
        return false
    end
    if OptionButtons.debug then
        if session.placedRects == nil then
            reportFirstPlacement(rects, bounds, target[chain[1]])
        elseif not inPlace and sameRects and sameTarget and not session.reportedMoveBack then
            session.reportedMoveBack = true
            log("the game moved the chat area back; laid it over the reader again (logged once)")
        end
    end
    if not sameRects then session.placedRects = copyRects(rects) end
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
OptionButtons.continueBox = continueBox -- for tests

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
        continueFound = { interfaceID = interfaceID, boxKey = boxKey, tries = 0 }
    end
    if continueFound.button == nil then
        -- (once per capture poll; the first try at once)
        if continueFound.tries >= CONTINUE_TRIES or continueFound.poll == polls then return false end
        continueFound.tries, continueFound.poll = continueFound.tries + 1, polls
        local ok, button = pcall(findContinue, interfaceID)
        continueFound.button = ok and button or nil
        if continueFound.button == nil then
            if continueFound.tries == CONTINUE_TRIES and OptionButtons.debug then
                log("no continue button found in " .. tostring(interfaceID) .. "; its components:")
                dump(interfaceID)
            end
            return false
        end
        if boxKey == "seen" and OptionButtons.debug then
            log("continue button of " .. tostring(interfaceID) .. " laid out before its text was read")
        end
    end
    if session == nil then
        session = { interfaceID = interfaceID, continue = true, saved = {}, hooked = {}, buttonSet = {},
            buttons = { [1] = continueFound.button } }
    end
    continueRects[1] = rect
    return OptionButtons.placeAll(continueRects, bounds)
end

-- The option index of a button laid under the reader, if `control` is one.
function OptionButtons.indexOf(control)
    if session == nil or session.buttons == nil or session.continue then return nil end
    for index, button in pairs(session.buttons) do
        if button == control and session.hooked[button] then return index end
    end
    return nil
end

return OptionButtons
