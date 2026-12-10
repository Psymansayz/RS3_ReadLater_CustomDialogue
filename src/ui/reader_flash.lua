-- Flashes whatever leads to the dialogue waiting in the reader while the player can't see it. That can be the
-- Dialogue tab, the scrollbar arrow pointing towards it, or the frame of the separate Dialogue window. With no
-- dialogue waiting, it flashes the Books tab while a page just saved waits there and its book is open in game.

local Settings = require("src/data/settings")
local Documents = require("src/game/documents")
local GameIDs = require("src/game/game_ids")
local State = require("src/ui/reader_state")

local ReaderFlash = {}

-- The flash on the separate Dialogue window's frame, which stops once the player hovers over or clicks the window.
-- Its fields: window, saved (each frame part's own colour), overlay, time, on, and noticed (nil while no flash was
-- wanted lately, true once the player has hovered over or clicked the window).
local windowFlash = {}

-- The sprites that make a tab look like the one currently shown.
local CURRENT_TAB_SPRITES = { left = GameIDs.sprite("RS3_PARENT_TAB_CURRENT_LEFT"),
    middle = GameIDs.sprite("RS3_PARENT_TAB_CURRENT_TILE"), right = GameIDs.sprite("RS3_PARENT_TAB_CURRENT_RIGHT") }
local FLASH_EVERY = 0.5 -- How many seconds a flash stays on, and then off.
local FLASH_COLOUR = 0xFAD794FF
-- The pixels of the waiting panel that must be in view for it to count as seen (all of it when it is shorter).
local MIN_SEEN_HEIGHT = 20
-- The frame and header parts of the separate window that get tinted.
local FLASH_PARTS = { "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft", "bottomRight",
    "headerLeft", "headerRight", "headerTop", "headerFill" }

-- Puts the window's frame back to its own colours, removes the overlay and forgets the window.
local function stopWindowFlash()
    for part, colour in pairs(windowFlash.saved) do part.rgba = colour end
    windowFlash.overlay:Destroy()
    windowFlash.window, windowFlash.saved, windowFlash.overlay, windowFlash.on = nil, nil, nil, false
end

-- Advances a flash's blink, returning whether it just turned on or off.
local function blink(state, dt)
    state.time = state.time + dt
    local on = math.floor(state.time / FLASH_EVERY) % 2 == 0
    if on == state.on then return false end
    state.on = on
    return true
end

-- Flashes the separate window's frame while its dialogue is out of view and the player hasn't noticed it yet.
local function flashWindowFrame(dt, window)
    if window == nil then windowFlash.noticed = nil end -- the flash may start again next time
    local wanted = window ~= nil and not windowFlash.noticed
    if windowFlash.window ~= nil and (not wanted or windowFlash.window ~= window) then stopWindowFlash() end
    if not wanted then return end
    if windowFlash.window == nil then
        windowFlash.window, windowFlash.saved, windowFlash.time, windowFlash.on = window, {}, 0, false
        for _, name in ipairs(FLASH_PARTS) do
            -- The frame's parts are on the window's surface, the header's on the window.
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
    if not blink(windowFlash, dt) then return end
    for part, colour in pairs(windowFlash.saved) do part.rgba = windowFlash.on and FLASH_COLOUR or colour end
end

-- The tab or scrollbar arrow currently flashing.
-- Its fields: component, kind ("tab" or "arrow"), dialogueTab (whether it is the Dialogue tab), colour (its own, to
-- put back), time, on and catcher.
local flash = {}

-- Gives the flashing tab or arrow back its own look.
local function showOwnLook()
    local component = flash.component
    if flash.kind == "tab" then
        component.label.rgba = flash.colour
        -- PrettyUI's own update gives the tab back the sprites for whether it is the open tab.
        State.tabs:_UpdateTab(component)
    else
        component.rgba = flash.colour
    end
end

-- Runs every frame to flash whatever leads to the waiting dialogue or book page while it is out of sight.
function ReaderFlash.onFrame(dt, boxUp)
    -- Nothing to do with no box up, no book page waiting and nothing flashing or remembered.
    if not boxUp and not State.bookWaiting and flash.component == nil and windowFlash.window == nil
        and windowFlash.noticed == nil then
        return
    end
    -- A waiting book page stops waiting once the Books tab is on screen or the book is closed in game.
    if State.bookWaiting and (State.tabOnScreen("books") or not Documents.documentOpen()) then
        State.bookWaiting = false
    end
    -- Choose what to flash: the Dialogue tab when another tab is open, or the scrollbar arrow towards the panel.
    local flashed, kind = nil, nil
    local targetKey = State.targetKey()
    local _, _, shown = State.targetWindow()
    if Settings.dialogueMode() == "reader" and shown and State.flows.dialogue ~= nil and boxUp then
        if targetKey == "reader" and State.openTabKey ~= "dialogue" then
            local index = State.tabIndex("dialogue")
            if index ~= nil then flashed, kind = State.tabs:GetTab(index), "tab" end
        else
            local currentPanel = State.flows.dialogue.currentPanel
            if currentPanel ~= nil then
                local scroll, background = State.flows.dialogue.page._scroll, currentPanel.background
                local top, bottom = scroll.scrollY, scroll.scrollY + scroll.height
                -- How many pixels of the panel's height are in view.
                local seenHeight = math.min(bottom, background.y + background.height) - math.max(top, background.y)
                if seenHeight < math.min(background.height, MIN_SEEN_HEIGHT) then
                    flashed, kind = background.y < top and scroll.upArrow or scroll.downArrow, "arrow"
                end
            end
        end
    end
    -- With no dialogue to flash, the Books tab flashes while a book page waits, if the reader is on screen with
    -- Books as one of its tabs. A page waits only while the Books tab isn't on screen, so it isn't the open tab.
    local reader = State.windowOf("reader")
    local booksIndex = State.bookWaiting and flashed == nil and reader ~= nil and reader.root.hidden ~= true
        and State.tabIndex("books")
    local dialogueTab = kind == "tab"
    if booksIndex then flashed, kind = State.tabs:GetTab(booksIndex), "tab" end
    -- The separate Dialogue window's frame flashes along with its scrollbar arrow, and at no other time.
    local windowToFlash = kind == "arrow" and targetKey == State.separateKey("dialogue")
        and State.windowOf(targetKey) or nil
    flashWindowFrame(dt, windowToFlash)
    -- Put back whatever was flashing if it stopped or something else flashes now.
    if flash.component ~= nil and flash.component ~= flashed then
        if flash.catcher ~= nil then flash.catcher:Destroy() end
        showOwnLook()
        flash = {}
    end
    if flashed == nil then return end
    -- Start a new flash, remembering the colour to put back afterwards.
    if flash.component == nil then
        flash.component, flash.kind, flash.dialogueTab, flash.time, flash.on = flashed, kind, dialogueTab, 0, false
        flash.colour = kind == "tab" and flashed.label.rgba or flashed.rgba
        -- Clicking a flashing arrow scrolls straight to the waiting dialogue.
        -- Extra listeners on PrettyUI's arrow don't fire, so a layer of ours over the arrow takes the click. The
        -- layer is made in the arrow's own parent, so it moves with the window as the arrow does. Raising it there
        -- once is enough to keep it above the arrow, because PrettyUI never raises the arrow.
        if kind == "arrow" then
            local up = flashed == State.flows.dialogue.page._scroll.upArrow
            local catcher = State.PrettyUI.NewComponent(ui.Layer, flashed.parent)
            catcher.clickthrough = false
            catcher:MoveToFront()
            State.bindWheel(catcher, State.flows.dialogue.page)
            catcher:Subscribe(ui.Hook.ONCLICK, function()
                -- The dialogue may have stopped waiting since the flash started.
                local current = State.flows.dialogue.currentPanel
                if current == nil then return false end
                -- The waiting dialogue is the newest, so below the view it is reached at the very bottom, past the
                -- page's bottom margin. A pending scroll with no position goes to the very bottom.
                if up then
                    State.flows.dialogue.pendingScroll = { position = math.max(0, math.floor(current.background.y)) }
                else
                    State.flows.dialogue.pendingScroll = {}
                end
                return false
            end)
            flash.catcher = catcher
        end
    end
    -- Keep the arrow's click catcher over the arrow as the window is resized.
    if flash.catcher ~= nil then
        local catcher = flash.catcher
        if catcher.x ~= flashed.x or catcher.y ~= flashed.y then catcher:SetPos(flashed.x, flashed.y) end
        if catcher.width ~= flashed.width or catcher.height ~= flashed.height then
            catcher:SetSize(flashed.width, flashed.height)
        end
    end
    -- Blink between the flash colour and the tab's or arrow's own look.
    if not blink(flash, dt) then return end
    if not flash.on then
        showOwnLook()
    elseif kind == "arrow" then
        flashed.rgba = FLASH_COLOUR
    else
        -- If the game has no sprite for a part, that part keeps its own look.
        for part, sprite in pairs(CURRENT_TAB_SPRITES) do flashed[part].spriteID = sprite end
        flashed.label.rgba, flashed.label.alpha = FLASH_COLOUR, 1
    end
end

-- Whether the Dialogue tab is flashing.
function ReaderFlash.dialogueTabFlashing()
    return flash.dialogueTab == true
end

-- Forgets the flashes when the windows are destroyed, restoring the separate window's frame since it outlives its page.
function ReaderFlash.forget()
    -- A window already destroyed has no frame to put back.
    if windowFlash.window ~= nil and windowFlash.window.root ~= nil then stopWindowFlash() end
    flash, windowFlash = {}, {}
end

return ReaderFlash
