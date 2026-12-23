--[[
	QuestTracker: a compact objective tracker. Off by default; a checkbox on the TinyTweaks settings
	page turns it on.

	  * Every header of the tracker ("All Objectives" and each section's: Quests, Campaign,
	    Achievements…) is drawn at HEADER_SCALE, text, art and collapse button together.
	  * The room the smaller headers free is taken back. Blizzard keeps fixed room for its headers:
	    the first section starts 38 below the tracker's top (a file-local constant), and each section's
	    height counts 25 for its header. So after Blizzard places the first section, it moves up by what
	    the All Objectives header gave up; after Blizzard sizes a section, it gets shorter by what its
	    own header gave up. Quests hang from their section's header and follow it. Every gap Blizzard
	    keeps between rows stays as it is.
	  * A scaled frame's anchor offsets scale with it, so a header that Blizzard anchors with an offset
	    (All Objectives below a top padding provider, the Scenario header in from the left) gets its
	    anchors again with the offsets divided by the scale, and stays where Blizzard put it.
	  * While compact is off, every hook returns at once. When it begins (the checkbox, or a section
	    Blizzard adds while it's on), Blizzard's anchors, heights and first section are read with
	    getters, since TinyTweaks hasn't touched them; from then on the hooks keep them current.
	    Turning it off repeats Blizzard's last calls: each header at scale 1 on Blizzard's anchors, the
	    first section at Blizzard's offset, each section at Blizzard's height.

	Limitation: with a tracker height set in Edit Mode, Blizzard still counts its own header sizes when
	it decides which quests fit, so a quest can be left out a few pixels before the tracker is full.

	Stored (account-wide, not per layout): TinyTweaksDB.questTracker = { compact = true }, absent
	while off.

	Taint notes: TinyTweaks only makes widget calls (SetScale, SetPoint, SetHeight) on the tracker's
	headers and sections, from the checkbox and from post-hooks on those same widget methods. It
	never writes a Blizzard field and never calls the tracker's own functions (Update, UpdateHeight,
	MarkDirty would run Blizzard's layout as addon code). The values come from the hooked calls'
	arguments and from widget getters, kept in local tables keyed by frame. ObjectiveTrackerFrame
	itself, an Edit Mode system frame whose SetPoint and SetScale are Blizzard overrides, is never
	moved or scaled. Nothing in the tracker is protected, so all of this applies in combat too.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local LABEL = "Compact quest tracker"
local HEADER_SCALE = 0.7

local tracker
local headers = {} -- each header followed → true
local sections = {} -- each section followed → true
-- While compact: Blizzard's state, from its getters when compact begins, then from its calls.
local anchors = {} -- header → { [point] = { point, relativeTo, relativePoint, x, y } }, at scale 1
local heights = {} -- section → the height Blizzard gave it
local first = {} -- the section Blizzard placed first (.section) and its offset from the top (.y)
local busy = false -- set while TinyTweaks makes the widget calls its own hooks watch

-- Storage ---------------------------------------------------------------------------------------

local function IsCompact()
	local db = ns.db.questTracker
	return db ~= nil and db.compact == true
end

local function SetCompact(on)
	ns.db.questTracker = on and { compact = true } or nil
end

-- Compute ---------------------------------------------------------------------------------------

-- The height a header of this height gives up while compact.
local function Freed(height)
	return height * (1 - HEADER_SCALE)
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

-- Blizzard's height and place for a section, from its getters. Only while TinyTweaks hasn't
-- changed them.
local function ReadSection(section)
	ReadHeader(section.Header)
	heights[section] = section:GetHeight()
	for i = 1, section:GetNumPoints() do
		local point, relativeTo, relativePoint, _, y = section:GetPoint(i)
		if point == "TOP" and relativeTo == tracker and relativePoint == "TOP" then
			first.section, first.y = section, y
		end
	end
end

-- Apply -----------------------------------------------------------------------------------------

-- Runs fn(...) with TinyTweaks' own widget calls hidden from its hooks; an error is reported, not
-- raised into Blizzard's layout.
local function Run(fn, ...)
	busy = true
	local ok, err = pcall(fn, ...)
	busy = false
	if not ok then
		geterrorhandler()(err)
	end
end

-- Blizzard's anchor for a header again, with the offsets divided by the header's scale.
local function AnchorHeader(header, anchor)
	local scale = header:GetScale()
	header:SetPoint(anchor[1], anchor[2], anchor[3], anchor[4] / scale, anchor[5] / scale)
end

local function ScaleHeader(header)
	header:SetScale(IsCompact() and HEADER_SCALE or 1)
	for _, anchor in pairs(anchors[header]) do
		AnchorHeader(header, anchor)
	end
end

local function SizeSection(section)
	local height = heights[section]
	if IsCompact() then
		height = math.max(0, height - Freed(section.Header:GetHeight()))
	end
	section:SetHeight(height)
end

local function PlaceFirst()
	local y = first.y
	if IsCompact() then
		y = y + Freed(tracker.Header:GetHeight())
	end
	first.section:SetPoint("TOP", 0, y)
end

-- Every header and section as compact has them, or as Blizzard last set them.
local function ApplyAll()
	for header in pairs(headers) do
		ScaleHeader(header)
	end
	for section in pairs(sections) do
		SizeSection(section)
	end
	if first.section then
		PlaceFirst()
	end
end

local function Toggle(on)
	SetCompact(on)
	if on then
		for header in pairs(headers) do
			ReadHeader(header)
		end
		for section in pairs(sections) do
			ReadSection(section)
		end
	end
	Run(ApplyAll)
end

-- Blizzard hooks --------------------------------------------------------------------------------
-- Each one returns at once while compact is off: TinyTweaks then leaves the tracker to Blizzard.

-- Blizzard anchored a header: keep the anchor, and divide its offsets by the scale.
local function OnHeaderSetPoint(header, ...)
	if busy or not IsCompact() then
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
		Run(AnchorHeader, header, anchor)
	end
end

-- Blizzard places the first section with SetPoint("TOP", 0, -topModulePadding) and every later one
-- below the one before (Blizzard_ObjectiveTrackerContainer.lua, ObjectiveTrackerContainerMixin:Update).
local function OnSectionSetPoint(section, point, a, b)
	if busy or not IsCompact() or point ~= "TOP" then
		return
	end
	if type(a) == "number" then
		first.section, first.y = section, b
		Run(PlaceFirst)
	elseif first.section == section then
		first.section, first.y = nil, nil
	end
end

local function OnSectionSetHeight(section, height)
	if busy or not IsCompact() then
		return
	end
	heights[section] = height
	Run(SizeSection, section)
end

local function FollowHeader(header)
	headers[header] = true
	hooksecurefunc(header, "SetPoint", OnHeaderSetPoint)
	if IsCompact() then
		ReadHeader(header)
		Run(ScaleHeader, header)
	end
end

-- Blizzard adds the tracker's sections once the player enters the world, after TinyTweaks has loaded
-- (ObjectiveTrackerManager:Init), and lays them out right after.
local function FollowSection(section)
	if sections[section] or not section.Header then
		return
	end
	sections[section] = true
	hooksecurefunc(section, "SetPoint", OnSectionSetPoint)
	hooksecurefunc(section, "SetHeight", OnSectionSetHeight)
	FollowHeader(section.Header)
	if IsCompact() then
		ReadSection(section)
		Run(SizeSection, section)
		if first.section == section then
			Run(PlaceFirst)
		end
	end
end

-- Settings page section -------------------------------------------------------------------------

local function BuildSection(page)
	local section = CreateFrame("Frame", nil, page)
	section:SetSize(400, 30)

	local box = ns:CreateCheckbox(section, LABEL)
	box:SetPoint("TOPLEFT")
	box:SetScript("OnClick", function(self)
		Toggle(self:GetChecked())
	end)
	box:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, LABEL, "Makes the headers in the objective tracker smaller, so it takes less room.")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)

	section:SetScript("OnShow", function()
		box:SetChecked(IsCompact())
	end)
	return section
end

-- Init ------------------------------------------------------------------------------------------

local function HasTracker()
	return ObjectiveTrackerFrame ~= nil and ObjectiveTrackerFrame.Header ~= nil
		and type(ObjectiveTrackerFrame.modules) == "table" and type(ObjectiveTrackerFrame.AddModule) == "function"
end

-- Blizzard_ObjectiveTracker isn't load-on-demand, so it has loaded before TinyTweaks; its sections
-- usually come later (FollowSection).
function M:Init()
	ns:WhenLoaded("Blizzard_ObjectiveTracker", function()
		if not HasTracker() then
			return
		end
		tracker = ObjectiveTrackerFrame
		FollowHeader(tracker.Header)
		for _, section in ipairs(tracker.modules) do
			FollowSection(section)
		end
		hooksecurefunc(tracker, "AddModule", function(_, section)
			FollowSection(section)
		end)
	end)
	if tracker then
		ns:AddPageSection(BuildSection)
	end
end
