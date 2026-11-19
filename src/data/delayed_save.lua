-- A save made a moment after the last change rather than on every one (so dragging a slider or a window doesn't
-- write every frame), shared by the history and the settings: DelayedSave.new(save, delay) gives
-- { mark() (something changed), tick(dt) (every frame: saves once delay seconds have gone without a change),
-- flush() (saves now if anything changed) }.

local DelayedSave = {}

function DelayedSave.new(save, delay)
    local saver = { pending = false, since = 0 }
    function saver.mark()
        saver.pending, saver.since = true, 0
    end
    function saver.flush()
        if not saver.pending then return end
        saver.pending = false
        save()
    end
    function saver.tick(dt)
        if not saver.pending then return end
        saver.since = saver.since + dt
        if saver.since >= delay then saver.flush() end
    end
    return saver
end

return DelayedSave
