local H = dofile("tests/warrior/helpers.lua")

local world = H.new()
world.time = 100
world.stanceID = 19
world.opening = 0
world.env.AwesomeForeverToolkitDB.warrior = { overpowerBar = 1, overpowerButton = 1, revengeBar = 1, revengeButton = 2 }
world.usable = {}
local button = world:newFrame()
world.env.ActionButton1 = button
local revengeButton = world:newFrame()
world.env.ActionButton2 = revengeButton
world.env.GetShapeshiftFormID = function() return world.stanceID end
world.env.UnitPower = function(_, kind) return kind == 4 and world.opening or 0 end
world.env.Enum = { SpellBookSpellBank = { Player = 0 }, SpellBookItemType = { Spell = 1 } }
world.env.C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = 2 } end,
    GetSpellBookItemInfo = function(index) return { itemType = 1, isPassive = false, isOffSpec = false, spellID = index == 1 and 7384 or 6572 } end,
}
world.env.C_Spell.GetSpellInfo = function(id) return id == 7384 and { name = "Overpower" } or id == 6572 and { name = "Revenge" } or nil end
world.env.C_Spell.IsSpellUsable = function(id) return world.usable[id] == true, false end
world.env.C_Spell.GetSpellCooldown = function() return { startTime = 0, duration = 0, isActive = false, isEnabled = true } end
world.env.C_SpellActivationOverlay = { IsSpellOverlayed = function() return false end }

local addon = world:loadManifest()
world:fire("PLAYER_LOGIN")
local timer = addon.OverpowerTimer
assert(timer, "OverpowerTimer must load")
local entry = timer.entries.overpower[button]
assert(entry, "the bar is created with the glow, outside combat")
assert(not entry.frame.visible, "no opening, no bar")
H.equal(entry.vertical, true, "the default edge is a vertical one")
local point = entry.frame.point
assert(point[1] == "BOTTOMLEFT" and point[2] == button and point[3] == "BOTTOMLEFT" and point[4] == 2 and point[5] == 2,
    "the bar sits inside the button's left edge")

local function frame() entry.frame.scripts.OnUpdate(entry.frame, 0.1) end

-- Preview: the bar drains with the three-second glow preview, with no opening needed.
local ok = addon.ReactiveAbilities:Preview("overpower")
H.equal(ok, true)
H.equal(entry.frame.visible, true, "the preview shows the bar with the glow")
H.equal(timer:Remaining("overpower"), 3)
world.time = 101.5
frame()
H.equal(entry.fraction, 0.5, "the preview bar drains over the preview")
world.time = 103.1
world:tick(0.2)
H.equal(entry.frame.visible, false, "the bar leaves with the preview")
H.equal(timer:Remaining("overpower"), 0)
world.time = 100

world.opening = 1
world:fire("UNIT_POWER_UPDATE", "player")
H.equal(world.glowActive[button], true, "the opening glows in Berserker Stance")
H.equal(entry.frame.visible, true, "the bar appears with the glow")
H.equal(timer:Remaining("overpower"), 5, "a new opening starts the full window")
H.equal(table.concat(entry.color, ","), "1.0,0.0,0.0", "the bar takes the Berserker Stance glow color")

world.time = 102
frame()
H.equal(timer:Remaining("overpower"), 3)
H.equal(entry.fraction, 0.6, "the bar drains with the window")

-- The glow follows the game's real signal; the bar is only an estimate.
world.time = 105.5
frame()
H.equal(entry.frame.visible, false, "an expired estimate hides the bar")
world:fire("UNIT_POWER_UPDATE", "player")
H.equal(world.glowActive[button], true, "the glow stays while the game still reports the opening")
H.equal(entry.frame.visible, false)

world.opening = 0
world:fire("UNIT_POWER_UPDATE", "player")
H.equal(world.glowActive[button], false)
H.equal(timer:LastWindow("overpower"), 5.5, "the real window length is remembered for calibration")

world.time = 110
world.opening = 1
world:fire("UNIT_POWER_UPDATE", "player")
H.equal(timer:Remaining("overpower"), 5, "the next opening starts a fresh window")
H.equal(entry.frame.visible, true)

addon.Config.Set("overpowerTimerSeconds", 4)
H.equal(timer:Remaining("overpower"), 4, "the window length is a setting")
addon.Config.Set("overpowerTimerPosition", "TOP")
H.equal(entry.vertical, false, "top and bottom bars drain sideways")
point = entry.frame.point
assert(point[1] == "TOPRIGHT" and point[3] == "TOPRIGHT" and point[4] == -2 and point[5] == -2,
    "the top bar is inset from the top edge")
H.equal(entry.frame.visible, true)

addon.Config.Set("overpowerTimerEnabled", false)
H.equal(entry.frame.visible, false, "the bar can be turned off without losing the glow")
H.equal(world.glowActive[button], true)

assert(not pcall(addon.Config.Set, "overpowerTimerPosition", "MIDDLE"))

-- Battle Stance: the same bar, in that stance's glow color (native gold by default).
addon.Config.Set("overpowerTimerEnabled", true)
world.opening = 0
world:fire("UNIT_POWER_UPDATE", "player")
world.stanceID = 17
world.time = 120
world.opening = 1
world.usable[7384] = true
world:fire("UPDATE_SHAPESHIFT_FORM")
H.equal(world.glowActive[button], true)
H.equal(entry.frame.visible, true, "the bar also shows in Battle Stance")
H.equal(string.format("%.2f", entry.color[2]), "0.82", "a native glow gives the bar the native gold")
addon.Config.Set("overpowerBattleNativeColor", false)
addon.Config.Set("overpowerBattleGlowColor", "ff0000ff")
H.equal(table.concat(entry.color, ","), "0.0,0.0,1.0", "a custom Battle Stance color is followed")

-- Revenge: the window opens with usability, even while its own cooldown hides the glow.
world.stanceID = 18
world.time = 130
world.cooldowns = true
world.env.C_Spell.GetSpellCooldown = function(id)
    if id == 6572 and world.revengeCooldown then
        return { startTime = 129, duration = 5, isActive = true, isEnabled = true }
    end
    return { startTime = 0, duration = 0, isActive = false, isEnabled = true }
end
world.revengeCooldown = true
world.usable[6572] = true
world:fire("UPDATE_SHAPESHIFT_FORM")
local revenge = timer.entries.revenge[revengeButton]
assert(revenge and revenge.kind == "revenge", "Revenge gets its own bar")
H.equal(world.glowActive[revengeButton], false, "no glow during Revenge's own cooldown")
H.equal(revenge.frame.visible, false)
H.equal(timer:Remaining("revenge"), 5, "but the window is already running")

world.time = 132
world.revengeCooldown = false
world:fire("SPELL_UPDATE_COOLDOWN")
H.equal(world.glowActive[revengeButton], true)
H.equal(revenge.frame.visible, true)
H.equal(timer:Remaining("revenge"), 3, "the bar shows what is left, not a fresh window")
H.equal(entry.frame.visible, false, "Overpower's bar is not shown in Defensive Stance")

world.usable[6572] = false
world:fire("SPELL_UPDATE_USABLE")
H.equal(revenge.frame.visible, false)
H.equal(timer:LastWindow("revenge"), 2)
-- Stance paging puts Overpower and Revenge on the same button frame. Each
-- ability must keep its own bar there.
addon.Config.Set("revengeButton", 1)
world.stanceID = 19
world.usable = {}
world.opening = 0
world:fire("UPDATE_SHAPESHIFT_FORM")
world.time = 140
world.opening = 1
world:fire("UNIT_POWER_UPDATE", "player")
assert(timer.entries.revenge[button], "Revenge gets a bar on the shared button")
assert(timer.entries.overpower[button] == entry, "without replacing Overpower's bar")
H.equal(entry.frame.visible, true, "Overpower's bar still shows on a button it shares with Revenge")
H.equal(timer.entries.revenge[button].frame.visible, false)
assert(addon.OverpowerTimer:State("overpower"):find("last shown", 1, true) or entry.decision == "shown")

print("overpower timer: PASS")
