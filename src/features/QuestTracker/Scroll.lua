-- Scrolling the quests while not all of them fit: which part of the list shows, the lines that say how many more there
-- are above and below it, and the mouse wheel.

local _, ns = ...

local M = ns.QuestTracker

local MORE_HEIGHT = 4 -- less than its text, which reaches into the gaps above and below
local MORE_REACH = 5 -- how far into those gaps a click counts
local MORE_TEXT_SCALE = 0.8 -- of the quests' text
local MORE_LEFT = 20 -- where the quests' text begins (Blizzard_ObjectiveTrackerModule.lua, blockOffsetX)
local MORE_GRAY = 0.6
local ABOVE_QUESTS = 50 -- frame levels, more than a quest's buttons and bars go up

local rows = {} -- the whole list (M.ListRows)
local top, last = 1, 0 -- the first and last row that show
local wheel, moreAbove, moreBelow -- made when they are first needed
local rowsRoom = 0 -- the room for the list, with those lines

-- Compute ---------------------------------------------------------------------------------------

local function MoreRoom(section)
	return MORE_HEIGHT - section.fromBlockOffsetY
end

-- A zone's name is scrolled out of sight and back together with the zone's first quest.
local function IsFirstOfZone(i)
	return i > 1 and M.IsExpandedZone(rows[i - 1])
end

-- The last row that fits in the room when the list starts with this one; the one before it if not even this one does.
local function LastThatFits(section, from, room)
	local fits = from - 1
	for i = from, #rows do
		room = room - M.RowRoom(section, rows[i])
		if room < -0.5 then -- the heights are sums of fractions
			break
		end
		fits = i
	end
	return fits
end

-- The first row to show so that the list down to this one fits in the room, or this one if not even it does.
local function FirstThatFits(section, to, room)
	local first = to
	for i = to, 1, -1 do
		room = room - M.RowRoom(section, rows[i])
		if room < -0.5 then
			break
		end
		first = i
	end
	return first < to and IsFirstOfZone(first) and first + 1 or first
end

-- Sets which rows show, from the current first one on or, near the end of the list, from an earlier one that fills
-- the room.
local function FitList(section)
	last = LastThatFits(section, 1, rowsRoom)
	if last == #rows then
		top = 1
		return
	end
	local more = MoreRoom(section)
	top = math.max(1, math.min(top, FirstThatFits(section, #rows, rowsRoom - more)))
	local room = rowsRoom - (top > 1 and more or 0)
	last = LastThatFits(section, top, room)
	if last < #rows then
		last = LastThatFits(section, top, room - more)
		if last >= top and M.IsExpandedZone(rows[last]) then
			last = last - 1 -- a zone's name without a quest below it
		end
	end
end

local function CountQuests(section, from, to)
	local count = 0
	for i = from, to do
		count = count + M.QuestsIn(section, rows[i])
	end
	return count
end

-- Apply -----------------------------------------------------------------------------------------

local function ScrollTo(row)
	top = row
	M.ArrangeAgain()
end

local function OnWheel(_, delta)
	local step = delta > 0 and -1 or 1
	ScrollTo(top + step + (IsFirstOfZone(top + step) and step or 0))
end

local function ShowEarlier()
	ScrollTo(FirstThatFits(QuestObjectiveTracker, top - 1, rowsRoom - 2 * MoreRoom(QuestObjectiveTracker)))
end

local function ShowLater()
	ScrollTo(math.max(top, last) + 1)
end

-- A frame over the quests that takes the mouse wheel only: clicks and hovering go through it.
local function ShowWheel(section)
	if not wheel then
		wheel = CreateFrame("Frame", nil, section.ContentsFrame)
		wheel:SetAllPoints(section.ContentsFrame)
		wheel:SetFrameLevel(section.ContentsFrame:GetFrameLevel() + ABOVE_QUESTS)
		wheel:EnableMouse(false)
		wheel:EnableMouseWheel(true)
		wheel:SetScript("OnMouseWheel", OnWheel)
	end
	wheel:Show()
end

local function CreateMoreLine(section, onClick)
	local line = CreateFrame("Button", nil, section.ContentsFrame)
	line:SetHeight(MORE_HEIGHT)
	line:SetHitRectInsets(0, 0, -MORE_REACH, -MORE_REACH)
	line:SetPoint("LEFT", section.ContentsFrame, "LEFT", MORE_LEFT, 0)
	line:SetPoint("RIGHT", section.ContentsFrame, "RIGHT", 0, 0)
	line.Text = line:CreateFontString(nil, "ARTWORK", "ObjectiveTrackerLineFont")
	line.Text:SetTextScale(MORE_TEXT_SCALE)
	line.Text:SetPoint("LEFT")
	line.Text:SetTextColor(MORE_GRAY, MORE_GRAY, MORE_GRAY)
	line:SetScript("OnEnter", function()
		line.Text:SetTextColor(1, 1, 1)
	end)
	line:SetScript("OnLeave", function()
		line.Text:SetTextColor(MORE_GRAY, MORE_GRAY, MORE_GRAY)
	end)
	line:SetScript("OnClick", onClick)
	return line
end

-- Places a line for this many quests below the row above it, or hides it for none. Returns the last row.
local function PlaceMoreLine(section, line, count, above)
	if count == 0 then
		line:Hide()
		return above
	end
	if line.count ~= count then
		line.count = count
		line.Text:SetText(count .. " more")
	end
	line:Show()
	M.AddRoom(section, MoreRoom(section))
	return M.PlaceRow(section, line, above)
end

function M.HideScrolling()
	if wheel then
		wheel:Hide()
		moreAbove:Hide()
		moreBelow:Hide()
	end
end

-- Places the part of a section's list that shows in this room, below the row above it, and the rest out of sight.
function M.PlaceScrolled(section, above, room)
	rowsRoom = room
	M.ListRows(section, rows)
	FitList(section)
	local overflows = top > 1 or last < #rows
	if overflows then
		ShowWheel(section)
		moreAbove = moreAbove or CreateMoreLine(section, ShowEarlier)
		moreBelow = moreBelow or CreateMoreLine(section, ShowLater)
		above = PlaceMoreLine(section, moreAbove, CountQuests(section, 1, top - 1), above)
	else
		M.HideScrolling()
	end
	for i, row in ipairs(rows) do
		if i >= top and i <= last then
			above = M.ShowRow(section, row, above)
		else
			M.HideRow(section, row)
		end
	end
	if overflows then
		PlaceMoreLine(section, moreBelow, CountQuests(section, last + 1, #rows), above)
	end
end
