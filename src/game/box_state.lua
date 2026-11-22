-- Whether one of the game's dialogue boxes is on screen, and for how long none has been: worked out once per frame
-- (main.lua's Draw, BoxState.update, from Capture.boxOnScreen) and read by everything that follows the box.

local BoxState = {}

-- How long a window shown with the game's dialogue box stays after the box goes (the current dialogue's window, the
-- chat head panels), so it doesn't blink between one box and the next.
BoxState.HIDE_DELAY = 0.15

BoxState.onScreen = nil -- the interface id of the box on screen this frame, or nil
BoxState.goneFor = math.huge -- seconds since a box was last on screen (0 while one is)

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
