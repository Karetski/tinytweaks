-- Quests under the name of their zone: which zone each is in, a row for each zone's name, and collapsing them.

local _, ns = ...

local M = ns.QuestTracker

local SECTION_HEIGHT = 26 -- a section's header at scale 1 (ObjectiveTrackerModuleHeaderTemplate)
local ZONE_HEIGHT = 20 -- a zone's row at scale 1
local ZONE_RAISE = 2 -- how far above its middle a zone's name and button sit, clear of the band's line
local BAND = "UI-QuestTracker-Secondary-Objective-Header" -- the art behind a section's header
local ZONE_BAND_ALPHA = 0.5 -- of the band behind a zone's name, fainter than a section header's
local OFF_SCREEN = 10000 -- above the tracker, for the quests of a collapsed zone and those that don't fit

local zoneNames = {} -- quest ID → the name of its zone
local zones = {} -- the names of the zones in the tracker, in order
local current -- the zone that comes first whatever its name, if any
local zoneRows = {} -- their rows, a button each, made as more are needed
-- Quest block → what grouping takes off its section's height for it: all of it while it's out of sight, less
-- the room of the zone's row for the first one in a zone.
local givenUp = {}
local fixedHeights = {} -- quest ID → what Blizzard counted for it that can't be cut
-- While Blizzard lays out quests, what it has yet to count at least: for the quests after this one, and for this one.
local reserved, ownFixed = 0, 0
local placedRoom = 0 -- the room for a section's quests when they were last placed
local roomLeft = 0 -- while placing them: the room for those still to be placed
local laidOut = false -- whether Blizzard has laid out quests since they were last grouped

function M.GivenUp(block)
	return givenUp[block] or 0
end

function M.IsZoneCollapsed(zone)
	local collapsed = M.Get("collapsed")
	return collapsed ~= nil and collapsed[zone] == true
end

-- Read ------------------------------------------------------------------------------------------

function M.CanGroup()
	return C_QuestLog ~= nil and type(C_QuestLog.GetHeaderIndexForQuest) == "function"
		and type(C_QuestLog.GetInfo) == "function" and type(C_QuestLog.GetNumQuestWatches) == "function"
		and type(C_QuestLog.GetQuestIDForQuestWatchIndex) == "function"
		and type(C_QuestLog.GetNumQuestObjectives) == "function"
		and type(GetRealZoneText) == "function"
end

-- The zone or category a quest's block belongs to, by its header in the quest log. Nil for other kinds of
-- block, such as the popup of an automatic quest.
function M.ZoneOf(block)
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

-- The room for a section's quests, as Blizzard counts it: the tracker's, less the sections above and the section's own
-- header. Not the section's availableHeight: that is from its last layout, and Blizzard skips the layout of a section
-- whose quests all fitted, as it believes of this one, when the tracker or a section above changes.
local function Room(section)
	local tracker = M.tracker
	local room = tracker:GetHeight() - tracker.topModulePadding - section.headerHeight
	for _, other in ipairs(tracker.modules) do
		if other ~= section and other:IsShown() and (other.hasDisplayPriority or other.uiOrder < section.uiOrder) then
			room = room - other.contentsHeight
		end
	end
	return room
end

-- Whether Blizzard has already placed a quest of this zone in the section.
local function HasZone(section, zone)
	local block = section.firstBlock
	while block do
		if M.ZoneOf(block) == zone then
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

local function ComesBefore(a, b)
	if (a == current) ~= (b == current) then
		return a == current
	end
	return a < b
end

-- Lists the zones of a section's quests: alphabetically, since Blizzard sorts both the tracked quests and the quest
-- log again as the player travels or opens the map, with the player's zone first if that is chosen.
local function ListZones(section)
	for i = #zones, 1, -1 do
		zones[i] = nil
	end
	local block = section.firstBlock
	while block do
		local zone = M.ZoneOf(block)
		if zone and not IsListed(zone) then
			table.insert(zones, zone)
		end
		block = block.nextBlock
	end
	current = M.IsCurrentFirst() and GetRealZoneText() or nil
	table.sort(zones, ComesBefore)
end

-- What Blizzard counts for a quest at least: the gaps above its lines, bars, and a pixel for each text. As large as
-- it was when last laid out, or as it can be for its objectives: a quest keeps their lines while they fade after it's
-- complete, and can have one for directions and one for money too.
local function FixedHeight(questID)
	local lines = C_QuestLog.GetNumQuestObjectives(questID) + 2
	return math.max(lines * (M.LINE_SPACING + M.LEAST_HEIGHT) + M.LEAST_HEIGHT, fixedHeights[questID] or 0)
end

-- Blizzard filled a quest's block and counted its height: notes how much of it can't be cut. Also for a quest
-- that didn't fit, so that it gets its room the next time.
local function NoteFixedHeight(block)
	local fixed = block.height - block.HeaderText:GetHeight() + M.LEAST_HEIGHT
	for _, line in pairs(block.usedLines) do
		if line.used then
			fixed = fixed - line:GetHeight() + M.LEAST_HEIGHT
		end
	end
	fixedHeights[block.id] = fixed
end

-- The room for the blocks of quests that were turned in. Blizzard keeps them until their animation ends, at the
-- height it last counted, and puts them back between the others without asking for them first.
local function CachedHeight(section, gap)
	local height = 0
	if not section.cachedOrderList then
		return height
	end
	for _, item in ipairs(section.cachedOrderList) do -- quest IDs, and the blocks that are kept
		if type(item) == "table" and not item.used then
			height = height + item.height + gap
		end
	end
	return height
end

-- Blizzard takes a block, for a quest or a popup: reserves room for what it counts in any case for this quest and
-- those after it. A quest takes more than that at its own height, so this changes little while all of them fit.
function M.ReserveRoom(section, block)
	local gap = -section.fromBlockOffsetY
	if not section.firstBlock then -- a new layout
		reserved = CachedHeight(section, gap)
		for i = 1, C_QuestLog.GetNumQuestWatches() do
			local questID = C_QuestLog.GetQuestIDForQuestWatchIndex(i)
			reserved = reserved + (questID and gap + FixedHeight(questID) or 0)
		end
	end
	ownFixed = 0
	if M.ZoneOf(block) then
		ownFixed = FixedHeight(block.id)
		reserved = math.max(0, reserved - gap - ownFixed)
	end
end

-- Blizzard takes a line for the quest, and counts the gap above it from now on.
function M.TakeLineGap()
	ownFixed = math.max(0, ownFixed - M.LINE_SPACING - M.LEAST_HEIGHT)
end

-- The room left for a text of the quest that Blizzard is filling a block for, below `above` of its block.
function M.RoomFor(block, above)
	local section = block.parentModule
	return section.availableHeight - section.contentsHeight + section.fromBlockOffsetY - above - ownFixed - reserved
end

-- What Blizzard is to count for a quest's title of height `full`: the row of the zone too with the title of the
-- zone's first quest, almost nothing for a title in a collapsed zone, and never more than there is room for.
function M.CountedTitleHeight(block, full)
	local section, zone = block.parentModule, M.ZoneOf(block)
	local collapsed = M.IsZoneCollapsed(zone)
	local counted = collapsed and M.LEAST_HEIGHT or full
	if not HasZone(section, zone) then
		-- The gap Blizzard counts for the quest is the row's while the quest is out of sight.
		counted = counted + ZONE_HEIGHT * M.HeaderScale() + (collapsed and 0 or -section.fromBlockOffsetY)
	end
	return math.max(M.LEAST_HEIGHT, math.min(counted, M.RoomFor(block, 0)))
end

-- Apply -----------------------------------------------------------------------------------------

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
		row.Text:SetPoint("RIGHT", row, "RIGHT", -M.COUNT_RIGHT, ZONE_RAISE)
		row.Text:SetWordWrap(false)
		local r, g, b = row.Text:GetTextColor() -- the font's, as Blizzard's headers have
		row:SetScript("OnEnter", function()
			row.Text:SetTextColor(1, 1, 1)
		end)
		row:SetScript("OnLeave", function()
			row.Text:SetTextColor(r, g, b)
		end)
		row:SetScript("OnClick", function()
			M.ToggleZone(row.zone)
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

-- Takes this much of the room that is left, if there is as much. If not, what comes further down can still take it.
local function TakeRoom(height)
	if height > roomLeft + 0.5 then -- the heights are sums of fractions
		return false
	end
	roomLeft = roomLeft - height
	return true
end

-- The row with a zone's name, below the row above it.
local function PlaceZoneRow(section, i, above)
	local zone = zones[i]
	local collapsed = M.IsZoneCollapsed(zone)
	local row = ZoneRow(section, i)
	if row.zone ~= zone or row.collapsed ~= collapsed then
		row.zone, row.collapsed = zone, collapsed
		row.Text:SetText(zone)
		row.Icon:SetAtlas(collapsed and "ui-questtrackerbutton-secondary-expand" or "ui-questtrackerbutton-secondary-collapse", true)
	end
	local scale = M.HeaderScale()
	if row:GetScale() ~= scale then
		row:SetScale(scale)
	end
	row:Show()
	return PlaceRow(section, row, above)
end

-- A zone's row with the quests below it that fit; the others, and all of them while it's collapsed, are out of sight.
-- Without room for any of its quests an expanded zone has no row. Returns the last row.
local function PlaceZone(section, i, above)
	local zone = zones[i]
	local collapsed = M.IsZoneCollapsed(zone)
	local gap = -section.fromBlockOffsetY
	local rowRoom = ZONE_HEIGHT * M.HeaderScale() + gap
	local hasRow = collapsed and TakeRoom(rowRoom)
	if hasRow then
		above = PlaceZoneRow(section, i, above)
	end
	local first
	local block = section.firstBlock
	while block do
		if M.ZoneOf(block) == zone then
			first = first or block
			local height = block.height - M.ShortenedBy(block) + gap
			if not collapsed and TakeRoom(height + (hasRow and 0 or rowRoom)) then
				if not hasRow then
					hasRow = true
					above = PlaceZoneRow(section, i, above)
				end
				above = PlaceRow(section, block, above)
				givenUp[block] = 0
			else
				block:SetPoint("TOP", section.ContentsFrame, "TOP", 0, OFF_SCREEN)
				givenUp[block] = height
			end
		end
		block = block.nextBlock
	end
	if hasRow then
		givenUp[first] = givenUp[first] - rowRoom
	elseif zoneRows[i] then
		zoneRows[i]:Hide()
	end
	return above
end

-- Hangs a section's quests from each other by zone, or in Blizzard's order while they aren't grouped.
function M.PlaceBlocks(section)
	local grouped = M.IsGrouped(section)
	for block in pairs(givenUp) do
		givenUp[block] = nil
	end
	placedRoom = Room(section)
	roomLeft = placedRoom
	local above
	local block = section.firstBlock
	while block do
		if not grouped or not M.ZoneOf(block) then
			above = PlaceRow(section, block, above)
			roomLeft = roomLeft - block.height + section.fromBlockOffsetY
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

-- Blizzard laid out a quest at its own height: what it gives up is set again when the section's quests are placed.
function M.NoteLaidOut(section, block)
	laidOut = laidOut or M.IsGrouped(section)
	givenUp[block] = nil
	if block.cached then
		reserved = math.max(0, reserved - block.height + section.fromBlockOffsetY)
	end
end

-- Blizzard is done with a quest's block in a layout, whether it fitted or not.
function M.NoteFilled(section, block)
	if M.IsGrouped(section) and M.ZoneOf(block) and not block.cached then
		NoteFixedHeight(block)
	end
end

-- Places a section's quests if Blizzard has laid them out since they were last placed.
function M.PlaceIfLaidOut(section)
	if laidOut and M.IsGrouped(section) then
		laidOut = false
		M.PlaceBlocks(section)
	end
end

local function ArrangeZones(section)
	M.PlaceBlocks(section)
	M.SizeSection(section)
end

-- Blizzard placed a section, as it does in every pass over the tracker, also when it didn't lay the section out.
function M.PlaceIfRoomChanged(section)
	if M.IsGrouped(section) and math.abs(Room(section) - placedRoom) > 0.5 then
		M.Run(ArrangeZones, section)
	end
end

local function ArrangeAgain()
	if M.IsGrouped(QuestObjectiveTracker) and M.IsFollowed(QuestObjectiveTracker) then
		M.Run(ArrangeZones, QuestObjectiveTracker)
	end
end

function M.SetByZone(on)
	M.Set("zones", on)
	local section = QuestObjectiveTracker
	if not M.IsFollowed(section) then
		return
	end
	if on and not M.IsCompact() then
		M.ReadHeight(section)
	end
	M.Run(M.FitBlocks, section)
	M.Run(ArrangeZones, section)
end

function M.SetCollapsedZones(collapsed)
	M.Set("collapsed", collapsed)
	ArrangeAgain()
end

function M.SetCurrentFirst(on)
	M.Set("currentZoneFirst", on)
	ArrangeAgain()
end

function M.OnZoneChanged()
	if M.IsCurrentFirst() then
		ArrangeAgain()
	end
end

function M.ToggleZone(zone)
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	local collapsed = M.Get("collapsed") or {}
	collapsed[zone] = not collapsed[zone] or nil
	M.SetCollapsedZones(next(collapsed) ~= nil and collapsed or nil)
end
