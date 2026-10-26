-- Opt-in (Settings > "Replace native dialogue UI"): the reader stands in for the game's dialogue
-- box. While any dialogue box shows, the chat area holding it takes the reader window's place and
-- size, invisible under it (see OptionButtons.cover). And the reader's option lines choose dialogue
-- options with the game's own option buttons, so nothing is sent to the game by the plugin: a
-- click there is a click on the game's button, handled by the game as usual. A box with only a
-- "continue" button has that button laid under the whole of the conversation's panel instead, so a
-- click anywhere on it carries on (OptionButtons.placeContinue).
--
-- A component only shows, and takes clicks, inside its containers, and the options box lives in the
-- chat area. So while the options are picked in the reader, the chat area takes the reader window's
-- exact place and size; every container inside it down to the buttons keeps its offset from its
-- parent (the box's header stays at the top, under the reader's title bar, where buttons can't go)
-- and stretches to its parent's far edges. The chat area is made invisible (so nothing that
-- stretches inside it can be seen), and each option's button is fitted to its option's text. The reader lets clicks through at those lines (see
-- Reader). Everything is put back exactly when the options close, the reader stops showing them,
-- or the setting is turned off.

local TextClean = require("src/text_clean")

local OptionButtons = {}

OptionButtons.enabled = false
OptionButtons.debug = false
-- Debug: leave the moved chat area visible, to see where the game draws it.
OptionButtons.showMoved = false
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
local CONTINUE = { options = {} }

local MAX_SCAN_ID = 80

local MAX_BUTTON_HEIGHT = 48
local LABEL = nil -- ui.ComponentType.LABEL, read when first needed
-- The options box is laid out again after its text arrives, so a match made too early can be
-- incomplete: buttons are only laid out once every option has one (else matching is tried again on
-- the next frame), and laid-out buttons the game moves back are put in place again.
-- A container whose parent covers this much of the screen can be moved anywhere without being cut off.
local SCREEN_FRACTION = 0.9

-- { interfaceID, line, age, buttons = { option index -> control } or nil, saved = { control -> snapshot },
--   chain = containers from the buttons' out to host (the chat area's outermost), placedKey = layout
--   last applied, placed = { option index -> true } }
local session = nil

local function log(message)
    if OptionButtons.debug then print("[read_later] option buttons: " .. message) end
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

-- Placement uses plain offsets from the parent's top-left: SetPos/SetSize with explicit zero
-- anchors, or a component the game anchored to its parent's centre or far edge would shift as the
-- (resized) parent changes. The saved state keeps the original anchors for the restore.
local function place(control, x, y, width, height)
    control:SetPos(x, y, 0, 0, 0, 0)
    if width ~= nil then control:SetSize(width, height, 0, 0) end
end

local function setGlobalPos(control, x, y)
    local parent = control.parent.xyGlobal
    place(control, x - parent.x, y - parent.y)
end

local function union(a, b)
    local x, y = math.min(a.x, b.x), math.min(a.y, b.y)
    return {
        x = x, y = y,
        width = math.max(a.x + a.width, b.x + b.width) - x,
        height = math.max(a.y + a.height, b.y + b.height) - y,
    }
end

local function rectText(r)
    return ("%d,%d %dx%d"):format(r.x, r.y, r.width, r.height)
end

-- Whether `control` sits somewhere inside `container`.
local function isInside(control, container)
    local ok, result = pcall(function()
        local parent = control.parent
        while parent ~= nil do
            if parent == container then return true end
            parent = parent.parent
        end
        return false
    end)
    return ok and result
end

-- Components directly inside a button (its artwork), found once per options box.
local function artworkOf(button)
    session.artwork = session.artwork or {}
    local found = session.artwork[button]
    if found ~= nil then return found end
    found = {}
    for staticID = 0, MAX_SCAN_ID do
        local control = component(session.interfaceID, staticID)
        if control ~= nil and control ~= button then
            local ok, inside = pcall(function() return control.parent == button end)
            if ok and inside then found[#found + 1] = control end
        end
    end
    pcall(function()
        button:IterateDynamicComponents(function(child)
            found[#found + 1] = child
            return false
        end)
    end)
    session.artwork[button] = found
    return found
end

local function hasNamedOp(control)
    local ok, result = pcall(function()
        local ops = control.opConfig
        if ops == nil then return false end
        for index = 1, ops.numOpNames do
            local name = ops:GetOpName(index)
            if name ~= nil and name ~= "" then return true end
        end
        return false
    end)
    return ok and result
end

-- Matches each option to the game's button whose rows hold the middle of the option's label.
-- Under each option of CHOICE_V2 sit five same-sized components (8-12, 13-17, ...): the button and
-- its artwork, all reporting clickthrough, and a dialogue option's "Continue" is a pause-button
-- action, not a named op. So neither flag finds it: the button is the one holding the others (or
-- else the lowest id), preferring ones with named ops where an interface has them.
local function discover()
    LABEL = LABEL or ui.ComponentType.LABEL
    local labels, candidates = {}, {}
    for staticID = 0, MAX_SCAN_ID do
        local control = component(session.interfaceID, staticID)
        if control ~= nil then
            pcall(function()
                if control.visibleGlobal ~= true then return end
                local position = control.xyGlobal
                local entry = { control = control, staticID = staticID, y = position.y, height = control.height }
                if control.type == LABEL then
                    entry.text = TextClean.plain(control.content)
                    labels[#labels + 1] = entry
                elseif control.height <= MAX_BUTTON_HEIGHT then
                    entry.named = hasNamedOp(control)
                    candidates[#candidates + 1] = entry
                end
            end)
        end
    end
    local buttons = {}
    for index, option in ipairs(session.line.options) do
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
                    log("option " .. index .. " -> " .. session.interfaceID .. "/" .. best.staticID)
                else
                    log("option " .. index .. " has no button under it")
                end
                break
            end
        end
    end
    -- Only a complete match counts; while the box is still being laid out, try again next time.
    for index in ipairs(session.line.options) do
        if buttons[index] == nil then
            session.discoverTries = (session.discoverTries or 0) + 1
            if session.discoverTries == 1 then log("not every option has a button yet; trying again") end
            return
        end
    end
    session.buttons = buttons
end

-- The dialogue's chat area while it is laid under the reader (see OptionButtons.cover):
-- { interfaceID, host, saved = snapshot, set = what was applied } or { interfaceID, failed = true }.
local cover = nil

local function sameComponent(a, b)
    local ok, same = pcall(function() return a.interfaceID == b.interfaceID and a.staticID == b.staticID end)
    return ok and same
end

-- The containers to lay over the reader, from the button's own out to the chat area's outermost:
-- the first whose parent covers (nearly) the whole screen, so it can go anywhere uncut. While the
-- chat area is laid under the reader, always out to it: a container inside it is placed from its
-- parent's position, which lags a frame behind the chat area's move (the box showed outside the
-- reader for that frame).
local function findChain(button)
    local okScreen, screen = pcall(function()
        local layer = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
        return { width = layer.width, height = layer.height }
    end)
    if not okScreen then return nil end
    local top = cover ~= nil and cover.host or nil
    if top ~= nil then
        -- Only if the button is inside it.
        local inside = false
        pcall(function()
            local parent = button.parent
            while parent ~= nil and not inside do
                inside = sameComponent(parent, top)
                parent = parent.parent
            end
        end)
        if not inside then top = nil end
    end
    local ok, chain, names = pcall(function()
        local chain, names = {}, {}
        local control = button.parent
        while control ~= nil do
            chain[#chain + 1] = control
            names[#names + 1] = control.interfaceID .. "/" .. control.staticID .. " " .. rectText(globalRect(control))
            if top ~= nil and sameComponent(control, top) then return chain, table.concat(names, " < ") end
            local parent = control.parent
            if top == nil and (parent == nil or (parent.width >= screen.width * SCREEN_FRACTION
                and parent.height >= screen.height * SCREEN_FRACTION)) then
                return chain, table.concat(names, " < ")
            end
            control = parent
        end
        return nil
    end)
    if not ok or chain == nil then return nil end
    log("containers to lay over the reader: " .. names)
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
            return ui.Interfaces:GetComponent(snapshot.interfaceID, snapshot.staticID, snapshot.categoryID, snapshot.dynamicID)
        end
        return ui.Interfaces:GetComponent(snapshot.interfaceID, snapshot.staticID)
    end)
    return ok and control or nil
end

-- Puts a changed component back, unless the game has replaced it since (never restore onto a new one).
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
    if OptionButtons.onWheel ~= nil then
        pcall(function() button:Subscribe(ui.Hook.ONSCROLLWHEEL, WHEEL_HOOK, OptionButtons.onWheel) end)
    end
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
    if OptionButtons.onHover then pcall(OptionButtons.onHover, index, false) end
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
    session.placedKey, session.placed, session.buttonSet, session.buttons = nil, {}, {}, nil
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
            if chain ~= nil then
                local host = chain[#chain]
                local ok, placeable = pcall(function() return host.parent ~= nil end)
                if ok and placeable then return host end
                return nil
            end
        end
    end
    return nil
end

-- Boxes whose chat area can't be found (a box the game opens without showing): left alone, and the
-- box already under the reader stays there, until capture reads one of them as a real box.
local unmovable = {} -- interfaceID -> true

-- A continue box's button found (or not) for the box shown: { key, button, tries }. Forgotten when
-- the box goes: a box opened again has new components, even with the same text (the same NPC
-- greeting again), and the old button is no longer the one on screen.
local continueFound = nil

-- The chat area back where the game had it (the options box's own changes first).
local function uncover()
    continueFound = nil
    if cover == nil then return end
    if cover.host ~= nil then
        if session ~= nil and session.host ~= nil and sameComponent(session.host, cover.host) then restoreAll() end
        putBack(cover.host, cover.saved)
        log("dialogue box back in its own place")
    end
    cover = nil
end

-- Called every frame with the dialogue box on screen (Capture.boxOnScreen), or nil: laid under the
-- reader at once, before capture has read its text (some boxes show their frame a moment before
-- it, and change without text for a moment). Only for a while after capture last read one: a box
-- that stays up without readable text is left alone.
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

-- Called by capture every poll: the dialogue box shown (its interface id), or nil when none is;
-- continue: it is continued (speech or a message, not options); key: what it says.
function OptionButtons.showing(interfaceID, continue, key)
    local wasContinue = showingContinue
    showingInterface, showingContinue, showingKey = interfaceID, interfaceID ~= nil and continue == true, key
    if showingContinue ~= wasContinue and OptionButtons.onContinueChanged then pcall(OptionButtons.onContinueChanged) end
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
    return showingContinue == true
end

-- Continue buttons by interface: seen in game (the speech boxes' is a plain 80x20 layer with no
-- text or op names a plugin can read, so nothing else finds it), and any the game's component names
-- call continue buttons (id.Component ..._CONTINUE...), read once.
local KNOWN_CONTINUE = {
    [1184] = 15, -- CHAT_V2_LEFT (clicked: 1184/15)
    [1191] = 15, -- CHAT_V2_RIGHT (the same layout)
    [1189] = 20, -- OBJBOX_V2 (the same layout, seen in its components)
}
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
                            log("continue button named " .. name .. ": " .. control.interfaceID .. "/" .. control.staticID)
                        end
                    end)
                end
            end
        end)
    end
    return namedContinue[interfaceID]
end

-- The layout of the boxes above: the button drawn by a layer holding its state layers (normal,
-- hover, pressed), and beside it in the same container, the same size and holding nothing, the
-- plain layer that takes the click. Returns that layer, if the box has one.
local function continueByLayout(interfaceID)
    local LAYER = 20 -- ui.ComponentType value of a layer (as the boxes' components report)
    -- Components by "interface/static" (the same component can come back as a different object).
    local function key(control) return control.interfaceID .. "/" .. control.staticID end
    local layers, held = {}, {}
    for staticID = 0, MAX_SCAN_ID do
        local control = component(interfaceID, staticID)
        if control ~= nil then
            pcall(function()
                local parent = control.parent
                local parentKey = parent ~= nil and key(parent) or nil
                if parentKey ~= nil then held[parentKey] = (held[parentKey] or 0) + 1 end
                if control.type == LAYER then
                    layers[#layers + 1] = { control = control, staticID = staticID, key = key(control), parent = parentKey,
                        width = control.width, height = control.height, shown = control.visibleGlobal == true }
                end
            end)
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
-- itself if nothing else holds it).
local function findContinue(interfaceID)
    LABEL = LABEL or ui.ComponentType.LABEL
    local staticID = KNOWN_CONTINUE[interfaceID] or continueByName(interfaceID)
    if staticID ~= nil then
        local control = component(interfaceID, staticID)
        local ok, shown = pcall(function() return control.visibleGlobal == true end)
        if control ~= nil and ok and shown then
            log("continue button: " .. interfaceID .. "/" .. staticID .. " (known)")
            return control
        end
    end
    local prompts, candidates = {}, {}
    for staticID = 0, MAX_SCAN_ID do
        local control = component(interfaceID, staticID)
        if control ~= nil then
            local found = nil
            pcall(function()
                if control.visibleGlobal ~= true then return end
                local ops = control.opConfig
                if ops ~= nil then
                    for index = 1, ops.numOpNames do
                        local name = ops:GetOpName(index)
                        if type(name) == "string" and TextClean.plain(name):lower():find("continue", 1, true) then
                            found = control
                            return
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
            end)
            if found ~= nil then
                log("continue button: " .. interfaceID .. "/" .. staticID .. " (its op)")
                return found
            end
        end
    end
    local laidOut = continueByLayout(interfaceID)
    if laidOut ~= nil then
        log("continue button: " .. interfaceID .. "/" .. laidOut.staticID .. " (by its layout)")
        return laidOut.control
    end
    local prompt = prompts[1]
    if prompt == nil then return nil end
    local middle = prompt.y + prompt.height / 2
    local best = nil
    for _, candidate in ipairs(candidates) do
        if middle >= candidate.y and middle <= candidate.y + candidate.height and isInside(prompt.control, candidate.control)
            and (best == nil or candidate.height < best.height) then
            best = candidate
        end
    end
    best = best or prompt
    log("continue button: " .. interfaceID .. "/" .. best.staticID .. (best == prompt and " (its text)" or " (under its text)"))
    return best.control
end

-- Debug: every component of an interface (statics and their dynamic children), once per interface,
-- to see where a continue button that wasn't found is.
local dumped = {}

local function dump(interfaceID)
    if not OptionButtons.debug or dumped[interfaceID] then return end
    dumped[interfaceID] = true
    local function describe(control, name)
        local ok, text = pcall(function()
            local position = control.xyGlobal
            local ops = {}
            pcall(function()
                local config = control.opConfig
                for index = 1, config.numOpNames do ops[#ops + 1] = tostring(config:GetOpName(index)) end
            end)
            local content = ""
            pcall(function() if control.type == LABEL then content = " '" .. TextClean.plain(control.content) .. "'" end end)
            local parent = ""
            pcall(function() parent = " in " .. control.parent.interfaceID .. "/" .. control.parent.staticID end)
            return ("%s type %s %s %s,%s %sx%s%s ops [%s] clickthrough %s%s"):format(name, tostring(control.type),
                control.visibleGlobal and "shown" or "hidden", tostring(position.x), tostring(position.y),
                tostring(control.width), tostring(control.height), parent, table.concat(ops, ", "),
                tostring(control.clickthrough), content)
        end)
        print("[read_later] option buttons: " .. interfaceID .. " " .. (ok and text or (name .. " unreadable: " .. tostring(text))))
    end
    for staticID = 0, 120 do
        local control = component(interfaceID, staticID)
        if control ~= nil then
            describe(control, tostring(staticID))
            pcall(function()
                local n = 0
                control:IterateDynamicComponents(function(child)
                    n = n + 1
                    describe(child, staticID .. "." .. n)
                    return false
                end)
            end)
        end
    end
end

local CONTINUE_TRIES = 30 -- frames to look for it before giving up on this box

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
    if cover ~= nil and cover.interfaceID ~= interfaceID then
        -- Another box: its chat area found before the one under the reader is let go, so a box that
        -- can't be moved never leaves the screen uncovered.
        local host = not unmovable[interfaceID] and hostOf(interfaceID) or nil
        if host == nil then
            if not unmovable[interfaceID] then
                unmovable[interfaceID] = true
                log("no chat area found for dialogue interface " .. tostring(interfaceID) .. "; the box under the reader stays")
            end
            interfaceID = cover.interfaceID
        elseif cover.host ~= nil and sameComponent(host, cover.host) then
            cover.interfaceID = interfaceID -- the same chat area: it stays where it is
        else
            uncover()
        end
    end
    if cover == nil then
        if unmovable[interfaceID] then return end
        local host = hostOf(interfaceID)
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
    local host, set, key = cover.host, cover.set, rectText(bounds)
    local okNow, inPlace = pcall(function()
        return set ~= nil and set.key == key and host.x == set.x and host.y == set.y
            and host.width == set.width and host.height == set.height
            and (OptionButtons.showMoved or host.alpha == 0)
    end)
    if okNow and inPlace then return end
    -- The reader didn't move, but the box did (or showed again): the game laid it out again. Logged
    -- (a few times per box), to see which boxes the game keeps moving back.
    if set ~= nil and set.key == key then
        cover.movedBack = (cover.movedBack or 0) + 1
        if cover.movedBack <= 5 then
            pcall(function()
                log(("the game moved dialogue box %s back (%d): at %d,%d %dx%d alpha %s, was put at %d,%d %dx%d"):format(
                    tostring(interfaceID), cover.movedBack, host.x, host.y, host.width, host.height, tostring(host.alpha),
                    set.x, set.y, set.width, set.height))
            end)
        end
    end
    local ok, err = pcall(function()
        setGlobalPos(host, bounds.x, bounds.y)
        host:SetSize(bounds.width, bounds.height, 0, 0)
        if not OptionButtons.showMoved then host.alpha = 0 end
        cover.set = { key = key, x = host.x, y = host.y, width = bounds.width, height = bounds.height }
    end)
    if not ok then
        log("could not lay the dialogue box under the reader: " .. tostring(err))
        putBack(host, cover.saved)
        cover = { interfaceID = interfaceID, failed = true }
    elseif set == nil then
        log("dialogue box " .. tostring(interfaceID) .. " laid under the reader at " .. key)
    end
end

-- Called by capture when an options box with `line` opens on interfaceID.
function OptionButtons.begin(interfaceID, line)
    OptionButtons.finish()
    continueFound = nil
    session = { interfaceID = interfaceID, line = line, age = 0, saved = {}, placed = {}, reported = {}, hooked = {},
        buttonSet = {} }
    if OptionButtons.enabled then log("options box opened: " .. #line.options .. " options") end
end

-- Called by capture every server tick while the options box stays open.
function OptionButtons.tick()
    if session ~= nil then session.age = session.age + 1 end
end

-- Puts everything back and forgets the options box. all: the dialogue box under the reader too
-- (on shutdown).
function OptionButtons.finish(all)
    if session ~= nil then
        restoreAll()
        session = nil
    end
    if all then
        showingInterface, showingContinue, continueFound = nil, false, nil
        uncover()
    end
end

-- Whether `line` is the open options box and the setting is on.
function OptionButtons.isOpen(line)
    return OptionButtons.enabled and session ~= nil and session.line == line
end

-- Whether its buttons can be moved now: not once an option is picked. From then on the box is the
-- game's, which must be free to close it and carry on with the dialogue.
function OptionButtons.isLive(line)
    return OptionButtons.isOpen(line) and not session.picked
end

-- Lays the game's buttons under the reader's option lines: rects = { option index -> rect } in
-- absolute interface units; bounds = the reader window, whose place and size the chat area takes.
-- Returns true if they are in place.
function OptionButtons.placeAll(rects, bounds)
    if session == nil or session.unplaceable then return false end
    if session.buttons == nil then discover() end
    if session.buttons == nil then return false end -- the box isn't laid out yet
    local block, parts = nil, {}
    for index, rect in pairs(rects) do
        if session.buttons[index] ~= nil then
            block = block and union(block, rect) or rect
            parts[#parts + 1] = index .. "=" .. rectText(rect)
        end
    end
    if block == nil then
        OptionButtons.clear()
        return false
    end
    table.sort(parts)
    local key = table.concat(parts, ";")

    if bounds == nil then
        OptionButtons.clear()
        return false
    end
    if session.chain == nil then
        -- Where everything is before anything moves: the layout is worked out from these.
        local any = nil
        for _, button in pairs(session.buttons) do any = button break end
        session.chain = findChain(any)
        if session.chain == nil then
            log("no chat area container found")
            return false
        end
        session.host = session.chain[#session.chain]
        -- A box that isn't really laid out (0x0, its chat area outside the interface tree) can't
        -- be moved: it's left alone (the game's own box).
        local okParent, hasParent = pcall(function() return session.host.parent ~= nil and session.host.parent.xyGlobal ~= nil end)
        if not (okParent and hasParent) then
            log("the chat area of dialogue interface " .. tostring(session.interfaceID) .. " has no parent; its buttons stay")
            session.chain, session.buttons = nil, nil
            session.unplaceable = true
            return false
        end
        session.original = {}
        for _, container in ipairs(session.chain) do session.original[container] = globalRect(container) end
        -- (debug: how much room the box takes as the game lays it out in the chat area as it is now, to
        -- size the window it goes under: each option's button, from the chat area's top)
        if OptionButtons.debug and not session.continue then
            pcall(function()
                local top = session.original[session.host]
                local rows = {}
                for index, button in pairs(session.buttons) do
                    local r = globalRect(button)
                    rows[#rows + 1] = ("%d: %d+%d"):format(index, r.y - top.y, r.height)
                end
                table.sort(rows)
                log(("options box in a chat area %dx%d: buttons at %s"):format(top.width, top.height, table.concat(rows, ", ")))
            end)
        end
    end
    local host, chain, original = session.host, session.chain, session.original

    -- The chat area: the reader window. Each container inside: its old offset from its parent, out to
    -- the parent's far edges.
    local target = { [host] = { x = bounds.x, y = bounds.y, width = bounds.width, height = bounds.height } }
    for index = #chain - 1, 1, -1 do
        local container, parentContainer = chain[index], chain[index + 1]
        local o, parentOriginal, parent = original[container], original[parentContainer], target[parentContainer]
        local x = parent.x + (o.x - parentOriginal.x)
        local y = parent.y + (o.y - parentOriginal.y)
        target[container] = {
            x = x, y = y,
            width = math.max(1, parent.x + parent.width - x),
            height = math.max(1, parent.y + parent.height - y),
        }
    end

    -- Whether the chat area is still where it was put: compared by the offset and size set on it,
    -- which (unlike its screen position) are current at once.
    local hostTarget = target[host]
    local set = session.hostSet
    local okNow, inPlace = pcall(function()
        return set ~= nil and host.x == set.x and host.y == set.y and host.width == set.width
            and host.height == set.height and set.target == rectText(hostTarget)
    end)
    inPlace = okNow and inPlace
    -- ... and every laid-out button too (the game may lay the box out again just after it opens).
    if inPlace and key == session.placedKey then
        for button, set in pairs(session.buttonSet) do
            local okButton, same = pcall(function()
                return button.x == set.x and button.y == set.y and button.width == set.width and button.height == set.height
            end)
            if not (okButton and same) then
                inPlace = false
                break
            end
        end
    end
    if inPlace and key == session.placedKey then return true end

    local ok, err = pcall(function()
        -- Positions are set relative to each parent's target, so they hold even before the game lays
        -- out the moved components, and anchors (kept in the saved state) can't shift them.
        remember(host)
        setGlobalPos(host, hostTarget.x, hostTarget.y)
        host:SetSize(hostTarget.width, hostTarget.height, 0, 0)
        if not OptionButtons.showMoved then host.alpha = 0 end -- still takes clicks; hidden under the reader
        session.hostSet = { x = host.x, y = host.y, width = hostTarget.width, height = hostTarget.height,
            target = rectText(hostTarget) }
        for index = #chain - 1, 1, -1 do
            local container, parent = chain[index], target[chain[index + 1]]
            local t = target[container]
            remember(container)
            place(container, t.x - parent.x, t.y - parent.y, t.width, t.height)
        end
        local holder = target[chain[1]]
        for index, button in pairs(session.buttons) do
            local rect = rects[index]
            if rect ~= nil then
                remember(button)
                place(button, rect.x - holder.x, rect.y - holder.y, rect.width, rect.height)
                session.buttonSet[button] = { x = rect.x - holder.x, y = rect.y - holder.y, width = rect.width, height = rect.height }
                -- Its artwork has sizes of its own; it fills the button so the two match.
                for _, art in ipairs(artworkOf(button)) do
                    remember(art)
                    place(art, 0, 0, rect.width, rect.height)
                end
                hook(index, button)
                if not session.reported[index] then
                    session.reported[index] = true
                    log(("option %d fitted to %dx%d at %d,%d (%d artwork pieces)"):format(index, rect.width, rect.height,
                        rect.x, rect.y, #artworkOf(button)))
                end
                session.placed[index] = true
            else
                -- Its line is out of view (scrolled off): shrunk to nothing. Left where the game has it,
                -- it would be in the box laid under the reader, maybe under another option's line,
                -- and a click there would pick it.
                unhook(button)
                remember(button)
                place(button, 0, 0, 0, 0)
                session.buttonSet[button] = { x = 0, y = 0, width = 0, height = 0 }
                session.placed[index] = nil
            end
        end
    end)
    if not ok then
        log("could not place the buttons: " .. tostring(err))
        restoreAll()
        return false
    end
    if session.placedKey == nil then
        log("chat area laid over the reader at " .. rectText(hostTarget) .. "; buttons can go in "
            .. rectText(target[chain[1]]) .. "; option lines " .. rectText(block))
        local holder = target[chain[1]]
        if block.y < holder.y or block.x < holder.x then
            log("some option lines are above or left of where the buttons can go (the box's header): those can't be clicked")
        end
    elseif not inPlace and key == session.placedKey and set ~= nil and set.target == rectText(hostTarget)
        and not session.reportedMoveBack then
        session.reportedMoveBack = true
        log("the game moved the chat area back; laid it over the reader again (logged once)")
    end
    session.placedKey = key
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

-- Called by the reader every frame while the setting is on and nothing else is laid under it: lays
-- the shown continue box's button under rect (the conversation's panel, absolute interface units),
-- bounds being the reader window as for placeAll. nil rect: the button goes back. True if in place.
-- The box to continue: the one capture read, or a new one already on screen that it hasn't read
-- yet (a known continue box, come up since the last read: the game shows the next box up to a
-- server tick before its text is read). Its button goes under the panel at once, so a click just
-- after the box changes isn't lost on the button's own small place. Returns its id and what it says
-- (unread: "seen"), or nil.
local function continueBox()
    if seenSinceShowing and seenInterface ~= nil and seenInterface ~= showingInterface
        and KNOWN_CONTINUE[seenInterface] ~= nil and seenFrames <= EARLY_FRAMES then
        return seenInterface, "seen"
    end
    if showingContinue then return showingInterface, showingKey end
    return nil
end
OptionButtons.continueBox = continueBox -- for tests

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
    local key = tostring(interfaceID) .. "\n" .. tostring(boxKey)
    if continueFound == nil or continueFound.key ~= key then
        -- A new box: its button looked for again (the game may have made new components).
        endContinue()
        continueFound = { key = key, tries = 0 }
    end
    if continueFound.button == nil then
        if continueFound.tries >= CONTINUE_TRIES then return false end
        continueFound.tries = continueFound.tries + 1
        continueFound.button = findContinue(interfaceID)
        if continueFound.button == nil then
            if continueFound.tries == CONTINUE_TRIES then
                log("no continue button found in " .. tostring(interfaceID) .. "; its components:")
                dump(interfaceID)
            end
            return false
        end
        if boxKey == "seen" then log("continue button of " .. tostring(interfaceID) .. " laid out before its text was read") end
    end
    if session == nil then
        session = { interfaceID = interfaceID, line = CONTINUE, continue = true, age = 0, saved = {}, placed = {},
            reported = {}, hooked = {}, buttonSet = {}, buttons = { [1] = continueFound.button } }
    end
    return OptionButtons.placeAll({ [1] = rect }, bounds)
end

-- The option index of a button laid under the reader, if `control` is one.
function OptionButtons.indexOf(control)
    if session == nil or session.buttons == nil or session.continue then return nil end
    for index, button in pairs(session.buttons) do
        if button == control and session.placed[index] then return index end
    end
    return nil
end

return OptionButtons
