-- Tracks the dialogue box on screen and what capture read in it, how long since one was up, and how recent the last
-- server tick is.

local BoxState = {}

-- How long windows shown with a dialogue box stay after it goes, so they don't blink between one box and the next.
local HIDE_DELAY = 0.15

-- Boxes only appear just after a server tick, so with no box up they are looked for only in the next few frames.
local TICK_FRAMES = 8

BoxState.onScreen = nil -- The interface id of the box on screen this frame.
local goneFor = math.huge -- seconds since a box was last on screen
BoxState.seconds = 0 -- Seconds since the plugin started, for timeouts that mustn't depend on the frame rate.

-- The box whose text capture read this frame, whether it waits to be continued, and what it says. A box can be on
-- screen for a while before its text can be read.
BoxState.readInterface, BoxState.readContinue, BoxState.readSignature = nil, false, nil
BoxState.readVersion = 0 -- Counts each change of the box read or of what it says.
-- Set by src/ui/reader.lua, and called when the box read starts or stops being one to continue.
BoxState.onContinueChanged = nil
local lastContinue = false -- whether the last box read waited to be continued

-- Some boxes show before their text can be read, so for a while a box on screen is handled before it is read.
local EARLY_SECONDS = 5
local unreadSince = 0 -- when the box on screen appeared or was last read

local framesSinceTick = math.huge -- frames since the last server tick, starting as if it was long ago

-- Notes a server tick.
function BoxState.onServerTick()
    framesSinceTick = 0
end

-- Counts a frame since the last server tick.
function BoxState.newFrame()
    framesSinceTick = framesSinceTick + 1
end

-- Whether this frame comes soon enough after a server tick for the game to be changing its boxes.
function BoxState.nearTick()
    return framesSinceTick <= TICK_FRAMES
end

-- Records the box on screen this frame, by its interface id or nil with none. dt is the seconds since the last
-- frame, which this also adds to the plugin's clock.
function BoxState.setOnScreen(onScreen, dt)
    BoxState.seconds = BoxState.seconds + dt
    -- A different box starts its early time afresh.
    if onScreen ~= BoxState.onScreen then unreadSince = BoxState.seconds end
    BoxState.onScreen = onScreen
    goneFor = onScreen ~= nil and 0 or goneFor + dt
end

-- Whether a box is up or went only a moment ago.
function BoxState.recentlyUp()
    return goneFor < HIDE_DELAY
end

-- Records the box capture read this frame, or nil when it could read none. continue says whether it waits to be
-- continued, and signature what it says.
function BoxState.setRead(interfaceID, continue, signature)
    continue = continue == true
    if interfaceID ~= BoxState.readInterface or signature ~= BoxState.readSignature then
        BoxState.readVersion = BoxState.readVersion + 1
    end
    local wasContinue = BoxState.readContinue
    BoxState.readInterface, BoxState.readContinue, BoxState.readSignature = interfaceID, continue, signature
    -- A box that was read is remembered for when it goes, and its early time starts again from now.
    if interfaceID ~= nil then
        lastContinue = continue
        unreadSince = BoxState.seconds
    end
    if continue ~= wasContinue then BoxState.onContinueChanged() end
end

-- Whether the box on screen is one to continue, which lasts while a box that has gone is kept up a moment, so our
-- continue buttons hide with the box.
function BoxState.continueShowing()
    return BoxState.readContinue or (BoxState.readInterface == nil and lastContinue and BoxState.recentlyUp())
end

-- Whether the box on screen appeared, or was last read, recently enough to be handled before its text is read.
function BoxState.withinEarlyTime()
    return BoxState.seconds - unreadSince <= EARLY_SECONDS
end

return BoxState
