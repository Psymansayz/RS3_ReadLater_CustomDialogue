-- What leads to the dialogue waiting in the reader, flashing while it can't be seen: the Dialogue tab, the scrollbar's
-- arrow towards it, and the separate Dialogue panel's frame.

local OptionButtons = require("src/game/option_buttons")
local GameIDs = require("src/game/game_ids")
local State = require("src/ui/reader_state")
local Reader = State.Reader

local DialogueFlash = {}

-- The separate Dialogue panel's frame (and its header, shown while unlocked) flashes too (tinted gold, in
-- turn) while the dialogue waiting in it is scrolled out of view (own: that panel then, else nil), until
-- the mouse goes over the panel or it's clicked: noticed, they stop, and don't start again until the
-- dialogue's been in view or the box has gone. A see-through layer of ours over the panel notices that
-- (hooks run on see-through layers; clicks still go through it to what's under it). windowFlash: { window,
-- saved = { part -> rgba }, time, on, noticed, overlay }.
local windowFlash = {}

-- A tab drawn as the one shown, flashing (its three parts).
local CURRENT_TAB_SPRITES = { left = GameIDs.sprite("RS3_PARENT_TAB_CURRENT_LEFT"),
    middle = GameIDs.sprite("RS3_PARENT_TAB_CURRENT_TILE"), right = GameIDs.sprite("RS3_PARENT_TAB_CURRENT_RIGHT") }
local FLASH_EVERY, FLASH_COLOUR = 0.5, 0xFAD794FF
-- (the NIS panel's: its frame's sprites are its surface's, its header's its own)
local FLASH_PARTS = { "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft", "bottomRight",
    "headerLeft", "headerRight", "headerTop", "headerFill" }

-- The flashing window's frame back to its own colours and the overlay gone.
local function stopWindowFlash()
    for part, colour in pairs(windowFlash.saved) do part.rgba = colour end
    windowFlash.overlay:Destroy()
end

local function tickWindowFlash(dt, own)
    local window = own and own.window or nil
    if window == nil then windowFlash.noticed = nil end -- (the dialogue seen, or the box gone: may flash again)
    local wanted = window ~= nil and not windowFlash.noticed
    if windowFlash.window ~= nil and (not wanted or windowFlash.window ~= window) then
        stopWindowFlash()
        windowFlash.window, windowFlash.saved, windowFlash.overlay, windowFlash.on = nil, nil, nil, false
    end
    if not wanted then return end
    if windowFlash.window == nil then
        windowFlash.window, windowFlash.saved, windowFlash.time, windowFlash.on = window, {}, 0, false
        for _, name in ipairs(FLASH_PARTS) do
            local part = window.surface[name] or window[name]
            if part ~= nil then windowFlash.saved[part] = part.rgba end
        end
        local overlay = State.PrettyUI.NewComponent(ui.Layer, window.root)
        overlay:SetPos(0, 0)
        overlay:SetSize(0, 0, 1.0, 1.0)
        overlay.clickthrough = true
        local function noticed()
            windowFlash.noticed = true
            return false
        end
        for _, hook in ipairs({ ui.Hook.ONMOUSEOVER, ui.Hook.ONMOUSEREPEAT, ui.Hook.ONCLICK }) do
            overlay:Subscribe(hook, noticed)
        end
        State.bindWheel(overlay, State.dialogueFlow.page) -- (only the arrow's flash, which needs the flow, gets here)
        windowFlash.overlay = overlay
    end
    windowFlash.overlay:MoveToFront()
    windowFlash.time = windowFlash.time + dt
    local on = math.floor(windowFlash.time / FLASH_EVERY) % 2 == 0
    if on == windowFlash.on then return end
    windowFlash.on = on
    for part, colour in pairs(windowFlash.saved) do part.rgba = on and FLASH_COLOUR or colour end
end

-- Puts a flashing thing (a tab, or a scrollbar arrow) back to its own look.
local function unflash(flash)
    if flash.catcher ~= nil then flash.catcher:Destroy() end
    flash.catcher = nil
    local was, colour = flash.thing, flash.colour
    if flash.kind == "tab" then
        was.label.rgba = colour
        State.tabs:_UpdateTab(was)
    else
        was.rgba = colour
    end
    flash.thing, flash.on = nil, false
end

-- Every frame: while the dialogue in progress is picked in the reader's Dialogue tab (or the separate
-- dialogue window) and waits on the game's box, but can't be seen, what leads to it flashes, twice a
-- second: the Dialogue tab (the chosen tab's look, its name in gold) with another tab chosen; the
-- scrollbar's arrow towards it (tinted gold) with its panel scrolled out of view.
-- flash: { thing, kind ("tab" or "arrow"), time, on, colour, catcher }.
local flash = {}

function DialogueFlash.tick(dt, boxUp)
    -- (no box up and nothing flashing, nor noticed to be forgotten: nothing to do)
    if not boxUp and flash.thing == nil and windowFlash.window == nil
        and windowFlash.noticed == nil then
        return
    end
    local thing, kind = nil, nil
    local target, own = Reader.targetKey(), State.separate.dialogue
    local open = State.wantOpen
        and ((target == "reader" and not State.readerClosed)
            or (target == "separate:dialogue" and State.separateShown("dialogue")))
    if open and OptionButtons.enabled and State.dialogueFlow ~= nil and boxUp then
        if target == "reader" and State.openTabKey ~= "dialogue" then
            local index = State.dialogueTabIndex()
            if index ~= nil then thing, kind = State.tabs:GetTab(index), "tab" end
        else
            local livePanel = State.dialogueFlow.livePanel
            if livePanel ~= nil then -- (else nothing waiting in it)
                local scroll, panel = State.dialogueFlow.page._scroll, livePanel.background
                local top, bottom = scroll.scrollY, scroll.scrollY + scroll.height
                local shown = math.min(bottom, panel.y + panel.height) - math.max(top, panel.y)
                if shown < math.min(panel.height, 20) then
                    thing, kind = panel.y < top and scroll.upArrow or scroll.downArrow, "arrow"
                end
            end
        end
    end
    -- (the separate dialogue window's frame too, while its dialogue is scrolled out of view)
    tickWindowFlash(dt, kind == "arrow" and target == "separate:dialogue" and own or nil)
    -- (stopped, or something else flashing now: the one flashing back to its own look)
    if flash.thing ~= nil and flash.thing ~= thing then unflash(flash) end
    if thing == nil then return end
    if flash.thing == nil then
        flash.thing, flash.kind, flash.time, flash.on = thing, kind, 0, false
        flash.colour = kind == "tab" and thing.label.rgba or thing.rgba
        -- A flashing arrow clicked: scrolled straight to the waiting dialogue's panel (all of it in view, from
        -- the side it was on), not by PrettyUI's step.
        -- Workaround: extra listeners on PrettyUI's arrow don't fire; so a layer of our own over the arrow
        -- takes the click (kept over it as it moves; gone with the flash).
        if kind == "arrow" then
            local up = thing == State.dialogueFlow.page._scroll.upArrow
            local catcher = State.PrettyUI.NewComponent(ui.Layer, thing.parent)
            catcher.clickthrough = false
            State.bindWheel(catcher, State.dialogueFlow.page)
            catcher:Subscribe(ui.Hook.ONCLICK, function()
                -- (a render since the flash started may have left nothing waiting)
                local live = State.dialogueFlow.livePanel
                if live == nil then return false end
                local scroll, panel = State.dialogueFlow.page._scroll, live.background
                local position = up and panel.y or panel.y + panel.height - scroll.height
                State.dialogueFlow.follow = { position = math.max(0, math.floor(position)) }
                return false
            end)
            flash.catcher = catcher
        end
    end
    if flash.catcher ~= nil then
        local catcher = flash.catcher
        if catcher.x ~= thing.x or catcher.y ~= thing.y then catcher:SetPos(thing.x, thing.y) end
        if catcher.width ~= thing.width or catcher.height ~= thing.height then
            catcher:SetSize(thing.width, thing.height)
        end
        catcher:MoveToFront()
    end
    flash.time = flash.time + dt
    local on = math.floor(flash.time / FLASH_EVERY) % 2 == 0
    if on == flash.on then return end
    flash.on = on
    if kind == "arrow" then
        thing.rgba = on and FLASH_COLOUR or flash.colour
    elseif on then
        for part, sprite in pairs(CURRENT_TAB_SPRITES) do thing[part].spriteID = sprite end
        thing.label.rgba, thing.label.alpha = FLASH_COLOUR, 1
    else
        thing.label.rgba = flash.colour
        State.tabs:_UpdateTab(thing)
    end
end

-- Whether the Dialogue tab is flashing (for the dialogue waiting in it).
function DialogueFlash.tabFlashing()
    return flash.thing ~= nil and flash.kind == "tab"
end

-- The windows destroyed: the flashes forgotten (their catcher and overlay went with the windows).
-- The separate panel's frame put back to its own colours and its overlay gone: they're on the panel, which
-- outlives its page (the page is let go when the panel is turned off from its ribbon button). The rest was on
-- the page, gone with it.
function DialogueFlash.forget()
    if windowFlash.window ~= nil and windowFlash.window.root ~= nil then stopWindowFlash() end
    flash, windowFlash = {}, {}
end

return DialogueFlash
