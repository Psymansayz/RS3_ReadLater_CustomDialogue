-- Runs work a number of seconds later, counted down every frame from main.lua's Draw. Delayed saves, window rebuilds
-- outside a click, search boxes closing and cache clean-up all wait here, so a frame with nothing waiting does no
-- other checks.

local Later = {}

local jobs = {} -- Waiting jobs by key, each with its seconds left and the function to run.

-- Schedules a function to run after a delay, restarting the wait if the same key is already waiting.
function Later.schedule(key, seconds, job)
    local waiting = jobs[key]
    if waiting == nil then
        jobs[key] = { secondsLeft = seconds, run = job }
    else
        waiting.secondsLeft, waiting.run = seconds, job
    end
end

function Later.cancel(key)
    jobs[key] = nil
end

function Later.tick(dt)
    if next(jobs) == nil then return end
    local due = nil
    for key, job in pairs(jobs) do
        job.secondsLeft = job.secondsLeft - dt
        if job.secondsLeft <= 0 then
            due = due or {}
            due[#due + 1] = key
        end
    end
    if due == nil then return end
    -- Each job is removed before it runs, so a failing job doesn't repeat and a job can schedule itself again.
    for _, key in ipairs(due) do
        local waiting = jobs[key]
        if waiting ~= nil and waiting.secondsLeft <= 0 then
            jobs[key] = nil
            waiting.run()
        end
    end
end

return Later
