local H = dofile("tests/hunter/reactive/helpers.lua")
local world = H.new()
local addon = world:loadReactive("Services/ReactiveSpells", "Services/CounterattackOverlay", "Features/ReactiveAbilities")
addon.ReactiveAbilities:Initialize()

local rebuilds = 0
local rebuild = addon.ReactiveSpells.Rebuild
addon.ReactiveSpells.Rebuild = function(...) rebuilds = rebuilds + 1; return rebuild(...) end

for _ = 1, 50 do world:fire("SPELL_DATA_LOAD_RESULT", 424242, true) end
H.equal(rebuilds, 0, "unrelated spell data never rescans the spellbook")

for _ = 1, 50 do world:fire("SPELL_DATA_LOAD_RESULT", 1495, true) end
H.equal(rebuilds, 1, "a repeated load of a tracked spell rescans once")

for _ = 1, 50 do world:fire("SPELL_DATA_LOAD_RESULT", 19306, false) end
H.equal(rebuilds, 1, "failed loads never rescan")

world:fire("SPELLS_CHANGED")
H.equal(rebuilds, 2, "spellbook changes still rescan")
world:fire("SPELL_DATA_LOAD_RESULT", 1495, true)
H.equal(rebuilds, 3, "a spellbook change re-arms tracked spells")
print("hunter reactive load storm: PASS")
