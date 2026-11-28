-- Work put off to a later frame (src/later.lua).
local Later = require("src/later")

-- Next frame: not on the frame it's asked for (main.lua ticks Later first), on the one after.
local ran = 0
Later.schedule("a", 0, function() ran = ran + 1 end)
Later.onFrame(0.016)
assert(ran == 1, "ran on the next tick")
Later.onFrame(0.016)
assert(ran == 1, "once")
-- After a delay; asked again before then, the wait starts over.
Later.schedule("a", 1, function() ran = ran + 1 end)
Later.onFrame(0.6)
Later.schedule("a", 1, function() ran = ran + 10 end)
Later.onFrame(0.6)
assert(ran == 1, "the wait started over")
Later.onFrame(0.5)
assert(ran == 11, "then the latest run")
-- Cancelled: never run.
Later.schedule("b", 0, function() error("cancelled") end)
Later.cancel("b")
Later.onFrame(1)
-- A job asking for itself again waits for the next tick.
local count = 0
local function again()
    count = count + 1
    if count < 3 then Later.schedule("c", 0, again) end
end
Later.schedule("c", 0, again)
Later.onFrame(0.1)
assert(count == 1, "one per tick")
Later.onFrame(0.1)
Later.onFrame(0.1)
Later.onFrame(0.1)
assert(count == 3, "until it stops asking")

print("ok")
