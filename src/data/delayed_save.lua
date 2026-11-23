-- Saves a moment after the last change instead of on every change, so dragging a slider or a window doesn't write
-- to disk every frame. The history and the settings both use it: mark() says something changed and flush() saves
-- straight away if anything is waiting.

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
