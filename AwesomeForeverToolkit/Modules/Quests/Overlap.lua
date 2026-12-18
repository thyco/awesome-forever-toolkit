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
    'ZONE_CHANGED_NEW_AREA', 'CINEMATIC_STOP', 'PET_BATTLE_CLOSE', 'UNIT_EXITED_VEHICLE',
    'QUEST_WATCH_LIST_CHANGED', 'QUEST_ACCEPTED', 'QUEST_TURNED_IN', 'QUEST_REMOVED', 'QUEST_AUTOCOMPLETE',
    'SUPER_TRACKING_CHANGED', 'PLAYER_MOUNT_DISPLAY_CHANGED', 'PLAYER_LEVEL_UP', 'UPDATE_SHAPESHIFT_FORM',
    'SCENARIO_UPDATE', 'TRACKED_ACHIEVEMENT_LIST_CHANGED', 'UPDATE_UI_WIDGET'}

-- Screen-space rectangle of a shown frame, or nil when any part is unreadable.
local function rect(name, visible)
    local frame = _G[name]
    if type(frame) ~= 'table' or Client.Read(frame.IsShown, frame) ~= true then return nil end
    if visible and Client.Read(frame.IsVisible, frame) ~= true then return nil end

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
        local bar = rect(name, true)
        if bar and tracker.right > bar.left + 1 and tracker.left < bar.right - 1
            and tracker.top > bar.bottom + 1 and tracker.bottom < bar.top - 1 then
            return name
        end
    end
    return false
end

function Overlap:Note(event)
    local log = self.log
    -- Bursts of one event, or two alternating ones, must not push the rest of
    -- the history out.
    for index = #log, math.max(1, #log - 1), -1 do
        local recent = log[index]
        if recent.event == event then
            recent.count, recent.time = recent.count + 1, GetTime()
            return
        end
    end

    log[#log + 1] = {event = event, count = 1, time = GetTime(), combat = InCombatLockdown() and true or false}
    if #log > 20 then table.remove(log, 1) end
end

local function nameOf(frame)
    local name = type(frame) == 'table' and Client.Read(frame.GetName, frame)
    return Client.String(name) and name or 'unnamed'
end

-- Describes a frame's anchors and returns the first frame it is anchored to.
local function anchors(name, frame)
    if type(frame) ~= 'table' or type(frame.GetNumPoints) ~= 'function' then return name .. ': unavailable' end

    local parts, target = {}, nil
    for index = 1, Client.Number(Client.Read(frame.GetNumPoints, frame)) or 0 do
        local ok, point, relative, relativePoint, x, y = pcall(frame.GetPoint, frame, index)
        if ok and Client.String(point) then
            if type(relative) == 'table' and not target then target = relative end
            parts[#parts + 1] = string.format('%s -> %s %s (%.0f, %.0f)', point,
                type(relative) == 'table' and nameOf(relative) or 'screen',
                Client.String(relativePoint) and relativePoint or '?',
                Client.Number(x) or 0, Client.Number(y) or 0)
        end
    end
    return name .. ': ' .. (#parts > 0 and table.concat(parts, '; ') or 'no anchors'), target
end

local function edges(frame)
    if type(frame) ~= 'table' then return '' end
    local scale = Client.Number(Client.Read(frame.GetEffectiveScale, frame)) or 1
    local left = Client.Number(Client.Read(frame.GetLeft, frame))
    local right = Client.Number(Client.Read(frame.GetRight, frame))
    if not left or not right then return ' | no position' end
    return string.format(' | x %.0f to %.0f', left * scale, right * scale)
        .. (Client.Read(frame.IsShown, frame) == true and '' or ' (hidden)')
end

-- The game only counts a side bar when IsVisible() is true, which also needs
-- every ancestor shown. Name the ancestor that is hidden, if any.
local function hiddenAncestor(frame)
    local parent = Client.Read(frame.GetParent, frame)
    for _ = 1, 8 do
        if type(parent) ~= 'table' then return nil end
        if Client.Read(parent.IsShown, parent) ~= true then return nameOf(parent) end
        parent = Client.Read(parent.GetParent, parent)
    end
end

local function barState()
    local parts = {}
    for _, name in ipairs(bars) do
        local bar = _G[name]
        if type(bar) == 'table' then
            local default = Client.Boolean(Client.Read(bar.IsInDefaultPosition, bar))
            -- The game derives the container offset from these two numbers.
            local ok, _, _, _, x = pcall(bar.GetPoint, bar, 1)
            local width = Client.Number(Client.Read(bar.GetWidth, bar))
            local visible = Client.Read(bar.IsVisible, bar) == true
            local blocker = not visible and hiddenAncestor(bar)
            parts[#parts + 1] = name .. (Client.Read(bar.IsShown, bar) == true and ' shown' or ' hidden')
                .. (visible and ', visible' or ', NOT visible' .. (blocker and (' (hidden parent: ' .. blocker .. ')') or ''))
                .. (default == true and ', default position' or default == false and ', moved' or '')
                .. string.format(', width %s, x %s', width and string.format('%.0f', width) or '?',
                    ok and Client.Number(x) and string.format('%.0f', x) or '?')
        end
    end
    local util = _G.EditModeUtil
    local ok, width = pcall(function() return util:GetRightActionBarWidth() end)
    parts[#parts + 1] = 'game bar width ' .. (ok and Client.Number(width) and string.format('%.0f', width)
        or ok and 'unreadable' or 'unavailable')
    return table.concat(parts, '; ')
end

-- The tracker follows the frame it is anchored to. Record who re-anchors that
-- frame and what the side bars looked like at that moment.
function Overlap:Watch()
    if self.container then return end
    local tracker = _G.ObjectiveTrackerFrame
    if type(tracker) ~= 'table' or type(tracker.GetPoint) ~= 'function' or type(hooksecurefunc) ~= 'function' then
        return
    end

    local ok, _, container = pcall(tracker.GetPoint, tracker, 1)
    if not ok or type(container) ~= 'table' or container == _G.UIParent
        or type(container.SetPoint) ~= 'function' then
        return
    end

    self.container, self.moves, self.moveOrder = container, {}, {}
    hooksecurefunc(container, 'SetPoint', function() self:Moved() end)
end

function Overlap:Moved()
    local line = anchors('Container', self.container):gsub('^Container: ', '')
    local move = self.moves[line]
    if not move then
        if #self.moveOrder >= 6 then return end
        move = {count = 0}
        self.moves[line] = move
        self.moveOrder[#self.moveOrder + 1] = line
    end

    move.count = move.count + 1
    move.time = GetTime()
    move.bars = barState()
    -- The bottom of the stack shows what started the layout, so keep more of it.
    move.stack = type(debugstack) == 'function' and debugstack(3, 5, 12) or nil
end

-- The game positions the tracker's container at "side bar width + 5" from the
-- screen edge on every tracker update, counting only bars that are visible.
-- While an NPC quest window is open the side bars are not visible, so an
-- update in that moment parks the container at the edge, over the bars, and
-- nothing revisits it once they are back. Redo the game's own calculation.
function Overlap:Correct()
    local container, util = self.container, _G.EditModeUtil
    if not container or type(util) ~= 'table' or InCombatLockdown() then return end

    local ok, width = pcall(function() return util:GetRightActionBarWidth() end)
    width = ok and Client.Number(width)
    -- Zero means the game sees no side bars right now; its position is then right.
    if not width or width <= 0 then return end
    if Client.Number(Client.Read(container.GetNumPoints, container)) ~= 1 then return end

    local read, point, relative, relativePoint, x, y = pcall(container.GetPoint, container, 1)
    if not read or point ~= 'TOPRIGHT' or relativePoint ~= 'TOPRIGHT' or relative ~= _G.UIParent
        or not Client.Number(x) or not Client.Number(y) then
        return
    end

    local wanted = -width - 5
    if math.abs(x - wanted) < 0.5 then return end

    container:SetPoint('TOPRIGHT', _G.UIParent, 'TOPRIGHT', wanted, y)
    self.corrections = (self.corrections or 0) + 1
    self:Note('toolkit corrected tracker position')
end

function Overlap:Check()
    self:Watch()
    self:Correct()
    local bar = self:Find()
    if bar and not self.active then
        self.detected = GetTime()
        self.before = {}
        for index, entry in ipairs(self.log) do
            self.before[index] = {event = entry.event, count = entry.count, time = entry.time, combat = entry.combat}
        end
        print('Awesome Forever Toolkit: the quest tracker now overlaps ' .. bar
            .. '. Before reloading, run /aft quests status and share the output.')
    end
    self.active = bar
end

function Overlap:Diagnostics()
    print('Tracker position corrections this session: ' .. (self.corrections or 0))
    print('Tracker placement: ' .. (self.active and ('overlapping ' .. self.active) or 'clear of the side bars')
        .. ' | quest enhancements ' .. (addon.Config.Get('enabled') and 'on' or 'off')
        .. ' | in combat ' .. tostring(InCombatLockdown() and true or false))
    -- Follow the tracker's anchor upwards: one of these frames decides where it sits.
    local frame, name = _G.ObjectiveTrackerFrame, 'ObjectiveTrackerFrame'
    for _ = 1, 4 do
        local line, target = anchors(name, frame)
        print(line .. edges(frame))
        if not target or target == _G.UIParent then break end
        frame, name = target, nameOf(target)
    end
    for _, bar in ipairs(bars) do
        print((anchors(bar, _G[bar])) .. edges(_G[bar]))
    end

    for _, line in ipairs(self.moveOrder or {}) do
        local move = self.moves[line]
        print(string.format('Container anchored %s x%d, last %.0f s ago | %s', line, move.count,
            GetTime() - move.time, move.bars))
        local shown = 0
        for entry in (Client.String(move.stack) and move.stack or ''):gmatch('[^\r\n]+') do
            if shown < 18 then
                print('    ' .. entry:gsub('^%s+', ''):gsub('Interface/AddOns/', ''):gsub('|', '||'))
                shown = shown + 1
            end
        end
    end

    if not self.detected then return end
    print(string.format('Overlap first seen %.0f s ago. Events before it:', GetTime() - self.detected))
    for _, entry in ipairs(self.before) do
        print(string.format('  %.1f s earlier: %s%s%s', self.detected - entry.time, entry.event,
            entry.count > 1 and (' x' .. entry.count) or '', entry.combat and ' (in combat)' or ''))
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
        -- One cheap read per frame: short visibility blips are invisible to the 1 s check.
        local bar = _G.MultiBarLeft
        local visible = type(bar) == 'table' and Client.Read(bar.IsVisible, bar) == true
        if self.barsVisible ~= nil and visible ~= self.barsVisible then
            self:Note(visible and 'side bars became visible' or 'side bars became NOT visible')
            if visible then self:Correct() end
        end
        self.barsVisible = visible

        self.elapsed = self.elapsed + elapsed
        if self.elapsed >= 1 then
            self.elapsed = 0
            self:Check()
        end
    end)
end
