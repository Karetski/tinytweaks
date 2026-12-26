-- What the dragged bar snaps to, by the rules of Blizzard's EditModeMagnetismManager (FindClosestGridLine) but only to
-- the grid and the screen, and the red lines that show it during the drag, as for Blizzard's frames
-- (EditModeManager.lua, RefreshSnapPreviewLines; MagnetismPreviewLineTemplate).

local _, ns = ...

local M = ns.FlightTimer

local SNAP_RANGE = 8 -- on screen, as EditModeMagnetismManager.magnetismRange
local LINE_WIDTH = 1.5

-- Each direction the bar snaps in: the names of its sides, how to measure it, and the ends of its line on the
-- screen. found is the closest snap, one table reused, since this runs every frame of a drag: { point = the bar's side,
-- relativePoint, offset? (as EditModeMagnetismManager describes a snap), move = how far the bar has to go, line = where it
-- snaps to, from the screen's center, distance }.
local X = { low = "LEFT", high = "RIGHT", size = "GetWidth", from = "TOP", to = "BOTTOM", found = {} }
local Y = { low = "BOTTOM", high = "TOP", size = "GetHeight", from = "LEFT", to = "RIGHT", found = {} }

local guides -- the frame with the lines, X.guide and Y.guide; created on the first drag
local lastX, lastY -- where the bar was when they were last updated

-- The bar's center from the screen's, on screen.
function M.BarCenter()
	local x, y = M.bar:GetCenter()
	local scale = M.bar:GetScale()
	return x * scale - UIParent:GetWidth() / 2, y * scale - UIParent:GetHeight() / 2
end

local function Try(found, range, point, side, line, relativePoint, offset)
	local distance = math.abs(line - side)
	if distance <= range and (not found.point or distance < found.distance) then
		found.point, found.relativePoint, found.offset = point, relativePoint, offset
		found.distance, found.move, found.line = distance, line - side, line
	end
end

-- The closest thing in range for a bar with its center at `center`, or nil.
local function FindSnap(axis, center)
	local found, low, high = axis.found, axis.low, axis.high
	local half = M.bar[axis.size](M.bar) * M.bar:GetScale() / 2
	local lowSide, highSide = center - half, center + half
	local screenHalf = UIParent[axis.size](UIParent) / 2
	local range = SNAP_RANGE / UIParent:GetEffectiveScale()
	found.point = nil
	Try(found, range, low, lowSide, -screenHalf, low)
	Try(found, range, high, highSide, screenHalf, high)
	Try(found, range, "CENTER", center, 0, "CENTER")
	Try(found, range, low, lowSide, 0, "CENTER")
	Try(found, range, high, highSide, 0, "CENTER")
	local grid = EditModeManagerFrame.Grid
	local spacing = grid:IsShown() and grid.gridSpacing
	for i = 1, spacing and math.floor(screenHalf / spacing) or 0 do
		local line = i * spacing
		for sign = 1, -1, -2 do
			Try(found, range, low, lowSide, sign * line, low, sign * line)
			Try(found, range, high, highSide, sign * line, high, sign * line)
			Try(found, range, "CENTER", center, sign * line, "CENTER", sign * line)
		end
	end
	return found.point and found or nil
end

-- What a bar with its center at x, y snaps to horizontally and vertically, each nil for nothing. Valid until the
-- next call.
function M.FindSnaps(x, y)
	if EditModeManagerFrame:IsSnapEnabled() then
		return FindSnap(X, x), FindSnap(Y, y)
	end
end

-- The lines ---------------------------------------------------------------------------------------

local function CreateGuides()
	guides = CreateFrame("Frame", nil, UIParent)
	guides:SetFrameStrata("HIGH")
	guides:SetAllPoints()
	local width = LINE_WIDTH
	if PixelUtil and type(PixelUtil.GetNearestPixelSize) == "function" then
		width = PixelUtil.GetNearestPixelSize(LINE_WIDTH, guides:GetEffectiveScale(), LINE_WIDTH)
	end
	for _, axis in ipairs({ X, Y }) do
		axis.guide = guides:CreateTexture(nil, "OVERLAY")
		axis.guide:SetColorTexture(1, 0, 0)
		axis.guide:SetSize(width, width) -- its two ends stretch it one way
		axis.guide:Hide()
	end
end

local function ShowGuide(axis, line)
	if line == axis.shownAt then
		return
	end
	axis.shownAt = line
	axis.guide:SetShown(line ~= nil)
	if line then
		local x, y = axis == X and line or 0, axis == Y and line or 0
		axis.guide:SetPoint(axis.from, guides, axis.from, x, y)
		axis.guide:SetPoint(axis.to, guides, axis.to, x, y)
	end
end

local function UpdateGuides()
	if not M.IsEditing() then
		M.StopGuides() -- Edit Mode closed with the bar held
		return
	end
	local x, y = M.BarCenter()
	if x == lastX and y == lastY then
		return
	end
	lastX, lastY = x, y
	local snapX, snapY = M.FindSnaps(x, y)
	ShowGuide(X, snapX and snapX.line)
	ShowGuide(Y, snapY and snapY.line)
end

-- Shows the lines while the bar is dragged. The updates must not outlive the drag, also when the bar hides first.
function M.StartGuides()
	if not guides then
		CreateGuides()
	end
	lastX, lastY = nil, nil
	M.bar:SetScript("OnUpdate", UpdateGuides)
end

function M.StopGuides()
	M.bar:SetScript("OnUpdate", nil)
	if guides then
		ShowGuide(X, nil)
		ShowGuide(Y, nil)
	end
end
