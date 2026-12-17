local _, root = ...
local addon = root.modules.Utilities
local frame = CreateFrame("Frame")
if root.Perf then root.Perf.Instrument(frame, "Utilities") end
local elapsedSinceUpdate, elapsedSinceDiscovery, elapsedSinceCooldown = 0, 0, 0
local discoveryDirty, catalogDirty, cooldownDirty = false, false, false
local discoveryEvents = {
    "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
    "UPDATE_OVERRIDE_ACTIONBAR", "UPDATE_VEHICLE_ACTIONBAR", "UPDATE_MACROS",
    "ACTIONBAR_SHOWGRID", "ACTIONBAR_HIDEGRID",
}

-- Next-swing families and the class melee references read outside the spellbook.
local loadFilter = addon.Client.NewSpellLoadFilter({
    [78] = true, [845] = true, [2973] = true, [6807] = true, [2974] = true, [1715] = true,
})

local function update(_, elapsed)
    elapsedSinceUpdate = elapsedSinceUpdate + elapsed
    elapsedSinceDiscovery = elapsedSinceDiscovery + elapsed
    elapsedSinceCooldown = elapsedSinceCooldown + elapsed
    if elapsedSinceUpdate < 0.1 then
        return
    end

    -- Action bar events request discovery directly. The timed pass is only a
    -- fallback for buttons that appear without an event, so it can be slow.
    local discover = discoveryDirty or elapsedSinceDiscovery >= 2
    local refreshCooldown = cooldownDirty or discover or elapsedSinceCooldown >= 0.25
    elapsedSinceUpdate = 0
    if discover then
        elapsedSinceDiscovery = 0
    end
    if refreshCooldown then
        elapsedSinceCooldown = 0
        cooldownDirty = false
    end

    addon:Refresh(discover, catalogDirty, refreshCooldown)
    discoveryDirty, catalogDirty = false, false
end

function addon:SetPolling(enabled)
    elapsedSinceUpdate, elapsedSinceDiscovery, elapsedSinceCooldown = 0, 0, 0
    discoveryDirty, catalogDirty, cooldownDirty = false, false, false
    frame:SetScript("OnUpdate", enabled and update or nil)
end

frame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        addon.Config.Initialize()
        addon.Graphics.Initialize()
        addon:StartFeatures()
        if not addon.started then
            self:UnregisterAllEvents()
            return
        end

        for _, name in ipairs(discoveryEvents) do
            self:RegisterEvent(name)
        end
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        self:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("MODIFIER_STATE_CHANGED")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("CVAR_UPDATE")
        self:RegisterEvent("SPELLS_CHANGED")
        self:RegisterEvent("PLAYER_TALENT_UPDATE")
        self:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
        self:RegisterEvent("SPELL_DATA_LOAD_RESULT")
        self:RegisterEvent("ACTIONBAR_UPDATE_COOLDOWN")
        self:RegisterEvent("ACTIONBAR_UPDATE_STATE")
        self:RegisterEvent("SPELL_UPDATE_COOLDOWN")
        self:RegisterEvent("BAG_UPDATE_COOLDOWN")
        self:RegisterEvent("PET_BAR_UPDATE_COOLDOWN")
        return
    end

    if event == "PLAYER_TARGET_CHANGED" or event == "UPDATE_MOUSEOVER_UNIT" then
        cooldownDirty = true
        addon.QueuedAttackGlow:MarkDirty()
        addon:Refresh(false, catalogDirty, false)
        catalogDirty = false
    elseif event == "PLAYER_REGEN_ENABLED" then
        addon.Graphics.ApplySaved()
        if root.Window then root.Window:Refresh() end
        addon.BarClickThrough:OnCombatEnd()
        -- Buttons created in combat need their hooks now; the spell and macro
        -- catalogue only needs a rescan if something changed meanwhile.
        addon:Refresh(true, catalogDirty)
        discoveryDirty, catalogDirty = false, false
    elseif event == "PLAYER_ENTERING_WORLD" then
        addon.Graphics.ApplySaved()
        addon:Refresh(true, true)
        discoveryDirty, catalogDirty = false, false
    elseif event == "CVAR_UPDATE" then
        addon.Graphics.OnCVarUpdate(...)
    elseif event == "PLAYER_REGEN_DISABLED" then
        if root.Window then root.Window:Refresh() end
        addon.QueuedAttackGlow:MarkDirty()
        if addon.BarClickThrough:Enabled() then
            addon.BarClickThrough:Refresh(false)
        end
    elseif event == "MODIFIER_STATE_CHANGED" then
        addon.BarClickThrough:OnModifierChanged(...)
        addon.QueuedAttackGlow:MarkDirty()
    elseif event == "ACTIONBAR_UPDATE_STATE" then
        addon.QueuedAttackGlow:MarkDirty()
    elseif event == "UPDATE_MACROS" then
        catalogDirty, discoveryDirty = true, true
    elseif event == "SPELL_DATA_LOAD_RESULT" then
        -- Payload: spell ID, success. Unrelated or repeated loads change nothing.
        if loadFilter.Accept(...) then catalogDirty = true end
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE"
        or event == "UPDATE_SHAPESHIFT_FORM" then
        if event ~= "UPDATE_SHAPESHIFT_FORM" then loadFilter.Reset() end
        catalogDirty = true
    elseif event == "ACTIONBAR_UPDATE_COOLDOWN" or event == "SPELL_UPDATE_COOLDOWN"
        or event == "BAG_UPDATE_COOLDOWN" or event == "PET_BAR_UPDATE_COOLDOWN" then
        -- Usability events fire many times a second and are not registered:
        -- the 0.25 s cooldown pass picks up usability changes on its own.
        cooldownDirty = true
    else
        discoveryDirty = true
    end
end)

function addon:Diagnostics(message)
    local command = (message or ""):match("^%s*(.-)%s*$"):lower()
    if command == "config" then
        if root.Window then root.Window:Open() end
        return
    end

    if addon.BarClickThrough:Command(message) then
        return
    end

    if addon.RangeCheck:Enabled() then
        addon.RangeCheck.diagnoseNext = true
    end
    addon:Refresh(true, true)
    print("Awesome Forever Toolkit " .. addon.version .. " | /aft utilities config to configure")
    print("Ranged: " .. (addon.Config.Get("checkRangedAbilities") and "enabled" or "disabled")
        .. " | melee: " .. (addon.Config.Get("checkMeleeAbilities") and "enabled" or "disabled"))
    print("Default buttons: " .. #addon.RangeCheck.buttons
        .. " | out-of-range buttons: " .. addon.RangeCheck.colored)
    print("Cooldown greying: " .. (addon.Config.Get("greyOnCooldown") and "enabled" or "disabled")
        .. " | greyed buttons: " .. addon.CooldownGrey.greyed)
    local clickThrough = {}
    for index = 1, 8 do
        if addon.Config.Get("clickThroughBar" .. index) then
            clickThrough[#clickThrough + 1] = index
        end
    end
    print("Click-through bars: " .. (#clickThrough > 0 and table.concat(clickThrough, ", ") or "none"))
    if addon.RangeCheck:Enabled() then
        for _, line in ipairs(addon.RangeCheck.references or {}) do
            print(line)
        end
        for _, line in ipairs(addon.Range:DescribeChecks()) do
            print(line)
        end
    end
end


function addon:Start()
    frame:GetScript("OnEvent")(frame, "PLAYER_LOGIN")
end
