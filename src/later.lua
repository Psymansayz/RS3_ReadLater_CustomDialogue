-- Work put off to a later frame: run once so many seconds have passed (0: on the next frame), counted on main.lua's
-- Draw (Later.tick). The delayed saves, the windows and the Settings page made again outside a click, the search boxes
-- closing a moment after they're emptied and the search cache dropped when unused all wait here, so a frame with
-- nothing waiting checks nothing else.

local Later = {}

local jobs = {} -- key -> { left (seconds), run }

-- run(), once seconds have passed. Asked again under the same key before then, the wait starts over (with this run).
function Later.run(key, seconds, run)
    local job = jobs[key]
    if job == nil then
        jobs[key] = { left = seconds, run = run }
    else
        job.left, job.run = seconds, run
    end
end

function Later.cancel(key)
    jobs[key] = nil
end

function Later.tick(dt)
    if next(jobs) == nil then return end
    local due = nil
    for key, job in pairs(jobs) do
        job.left = job.left - dt
        if job.left <= 0 then
            due = due or {}
            due[#due + 1] = key
        end
    end
    if due == nil then return end
    -- (each forgotten before it runs, so one that fails isn't run again, and one can ask for itself again)
    for _, key in ipairs(due) do
        local job = jobs[key]
        if job ~= nil and job.left <= 0 then
            jobs[key] = nil
            job.run()
        end
    end
end

return Later
