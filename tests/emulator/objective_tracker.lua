--[[
	The quest log and Blizzard's objective tracker (Blizzard_ObjectiveTracker, not load-on-demand).

	OT = Blizzard_ObjectiveTracker.lua/.xml, OC = Blizzard_ObjectiveTrackerContainer.lua/.xml,
	OM = Blizzard_ObjectiveTrackerModule.lua/.xml, OB = Blizzard_ObjectiveTrackerBlock.lua,
	OQ = Blizzard_QuestObjectiveTracker.lua, OP = Blizzard_ObjectiveTrackerQuestPOIBlock.lua,
	OS = Blizzard_ScenarioObjectiveTracker.lua, MU = Blizzard_SharedXML/MixinUtil.lua.

	  * Objective tracker (Blizzard_ObjectiveTracker, not load-on-demand; OT, OC, OM as in its section).
	    ObjectiveTrackerFrame's header ("All Objectives", 32 tall) sits at its top left, lowered by the
	    top padding providers; the first module goes TOP at -(38 + that padding), from a file-local
	    constant (OC:15, OC:57, OT:54), every later one 10 below the one before, and the background
	    ends 10 below the last (OC:65-130). A module's header (26 tall) sits at its top left, its
	    ContentsFrame hangs from the header's bottom, the first quest 10 below that and each next one
	    10 below the last; the module's height is headerHeight (25) plus each quest's height and gap
	    (OM:16, OM:169-230, OM:341-450). Every quest goes through the module's LayoutBlock (OM:349), which
	    gives its block Blizzard's height again, links it from firstBlock through nextBlock and frees the
	    lines this layout didn't use; a line that stays in use is not shown again (OB:87 GetLine shows a
	    line only when it takes one from the pool). A block is its title and a line per objective, 4 below
	    each other, as tall as its text measures right after SetHeight(0) and SetText (OB:131); the block's
	    height and what still fits are counted from those measurements. A quest ready to turn in keeps one line, "QuestComplete" or "Waypoint" (OQ:317-345),
	    or "QuestComplete" and "ClickComplete" when a click completes it, and finished objectives stay
	    beside it while they fade. Its icon left of the title (poiButton) is there only while the questPOI
	    CVar is on. Dirty updates run on the next frame through a closure over
	    the Update method taken at load (OC:22, MU:339), so a hook on the frame's Update field misses
	    them; a dirty update skips the layout of a clean, complete module (OM:126). Collapsing a
	    module keeps its header only (OM:391, OM:479); collapsing the tracker hides its modules
	    (OM:201). Not modelled: animations, slides, display-priority modules, Edit Mode height,
	    ManageFramePositions after a layout (OC:127). The tracker loads before addons with no modules;
	    the manager adds them and lays out only after PLAYER_ENTERING_WORLD and VARIABLES_LOADED
	    (ObjectiveTrackerManager.lua:190-235), modelled by world:enterWorld(). The quest log's count
	    and limit are what Blizzard's quest log shows (Camelot/QuestMapFrameUtils.lua:16-21):
	    world.questLogCount and Constants.QuestLogConsts, changed by world:setQuestLogCount(). A block is
	    anchored when Blizzard takes it, before it is filled, and again when it is added, each time after
	    ClearAllPoints and only to a block already added in the same layout (OM:276-281, OM:422). Popups of
	    automatic quests come before the quests and are blocks of another kind, without SetPOIInfo, from GetBlock with a
	    template of their own (Blizzard_AutoQuestPopUpTracker.lua:16-81). The block of a quest that is turned in stays, as it was last laid
	    out, until its animation ends, although the quest is no longer tracked: a layout puts it back before the
	    quest that followed it, or at the end (OM:660-755), without GetBlock. A quest's header in the quest log
	    (GetHeaderIndexForQuest, then GetInfo's title; QuestMapFrame.lua:1273) names its zone or
	    category. Entering a zone sorts the tracked quests again (OT:24, C_QuestLog.SortQuestWatches).
	    The quest log's headers have no lasting order: opening the log sorts them for the map it shows
	    (QuestMapFrame.lua:301-308), so here they are just in the order they are first asked for.
	    Assumed, not measured: a header's name equals GetRealZoneText() in the quest's zone, and the sort of the
	    tracked quests puts the zone's first.
]]

local wow = require("emulator.base")
local World = wow.World

local TRACKER_BASE_TOP_PADDING = 38 -- OC:15, a file local
local POPUP_TEMPLATE = "AutoQuestPopUpBlockTemplate"
local QUEST_TITLE_HEIGHT = 14 -- one line of text
local QUEST_LINE_SPACING = 4 -- OM lineSpacing

function World:createQuestLog()
	local world = self
	local set = self:globalSetter()
	world.questLogCount = 0
	set("C_QuestLog", {
		GetNumQuestWatches = function() -- the tracked quests, whether they fit the tracker or not (OQ:187)
			return #world.G.QuestObjectiveTracker.quests
		end,
		GetQuestIDForQuestWatchIndex = function(index)
			local quest = world.G.QuestObjectiveTracker.quests[index]
			return quest and quest.title
		end,
		GetNumQuestObjectives = function(questID)
			for _, quest in ipairs(world.G.QuestObjectiveTracker.quests) do
				if quest.title == questID then
					return #quest.lines
				end
			end
			return 0
		end,
		GetNumQuestLogEntries = function() -- the rows shown (quests and headers), then the quests
			return world.questLogCount + 1, world.questLogCount
		end,
		-- The quest log's rows are headers (zones and categories) and the quests under them. Only the
		-- headers are modelled, each at an index of its own.
		GetHeaderIndexForQuest = function(questID)
			local zone = world.questZones[questID]
			for i, header in ipairs(world.questHeaders) do
				if header == zone then
					return i
				end
			end
			if zone then
				table.insert(world.questHeaders, zone)
				return #world.questHeaders
			end
		end,
		GetInfo = function(index)
			local title = world.questHeaders[index]
			return title and { title = title, isHeader = true, questLogIndex = index }
		end,
	})
	world.questZones, world.questHeaders = {}, {} -- questZones: quest -> its header
	world.zone = "Elwynn Forest" -- where the player is
	set("GetRealZoneText", function()
		return world.zone
	end)
end

-- A tracked quest from { title, height, complete =, lines =, itemButton = }: lines are { key, text,
-- height }, objectives keyed by number. Without lines it has one objective that fills the height.
-- itemButton is the height of a button at the block's right edge (OB:293). zone is the quest log header
-- the quest is under. The title stands in for the quest's ID.
function World:trackerQuest(spec)
	local lines = spec.lines
		or { { 1, "0/1 objective", (spec[2] or 30) - QUEST_TITLE_HEIGHT - QUEST_LINE_SPACING } }
	self.questZones[spec[1]] = spec.zone
	return { title = spec[1], complete = spec.complete or false, lines = lines, itemButton = spec.itemButton }
end

-- OM:771 the header of a container (OC xml:18, 260x32) or of a module (OM xml:14, 260x26): its text
-- and its collapse button.
function World:createTrackerHeader(parent, text, height)
	local header = self:newWidget("Frame", nil, parent, true)
	local hs = self.ws[header]
	hs.width, hs.height = 260, height
	hs.points = { { "TOPLEFT", parent, "TOPLEFT", 0, 0 } }
	local label = self:newWidget("FontString", nil, header, true)
	self.ws[label].text = text
	self:bset(header, "Text", label)
	self:bset(header, "MinimizeButton", self:newWidget("Button", nil, header, true))
	return header
end

-- ObjectiveTrackerFrame (OT xml:3), with the container behavior it inherits (OC) and its own Update
-- (OT:62). It holds no modules until enterWorld and addTrackerModule add them, as the manager does
-- (ObjectiveTrackerManager.lua:49-58).
function World:createObjectiveTracker()
	local world = self
	local tracker = self:newWidget("Frame", "ObjectiveTrackerFrame", self.UIParent, true)
	local ts = self.ws[tracker]
	ts.width, ts.height = 260, 800
	ts.points = { { "TOPRIGHT", self.UIParent, "TOPRIGHT", -100, -200 } }
	self.tracker = tracker
	self.cvars.questPOI = "1" -- ObjectiveTrackerManager.lua:163
	self.trackerFreeBlocks = {} -- quest blocks not in use
	self.trackerTopPadding = 0 -- the sum of the top padding providers (maw buffs, delve traits)

	local header = self:createTrackerHeader(tracker, "All Objectives", 32)
	local nineSlice = self:newWidget("Frame", nil, tracker, true)
	self.ws[nineSlice].points = {
		{ "TOPLEFT", tracker, "TOPLEFT", -30, 0 }, { "TOPRIGHT", tracker, "TOPRIGHT", 5, 0 },
	}
	self:bset(tracker, "Header", header)
	self:bset(tracker, "NineSlice", nineSlice)
	self:bset(tracker, "modules", {})
	self:bset(tracker, "topModulePadding", 0) -- OC xml:66
	self:bset(tracker, "bottomModulePadding", 10)
	self:bset(tracker, "moduleSpacing", 10)
	self:bset(tracker, "isCollapsed", false)

	-- OC:65 container Update, then OT:84 UpdateHeaderPosition (OT:54).
	local function update(this, dirtyUpdate)
		if #this.modules == 0 then -- OT:42 ShouldShowHeader
			this.Header:Hide()
			return
		end
		this.Header:Show()
		table.sort(this.modules, function(a, b)
			return a.uiOrder < b.uiOrder
		end)
		local availableHeight = this:GetHeight() - this.topModulePadding -- before the padding update, as OC:74
		this.topModulePadding = TRACKER_BASE_TOP_PADDING + world.trackerTopPadding
		local prev
		for _, module in ipairs(this.modules) do
			module:Update(availableHeight, dirtyUpdate)
			local heightUsed = module:GetContentsHeight()
			if heightUsed > 0 then
				availableHeight = availableHeight - heightUsed
				module:ClearAllPoints()
				if prev then
					module:SetPoint("TOP", prev, "BOTTOM", 0, -this.moduleSpacing)
				else
					module:SetPoint("TOP", 0, -this.topModulePadding)
				end
				module:SetPoint("LEFT", this, "LEFT", 0, 0)
				prev = module
			end
			if module.hasSkippedBlocks and not module.isCollapsed then -- OC:112: nothing goes below a full section
				availableHeight = 0
			end
		end
		if prev then
			this.NineSlice:SetPoint("BOTTOM", prev, "BOTTOM", 0, -this.bottomModulePadding)
			this:Show()
		else
			this:Hide()
		end
		this.Header:SetPoint("TOPLEFT", this.Header:GetParent(), "TOPLEFT", 0, -world.trackerTopPadding)
	end
	self:defineMethod(tracker, "Update", update, true)
	-- OC:22 + MU:339: the dirty callback is a closure over the Update method as it was at OnLoad, so it
	-- runs Blizzard's Update even after a hook replaced the frame's field.
	local function dirtyCallback()
		update(tracker, true)
		tracker.dirty = nil
	end
	self:defineMethod(tracker, "MarkDirty", function(this)
		if not this.dirty then
			world:runNextFrame(dirtyCallback)
		end
		this.dirty = true
	end, true)
	-- OC:134 AddModule; OM:63 SetContainer, run on the module.
	self:defineMethod(tracker, "AddModule", function(this, module)
		table.insert(this.modules, module)
		module.parentContainer = this
		module:ClearAllPoints()
		module:SetPoint("TOPLEFT")
		this:MarkDirty()
	end, true)
	self:defineMethod(tracker, "SetCollapsed", function(this, collapsed) -- OC:195
		this.isCollapsed = collapsed
		this:Update()
	end, true)
	self:defineMethod(tracker, "IsCollapsed", function(this)
		return this.isCollapsed
	end)
	self:defineMethod(tracker, "GetAvailableHeight", function(this)
		return this:GetHeight() - this.topModulePadding
	end)
	return tracker
end

-- A module (OM xml:81): its Header at the top left and a ContentsFrame from the header's bottom down,
-- which quest blocks hang from. Spec: name, header (text), uiOrder, quests (see trackerQuest),
-- headerAnchor = { x, y } for a module that re-anchors its header (OS:77 puts the scenario header at
-- blockOffsetX).
function World:createTrackerModule(spec)
	local world = self
	local module = self:newWidget("Frame", spec.name, self.tracker, true)
	local ms = self.ws[module]
	ms.width, ms.height, ms.shown = 260, 10, false
	local header = self:createTrackerHeader(module, spec.header, 26)
	if spec.headerAnchor then
		self.ws[header].points[1] = { "TOPLEFT", module, "TOPLEFT", spec.headerAnchor[1], spec.headerAnchor[2] }
	end
	local contents = self:newWidget("Frame", nil, module, true)
	self.ws[contents].points = {
		{ "TOP", header, "BOTTOM", 0, 0 }, { "LEFT", module, "LEFT", 0, 0 },
		{ "RIGHT", module, "RIGHT", 0, 0 }, { "BOTTOM", module, "BOTTOM", 0, 0 },
	}
	self:bset(module, "Header", header)
	self:bset(module, "ContentsFrame", contents)
	self:bset(module, "uiOrder", spec.uiOrder)
	self:bset(module, "headerHeight", 25) -- OM:16
	self:bset(module, "fromHeaderOffsetY", spec.fromHeaderOffsetY or -10)
	self:bset(module, "fromBlockOffsetY", -10)
	self:bset(module, "bottomSpacing", 0)
	self:bset(module, "contentsHeight", 0)
	self:bset(module, "availableHeight", 0) -- OM:33
	self:bset(module, "displayable", false)
	self:bset(module, "complete", false)
	self:bset(module, "isCollapsed", false)
	self:bset(module, "isDirty", false)
	self:bset(module, "quests", {})
	self:bset(module, "numCachedBlocks", 0)
	self:bset(module, "heightModifier", 0) -- of a popup sliding in
	self:bset(module, "popups", {}) -- titles of automatic quests offered or completed (GetNumAutoQuestPopUps)
	self:bset(module, "blocks", {})

	-- OM:422 AnchorBlock: below the last block added in this layout, or at the top of the contents.
	local function anchorBlock(b)
		local anchor, offsetY, relPoint = module.ContentsFrame, module.fromHeaderOffsetY, "TOP"
		if module.lastBlock then
			anchor, offsetY, relPoint = module.lastBlock, module.fromBlockOffsetY, "BOTTOM"
		end
		b:ClearAllPoints()
		b:SetPoint("TOP", anchor, relPoint, 0, offsetY)
	end

	-- OM:254 GetBlock: the quest's block, kept while the quest is shown, or one from the pool that all modules
	-- share (ObjectiveTrackerManager.lua:61-84), reset and anchored before it is filled.
	local used, free = {}, self.trackerFreeBlocks
	local popupBlocks, popupBlock = {}, nil -- by ID; popups have a template of their own
	self:defineMethod(module, "GetExistingBlock", function(_, id, template) -- OM:287
		return (template == POPUP_TEMPLATE and popupBlocks or used)[id]
	end)
	self:defineMethod(module, "GetBlock", function(this, id, template)
		if template == POPUP_TEMPLATE then
			return popupBlock(id)
		end
		local b = used[id] or table.remove(free)
		if not b then
			b = world:newWidget("Frame", nil, this.ContentsFrame, true)
			world.ws[b].width = 240
			local title = world:newWidget("FontString", nil, b, true)
			world.ws[title].height, world.ws[title].textHeight = 0, QUEST_TITLE_HEIGHT
			world.ws[title].points = { { "TOPLEFT", b, "TOPLEFT", 0, 0 } }
			world:bset(b, "HeaderText", title)
			world:bset(b, "usedLines", {})
			world:bset(b, "freeLines", {})
			world:defineMethod(b, "GetLine", function(block, key) -- OB:87
				local line = block.usedLines[key]
				if not line then
					line = table.remove(block.freeLines)
					if not line then
						line = world:newWidget("Frame", nil, block, true)
						world:bset(line, "Text", world:newWidget("FontString", nil, line, true))
					end
					line:Show()
					block.usedLines[key] = line
				end
				line.objectiveKey, line.parentBlock, line.used = key, block, true
				return line
			end, true)
			world:defineMethod(b, "SetPOIInfo", function(block, _, isComplete) -- OP:53
				block.poiIsComplete = isComplete
			end, true)
			this.blocks[#this.blocks + 1] = b
		elseif b.parentModule ~= this then
			for i, other in ipairs(b.parentModule.blocks) do
				if other == b then
					table.remove(b.parentModule.blocks, i)
					break
				end
			end
			b:SetParent(this.ContentsFrame)
			this.blocks[#this.blocks + 1] = b
		end
		used[id] = b
		b.id, b.parentModule = id, this
		b.used, b.nextBlock, b.rightEdgeFrame, b.height = false, nil, nil, 0 -- OB:24 Reset
		for _, line in pairs(b.usedLines) do
			line.used = nil
		end
		anchorBlock(b)
		return b
	end, true)

	local function freeLine(b, key) -- OB:116
		local line = b.usedLines[key]
		b.usedLines[key] = nil
		line:Hide()
		table.insert(b.freeLines, line)
	end

	local function freeBlock(title) -- OM:315, OB:48, OP:62
		local b = used[title]
		used[title] = nil
		for key in pairs(b.usedLines) do
			freeLine(b, key)
		end
		b.HeaderText:SetText("")
		b.poiButton, b.poiIsComplete = nil, nil
		b:Hide()
		table.insert(free, b)
	end

	-- OQ:285 UpdateSingle up to LayoutBlock: the title, then each line below the one before (OB:176).
	local function fillBlock(b, quest)
		if quest.itemButton then
			b.itemButton = b.itemButton or world:newWidget("Button", nil, b, true)
			world.ws[b.itemButton].height = quest.itemButton
			b.rightEdgeFrame = b.itemButton
		end
		b.HeaderText:SetHeight(0) -- OB:134 SetStringText
		b.HeaderText:SetText(quest.title)
		b.height = b.HeaderText:GetHeight()
		local anchor = b.HeaderText
		for _, info in ipairs(quest.lines) do
			local key, text, height = info[1], info[2], info[3] or 14
			local line = b:GetLine(key)
			line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -QUEST_LINE_SPACING)
			world.ws[line.Text].textHeight = height
			line.Text:SetHeight(0) -- OB:131 SetStringText
			line.Text:SetText(text)
			height = line.Text:GetHeight()
			line:SetHeight(height)
			b.height = b.height + height + QUEST_LINE_SPACING
			anchor = line
		end
		b:SetPOIInfo(quest.title, quest.complete) -- after the lines, as OQ:378
	end

	local function updateCachedOrderList(this) -- OM:689, before the last layout's blocks are forgotten
		this.cachedOrderList, this.cacheIndex = nil, 1
		if this.numCachedBlocks > 0 then
			this.cachedOrderList = {}
			local b = this.firstBlock
			while b do
				table.insert(this.cachedOrderList, b.cached and b or b.id)
				b = b.nextBlock
			end
		end
	end

	local function freeUnusedBlocks(this) -- OM:305
		for title, b in pairs(used) do
			if not b.used then
				if b.cached then
					b.cached = nil
					this.numCachedBlocks = this.numCachedBlocks - 1
				end
				freeBlock(title)
			end
		end
	end

	-- OM:709: lays out the cached blocks that were before the upcoming one, or all that are left without one.
	local function checkCachedBlocks(this, upcoming)
		local list = this.cachedOrderList
		local last = list and #list or 0
		if upcoming then
			last = 0
			for i = this.cacheIndex or 1, list and #list or 0 do
				if list[i] == upcoming.id then
					last = i
					break
				end
			end
		end
		for i = this.cacheIndex or 1, last do
			local item = list[i]
			if type(item) == "table" and not item.used and not this:LayoutBlock(item) then
				break
			end
		end
		this.cacheIndex = math.max(this.cacheIndex or 1, last + 1)
	end

	self:defineMethod(module, "LayoutBlock", function(this, b) -- OM:349, AddBlock, InternalAddBlock
		if not b.cached then
			checkCachedBlocks(this, b)
		end
		b:SetHeight(b.height)
		local offsetY = this.lastBlock and this.fromBlockOffsetY or this.fromHeaderOffsetY
		if this.contentsHeight + b.height - offsetY > this.availableHeight then -- OM:385 CanFitBlock
			this.hasSkippedBlocks = true
			return false
		end
		this.hasContents = true
		if this.isCollapsed then
			return false
		end
		anchorBlock(b)
		b.nextBlock = nil
		if this.lastBlock then
			this.lastBlock.nextBlock = b
		else
			this.firstBlock = b
		end
		this.lastBlock = b
		this.contentsHeight = this.contentsHeight + b.height - offsetY
		b.used = true
		b:Show()
		for key, line in pairs(b.usedLines) do -- OB:108
			if not line.used then
				freeLine(b, key)
			end
		end
		if b.isPopup then
			return true
		end
		if world.cvars.questPOI == "1" then -- OP:7
			b.poiButton = b.poiButton or world:newWidget("Button", nil, b, true)
		else
			b.poiButton = nil
		end
		return true
	end, true)

	-- The block of an automatic quest's popup, 68 tall (Blizzard_AutoQuestPopUpTracker.lua:16-81). It comes
	-- before the quests, and has no title of its own kind, no SetPOIInfo and no lines.
	popupBlock = function(id)
		local b = popupBlocks[id]
		if not b then
			b = world:newWidget("Frame", nil, module.ContentsFrame, true)
			world:bset(b, "usedLines", {})
			world:bset(b, "isPopup", true)
			world:bset(b, "height", 68)
			world:bset(b, "id", id)
			world.ws[world:newWidget("FontString", nil, b, true)].text = id:gsub("COMPLETE$", "")
			popupBlocks[id] = b
			module.blocks[#module.blocks + 1] = b
		end
		anchorBlock(b)
		return b
	end

	local function layOutPopups(this)
	for _, b in pairs(popupBlocks) do
		b:Hide()
	end
	for _, title in ipairs(this.popups) do
		local id = title .. "COMPLETE"
		local isNew = not popupBlocks[id]
		local b = this:GetBlock(id, POPUP_TEMPLATE)
		this:LayoutBlock(b)
		if isNew then -- AutoQuestPopUpTracker.lua:27, SlideIn: sizes the module before its quests are laid out
			b:SetHeight(0)
			this.heightModifier = -b.height
			this:UpdateHeight()
			world:runNextFrame(function() -- the end of the slide, 0.4 s later in the client
				b:SetHeight(b.height)
				this.heightModifier = 0
				this:UpdateHeight()
				this:MarkDirty()
			end)
		end
	end
	end

	-- OM:126 Update: BeginLayout (OM:169), LayoutContents adding blocks while they fit (OM:349-420),
	-- EndLayout (OM:201). A collapsed module counts as having contents when its first block would fit,
	-- but lays none out (OM:391). A dirty update of a clean, complete module that fits changes nothing.
	self:defineMethod(module, "Update", function(this, availableHeight, dirtyUpdate)
		if dirtyUpdate and not this.isDirty and this.complete and this.contentsHeight <= availableHeight
			and not this.isCollapsed then
			return this:GetContentsHeight()
		end
		this.isDirty = false
		if availableHeight <= 0 then -- OM:145: skipped
			this.displayable, this.complete = false, false
			this:Hide()
			return 0
		end
		this.contentsHeight, this.availableHeight = this.headerHeight, availableHeight
		updateCachedOrderList(this)
		this.firstBlock, this.lastBlock = nil, nil
		this.hasContents, this.hasSkippedBlocks = false, false
		for _, b in pairs(used) do
			b.used = nil
		end
		layOutPopups(this)
		for _, quest in ipairs(this.quests) do
			local b = this:GetBlock(quest.title)
			fillBlock(b, quest)
			if not this:LayoutBlock(b) then
				break
			end
		end
		checkCachedBlocks(this)
		freeUnusedBlocks(this)
		this.displayable = this.hasContents
		this.complete = not this.hasSkippedBlocks
		if this.displayable and not this.parentContainer:IsCollapsed() then
			this:UpdateHeight()
			this:Show()
		else
			this:Hide()
		end
		return this:GetContentsHeight()
	end, true)
	self:defineMethod(module, "UpdateHeight", function(this) -- OM:223
		this:SetHeight(this.contentsHeight + this.bottomSpacing + this.heightModifier)
	end, true)
	self:defineMethod(module, "GetContentsHeight", function(this) -- OM:117
		return this.displayable and this.contentsHeight or 0
	end)
	self:defineMethod(module, "MarkDirty", function(this) -- OM:86
		if this.parentContainer then
			this.isDirty = true
			this.parentContainer:MarkDirty()
		end
	end, true)
	self:defineMethod(module, "SetCollapsed", function(this, collapsed) -- OM:479
		this.isCollapsed = collapsed
		this.ContentsFrame:SetShown(not collapsed)
		this:MarkDirty()
	end, true)
	self:defineMethod(module, "IsCollapsed", function(this)
		return this.isCollapsed
	end)
	for _, quest in ipairs(spec.quests or {}) do
		table.insert(module.quests, self:trackerQuest(quest))
	end
	return module
end

-- Entering the world, on login and after each /reload, after every addon has loaded: once
-- VARIABLES_LOADED and PLAYER_ENTERING_WORLD have both fired, the tracker's manager adds its modules
-- and lays the tracker out at once (ObjectiveTrackerManager.lua:190-235). Only the Quests module
-- (uiOrder 4 of the manager's order) is modelled, tracking the quests given (see trackerQuest).
function World:enterWorld(quests)
	self:fire("VARIABLES_LOADED")
	self:login()
	self:fire("PLAYER_ENTERING_WORLD")
	self:blizzard(function()
		local module = self:createTrackerModule({ name = "QuestObjectiveTracker", header = "Quests", uiOrder = 4,
			quests = quests or { { "A Fine Mess", 30 }, { "Into the Woods", 44 } } })
		self.tracker:AddModule(module)
		self.tracker:Update()
	end)
end

-- Adds a module to the tracker as the manager does (ObjectiveTrackerManager.lua:49-58); the tracker
-- lays it out on the next frame. Spec: see createTrackerModule.
function World:addTrackerModule(spec)
	return self:blizzard(function()
		local module = self:createTrackerModule(spec)
		self.tracker:AddModule(module)
		return module
	end)
end

-- Tracks a quest (a block this tall) in a module, which lays out again on the next frame.
function World:trackQuest(module, title, height)
	self:blizzard(function()
		table.insert(module.quests, self:trackerQuest({ title, height }))
		module:MarkDirty()
	end)
end

-- A popup for an automatic quest shows in the Quests module, which lays out again on the next frame.
function World:showQuestPopup(title)
	self:blizzard(function()
		table.insert(self.G.QuestObjectiveTracker.popups, title)
		self.G.QuestObjectiveTracker:MarkDirty()
	end)
end

-- The player accepts or loses quests, and has this many now.
function World:setQuestLogCount(count)
	self.questLogCount = count
	self:fire("QUEST_LOG_UPDATE")
end

-- A tracked quest changes to this one (see trackerQuest), or with no spec leaves the tracker; the
-- module lays out again on the next frame.
function World:changeQuest(module, title, spec)
	self:blizzard(function()
		for i, quest in ipairs(module.quests) do
			if quest.title == title then
				if spec then
					module.quests[i] = self:trackerQuest(spec)
				else
					table.remove(module.quests, i)
				end
				break
			end
		end
		module:MarkDirty()
	end)
end

-- The player turns in a tracked quest: it is no longer tracked, and its block stays until endTurnIn(title), the end
-- of its animation (Blizzard_ObjectiveTrackerAnimTemplates.lua). Both lay out again on the next frame.
function World:turnInQuest(title)
	self:blizzard(function()
		local module = self.G.QuestObjectiveTracker
		local block = module:GetExistingBlock(title)
		if block and block.used and not block.cached then
			block.cached = true
			module.numCachedBlocks = module.numCachedBlocks + 1
		end
	end)
	self:changeQuest(self.G.QuestObjectiveTracker, title, nil)
end

function World:endTurnIn(title)
	self:blizzard(function()
		local module = self.G.QuestObjectiveTracker
		local block = module:GetExistingBlock(title)
		if block and block.cached then
			block.cached = nil
			module.numCachedBlocks = module.numCachedBlocks - 1
			module:MarkDirty()
		end
	end)
end

-- The tracker gets another height, in Edit Mode or as other frames come and go: it lays out again on the next frame,
-- but its sections aren't dirty (OC:29).
function World:resizeTracker(height)
	self:blizzard(function()
		self.tracker:SetHeight(height)
		self.tracker:MarkDirty()
	end)
end

-- The texts the player sees under a quest's title, sorted.
function World:questLines(title)
	local texts = {}
	for _, module in ipairs(self.tracker.modules) do
		for _, b in ipairs(module.blocks) do
			if b:IsVisible() and self.ws[b.HeaderText].text == title then
				for _, line in pairs(b.usedLines) do
					if line:IsVisible() then
						texts[#texts + 1] = self.ws[line.Text].text
					end
				end
			end
		end
	end
	table.sort(texts)
	return texts
end

-- Clicks a module header's collapse button (OM:783 → OM:479).
function World:toggleTrackerSection(module)
	self:blizzard(function()
		module:SetCollapsed(not module:IsCollapsed())
	end)
end

-- Clicks the All Objectives collapse button (OC:259 → OC:195), which lays out at once.
function World:toggleTracker()
	self:blizzard(function()
		self.tracker:SetCollapsed(not self.tracker:IsCollapsed())
	end)
end

-- A top padding provider (Torghast's maw buffs, delve traits) needs this much room above the tracker's
-- header (OC:57, OT:54); the tracker lays out again on the next frame.
function World:setTrackerTopPadding(padding)
	self.trackerTopPadding = padding
	self:blizzard(function()
		self.tracker:MarkDirty()
	end)
end

-- Where a frame inside the tracker sits: its top and bottom in the tracker's units, measured down from
-- the tracker's top. Follows the frame's TOP and BOTTOM anchors; an offset and a height count at the
-- frame's scale relative to the tracker, as in the client.
function World:trackerSpan(frame)
	local tracker = self.tracker
	local s = self.ws[frame]
	if frame == tracker then
		return 0, s.height
	end
	local scale, parent = s.scale, s.parent
	while parent ~= tracker do
		scale = scale * self.ws[parent].scale
		parent = self.ws[parent].parent
	end
	local top, bottom
	for _, p in ipairs(s.points) do
		local relTop, relBottom = self:trackerSpan(p[2])
		local ref = (p[3]:find("^TOP") and relTop) or (p[3]:find("^BOTTOM") and relBottom) or (relTop + relBottom) / 2
		local y = ref - p[5] * scale
		if not top and p[1]:find("^TOP") then
			top = y
		elseif not bottom and p[1]:find("^BOTTOM") then
			bottom = y
		end
	end
	top = top or bottom - s.height * scale
	bottom = bottom or top + s.height * scale
	return top, bottom
end

-- The player enters another zone. The game puts its quests first among the tracked ones, and the Quests module lays
-- out again on the next frame.
function World:enterZone(zone)
	self.zone = zone
	self:blizzard(function()
		local module, here, elsewhere = self.G.QuestObjectiveTracker, {}, {}
		for _, quest in ipairs(module.quests) do
			table.insert(self.questZones[quest.title] == zone and here or elsewhere, quest)
		end
		for i = 1, #module.quests do
			module.quests[i] = here[i] or elsewhere[i - #here]
		end
		module:MarkDirty()
	end)
	self:fire("ZONE_CHANGED_NEW_AREA")
end

-- Where the tracker's background ends, down from its top (trackerSpan).
function World:trackerBottom()
	local _, bottom = self:trackerSpan(self.tracker.NineSlice)
	return math.floor(bottom * 100 + 0.5) / 100
end
