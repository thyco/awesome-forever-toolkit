local H = dofile("tests/helpers.lua")
local world = H.new()
local env = world.env
local clock = 0
local printed = {}
env.debugprofilestop = function() return clock end
env.print = function(text) printed[#printed + 1] = text end
local addon = world:load({"Core/Addon", "Core/Config", "Services/Perf", "Core/Bootstrap"})
local Perf = addon.Perf

local frame = world:newFrame()
local calls = 0
Perf.Instrument(frame, "Demo")
frame:SetScript("OnEvent", function(_, event) calls = calls + 1; clock = clock + (event == "SLOW" and 6 or 1) end)
frame:SetScript("OnUpdate", function() calls = calls + 1 end)
local onEvent, onUpdate = frame:GetScript("OnEvent"), frame:GetScript("OnUpdate")

-- Disabled: handlers still run, nothing is recorded.
onEvent(frame, "FAST")
assert(calls == 1 and next(Perf.stats) == nil)

env.SlashCmdList.AWESOMEFOREVERTOOLKIT("perf on 5")
assert(Perf.enabled and Perf.threshold == 5)
onEvent(frame, "FAST")
onEvent(frame, "SLOW")
onUpdate(frame, 0.1)
assert(calls == 4)
assert(Perf.stats["Demo FAST"].count == 1 and Perf.stats["Demo FAST"].total == 1)
assert(Perf.stats["Demo SLOW"].max == 6)
assert(Perf.stats["Demo OnUpdate"].count == 1)

local spikes = 0
for _, text in ipairs(printed) do
    if text:match("spike") then
        spikes = spikes + 1
        assert(text:match("Demo SLOW"))
    end
end
assert(spikes == 1)

printed = {}
env.SlashCmdList.AWESOMEFOREVERTOOLKIT("perf report")
assert(printed[2]:match("^1%. Demo SLOW"))

-- Nested steps are listed but kept out of the totals and spike output.
Perf.Reset()
printed = {}
Perf.Measure("Step", function(amount) clock = clock + amount end, 9)
assert(Perf.stats["Step"].nested and Perf.stats["Step"].total == 9)
assert(#printed == 0)
env.SlashCmdList.AWESOMEFOREVERTOOLKIT("perf report")
assert(printed[1]:match(" 0%.0 ms total"))
assert(printed[2]:match("^1%. %(part%) Step"))

-- Clearing a script must stay a clear.
frame:SetScript("OnUpdate", nil)
assert(frame:GetScript("OnUpdate") == nil)

env.SlashCmdList.AWESOMEFOREVERTOOLKIT("perf off")
assert(not Perf.enabled)
print("perf: PASS")
