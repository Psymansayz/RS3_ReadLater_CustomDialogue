-- Runs work a number of seconds later, counted down every frame from main.lua's Draw. Delayed saves, window rebuilds
-- outside a click, search boxes closing and cache clean-up all wait here, so a frame with nothing waiting does no
-- other checks.

local Later = {}

local jobs = {} -- Waiting jobs by key, each with its seconds left and the function to run.

-- Schedules a function to run after a delay, restarting the wait if the same key is already waiting.
function Later.schedule(key, seconds, job)
    jobs[key] = { secondsLeft = seconds, run = job }
end

-- Drops a waiting job, and does nothing when none is waiting under the key.
function Later.cancel(key)
    jobs[key] = nil
end

-- Counts every waiting job down by the frame's seconds and runs the ones whose wait is over.
function Later.onFrame(dt)
    -- The due jobs' keys are collected first, since a job that runs may schedule or cancel others.
    local due = nil
    for key, job in pairs(jobs) do
        job.secondsLeft = job.secondsLeft - dt
        if job.secondsLeft <= 0 then
            due = due or {}
            due[#due + 1] = key
        end
    end
    if due == nil then return end
    -- If a job fails, it doesn't repeat, because each is removed before it runs, which also lets it schedule itself
    -- again. A job that an earlier one cancelled or scheduled again this frame is skipped.
    for _, key in ipairs(due) do
        local waiting = jobs[key]
        if waiting ~= nil and waiting.secondsLeft <= 0 then
            jobs[key] = nil
            waiting.run()
        end
    end
end

return Later
