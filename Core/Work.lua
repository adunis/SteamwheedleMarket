-- GoldCraftForever: heavy work spread over frames, so the game never stalls.
-- ns.Work.Run(key, fn, done): runs fn in a coroutine a few milliseconds per frame. Inside fn,
-- ns.Work.Step() hands the frame back when the time slice is used up (it does nothing when
-- called outside a job, so the same code also runs straight through, e.g. in tests or tooltips).
-- Starting a job with the same key again cancels the old one.
local _, ns = ...

local Work = { jobs = {}, SLICE_MS = 8 }
ns.Work = Work

local now = debugprofilestop or function() return (GetTime and GetTime() or os.clock()) * 1000 end
local sliceStart = 0
local runner

local function Tick()
    for key, job in pairs(Work.jobs) do
        sliceStart = now()
        local ok, err = coroutine.resume(job.co)
        if not ok then
            Work.jobs[key] = nil
            ns.SafeCall("work " .. tostring(key), error, err, 0)
            if job.done then ns.SafeCall("work " .. tostring(key), job.done, false) end
        elseif coroutine.status(job.co) == "dead" then
            Work.jobs[key] = nil
            if job.done then ns.SafeCall("work " .. tostring(key), job.done, true) end
        end
    end
    if not next(Work.jobs) and runner then runner:SetScript("OnUpdate", nil) end
end

function Work.Run(key, fn, done)
    Work.jobs[key] = { co = coroutine.create(fn), done = done }
    if not runner then runner = CreateFrame("Frame") end
    runner:SetScript("OnUpdate", Tick)
end

function Work.Busy(key) return Work.jobs[key] ~= nil end
function Work.Cancel(key) Work.jobs[key] = nil end

function Work.Step()
    local co, main = coroutine.running()
    if not co or main then return end
    local own = false
    for _, job in pairs(Work.jobs) do if job.co == co then own = true; break end end
    if own and now() - sliceStart > Work.SLICE_MS then coroutine.yield() end
end

-- for tests: run every job to the end now
function Work.RunAll(maxTicks)
    local n = 0
    while next(Work.jobs) and n < (maxTicks or 100000) do Tick(); n = n + 1 end
    return n
end
