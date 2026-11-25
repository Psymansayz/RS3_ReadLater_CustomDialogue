-- Tracks whether one of the game's dialogue boxes is on screen, and for how long none has been. It is worked out once
-- per frame and read by everything that follows the box.

local BoxState = {}

-- How long windows shown with a dialogue box stay after it goes, so they don't blink between one box and the next.
BoxState.HIDE_DELAY = 0.15

-- Boxes only appear just after a server tick, so with no box up they are looked for only in the next few frames.
BoxState.TICK_FRAMES = 8

BoxState.onScreen = nil -- the interface id of the box on screen this frame, or nil
BoxState.goneFor = math.huge -- seconds since a box was last on screen

local framesSinceTick = math.huge

function BoxState.serverTick()
    framesSinceTick = 0
end

function BoxState.newFrame()
    framesSinceTick = framesSinceTick + 1
end

-- Whether this frame comes soon enough after a server tick for the game to be changing its boxes.
function BoxState.nearTick()
    return framesSinceTick <= BoxState.TICK_FRAMES
end

-- Whether to look for a box this frame.
function BoxState.lookNow()
    return BoxState.onScreen ~= nil or BoxState.nearTick()
end

-- Records the box on screen this frame, or nil.
function BoxState.setOnScreen(onScreen, dt)
    BoxState.onScreen = onScreen
    BoxState.goneFor = onScreen ~= nil and 0 or BoxState.goneFor + dt
end

-- Whether a box is up or went only a moment ago.
function BoxState.recentlyUp()
    return BoxState.goneFor < BoxState.HIDE_DELAY
end

return BoxState
