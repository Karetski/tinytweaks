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

	  * "Group quests by zone", off by default and independent of the others, puts the quests of the Quests
	    section under the name of their zone. The zone is the header the quest is under in the quest log,
	    so it can be a category too (a class, a dungeon). The zone the player is in comes first, the others in
	    the order Blizzard lists their first quest; popups of automatic quests stay above them all.
	  * Blizzard lays the quests out in its own order, each hanging from the one before. When it then
	    sizes the section, TinyTweaks hangs the same blocks from each other in the order of the zones, with
	    a row of its own for each zone's name, and the section grows by those rows. Every gap is Blizzard's.
	    A zone's row looks like a section's header at the same scale, but less tall and with a fainter band.
	  * A click on a zone's name collapses it or expands it. The blocks of a collapsed zone aren't
	    hidden but placed far above the screen: Blizzard waits for the animations of finished objectives,
	    which need a visible line, and a quest's item button and bars hang from its block, so they go along.
	  * Blizzard has to count the zones' rows, and not the collapsed quests, when it decides which quests
	    fit. As with completed quests, a post-hook on SetText changes the height of a text right before
	    Blizzard measures it: the title of a zone's first quest gets the room of the zone's row on top of
	    its own height, and the texts of a collapsed zone's quests almost none. The texts get their own
	    height back as soon as Blizzard has counted the quest.

	Limitations: Blizzard still counts its own header sizes, the 4 above a hidden line, and the gaps
	between and inside a collapsed zone's quests when it decides which quests fit, so a quest can be left
	out a little before the tracker is full. Which quests fit is decided in Blizzard's order, not by zone,
	and a gamepad moves through the quests in that order too, those of a collapsed zone included, though they
	are out of sight.

	Stored (account-wide, not per layout): TinyTweaksDB.questTracker = { compact = false?,
	completed = false?, count = false?, zones = true?, collapsed = { [zone name] = true }? }, each key
	absent while at its default (the first three on, zones off, no zone collapsed), the table absent
	while all are.

	Taint notes: TinyTweaks only makes widget calls (SetScale, SetPoint, SetHeight, Show, Hide) on the
	tracker's headers, sections, quest blocks and their lines, from the checkboxes and from post-hooks
	on the headers', sections', titles' and line texts' own widget methods, on the sections' GetBlock and
	LayoutBlock and on the blocks' GetLine. The tracker's own height, which would also make room, is
	never set: its OnSizeChanged runs Blizzard's layout, which would run as addon code. It never writes
	a Blizzard field and never calls the tracker's own functions (Update, UpdateHeight, MarkDirty,
	LayoutBlock would run Blizzard's layout as addon code). The values come from the hooked calls'
	arguments, from widget getters and from reading the blocks' fields, kept in local tables keyed by
	frame. ObjectiveTrackerFrame itself, an Edit Mode system frame whose SetPoint and SetScale are
	Blizzard overrides, is never moved or scaled. The quest count is TinyTweaks' own font string on the
	Quests header, a region that no Blizzard code walks, kept in a local; Blizzard's title isn't
	touched. The zones' rows are TinyTweaks' own buttons on the Quests section's ContentsFrame, a plain
	frame that lays nothing out by its children, so they show, hide and scale with the section; Blizzard
	never anchors anything to them. Only gamepad navigation walks the children, to find the buttons it can
	select. It expects addon frames there (Blizzard_GamepadSmartNavigation/Utility.lua reads what they hold
	behind securecallfunction), so a gamepad can reach the zones' names. Blizzard clears a block's points
	before it places it, and only hangs it from blocks it has already placed in the same layout, so the
	order TinyTweaks hangs them in can't make a circle of anchors with Blizzard's. Nothing in the tracker
	is protected, so all of this applies in combat too.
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
local SECTION_HEIGHT = 26 -- a section's header at scale 1 (ObjectiveTrackerModuleHeaderTemplate)
local ZONE_HEIGHT = 20 -- a zone's row at scale 1
local ZONE_RAISE = 2 -- how far above its middle a zone's name and button sit, clear of the band's line
local BAND = "UI-QuestTracker-Secondary-Objective-Header" -- the art behind a section's header
local ZONE_BAND_ALPHA = 0.5 -- of the band behind a zone's name, fainter than a section header's
local OFF_SCREEN = 10000 -- above the tracker, for the quests of a collapsed zone

local tracker
local headers = {} -- each header followed → true
local sections = {} -- each section followed → true
-- While compact: Blizzard's state, from its getters when compact begins, then from its calls.
local anchors = {} -- header → { [point] = { point, relativeTo, relativePoint, x, y } }, at scale 1
local heights = {} -- section → the height Blizzard gave it
local first = {} -- the section Blizzard placed first (.section) and its offset from the top (.y)
local blocks = {} -- each quest block followed → true
local titles = {} -- the text of each followed block's title → the block
local lines = {} -- the text of each line followed → the line
-- Line, or quest block for its title → the height the text lost before Blizzard measured it; below 0 for a
-- title that gained some.
local cut = {}
local resized = {} -- each text that has a height from TinyTweaks instead of its own → true
local titleHeights = {} -- quest block → its title's own height, where Blizzard counts another
local shortened = {} -- quest block → how much shorter it is than the height Blizzard counts for it
local canGroup = false -- whether the client tells a quest's zone
local zoneNames = {} -- quest ID → the name of its zone
local zones = {} -- the names of the zones in the tracker, in order
local zoneRows = {} -- their rows, a button each, made as more are needed
-- Quest block → what grouping takes off its section's height for it: all of it in a collapsed zone, less
-- the room of the zone's row for the first one in a zone.
local givenUp = {}
local laidOut = false -- whether Blizzard has laid out quests since they were last grouped
local countText -- the quest count on the Quests header, made when it is first shown
local countedQuests -- the number in it
local busy = false -- set while TinyTweaks makes the widget calls its own hooks watch

-- Storage ---------------------------------------------------------------------------------------

local Get, Set = ns.AccountSettings("questTracker", { compact = true, completed = true, count = true, zones = false })

local function IsCompact()
	return Get("compact")
end

local function IsCompletedChosen()
	return Get("completed")
end

local function IsCompletedCompact()
	return IsCompact() and IsCompletedChosen()
end

local function IsCountOn()
	return Get("count")
end

local function IsByZone()
	return Get("zones")
end

-- Whether a section's quests are grouped by zone.
local function IsGrouped(section)
	return canGroup and section == QuestObjectiveTracker and IsByZone()
end

-- Whether TinyTweaks changes a section's height.
local function IsAdjusted(section)
	return IsCompact() or IsGrouped(section)
end

local function IsZoneCollapsed(zone)
	local collapsed = Get("collapsed")
	return collapsed ~= nil and collapsed[zone] == true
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

-- What the title and lines of a block lost before Blizzard measured them, and whether any was changed.
local function CutFromBlock(block)
	local total, isCut = 0, false
	if blocks[block] then
		total, isCut = cut[block] or 0, cut[block] ~= nil
		for _, line in pairs(block.usedLines) do
			if cut[line] then
				total, isCut = total + cut[line], true
			end
		end
	end
	return total, isCut
end

-- The same for all blocks a section shows. Blizzard links them from firstBlock on.
local function CutFromBlocks(section)
	local total = 0
	local block = section.firstBlock
	while block do
		total = total + (CutFromBlock(block))
		block = block.nextBlock
	end
	return total
end

-- Blizzard's height for a section, from its getter. Only while TinyTweaks hasn't changed it.
local function ReadHeight(section)
	-- With everything off, a block is as tall as its text, also when Blizzard counted another height.
	heights[section] = section:GetHeight() - CutFromBlocks(section)
end

-- Blizzard's anchors for a section's header, and the section's place if it is the first. Only while
-- TinyTweaks hasn't changed them.
local function ReadSection(section)
	ReadHeader(section.Header)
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

-- The height a block's title needs, also while Blizzard counts another.
local function OwnTitleHeight(block)
	return titleHeights[block] or block.HeaderText:GetHeight()
end

-- The height of a block with only its title, no less than the button at its right edge.
local function TitleHeight(block)
	local height = OwnTitleHeight(block)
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
		freed = freed + (shortened[block] or 0) + (givenUp[block] or 0)
		block = block.nextBlock
	end
	return freed
end

-- The zone or category a quest's block belongs to, by its header in the quest log. Nil for other kinds of
-- block, such as the popup of an automatic quest.
local function ZoneOf(block)
	if not block.SetPOIInfo then
		return nil
	end
	local name = zoneNames[block.id]
	if not name then
		local index = C_QuestLog.GetHeaderIndexForQuest(block.id)
		local info = index and C_QuestLog.GetInfo(index)
		name = info and info.title
		zoneNames[block.id] = name
	end
	return name or OTHER
end

-- Whether Blizzard has already placed a quest of this zone in the section.
local function HasZone(section, zone)
	local block = section.firstBlock
	while block do
		if ZoneOf(block) == zone then
			return true
		end
		block = block.nextBlock
	end
	return false
end

local function IsListed(zone)
	for _, listed in ipairs(zones) do
		if listed == zone then
			return true
		end
	end
	return false
end

-- Lists the zones of a section's quests: the player's first, then in the order of Blizzard's quests.
local function ListZones(section)
	for i = #zones, 1, -1 do
		zones[i] = nil
	end
	local current = GetRealZoneText()
	local block = section.firstBlock
	while block do
		local zone = ZoneOf(block)
		if zone and not IsListed(zone) then
			table.insert(zones, zone == current and 1 or #zones + 1, zone)
		end
		block = block.nextBlock
	end
end

local function CanGroup()
	return C_QuestLog ~= nil and type(C_QuestLog.GetHeaderIndexForQuest) == "function"
		and type(C_QuestLog.GetInfo) == "function" and type(GetRealZoneText) == "function"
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

local function HeaderScale()
	return IsCompact() and HEADER_SCALE or 1
end

local function ScaleHeader(header)
	header:SetScale(HeaderScale())
	for _, anchor in pairs(anchors[header]) do
		AnchorHeader(header, anchor)
	end
end

local function Resize(text, height)
	text:SetHeight(height)
	resized[text] = true
end

-- As tall as its text again.
local function Unsize(text)
	if resized[text] then
		text:SetHeight(0)
		resized[text] = nil
	end
end

-- Gives a line's text less height, so that Blizzard counts less for it.
local function CutText(text, line, room)
	local full = text:GetHeight()
	local height = math.max(NO_HEIGHT, math.min(full, room))
	Resize(text, height)
	cut[line] = full - height
end

-- Cuts the text of a line that only says a quest can be turned in, but leaves the quest the room its
-- button needs.
local function CutTurnInLine(text, line, value)
	if IsTurnInLine(line, value) then
		local block = line.parentBlock
		CutText(text, line, TitleHeight(block) - OwnTitleHeight(block) - LINE_SPACING)
	end
end

-- Makes Blizzard count the row of the zone with the title of the zone's first quest, and almost nothing for a
-- title in a collapsed zone.
local function CountTitle(title, block)
	local section, zone = block.parentModule, ZoneOf(block)
	local collapsed = IsZoneCollapsed(zone)
	local full = title:GetHeight()
	local counted = collapsed and NO_HEIGHT or full
	if not HasZone(section, zone) then
		-- The gap Blizzard counts for the quest is the row's while the quest is out of sight.
		counted = counted + ZONE_HEIGHT * HeaderScale() + (collapsed and 0 or -section.fromBlockOffsetY)
	end
	if counted ~= full then
		Resize(title, counted)
		cut[block], titleHeights[block] = full - counted, full
	end
end

local function ShowLine(line)
	if cut[line] then
		Unsize(line.Text)
		line:SetHeight(line.Text:GetHeight())
	end
	line:Show()
end

-- A quest's block with only its title if it's ready to turn in, or as Blizzard laid it out.
local function FitBlock(block)
	local compact = IsCompletedCompact() and IsReadyForTurnIn(block)
	local fromTexts, isCut = CutFromBlock(block)
	if not compact and not shortened[block] and not isCut then
		return
	end
	Unsize(block.HeaderText)
	local height = block.height + fromTexts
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

-- Blizzard's band behind a header, for a row that is less tall. The art is a shadow that fades out upward from a
-- line, so what the row lacks is cut off its top; squeezing it showed. Its line stays as far below the row's
-- bottom as it is below a header's.
local function AddBand(row)
	local band = row:CreateTexture(nil, "BACKGROUND")
	band:SetAlpha(ZONE_BAND_ALPHA)
	local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(BAND)
	if not info then
		band:SetAtlas(BAND, true)
		band:SetPoint("CENTER")
		return band
	end
	local lacking = SECTION_HEIGHT - ZONE_HEIGHT
	local top, bottom = info.topTexCoord, info.bottomTexCoord
	band:SetTexture(info.file or info.filename)
	band:SetTexCoord(info.leftTexCoord, info.rightTexCoord, top + (bottom - top) * lacking / info.height, bottom)
	band:SetSize(info.width, info.height - lacking)
	band:SetPoint("BOTTOM", row, "BOTTOM", 0, (SECTION_HEIGHT - info.height) / 2)
	return band
end

-- The row for the zone at this place in the list: Blizzard's art and font for a section's header, as wide as the
-- section's own header, with its button at the same end. A click collapses the zone or expands it.
local ToggleZone
local function ZoneRow(section, i)
	local row = zoneRows[i]
	if not row then
		row = CreateFrame("Button", nil, section.ContentsFrame)
		row:SetHeight(ZONE_HEIGHT)
		row:SetPoint("LEFT", section.Header, "LEFT", 0, 0)
		row:SetPoint("RIGHT", section.Header, "RIGHT", 0, 0)
		row.Background = AddBand(row)
		row.Icon = row:CreateTexture(nil, "ARTWORK")
		row.Icon:SetPoint("CENTER", row, "RIGHT", -7, ZONE_RAISE) -- the middle of Blizzard's 16 wide button
		row.Text = row:CreateFontString(nil, "ARTWORK", "ObjectiveTrackerHeaderFont")
		row.Text:SetPoint("LEFT", row, "LEFT", 7, ZONE_RAISE)
		row.Text:SetPoint("RIGHT", row, "RIGHT", -COUNT_RIGHT, ZONE_RAISE)
		row.Text:SetWordWrap(false)
		local r, g, b = row.Text:GetTextColor() -- the font's, as Blizzard's headers have
		row:SetScript("OnEnter", function()
			row.Text:SetTextColor(1, 1, 1)
		end)
		row:SetScript("OnLeave", function()
			row.Text:SetTextColor(r, g, b)
		end)
		row:SetScript("OnClick", function()
			ToggleZone(row.zone)
		end)
		zoneRows[i] = row
	end
	return row
end

-- Hangs a quest's block or a zone's row from the one above it, or puts it at the top of the section.
local function PlaceRow(section, row, above)
	local scale = row:GetScale() -- a scaled frame's offsets scale with it
	if above then
		row:SetPoint("TOP", above, "BOTTOM", 0, section.fromBlockOffsetY / scale)
	else
		row:SetPoint("TOP", section.ContentsFrame, "TOP", 0, section.fromHeaderOffsetY / scale)
	end
	return row
end

-- A zone's row with its quests below it, or out of sight while it's collapsed. Returns the last row.
local function PlaceZone(section, i, above)
	local zone = zones[i]
	local collapsed = IsZoneCollapsed(zone)
	local row = ZoneRow(section, i)
	if row.zone ~= zone or row.collapsed ~= collapsed then
		row.zone, row.collapsed = zone, collapsed
		row.Text:SetText(zone)
		row.Icon:SetAtlas(collapsed and "ui-questtrackerbutton-secondary-expand" or "ui-questtrackerbutton-secondary-collapse", true)
	end
	local scale = HeaderScale()
	if row:GetScale() ~= scale then
		row:SetScale(scale)
	end
	row:Show()
	above = PlaceRow(section, row, above)
	local gap = -section.fromBlockOffsetY
	local rowRoom = ZONE_HEIGHT * scale + gap
	local block = section.firstBlock
	while block do
		if ZoneOf(block) == zone then
			local hidden = 0
			if collapsed then
				block:SetPoint("TOP", section.ContentsFrame, "TOP", 0, OFF_SCREEN)
				hidden = block.height - (shortened[block] or 0) + gap
			else
				above = PlaceRow(section, block, above)
			end
			givenUp[block] = hidden - rowRoom
			rowRoom = 0 -- counted once, with the zone's first quest
		end
		block = block.nextBlock
	end
	return above
end

-- Hangs a section's quests from each other by zone, or in Blizzard's order while they aren't grouped.
local function PlaceBlocks(section)
	local grouped = IsGrouped(section)
	for block in pairs(givenUp) do
		givenUp[block] = nil
	end
	local above
	local block = section.firstBlock
	while block do
		if not grouped or not ZoneOf(block) then
			above = PlaceRow(section, block, above)
		end
		block = block.nextBlock
	end
	local shown = 0
	if grouped then
		ListZones(section)
		shown = #zones
		for i = 1, shown do
			above = PlaceZone(section, i, above)
		end
	end
	for i = shown + 1, #zoneRows do
		zoneRows[i]:Hide()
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

-- After Blizzard sized a section: at the end of a layout, or on every frame while it slides, when the quests
-- are still in place.
local function OnSized(section)
	if laidOut and IsGrouped(section) then
		laidOut = false
		PlaceBlocks(section)
	end
	SizeSection(section)
end

local function ApplySection(section)
	FitBlocks(section)
	if IsGrouped(section) then
		PlaceBlocks(section)
	end
	SizeSection(section)
end

local function ApplySections()
	for section in pairs(sections) do
		ApplySection(section)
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
	Set("compact", on)
	if on then
		for header in pairs(headers) do
			ReadHeader(header)
		end
		for section in pairs(sections) do
			ReadSection(section)
			if not IsGrouped(section) then
				ReadHeight(section)
			end
		end
	end
	Run(ApplyAll)
end

local function ToggleCompleted(on)
	Set("completed", on)
	Run(ApplySections)
end

local function ArrangeZones(section)
	PlaceBlocks(section)
	SizeSection(section)
end

local function SetByZone(on)
	Set("zones", on)
	local section = QuestObjectiveTracker
	if not sections[section] then
		return
	end
	if on and not IsCompact() then
		ReadHeight(section)
	end
	Run(FitBlocks, section)
	Run(ArrangeZones, section)
end

local function SetCollapsedZones(collapsed)
	Set("collapsed", collapsed)
	if IsGrouped(QuestObjectiveTracker) and sections[QuestObjectiveTracker] then
		Run(ArrangeZones, QuestObjectiveTracker)
	end
end

function ToggleZone(zone)
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	local collapsed = Get("collapsed") or {}
	collapsed[zone] = not collapsed[zone] or nil
	SetCollapsedZones(next(collapsed) ~= nil and collapsed or nil)
end

local function OnZoneChanged()
	if IsGrouped(QuestObjectiveTracker) and sections[QuestObjectiveTracker] then
		Run(PlaceBlocks, QuestObjectiveTracker)
	end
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
	Set("count", on)
	UpdateCount()
end

-- Blizzard hooks --------------------------------------------------------------------------------
-- While compact and grouping are off they make no widget call: TinyTweaks then leaves the tracker to
-- Blizzard.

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
	if busy or not IsAdjusted(section) then
		return
	end
	heights[section] = height
	Run(OnSized, section)
end

-- Blizzard set a quest's title and measures it next, or emptied it to put the block away. Another addon that
-- marks titles may set it again before Blizzard measures it, so the height given to the text before goes first.
-- Set after Blizzard laid the quest out, a title changes nothing: Blizzard has counted it.
local function OnTitleText(title, value)
	local block = titles[title]
	if busy or block.used then
		return
	end
	if resized[title] then
		Run(Unsize, title)
	end
	cut[block], titleHeights[block] = nil, nil
	if value ~= "" and IsGrouped(block.parentModule) then
		Run(CountTitle, title, block)
	end
end

-- Blizzard set a line's text and measures it next. Anything cut from an earlier text is over, also while
-- compact and grouping are off. The same goes for other addons as for a title.
local function OnLineText(text, value)
	local line = lines[text]
	local block = line.parentBlock
	if busy or block.used then
		return
	end
	if resized[text] then
		Run(Unsize, text)
	end
	cut[line] = nil
	if IsGrouped(block.parentModule) and IsZoneCollapsed(ZoneOf(block)) then
		Run(CutText, text, line, 0)
	elseif IsCompletedCompact() then
		Run(CutTurnInLine, text, line, value)
	end
end

-- Blizzard takes a line for a block, right before it sets the line's text.
local function OnGetLine(block, key)
	local canCut = IsCompletedCompact() and TURN_IN_LINES[key]
		or IsGrouped(block.parentModule) and IsZoneCollapsed(ZoneOf(block))
	if not canCut then
		return
	end
	local line = block.usedLines[key]
	if line and line.Text and not lines[line.Text] then
		lines[line.Text] = line
		hooksecurefunc(line.Text, "SetText", OnLineText)
	end
end

-- Blizzard takes a block for a quest, right before it fills it. Other kinds of block have no
-- SetPOIInfo. The sections share their blocks; a block's parentModule is the one that uses it now.
local function OnGetBlock(section, id, template)
	if not IsCompletedCompact() and not IsGrouped(section) then
		return
	end
	local block = section:GetExistingBlock(id, template)
	if block and not blocks[block] and block.SetPOIInfo and block.HeaderText and type(block.GetLine) == "function" then
		blocks[block] = true
		titles[block.HeaderText] = block
		hooksecurefunc(block, "GetLine", OnGetLine)
		hooksecurefunc(block.HeaderText, "SetText", OnTitleText)
	end
end

-- Blizzard laid out a quest (or another kind of block) in a section, at its own height; it sizes the
-- section after the last one. A block that didn't fit isn't used. This runs with only the headers
-- compact, or only grouping on, too: Blizzard reuses blocks, and FitBlock clears what a block gave up for an earlier quest.
local function OnLayoutBlock(section, block)
	if IsAdjusted(section) and block.used then
		laidOut = laidOut or IsGrouped(section)
		givenUp[block] = nil -- set again when the section's quests are placed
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
	if IsAdjusted(section) then
		ReadHeight(section)
		Run(ApplySection, section)
	end
	if IsCompact() then
		ReadSection(section)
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

local byZone = { -- added only on a client that tells a quest's zone
	kind = "toggle",
	label = "Group quests by zone",
	tooltip = "Puts the quests in the tracker under the name of their zone, the one you're in first. Click a zone's name to collapse or expand it.",
	default = false,
	get = IsByZone,
	set = SetByZone,
}

local collapsedZones = { -- set by clicks on the zones' names
	default = false,
	get = function()
		return Get("collapsed") ~= nil
	end,
	set = function()
		SetCollapsedZones(nil)
	end,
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
	canGroup = CanGroup()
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
		if canGroup then
			table.insert(settings.controls, byZone)
			settings.unlisted = { collapsedZones }
			ns:On("ZONE_CHANGED_NEW_AREA", OnZoneChanged)
		end
		ns:AddSettings(settings)
	end
end
