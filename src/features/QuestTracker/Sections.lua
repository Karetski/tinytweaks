-- The headers and sections of the objective tracker: smaller headers, and the room that frees taken back.

local _, ns = ...

local M = ns.QuestTracker

local HEADER_SCALE = 0.7

local headers = {} -- each header followed → true
local sections = {} -- each section followed → true
-- While compact: Blizzard's state, from its getters when compact begins, then from its calls.
local anchors = {} -- header → { [point] = { point, relativeTo, relativePoint, x, y } }, at scale 1
local heights = {} -- section → the height Blizzard gave it
local first = {} -- the section Blizzard placed first (.section) and its offset from the top (.y)

-- The height a header of this height gives up while compact.
local function Freed(height)
	return height * (1 - HEADER_SCALE)
end

function M.HeaderScale()
	return M.IsCompact() and HEADER_SCALE or 1
end

-- SetPoint's argument forms as (point, relativeTo, relativePoint, x, y); relativeTo defaults to the
-- frame's parent.
local function Normalize(parent, point, a, b, c, d)
	if type(b) == "string" then
		return point, a or parent, b, c or 0, d or 0
	elseif a == nil or type(a) == "number" then
		return point, parent, point, a or 0, b or 0
	end
	return point, a, point, b or 0, c or 0
end

-- Read ------------------------------------------------------------------------------------------

-- Blizzard's anchors for a header, from GetPoint. Only while the header is at scale 1, as Blizzard
-- left it.
local function ReadHeader(header)
	local list = {}
	for i = 1, header:GetNumPoints() do
		local point, relativeTo, relativePoint, x, y = header:GetPoint(i)
		list[point] = { point, relativeTo, relativePoint, x, y }
	end
	anchors[header] = list
end

-- Blizzard's height for a section, from its getter. Only while TinyTweaks hasn't changed it.
function M.ReadHeight(section)
	-- With everything off, a block is as tall as its text, also when Blizzard counted another height.
	heights[section] = section:GetHeight() - M.CutFromBlocks(section)
end

-- Blizzard's anchors for a section's header, and the section's place if it is the first. Only while
-- TinyTweaks hasn't changed them.
local function ReadSection(section)
	ReadHeader(section.Header)
	for i = 1, section:GetNumPoints() do
		local point, relativeTo, relativePoint, _, y = section:GetPoint(i)
		if point == "TOP" and relativeTo == M.tracker and relativePoint == "TOP" then
			first.section, first.y = section, y
		end
	end
end

-- Reads what Blizzard last set, when compact begins.
function M.ReadFromBlizzard()
	for header in pairs(headers) do
		ReadHeader(header)
	end
	for section in pairs(sections) do
		ReadSection(section)
		if not M.IsPlaced(section) then
			M.ReadHeight(section)
		end
	end
end

function M.IsFollowed(section)
	return sections[section] == true
end

-- Apply -----------------------------------------------------------------------------------------

-- Blizzard's anchor for a header again, with the offsets divided by the header's scale.
local function AnchorHeader(header, anchor)
	local scale = header:GetScale()
	header:SetPoint(anchor[1], anchor[2], anchor[3], anchor[4] / scale, anchor[5] / scale)
end

local function ScaleHeader(header)
	header:SetScale(M.HeaderScale())
	for _, anchor in pairs(anchors[header]) do
		AnchorHeader(header, anchor)
	end
end

-- What the blocks a section shows give up together.
local function FreedByBlocks(section)
	local freed = 0
	local block = section.firstBlock
	while block do
		freed = freed + M.ShortenedBy(block) + M.GivenUp(block)
		block = block.nextBlock
	end
	return freed
end

function M.SizeSection(section)
	local height = heights[section] - FreedByBlocks(section)
	if M.IsCompact() then
		height = height - Freed(section.Header:GetHeight())
	end
	section:SetHeight(math.max(0, height))
end

local function PlaceFirst()
	local y = first.y
	if M.IsCompact() then
		y = y + Freed(M.tracker.Header:GetHeight())
	end
	first.section:SetPoint("TOP", 0, y)
end

-- After Blizzard sized a section: at the end of a layout, or on every frame while it slides, when the quests
-- are still in place.
local function OnSized(section)
	M.PlaceIfLaidOut(section)
	M.SizeSection(section)
end

local function ApplySection(section)
	M.FitBlocks(section)
	if M.IsPlaced(section) then
		M.PlaceBlocks(section)
	end
	M.SizeSection(section)
end

function M.ApplySections()
	for section in pairs(sections) do
		ApplySection(section)
	end
end

-- Every header, section and quest as compact has them, or as Blizzard last set them.
function M.ApplyAll()
	for header in pairs(headers) do
		ScaleHeader(header)
	end
	M.ApplySections()
	if first.section then
		PlaceFirst()
	end
end

-- Blizzard hooks --------------------------------------------------------------------------------
-- While compact, scrolling and grouping are off they make no widget call: TinyTweaks then leaves the tracker to
-- Blizzard.

-- Blizzard anchored a header: keep the anchor, and divide its offsets by the scale.
local function OnHeaderSetPoint(header, ...)
	if M.busy or not M.IsCompact() then
		return
	end
	local point, relativeTo, relativePoint, x, y = Normalize(header:GetParent(), ...)
	local anchor = anchors[header][point]
	if anchor then
		anchor[2], anchor[3], anchor[4], anchor[5] = relativeTo, relativePoint, x, y
	else
		anchor = { point, relativeTo, relativePoint, x, y }
		anchors[header][point] = anchor
	end
	if x ~= 0 or y ~= 0 then
		M.Run(AnchorHeader, header, anchor)
	end
end

-- Blizzard places the first section with SetPoint("TOP", 0, -topModulePadding) and every later one
-- below the one before (Blizzard_ObjectiveTrackerContainer.lua, ObjectiveTrackerContainerMixin:Update).
local function OnSectionSetPoint(section, point, a, b)
	if M.busy or point ~= "TOP" then
		return
	end
	M.PlaceIfRoomChanged(section)
	if not M.IsCompact() then
		return
	end
	if type(a) == "number" then
		first.section, first.y = section, b
		M.Run(PlaceFirst)
	elseif first.section == section then
		first.section, first.y = nil, nil
	end
end

local function OnSectionSetHeight(section, height)
	if M.busy or not M.IsAdjusted(section) then
		return
	end
	heights[section] = height
	M.Run(OnSized, section)
end

function M.FollowHeader(header)
	headers[header] = true
	hooksecurefunc(header, "SetPoint", OnHeaderSetPoint)
	if M.IsCompact() then
		ReadHeader(header)
		M.Run(ScaleHeader, header)
	end
end

-- Blizzard adds the tracker's sections once the player enters the world, after TinyTweaks has loaded
-- (ObjectiveTrackerManager:Init), and lays them out right after.
function M.FollowSection(section)
	if sections[section] or not section.Header then
		return
	end
	sections[section] = true
	hooksecurefunc(section, "SetPoint", OnSectionSetPoint)
	hooksecurefunc(section, "SetHeight", OnSectionSetHeight)
	if type(section.LayoutBlock) == "function" then
		hooksecurefunc(section, "LayoutBlock", M.OnLayoutBlock)
	end
	if type(section.GetBlock) == "function" and type(section.GetExistingBlock) == "function" then
		hooksecurefunc(section, "GetBlock", M.OnGetBlock)
	end
	M.FollowHeader(section.Header)
	if M.IsAdjusted(section) then
		M.ReadHeight(section)
		M.Run(ApplySection, section)
	end
	if M.IsCompact() then
		ReadSection(section)
		if first.section == section then
			M.Run(PlaceFirst)
		end
	end
	if section == QuestObjectiveTracker then
		M.UpdateCount()
	end
end
