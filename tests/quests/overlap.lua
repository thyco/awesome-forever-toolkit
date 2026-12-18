local H = dofile('tests/helpers.lua')
local w = H.new()
w.env.AwesomeForeverToolkitCharacterDB.quests = {enabled = false}

local function rect(left, right, bottom, top)
    local frame = w:newFrame()
    frame.rect = {left = left, right = right, bottom = bottom, top = top}
    frame.GetLeft = function(self) return self.rect.left end
    frame.GetRight = function(self) return self.rect.right end
    frame.GetBottom = function(self) return self.rect.bottom end
    frame.GetTop = function(self) return self.rect.top end
    frame.IsShown = function(self) return not self.hidden end
    frame.IsVisible = function(self) return not self.hidden and not (self.parent and self.parent.hidden) end
    return frame
end

-- Normal layout: the tracker ends left of the two side bars.
local tracker = rect(1500, 1790, 100, 900)
local container = rect(1500, 1790, 100, 900)
container.GetName = function() return 'RightManagedFrameContainer' end
container.GetNumPoints = function() return 1 end
container.GetPoint = function() return 'TOPRIGHT', nil, 'TOPRIGHT', -110, -200 end
tracker.GetNumPoints = function() return 1 end
tracker.GetPoint = function() return 'TOPRIGHT', container, 'TOPRIGHT', 0, -26 end
w.env.ObjectiveTrackerFrame = tracker
w.env.MultiBarLeft = rect(1800, 1850, 200, 800)
w.env.MultiBarRight = rect(1860, 1910, 200, 800)
w.env.EditModeUtil = {GetRightActionBarWidth = function() return 100 end}
w.root = w:loadManifest()
w:fire('PLAYER_LOGIN')
local overlap = w.root.modules.Quests.TrackerOverlap
assert(overlap, 'detector runs even with quest enhancements disabled')

w.messages = {}
w:tick(1.1)
assert(not overlap.active and #w.messages == 0, 'normal layout is silent')

w:fire('PLAYER_REGEN_DISABLED')
w:fire('PLAYER_REGEN_ENABLED')
for _ = 1, 30 do w:fire('UPDATE_VEHICLE_ACTIONBAR') end
for _ = 1, 15 do
    overlap:Note('toolkit quest reorder')
    w:fire('QUEST_WATCH_LIST_CHANGED')
end
w:fire('QUEST_TURNED_IN')
overlap:Note('toolkit quest reorder')
tracker.rect.left, tracker.rect.right = 1620, 1910
w:tick(1.1)
assert(overlap.active == 'MultiBarLeft', 'tracker drawn over the side bars is detected')
assert(#w.messages == 1 and w.messages[1]:find('/aft quests status', 1, true), 'reported once with the next step')
w:tick(1.1)
assert(#w.messages == 1, 'an ongoing overlap is not repeated')

w.messages = {}
overlap:Diagnostics()
local text = table.concat(w.messages, '\n')
assert(text:find('overlapping MultiBarLeft', 1, true))
assert(text:find('PLAYER_REGEN_ENABLED', 1, true), 'repeated events must not push older ones out of the log')
assert(text:find('UPDATE_VEHICLE_ACTIONBAR x30', 1, true), 'repeats are counted on one line')
assert(text:find('QUEST_WATCH_LIST_CHANGED x15', 1, true), 'alternating events are counted, not repeated')
assert(text:find('QUEST_TURNED_IN', 1, true) and text:find('toolkit quest reorder', 1, true))
assert(text:find('RightManagedFrameContainer: TOPRIGHT -> screen TOPRIGHT (-110, -200)', 1, true),
    'status follows the tracker anchor to the frame that positions it')

-- Every re-anchoring of the tracker's container is captured with its call stack.
w.env.debugstack = function() return 'Blizzard_Layout.lua:10: in function Layout\nBlizzard_Tracker.lua:20: in function Update' end
container.GetPoint = function() return 'TOPRIGHT', nil, 'TOPRIGHT', -5, -260 end
local holder = rect(0, 1920, 0, 1080)
holder.GetName = function() return 'BarHolder' end
w.env.MultiBarLeft.parent, w.env.MultiBarLeft.GetParent = holder, function(self) return self.parent end
holder.hidden = true
w:tick(0.1)
container:SetPoint('TOPRIGHT', nil, 'TOPRIGHT', -5, -260)
container:SetPoint('TOPRIGHT', nil, 'TOPRIGHT', -5, -260)
w.messages = {}
overlap:Diagnostics()
text = table.concat(w.messages, '\n')
assert(text:find('Container anchored TOPRIGHT -> screen TOPRIGHT (-5, -260) x2', 1, true), text)
assert(text:find('Blizzard_Tracker.lua:20', 1, true), 'the call stack shows which code moved it')
assert(text:find('MultiBarLeft shown, NOT visible (hidden parent: BarHolder)', 1, true), text)
assert(overlap.log[#overlap.log].event == 'side bars became NOT visible', 'visibility blips are logged')
holder.hidden = false
assert(text:find('game bar width 100', 1, true), 'the value the game itself computes is recorded')

-- A hidden bar or a tracker placed elsewhere is not an overlap.
w.env.MultiBarLeft.hidden, w.env.MultiBarRight.hidden = true, true
w:tick(1.1)
assert(not overlap.active)
-- The game parks the container at the screen edge when it lays out while the
-- side bars are not visible, and does not revisit it when they come back.
w.env.MultiBarLeft.hidden, w.env.MultiBarRight.hidden = false, false
local anchor = {'TOPRIGHT', w.env.UIParent, 'TOPRIGHT', -5, -260}
container.GetPoint = function() return table.unpack(anchor) end
local set = container.SetPoint
container.SetPoint = function(self, point, relative, relativePoint, x, y)
    anchor = {point, relative, relativePoint, x, y}
    -- The tracker follows its container on screen.
    if x == -105 then tracker.rect.left, tracker.rect.right = 1500, 1790 end
    return set(self, point, relative, relativePoint, x, y)
end

w.env.EditModeUtil.GetRightActionBarWidth = function() return 0 end
w:tick(1.1)
assert(anchor[4] == -5, 'no correction while the game itself sees no side bars')

w.env.EditModeUtil.GetRightActionBarWidth = function() return 100 end
w.combat = true
w:tick(1.1)
assert(anchor[4] == -5, 'never moved in combat')

w.combat = false
w.messages = {}
w:tick(1.1)
assert(anchor[4] == -105 and anchor[5] == -260, 'container is put back left of the side bars')
assert(not overlap.active and #w.messages == 0, 'a corrected layout is not reported as an overlap')
local corrections = overlap.corrections
w:tick(1.1)
assert(overlap.corrections == corrections, 'a correct anchor is left alone')

anchor = {'TOPLEFT', w.env.UIParent, 'TOPLEFT', 40, -260}
w:tick(1.1)
assert(anchor[1] == 'TOPLEFT' and anchor[4] == 40, 'an anchor the game did not choose is never touched')

print('quest tracker overlap detector: PASS')
