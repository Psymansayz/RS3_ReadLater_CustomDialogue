-- Flashes whatever leads to the dialogue waiting in the reader while the player can't see it. That can be the
-- Dialogue tab, the scrollbar arrow pointing towards it, or the frame of the separate Dialogue panel.

local Settings = require("src/data/settings")
local GameIDs = require("src/game/game_ids")
local State = require("src/ui/reader_state")

local DialogueFlash = {}

-- The flash on the separate Dialogue panel's frame, which stops once the player hovers over or clicks the panel.
local windowFlash = {}

-- The sprites that make a tab look like the one currently shown.
local CURRENT_TAB_SPRITES = { left = GameIDs.sprite("RS3_PARENT_TAB_CURRENT_LEFT"),
    middle = GameIDs.sprite("RS3_PARENT_TAB_CURRENT_TILE"), right = GameIDs.sprite("RS3_PARENT_TAB_CURRENT_RIGHT") }
local FLASH_EVERY, FLASH_COLOUR = 0.5, 0xFAD794FF
-- The pixels of the waiting panel that must be in view for it to count as seen (all of it when it is shorter).
local MIN_SEEN_HEIGHT = 20
-- The frame and header parts of the panel that get tinted.
local FLASH_PARTS = { "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft", "bottomRight",
    "headerLeft", "headerRight", "headerTop", "headerFill" }

-- Puts the panel's frame back to its own colours, removes the overlay and forgets the panel.
local function stopWindowFlash()
    for part, colour in pairs(windowFlash.saved) do part.rgba = colour end
    windowFlash.overlay:Destroy()
    windowFlash.window, windowFlash.saved, windowFlash.overlay, windowFlash.on = nil, nil, nil, false
end

-- Flashes the separate panel's frame while its dialogue is out of view and the player hasn't noticed it yet.
local function tickWindowFlash(dt, own)
    local window = own and own.window or nil
    if window == nil then windowFlash.noticed = nil end -- the flash may start again next time
    local wanted = window ~= nil and not windowFlash.noticed
    if windowFlash.window ~= nil and (not wanted or windowFlash.window ~= window) then
        stopWindowFlash()
    end
    if not wanted then return end
    if windowFlash.window == nil then
        windowFlash.window, windowFlash.saved, windowFlash.time, windowFlash.on = window, {}, 0, false
        for _, name in ipairs(FLASH_PARTS) do
            local part = window.surface[name] or window[name]
            windowFlash.saved[part] = part.rgba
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
        State.bindWheel(overlay, State.flows.dialogue.page)
        windowFlash.overlay = overlay
    end
    windowFlash.overlay:MoveToFront()
    windowFlash.time = windowFlash.time + dt
    local on = math.floor(windowFlash.time / FLASH_EVERY) % 2 == 0
    if on == windowFlash.on then return end
    windowFlash.on = on
    for part, colour in pairs(windowFlash.saved) do part.rgba = on and FLASH_COLOUR or colour end
end

-- Puts a flashing tab or scrollbar arrow back to its own look.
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

-- The tab or scrollbar arrow currently flashing.
local flash = {}

-- Runs every frame to flash whatever leads to the waiting dialogue while it is out of sight.
function DialogueFlash.tick(dt, boxUp)
    -- Nothing to do with no box up and nothing flashing or remembered.
    if not boxUp and flash.thing == nil and windowFlash.window == nil
        and windowFlash.noticed == nil then
        return
    end
    -- Choose what to flash: the Dialogue tab when another tab is open, or the scrollbar arrow towards the panel.
    local thing, kind = nil, nil
    local target, own = State.targetKey(), State.windows["separate:dialogue"]
    local _, _, shown = State.liveTarget()
    local open = target ~= "active" and shown
    if open and Settings.replacing() and State.flows.dialogue ~= nil and boxUp then
        if target == "reader" and State.openTabKey ~= "dialogue" then
            local index = State.dialogueTabIndex()
            if index ~= nil then thing, kind = State.tabs:GetTab(index), "tab" end
        else
            local livePanel = State.flows.dialogue.livePanel
            if livePanel ~= nil then -- otherwise nothing is waiting in it
                local scroll, panel = State.flows.dialogue.page._scroll, livePanel.background
                local top, bottom = scroll.scrollY, scroll.scrollY + scroll.height
                local visible = math.min(bottom, panel.y + panel.height) - math.max(top, panel.y)
                if visible < math.min(panel.height, MIN_SEEN_HEIGHT) then
                    thing, kind = panel.y < top and scroll.upArrow or scroll.downArrow, "arrow"
                end
            end
        end
    end
    tickWindowFlash(dt, kind == "arrow" and target == "separate:dialogue" and own or nil)
    -- Put back whatever was flashing if it stopped or something else flashes now.
    if flash.thing ~= nil and flash.thing ~= thing then unflash(flash) end
    if thing == nil then return end
    -- Start a new flash, remembering the colour to put back afterwards.
    if flash.thing == nil then
        flash.thing, flash.kind, flash.time, flash.on = thing, kind, 0, false
        flash.colour = kind == "tab" and thing.label.rgba or thing.rgba
        -- Clicking a flashing arrow scrolls straight to the waiting dialogue.
        -- Extra listeners on PrettyUI's arrow don't fire, so a layer of ours over the arrow takes the click. It is
        -- raised once in the arrow's own parent, since PrettyUI never moves the arrow and the window carries both.
        if kind == "arrow" then
            local up = thing == State.flows.dialogue.page._scroll.upArrow
            local catcher = State.PrettyUI.NewComponent(ui.Layer, thing.parent)
            catcher.clickthrough = false
            catcher:MoveToFront()
            State.bindWheel(catcher, State.flows.dialogue.page)
            catcher:Subscribe(ui.Hook.ONCLICK, function()
                -- The dialogue may have stopped waiting since the flash started.
                local live = State.flows.dialogue.livePanel
                if live == nil then return false end
                -- The waiting dialogue is the newest, so below the view it is reached at the very bottom, past the
                -- page's bottom margin.
                State.flows.dialogue.follow = up and { position = math.max(0, math.floor(live.background.y)) }
                    or { toBottom = true }
                return false
            end)
            flash.catcher = catcher
        end
    end
    -- Keep the arrow's click catcher over the arrow as the window is resized.
    if flash.catcher ~= nil then
        local catcher = flash.catcher
        if catcher.x ~= thing.x or catcher.y ~= thing.y then catcher:SetPos(thing.x, thing.y) end
        if catcher.width ~= thing.width or catcher.height ~= thing.height then
            catcher:SetSize(thing.width, thing.height)
        end
    end
    -- Blink between the flash colour and the tab's or arrow's own look.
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

-- Whether the Dialogue tab is flashing.
function DialogueFlash.tabFlashing()
    return flash.thing ~= nil and flash.kind == "tab"
end

-- Forgets the flashes when the windows are destroyed, restoring the separate panel's frame since it outlives its page.
function DialogueFlash.forget()
    if windowFlash.window ~= nil and windowFlash.window.root ~= nil then stopWindowFlash() end
    flash, windowFlash = {}, {}
end

return DialogueFlash
