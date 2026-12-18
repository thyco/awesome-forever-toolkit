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
assert(text:find('QUEST_TURNED_IN', 1, true) and text:find('toolkit quest reorder', 1, true))
assert(text:find('RightManagedFrameContainer: TOPRIGHT -> screen TOPRIGHT (-110, -200)', 1, true),
    'status follows the tracker anchor to the frame that positions it')

-- A hidden bar or a tracker placed elsewhere is not an overlap.
w.env.MultiBarLeft.hidden, w.env.MultiBarRight.hidden = true, true
w:tick(1.1)
assert(not overlap.active)
print('quest tracker overlap detector: PASS')
