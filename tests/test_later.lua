-- Work put off to a later frame (src/later.lua), and the delayed saves made on it (src/data/delayed_save.lua).
local Later = require("src/later")
local DelayedSave = require("src/data/delayed_save")

-- Next frame: not on the frame it's asked for (main.lua ticks Later first), on the one after.
local ran = 0
Later.run("a", 0, function() ran = ran + 1 end)
Later.tick(0.016)
assert(ran == 1, "ran on the next tick")
Later.tick(0.016)
assert(ran == 1, "once")
-- After a delay; asked again before then, the wait starts over.
Later.run("a", 1, function() ran = ran + 1 end)
Later.tick(0.6)
Later.run("a", 1, function() ran = ran + 10 end)
Later.tick(0.6)
assert(ran == 1, "the wait started over")
Later.tick(0.5)
assert(ran == 11, "then the latest run")
-- Cancelled: never run.
Later.run("b", 0, function() error("cancelled") end)
Later.cancel("b")
Later.tick(1)
-- A job asking for itself again waits for the next tick.
local count = 0
local function again()
    count = count + 1
    if count < 3 then Later.run("c", 0, again) end
end
Later.run("c", 0, again)
Later.tick(0.1)
assert(count == 1, "one per tick")
Later.tick(0.1)
Later.tick(0.1)
Later.tick(0.1)
assert(count == 3, "until it stops asking")

-- Delayed saves: once the delay goes by without another change; flushed at once; nothing to flush, nothing saved.
local saves = 0
local saver = DelayedSave.new("test save", function() saves = saves + 1 end, 3)
saver.mark()
Later.tick(2)
saver.mark()
Later.tick(2)
assert(saves == 0, "still changing")
Later.tick(1.5)
assert(saves == 1, "saved once quiet")
saver.mark()
saver.flush()
assert(saves == 2, "flushed")
Later.tick(5)
saver.flush()
assert(saves == 2, "nothing more to save")
print("ok")
