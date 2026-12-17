local _, addon = ...
-- Temporary diagnostics: times the toolkit's own event and update handlers.
-- Off by default; a disabled wrapper only adds one branch per call.
local Perf = { enabled = false, threshold = 4, stats = {}, started = 0 }
addon.Perf = Perf

local function now()
    return debugprofilestop()
end

local function record(label, ms, kb, nested)
    local entry = Perf.stats[label]
    if not entry then
        entry = { count = 0, total = 0, max = 0, kb = 0, nested = nested }
        Perf.stats[label] = entry
    end

    entry.count = entry.count + 1
    entry.total = entry.total + ms
    if ms > entry.max then entry.max = ms end
    -- A collection during the call makes the delta negative; ignore those.
    if kb > 0 then entry.kb = entry.kb + kb end

    if ms >= Perf.threshold and not nested then
        print(string.format("AFT perf spike: %.1f ms in %s", ms, label))
    end
end

-- The first handler argument is the event name for OnEvent and a number for OnUpdate.
function Perf.Wrap(label, handler)
    return function(self, first, ...)
        if not Perf.enabled then
            return handler(self, first, ...)
        end

        local memory = collectgarbage("count")
        local start = now()
        handler(self, first, ...)
        local ms = now() - start
        record(type(first) == "string" and (label .. " " .. first) or label,
            ms, collectgarbage("count") - memory)
    end
end

-- Times one step inside an already timed handler. Its cost is part of that
-- handler's line, so the report lists it separately and leaves it out of totals.
function Perf.Measure(label, step, ...)
    local memory = collectgarbage("count")
    local start = now()
    step(...)
    record(label, now() - start, collectgarbage("count") - memory, true)
end

-- Call right after creating a frame: every OnEvent/OnUpdate handler set on it
-- afterwards is timed, including handlers that are swapped in and out later.
function Perf.Instrument(frame, label)
    local set = frame.SetScript
    frame.SetScript = function(self, script, handler)
        if type(handler) == "function" then
            if script == "OnEvent" then
                handler = Perf.Wrap(label, handler)
            elseif script == "OnUpdate" then
                handler = Perf.Wrap(label .. " OnUpdate", handler)
            end
        end

        return set(self, script, handler)
    end
end

function Perf.Reset()
    Perf.stats = {}
    Perf.started = now()
end

function Perf.Report()
    local elapsed = now() - Perf.started
    local rows, total, kb = {}, 0, 0
    for label, entry in pairs(Perf.stats) do
        rows[#rows + 1] = { label = label, entry = entry }
        if not entry.nested then
            total = total + entry.total
            kb = kb + entry.kb
        end
    end
    table.sort(rows, function(a, b) return a.entry.total > b.entry.total end)

    print(string.format("AFT perf: %.0f s measured, %.1f ms total (%.2f%% of time), %.0f KB allocated",
        elapsed / 1000, total, elapsed > 0 and total / elapsed * 100 or 0, kb))
    for index = 1, math.min(#rows, 20) do
        local row = rows[index]
        local entry = row.entry
        print(string.format("%d. " .. (entry.nested and "(part) " or "") .. "%s: %d calls, %.1f ms total, %.3f avg, %.1f max, %.0f KB",
            index, row.label, entry.count, entry.total, entry.total / entry.count, entry.max, entry.kb))
    end
    if #rows == 0 then print("No handler calls recorded.") end
end

function Perf.Command(message)
    local command, argument = (message or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if command == "on" then
        if type(debugprofilestop) ~= "function" then
            print("AFT perf: this client has no debugprofilestop timer.")
            return
        end

        local threshold = tonumber(argument)
        if threshold and threshold > 0 then Perf.threshold = threshold end
        Perf.Reset()
        Perf.enabled = true
        print(string.format("AFT perf: on. Spikes of %.1f ms or more are printed; /aft perf report for totals.",
            Perf.threshold))
    elseif command == "off" then
        Perf.enabled = false
        print("AFT perf: off.")
    elseif command == "reset" then
        Perf.Reset()
        print("AFT perf: counters reset.")
    elseif command == "report" then
        Perf.Report()
    else
        print("Use /aft perf on [spike ms] | off | reset | report")
    end
end
