-- Tracks the dialogue box on screen, how long since one was up, and how recent the last server tick is.

local BoxState = {}

-- How long windows shown with a dialogue box stay after it goes, so they don't blink between one box and the next.
local HIDE_DELAY = 0.15

-- Boxes only appear just after a server tick, so with no box up they are looked for only in the next few frames.
local TICK_FRAMES = 8

BoxState.onScreen = nil -- The interface id of the box on screen this frame.
local goneFor = math.huge -- seconds since a box was last on screen
BoxState.seconds = 0 -- Seconds since the plugin started, for timeouts that mustn't depend on the frame rate.

local framesSinceTick = math.huge

function BoxState.serverTick()
    framesSinceTick = 0
end

function BoxState.newFrame()
    framesSinceTick = framesSinceTick + 1
end

-- Whether this frame comes soon enough after a server tick for the game to be changing its boxes.
function BoxState.nearTick()
    return framesSinceTick <= TICK_FRAMES
end

-- Records the box on screen this frame.
function BoxState.setOnScreen(onScreen, dt)
    BoxState.onScreen = onScreen
    BoxState.seconds = BoxState.seconds + dt
    goneFor = onScreen ~= nil and 0 or goneFor + dt
end

-- Whether a box is up or went only a moment ago.
function BoxState.recentlyUp()
    return goneFor < HIDE_DELAY
end

return BoxState
