local H = dofile("tests/helpers.lua")
local world = H.new()
local addon = world:load({"Core/Addon", "Core/Config", "Services/Client"})
local Client = addon.Client

Client.spellbook = { [100] = true, [101] = true }
local filter = Client.NewSpellLoadFilter({ [7] = true })

assert(filter.Accept(100, true) == true, "first load of a spellbook spell rebuilds")
assert(filter.Accept(100, true) == false, "a repeated load of the same spell is ignored")
assert(filter.Accept(101, false) == false, "a failed load is ignored")
assert(filter.Accept(101, true) == true, "a failed load does not consume the spell")
assert(filter.Accept(999, true) == false, "an unrelated spell is ignored")
assert(filter.Accept(7, true) == true, "a seed outside the spellbook rebuilds once")
assert(filter.Accept(7, true) == false)
assert(filter.Accept(nil, nil) == true, "an event without a payload stays conservative")

filter.Reset()
assert(filter.Accept(100, true) == true, "a spellbook change allows one more rebuild per spell")
print("spell load filter: PASS")
