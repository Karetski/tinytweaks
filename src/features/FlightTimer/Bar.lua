-- The bar: where it is, its look, and the time on it.

local _, ns = ...

local M = ns.FlightTimer
local Get = M.Get

local HEIGHT = 11 -- Blizzard's cast bar's; its art gets blurry when drawn larger
local TEXT_SCALE = 0.9 -- the small font at 9 points instead of 10
local TOP_GAP = 70 -- from the top of the screen to the bar's center: above Edit Mode's window, which starts at 100
local FILL = "ui-castingbar-filling-standard" -- gold; shown gray and tinted with COLOR
local COLOR = { 1, 0.5, 0.1 } -- orange

-- Whole seconds as minutes and seconds, marked if they're an estimate.
function M.FormatTime(seconds, estimated)
	return string.format("%s%d:%02d", estimated and "~" or "", math.floor(seconds / 60), seconds % 60)
end

-- Puts the bar where the active layout has it. Its offsets are in its own scale.
function M.PlaceBar()
	local bar = M.bar
	if not bar or not M.IsOn() then
		return
	end
	M.Y.default = math.floor(UIParent:GetHeight() / 2) - TOP_GAP
	local scale = Get(M.SCALE) / 100
	bar:SetScale(scale)
	bar:SetWidth(Get(M.WIDTH))
	bar:ClearAllPoints()
	bar:SetPoint("CENTER", UIParent, "CENTER",
		(Get(M.X) + Get(M.OFFSETS.x)) / scale, (Get(M.Y) + Get(M.OFFSETS.y)) / scale)

	local hidden = Get(M.HIDE_DESTINATION)
	bar.Name:SetShown(not hidden)
	bar.Time:ClearAllPoints()
	if hidden then
		bar.Time:SetPoint("CENTER")
	else
		bar.Time:SetPoint("RIGHT", -6, 0)
	end
end

-- Shows a duration and what is left of it, or without a duration the time flown.
function M.ShowTime(duration, estimated, flown)
	local bar = M.bar
	local seconds
	if duration then
		local left = math.max(0, duration - flown)
		bar:SetMinMaxValues(0, duration)
		bar:SetValue(left)
		seconds = math.ceil(left)
	else
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(1)
		seconds = math.floor(flown)
	end
	if seconds ~= bar.seconds or estimated ~= bar.estimated then
		bar.seconds, bar.estimated = seconds, estimated
		bar.Time:SetText(M.FormatTime(seconds, estimated))
	end
end

function M.ShowFlight()
	M.ShowTime(M.flight.duration, M.flight.estimated, GetTime() - M.flight.start)
end

function M.CreateBar()
	local bar = CreateFrame("StatusBar", nil, UIParent)
	M.bar = bar
	bar:SetHeight(HEIGHT)
	bar:SetStatusBarTexture(FILL)
	bar:SetStatusBarDesaturated(true)
	bar:SetStatusBarColor(COLOR[1], COLOR[2], COLOR[3])
	bar:SetClampedToScreen(true)
	bar:SetMovable(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnMouseDown", M.Select)
	bar:SetScript("OnDragStart", function(self)
		self:StartMoving()
		M.StartGuides()
	end)
	bar:SetScript("OnHide", M.StopGuides)
	bar:SetScript("OnDragStop", M.OnDragStop)
	bar:Hide()
	ns.AddCastBarArt(bar, HEIGHT)

	bar.Name = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.Time = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.Name:SetTextScale(TEXT_SCALE)
	bar.Time:SetTextScale(TEXT_SCALE)
	bar.Name:SetPoint("LEFT", 6, 0)
	bar.Name:SetPoint("RIGHT", bar.Time, "LEFT", -6, 0)
	bar.Name:SetJustifyH("LEFT")
	bar.Name:SetWordWrap(false)

	bar.Highlight = CreateFrame("Frame", nil, bar)
	bar.Highlight:SetAllPoints()
end
