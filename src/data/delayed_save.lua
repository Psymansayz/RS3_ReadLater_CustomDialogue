-- A save made a moment after the last change rather than on every one (so dragging a slider or a window doesn't
-- write every frame), shared by the history and the settings: DelayedSave.new(key, save, delay) gives
-- { mark() (something changed: saved once delay seconds go by without another change), flush() (saved now if
-- anything changed) }. The wait is Later's (key names it there).

local Later = require("src/later")

local DelayedSave = {}

function DelayedSave.new(key, save, delay)
    local saver = { pending = false }
    function saver.flush()
        if not saver.pending then return end
        saver.pending = false
        Later.cancel(key)
        save()
    end
    function saver.mark()
        saver.pending = true
        Later.run(key, delay, saver.flush)
    end
    return saver
end

return DelayedSave
