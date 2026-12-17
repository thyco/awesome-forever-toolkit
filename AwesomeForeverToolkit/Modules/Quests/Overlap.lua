local _, root = ...
local addon = root.modules.Quests
local Client = root.Client
-- Temporary diagnostics: the native tracker is sometimes drawn over the side
-- action bars until a reload. The toolkit never positions either, so this only
-- watches for the overlap and remembers what happened just before it.
local Overlap = {log = {}, active = false, elapsed = 0}
addon.TrackerOverlap = Overlap

local bars = {'MultiBarLeft', 'MultiBarRight'}
local events = {'PLAYER_ENTERING_WORLD', 'PLAYER_REGEN_DISABLED', 'PLAYER_REGEN_ENABLED',
    'INPUT_DEVICE_INTERFACE_TRANSITION', 'ACTIONBAR_SHOWGRID', 'ACTIONBAR_HIDEGRID',
    'ACTIONBAR_PAGE_CHANGED', 'UPDATE_BONUS_ACTIONBAR', 'UPDATE_OVERRIDE_ACTIONBAR',
    'UPDATE_VEHICLE_ACTIONBAR', 'EDIT_MODE_LAYOUTS_UPDATED', 'UI_SCALE_CHANGED', 'DISPLAY_SIZE_CHANGED',
    'ZONE_CHANGED_NEW_AREA', 'CINEMATIC_STOP', 'PET_BATTLE_CLOSE', 'UNIT_EXITED_VEHICLE'}

-- Screen-space rectangle of a shown frame, or nil when any part is unreadable.
local function rect(name)
    local frame = _G[name]
    if type(frame) ~= 'table' or Client.Read(frame.IsShown, frame) ~= true then return nil end

    local scale = Client.Number(Client.Read(frame.GetEffectiveScale, frame)) or 1
    local result = {}
    for key, method in pairs({left = 'GetLeft', right = 'GetRight', bottom = 'GetBottom', top = 'GetTop'}) do
        local value = Client.Number(Client.Read(frame[method], frame))
        if not value then return nil end
        result[key] = value * scale
    end
    return result
end

function Overlap:Find()
    local tracker = rect('ObjectiveTrackerFrame')
    if not tracker then return false end

    for _, name in ipairs(bars) do
        local bar = rect(name)
        if bar and tracker.right > bar.left + 1 and tracker.left < bar.right - 1
            and tracker.top > bar.bottom + 1 and tracker.bottom < bar.top - 1 then
            return name
        end
    end
    return false
end

function Overlap:Note(event)
    local log = self.log
    log[#log + 1] = {event = event, time = GetTime(), combat = InCombatLockdown() and true or false}
    if #log > 12 then table.remove(log, 1) end
end

function Overlap:Check()
    local bar = self:Find()
    if bar and not self.active then
        self.detected = GetTime()
        self.before = {}
        for index, entry in ipairs(self.log) do self.before[index] = entry end
        print('Awesome Forever Toolkit: the quest tracker now overlaps ' .. bar
            .. '. Before reloading, run /aft quests status and share the output.')
    end
    self.active = bar
end

local function anchors(name)
    local frame = _G[name]
    if type(frame) ~= 'table' or type(frame.GetNumPoints) ~= 'function' then return name .. ': unavailable' end

    local parts = {}
    for index = 1, Client.Number(Client.Read(frame.GetNumPoints, frame)) or 0 do
        local ok, point, relative, relativePoint, x, y = pcall(frame.GetPoint, frame, index)
        if ok and Client.String(point) then
            local target = type(relative) == 'table' and Client.Read(relative.GetName, relative)
            parts[#parts + 1] = string.format('%s -> %s %s (%.0f, %.0f)', point,
                Client.String(target) and target or 'unnamed', Client.String(relativePoint) and relativePoint or '?',
                Client.Number(x) or 0, Client.Number(y) or 0)
        end
    end
    return name .. ': ' .. (#parts > 0 and table.concat(parts, '; ') or 'no anchors')
end

function Overlap:Diagnostics()
    print('Tracker placement: ' .. (self.active and ('overlapping ' .. self.active) or 'clear of the side bars')
        .. ' | quest enhancements ' .. (addon.Config.Get('enabled') and 'on' or 'off')
        .. ' | in combat ' .. tostring(InCombatLockdown() and true or false))
    for _, name in ipairs({'ObjectiveTrackerFrame', 'UIParentRightManagedFrameContainer', 'MultiBarLeft', 'MultiBarRight'}) do
        local area = rect(name)
        print(anchors(name) .. (area and string.format(' | x %.0f to %.0f', area.left, area.right) or ' | hidden'))
    end

    if not self.detected then return end
    print(string.format('Overlap first seen %.0f s ago. Events before it:', GetTime() - self.detected))
    for _, entry in ipairs(self.before) do
        print(string.format('  %.1f s earlier: %s%s', self.detected - entry.time, entry.event,
            entry.combat and ' (in combat)' or ''))
    end
    if #self.before == 0 then print('  none recorded') end
end

function Overlap:Start()
    if self.frame then return end

    local frame = CreateFrame('Frame')
    self.frame = frame
    if root.Perf then root.Perf.Instrument(frame, 'Quests.Overlap') end
    -- Not every client knows every event; an unknown name must not stop the rest.
    for _, event in ipairs(events) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript('OnEvent', function(_, event) self:Note(event) end)
    frame:SetScript('OnUpdate', function(_, elapsed)
        self.elapsed = self.elapsed + elapsed
        if self.elapsed >= 1 then
            self.elapsed = 0
            self:Check()
        end
    end)
end
