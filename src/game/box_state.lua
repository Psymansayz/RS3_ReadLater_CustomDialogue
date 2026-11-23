-- Whether one of the game's dialogue boxes is on screen, and for how long none has been: worked out once per frame
-- (main.lua's Draw, BoxState.update, from Capture.boxOnScreen) and read by everything that follows the box.

local BoxState = {}

-- How long a window shown with the game's dialogue box stays after the box goes (the current dialogue's window, the
-- chat head panels), so it doesn't blink between one box and the next.
BoxState.HIDE_DELAY = 0.15

-- The server opens and changes the boxes: seen in game, every box appeared or turned into another on the first frame
-- after a server tick. So with no box up, the boxes are only looked for in the frames just after one (TICK_FRAMES of
-- them, in case a high frame rate draws a frame before the game has shown the box). A box can go at any frame (a
-- pick takes it away), so while one is up it's looked at every frame.
BoxState.TICK_FRAMES = 8

BoxState.onScreen = nil -- the interface id of the box on screen this frame, or nil
BoxState.goneFor = math.huge -- seconds since a box was last on screen (0 while one is)

local framesSinceTick = math.huge -- frames drawn since the last server tick (1 on the first frame after it)

-- Called on every server tick.
function BoxState.serverTick()
    framesSinceTick = 0
end

-- Called at the start of every frame.
function BoxState.newFrame()
    framesSinceTick = framesSinceTick + 1
end

-- Whether this frame is one of the TICK_FRAMES after a server tick (when the game changes its boxes).
function BoxState.nearTick()
    return framesSinceTick <= BoxState.TICK_FRAMES
end

-- Whether to look for a box this frame: just after a server tick, or with a box up (to see it go).
function BoxState.lookNow()
    return BoxState.onScreen ~= nil or BoxState.nearTick()
end

-- Called every frame (dt: seconds since the last) with the box on screen now, or nil.
function BoxState.update(onScreen, dt)
    BoxState.onScreen = onScreen
    BoxState.goneFor = onScreen ~= nil and 0 or BoxState.goneFor + dt
end

-- Whether a box is up, or was HIDE_DELAY ago.
function BoxState.recentlyUp()
    return BoxState.goneFor < BoxState.HIDE_DELAY
end

return BoxState
