local _, root = ...
local addon = root.modules.Warrior
-- A draining bar along one inner edge of a reactive ability's button for the
-- length of its opening (Overpower, Revenge). The game reports that an opening
-- exists, not how long it lasts, so the bar runs a configured window from the
-- moment the opening appears. The glow keeps following the game's own signal;
-- the bar is an estimate on top of it.
-- entries[kind][button]: stance paging can put two abilities on one button frame,
-- so each ability keeps its own bar there.
local Timer = { entries = { overpower = {}, revenge = {} }, windows = {}, buttons = {} }
addon.OverpowerTimer = Timer

local unpack = unpack or table.unpack
-- The bar sits inside the button, just clear of its border.
local THICKNESS, INSET = 10, 2
local nativeGlow = { 1, 0.82, 0.29 }
local edges = {
    LEFT = { vertical = true, first = "TOPLEFT", second = "BOTTOMLEFT" },
    RIGHT = { vertical = true, first = "TOPRIGHT", second = "BOTTOMRIGHT" },
    TOP = { vertical = false, first = "TOPLEFT", second = "TOPRIGHT" },
    BOTTOM = { vertical = false, first = "BOTTOMLEFT", second = "BOTTOMRIGHT" },
}
Timer.edges = edges
Timer.kinds = { "overpower", "revenge" }

-- Offset that moves a corner towards the middle of the button.
local function inward(corner)
    return corner:find("LEFT", 1, true) and INSET or -INSET, corner:find("TOP", 1, true) and -INSET or INSET
end

local function now()
    local ok, value = pcall(GetTime)
    return ok and addon.Client.Number(value) or nil
end

local function window(kind)
    local state = Timer.windows[kind]
    if not state then
        state = {}
        Timer.windows[kind] = state
    end
    return state
end

function Timer:Supports(kind)
    return kind == "overpower" or kind == "revenge"
end

function Timer:LastWindow(kind)
    return window(kind).last
end

-- The settings preview runs its own short window so the bar can be seen
-- without a real opening.
function Timer:Preview(kind, seconds)
    self.preview = { kind = kind, started = now(), seconds = seconds }
end

function Timer:ClearPreview()
    self.preview = nil
end

function Timer:Previewing(kind)
    return self.preview ~= nil and self.preview.kind == kind
end

function Timer:Duration(kind)
    if self:Previewing(kind) then return self.preview.seconds end
    return addon.Config.Get(kind .. "TimerSeconds")
end

function Timer:Remaining(kind)
    local time = now()
    local started = self:Previewing(kind) and self.preview.started or window(kind).started
    if not started or not time then return 0 end
    return math.max(0, started + self:Duration(kind) - time)
end

-- For diagnostics: whether the bar could be created on the selected button.
function Timer:State(kind)
    if self.unavailable then return "could not be created: " .. tostring(self.failure) end

    -- The selected button depends on the input mode, and typing a chat command
    -- can switch a gamepad UI to keyboard. Report every bar that exists.
    local parts = {}
    for button, entry in pairs(self.entries[kind] or {}) do
        do
            local ok, name = pcall(function() return button:GetName() end)
            parts[#parts + 1] = (ok and addon.Client.String(name) and name or "unnamed button")
                .. (self.buttons[kind] == button and " (selected now)" or "") .. ": "
                .. (entry.seen or ("never shown, last decision: " .. tostring(entry.decision)))
        end
    end
    if #parts == 0 then
        return "not created (" .. (self.buttons[kind] and "a button is selected, but it has no bar"
            or "no button is selected in the current input mode") .. ")"
    end
    return table.concat(parts, " | ")
end

-- What the game actually did with the bar, read one frame after showing it.
local function describe(entry)
    local function read(method, ...)
        local ok, first, second = pcall(entry.frame[method], entry.frame, ...)
        if ok and addon.Client.Readable(first) then return first, second end
    end
    local width, height = addon.Client.Number(read("GetWidth")), addon.Client.Number(read("GetHeight"))
    local left, bottom = addon.Client.Number(read("GetLeft")), addon.Client.Number(read("GetBottom"))
    return string.format("last shown %sx%s at %s,%s / level %s / strata %s / visible %s / alpha %s",
        width and string.format("%.0f", width) or "?", height and string.format("%.0f", height) or "?",
        left and string.format("%.0f", left) or "?", bottom and string.format("%.0f", bottom) or "?",
        tostring((read("GetFrameLevel"))), tostring((read("GetFrameStrata"))), tostring((read("IsVisible"))),
        tostring((read("GetEffectiveAlpha"))))
end

-- Call with the game's current opening state. A new opening starts the window;
-- its end records how long the game really kept it, for calibration.
function Timer:Observe(kind, opening)
    local time, state = now(), window(kind)
    if opening and not state.started then
        state.started = time
    elseif not opening and state.started then
        if time then state.last = time - state.started end
        state.started = nil
    end
end

local function layout(entry)
    local edge = edges[addon.Config.Get(entry.kind .. "TimerPosition")] or edges.LEFT
    local frame, button = entry.frame, entry.button
    -- Follow the visible artwork: a gamepad button's frame is larger than its
    -- round icon, and a standard button's icon sits inside its border.
    local area = button.CircleMask or button.icon or button.Icon or button
    entry.vertical = edge.vertical
    frame:ClearAllPoints()
    frame:SetPoint(edge.first, area, edge.first, inward(edge.first))
    frame:SetPoint(edge.second, area, edge.second, inward(edge.second))
    if edge.vertical then frame:SetWidth(THICKNESS) else frame:SetHeight(THICKNESS) end

    entry.fill:ClearAllPoints()
    if edge.vertical then
        entry.fill:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        entry.fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    else
        entry.fill:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        entry.fill:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    end
end

local function draw(entry)
    local remaining = Timer:Remaining(entry.kind)
    if remaining <= 0 then
        entry.frame:Hide()
        return
    end

    entry.fraction = math.min(1, remaining / Timer:Duration(entry.kind))
    local read = entry.vertical and entry.frame.GetHeight or entry.frame.GetWidth
    local ok, length = pcall(read, entry.frame)
    length = ok and addon.Client.Number(length) or 36
    local size = math.max(0.5, length * entry.fraction)
    if entry.vertical then entry.fill:SetHeight(size) else entry.fill:SetWidth(size) end
end

function Timer:Prepare(kind, button)
    if not button or not addon.Client.Readable(button) or self.unavailable or InCombatLockdown()
        or not self.entries[kind] or self.entries[kind][button] then
        return
    end

    local frame
    local ok, entry = pcall(function()
        frame = CreateFrame("Frame", nil, button)
        frame:Hide()
        frame:SetFrameLevel(button:GetFrameLevel() + 8)
        frame:EnableMouse(false)

        local back = frame:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints(frame)
        back:SetColorTexture(0, 0, 0, 0.6)
        local fill = frame:CreateTexture(nil, "ARTWORK")

        local created = { frame = frame, fill = fill, button = button, kind = kind }
        layout(created)
        -- Runs only while the bar is shown.
        frame:SetScript("OnUpdate", function()
            draw(created)
            if created.describe then
                created.describe = nil
                local ok, text = pcall(describe, created)
                created.seen = ok and text or ("shown, but unreadable: " .. tostring(text))
            end
        end)
        return created
    end)

    if ok then
        self.entries[kind][button] = entry
    else
        if frame then pcall(frame.Hide, frame) end
        self.unavailable = true
        self.failure = entry
    end
end

function Timer:ApplySettings()
    for _, byButton in pairs(self.entries) do
        for _, entry in pairs(byButton) do layout(entry) end
    end
end

-- color is the glow's custom color, or nil for the native gold glow.
function Timer:Set(kind, button, active, color)
    local previous = self.buttons[kind]
    if previous and previous ~= button then
        local old = self.entries[kind][previous]
        if old then old.frame:Hide() end
    end
    self.buttons[kind] = button

    local entry = button and self.entries[kind][button]
    if not entry then return end
    if not active or self:Remaining(kind) <= 0 then
        entry.decision = not active and "glow off or bar disabled" or "no time left in the window"
        entry.frame:Hide()
        return
    end

    entry.decision = "shown"
    entry.describe = true
    local red, green, blue = unpack(color or nativeGlow)
    entry.color = { red, green, blue }
    entry.fill:SetColorTexture(red, green, blue, 1)
    draw(entry)
    entry.frame:Show()
end

function Timer:Stop()
    for _, kind in ipairs(self.kinds) do self:Set(kind, nil, false) end
    self.windows = {}
    self.preview = nil
end
