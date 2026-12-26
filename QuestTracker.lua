--[[
	QuestTracker: a compact objective tracker. On by default; "Compact quest tracker" on the Map &
	Quests tab of the TinyTweaks settings window turns it off.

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
	  * While compact is off, the hooks make no widget call. When it begins (the checkbox, or a section
	    Blizzard adds while it's on), Blizzard's anchors, heights and first section are read with
	    getters, since TinyTweaks hasn't touched them; from then on the hooks keep them current.
	    Turning it off repeats Blizzard's last calls: each header at scale 1 on Blizzard's anchors, the
	    first section at Blizzard's offset, each section at Blizzard's height (plus what was cut from
	    its quests' lines, see below).
	  * "Compact completed quests", a second checkbox that needs the first, leaves only the title of a
	    quest that is ready to turn in. After Blizzard lays out such a quest's block, the lines under
	    the title are hidden and the block gets the title's height (or its item button's, if taller).
	    The next quest hangs from the block and follows; the section gets shorter by the same amount.
	    The lines stay while a finished objective is still fading, when they say a click completes the
	    quest, and when Blizzard shows no icon beside the title, since nothing else would say the
	    quest is complete. Blizzard doesn't show a line again that stays in use, so TinyTweaks shows
	    the lines it hid when the quest is no longer compact.
	  * Blizzard decides which quests fit from the heights it measures, so hiding a line afterwards
	    wouldn't make room for another quest. It measures a line's text right after SetText; a
	    post-hook on that SetText gives a turn-in line's text almost no height, so Blizzard itself
	    counts the quest as short and goes on to the next one. What the text lost (`cut`) is given
	    back when the line has to show after all. Lists change the next time Blizzard lays the
	    section out, not at the click on the checkbox.

	  * "Show quest count", a checkbox of its own, writes how many quests are in the player's log and
	    how many fit ("12/40") at the right end of the Quests header, red while the log is full. The
	    numbers are the ones Blizzard's quest log shows (QuestLogQuests_ShowQuestCount in
	    Camelot/QuestMapFrameUtils.lua).

	Limitation: Blizzard still counts its own header sizes, and the 4 above a hidden line, when it
	decides which quests fit, so a quest can be left out a few pixels before the tracker is full.

	Stored (account-wide, not per layout): TinyTweaksDB.questTracker = { compact = false?,
	completed = false?, count = false? }, each key absent while on, the table absent while all are.

	Taint notes: TinyTweaks only makes widget calls (SetScale, SetPoint, SetHeight, Show, Hide) on the
	tracker's headers, sections, quest blocks and their lines, from the checkboxes and from post-hooks
	on the headers', sections' and line texts' own widget methods, on the sections' GetBlock and
	LayoutBlock and on the blocks' GetLine. The tracker's own height, which would also make room, is
	never set: its OnSizeChanged runs Blizzard's layout, which would run as addon code. It never writes
	a Blizzard field and never calls the tracker's own functions (Update, UpdateHeight, MarkDirty,
	LayoutBlock would run Blizzard's layout as addon code). The values come from the hooked calls'
	arguments, from widget getters and from reading the blocks' fields, kept in local tables keyed by
	frame. ObjectiveTrackerFrame itself, an Edit Mode system frame whose SetPoint and SetScale are
	Blizzard overrides, is never moved or scaled. The quest count is TinyTweaks' own font string on the
	Quests header, a region that no Blizzard code walks, kept in a local; Blizzard's title isn't
	touched. Nothing in the tracker is protected, so all of this applies in combat too.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local LABEL = "Compact quest tracker"
local HEADER_SCALE = 0.7
-- The lines Blizzard gives a quest that is ready to turn in, by their key in the block's usedLines.
local TURN_IN_LINES = { QuestComplete = true, Waypoint = true }
local LINE_SPACING = 4 -- above each line (Blizzard_ObjectiveTrackerModule.lua, lineSpacing)
local COUNT_RIGHT = 20 -- from the header's right edge, clear of its collapse button
local NO_HEIGHT = 0.001 -- 0 would let the text decide its height

local tracker
local headers = {} -- each header followed → true
local sections = {} -- each section followed → true
-- While compact: Blizzard's state, from its getters when compact begins, then from its calls.
local anchors = {} -- header → { [point] = { point, relativeTo, relativePoint, x, y } }, at scale 1
local heights = {} -- section → the height Blizzard gave it
local first = {} -- the section Blizzard placed first (.section) and its offset from the top (.y)
local blocks = {} -- each quest block followed → true
local lines = {} -- the text of each line followed → the line
local cut = {} -- line → the height its text lost before Blizzard measured it
local shortened = {} -- quest block → how much shorter it is than the height Blizzard counts for it
local countText -- the quest count on the Quests header, made when it is first shown
local countedQuests -- the number in it
local busy = false -- set while TinyTweaks makes the widget calls its own hooks watch

-- Storage ---------------------------------------------------------------------------------------

local function IsCompact()
	local db = ns.db.questTracker
	return db == nil or db.compact ~= false
end

local function IsCompletedChosen()
	local db = ns.db.questTracker
	return db == nil or db.completed ~= false
end

local function IsCompletedCompact()
	return IsCompact() and IsCompletedChosen()
end

local function IsCountOn()
	local db = ns.db.questTracker
	return db == nil or db.count ~= false
end

-- Stored only while off: absent means the default, on.
local function SetValue(key, on)
	local db = ns.db.questTracker or {}
	if on then
		db[key] = nil
	else
		db[key] = false
	end
	ns.db.questTracker = next(db) ~= nil and db or nil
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

-- What the lines of a block lost before Blizzard measured them.
local function CutFromBlock(block)
	local total = 0
	if blocks[block] then
		for _, line in pairs(block.usedLines) do
			total = total + (cut[line] or 0)
		end
	end
	return total
end

-- The same for all blocks a section shows. Blizzard links them from firstBlock on.
local function CutFromBlocks(section)
	local total = 0
	local block = section.firstBlock
	while block do
		total = total + CutFromBlock(block)
		block = block.nextBlock
	end
	return total
end

-- Blizzard's height and place for a section, from its getters. Only while TinyTweaks hasn't
-- changed them.
local function ReadSection(section)
	ReadHeader(section.Header)
	-- With compact off, a block is as tall as its text, also when Blizzard counted it without a cut.
	heights[section] = section:GetHeight() - CutFromBlocks(section)
	for i = 1, section:GetNumPoints() do
		local point, relativeTo, relativePoint, _, y = section:GetPoint(i)
		if point == "TOP" and relativeTo == tracker and relativePoint == "TOP" then
			first.section, first.y = section, y
		end
	end
end

-- Whether a quest's block shows nothing but its title, Blizzard's icon and that it can be turned in.
local function IsReadyForTurnIn(block)
	if not (block.poiButton and block.poiIsComplete and block.usedLines and block.HeaderText) then
		return false
	end
	for key in pairs(block.usedLines) do
		if not TURN_IN_LINES[key] then
			return false
		end
	end
	return true
end

-- The height of a block with only its title, no less than the button at its right edge.
local function TitleHeight(block)
	local height = block.HeaderText:GetHeight()
	if block.rightEdgeFrame then
		height = math.max(height, block.rightEdgeFrame:GetHeight())
	end
	return height
end

-- Whether Blizzard is adding the only line of a quest that is ready to turn in. Blizzard says so on the
-- block only after its lines, so a Waypoint line, which unfinished quests have too, counts once an
-- earlier layout did; QuestComplete is only for completed quests.
local function IsTurnInLine(line, text)
	local block = line.parentBlock
	if not (line.objectiveKey == "QuestComplete" or line.objectiveKey == "Waypoint" and block.poiIsComplete) then
		return false
	end
	-- Quests that a click completes, and quests without an icon, keep their lines.
	if text == QUEST_WATCH_QUEST_COMPLETE or C_CVar and C_CVar.GetCVar and C_CVar.GetCVar("questPOI") == "0" then
		return false
	end
	for key, other in pairs(block.usedLines) do
		if other.used and not TURN_IN_LINES[key] then
			return false
		end
	end
	return true
end

-- What the blocks a section shows give up together.
local function FreedByBlocks(section)
	local freed = 0
	local block = section.firstBlock
	while block do
		freed = freed + (shortened[block] or 0)
		block = block.nextBlock
	end
	return freed
end

local function HasQuestCount()
	return C_QuestLog ~= nil and type(C_QuestLog.GetNumQuestLogEntries) == "function"
		and Constants ~= nil and Constants.QuestLogConsts ~= nil
		and Constants.QuestLogConsts.MAXIMUM_NUM_QUESTS_LOG_CAN_ACCEPT ~= nil
end

-- Apply -----------------------------------------------------------------------------------------

-- Runs fn(...) with TinyTweaks' own widget calls hidden from its hooks.
local function Run(fn, ...)
	busy = true
	ns.Try(fn, ...)
	busy = false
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

-- Gives the text of a line that only says a quest can be turned in almost no height, so that Blizzard counts little for it, but leaves the
-- quest the room its button needs.
local function CutLine(text, line, value)
	if not IsTurnInLine(line, value) then
		return
	end
	local full = text:GetHeight()
	local block = line.parentBlock
	local room = TitleHeight(block) - block.HeaderText:GetHeight() - LINE_SPACING
	local height = math.max(NO_HEIGHT, math.min(full, room))
	text:SetHeight(height)
	cut[line] = full - height
end

local function ShowLine(line)
	if cut[line] then
		line.Text:SetHeight(0) -- as tall as its text
		line:SetHeight(line.Text:GetHeight())
	end
	line:Show()
end

-- A quest's block with only its title if it's ready to turn in, or as Blizzard laid it out.
local function FitBlock(block)
	local compact = IsCompletedCompact() and IsReadyForTurnIn(block)
	local fromLines = CutFromBlock(block)
	if not compact and not shortened[block] and fromLines == 0 then
		return
	end
	local height = block.height + fromLines
	if compact then
		height = math.min(height, TitleHeight(block))
	end
	shortened[block] = height ~= block.height and block.height - height or nil
	for _, line in pairs(block.usedLines) do
		if compact then
			line:Hide()
		else
			ShowLine(line)
		end
	end
	block:SetHeight(height)
end

local function FitBlocks(section)
	local block = section.firstBlock
	while block do
		FitBlock(block)
		block = block.nextBlock
	end
end

local function SizeSection(section)
	local height = heights[section] - FreedByBlocks(section)
	if IsCompact() then
		height = height - Freed(section.Header:GetHeight())
	end
	section:SetHeight(math.max(0, height))
end

local function PlaceFirst()
	local y = first.y
	if IsCompact() then
		y = y + Freed(tracker.Header:GetHeight())
	end
	first.section:SetPoint("TOP", 0, y)
end

local function ApplySections()
	for section in pairs(sections) do
		FitBlocks(section)
		SizeSection(section)
	end
end

-- Every header, section and quest as compact has them, or as Blizzard last set them.
local function ApplyAll()
	for header in pairs(headers) do
		ScaleHeader(header)
	end
	ApplySections()
	if first.section then
		PlaceFirst()
	end
end

local function Toggle(on)
	SetValue("compact", on)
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

local function ToggleCompleted(on)
	SetValue("completed", on)
	Run(ApplySections)
end

-- The quest count on the Quests header, or none while it's off.
local function UpdateCount()
	local section = QuestObjectiveTracker
	if not IsCountOn() or not HasQuestCount() or not sections[section] then
		if countText then
			countText:Hide()
		end
		return
	end
	if not countText then
		countText = section.Header:CreateFontString(nil, "ARTWORK", "ObjectiveTrackerHeaderFont")
		countText:SetPoint("RIGHT", section.Header, "RIGHT", -COUNT_RIGHT, 0)
	end
	countText:Show()
	local _, quests = C_QuestLog.GetNumQuestLogEntries()
	if quests == countedQuests then
		return -- the quest log updates often, mostly for progress on a quest
	end
	countedQuests = quests
	local limit = Constants.QuestLogConsts.MAXIMUM_NUM_QUESTS_LOG_CAN_ACCEPT
	countText:SetText(quests .. "/" .. limit)
	if quests >= limit then
		countText:SetTextColor(1, 0.1, 0.1)
	else
		countText:SetTextColor(1, 1, 1)
	end
end

local function ToggleCount(on)
	SetValue("count", on)
	UpdateCount()
end

-- Blizzard hooks --------------------------------------------------------------------------------
-- While compact is off they make no widget call: TinyTweaks then leaves the tracker to Blizzard.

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

-- Blizzard set a line's text and measures it next. Anything cut from an earlier text is over, also while
-- compact is off.
local function OnLineText(text, value)
	if busy then
		return
	end
	local line = lines[text]
	cut[line] = nil
	if IsCompletedCompact() then
		Run(CutLine, text, line, value)
	end
end

-- Blizzard takes a line for a block, right before it sets the line's text.
local function OnGetLine(block, key)
	if not IsCompletedCompact() then
		return
	end
	local line = block.usedLines[key]
	if TURN_IN_LINES[key] and line and line.Text and not lines[line.Text] then
		lines[line.Text] = line
		hooksecurefunc(line.Text, "SetText", OnLineText)
	end
end

-- Blizzard takes a block for a quest, right before it fills it. Other kinds of block have no
-- SetPOIInfo.
local function OnGetBlock(section, id, template)
	if not IsCompletedCompact() then
		return
	end
	local block = section:GetExistingBlock(id, template)
	if block and not blocks[block] and block.SetPOIInfo and type(block.GetLine) == "function" then
		blocks[block] = true
		hooksecurefunc(block, "GetLine", OnGetLine)
	end
end

-- Blizzard laid out a quest (or another kind of block) in a section, at its own height; it sizes the
-- section after the last one. A block that didn't fit isn't used. This runs with only the headers
-- compact too: Blizzard reuses blocks, and FitBlock clears what a block gave up for an earlier quest.
local function OnLayoutBlock(_, block)
	if IsCompact() and block.used then
		Run(FitBlock, block)
	end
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
	if type(section.LayoutBlock) == "function" then
		hooksecurefunc(section, "LayoutBlock", OnLayoutBlock)
	end
	if type(section.GetBlock) == "function" and type(section.GetExistingBlock) == "function" then
		hooksecurefunc(section, "GetBlock", OnGetBlock)
	end
	FollowHeader(section.Header)
	if IsCompact() then
		ReadSection(section)
		Run(FitBlocks, section)
		Run(SizeSection, section)
		if first.section == section then
			Run(PlaceFirst)
		end
	end
	if section == QuestObjectiveTracker then
		UpdateCount()
	end
end

-- Settings ----------------------------------------------------------------------------------------

local compact = {
	kind = "toggle",
	label = LABEL,
	tooltip = "Makes the headers in the objective tracker smaller, so it takes less room.",
	default = true,
	get = IsCompact,
	set = Toggle,
}

local count = { -- added only on a client that tells the numbers
	kind = "toggle",
	label = "Show quest count",
	tooltip = "Shows how many quests are in your quest log, and how many fit, on the Quests header. It turns red when your quest log is full.",
	default = true,
	get = IsCountOn,
	set = ToggleCount,
}

local settings = {
	tab = "Map & Quests",
	title = "Quest Tracker",
	controls = {
		compact,
		{
			kind = "toggle",
			label = "Compact completed quests",
			tooltip = "Shows only the title of quests that are ready to turn in.",
			default = true,
			dependsOn = compact,
			get = IsCompletedChosen,
			set = ToggleCompleted,
		},
	},
}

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
		if HasQuestCount() then
			table.insert(settings.controls, count)
			ns:On("QUEST_LOG_UPDATE", UpdateCount)
		end
		ns:AddSettings(settings)
	end
end
