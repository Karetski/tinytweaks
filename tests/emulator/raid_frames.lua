--[[
	Blizzard's raid frames.

	C = Blizzard_CompactRaidFrames/Blizzard_CompactRaidFrameContainer.lua,
	G = Blizzard_UnitFrame/Shared/CompactRaidGroup.lua; the flow is Blizzard_SharedXML's FlowContainer.lua.
	EM is the file named at the top of edit_mode.lua.

	  * Raid container, discrete mode: LayoutFrames hides what it flowed, re-adds only used groups
	    (generating them on first use), flows at 3000x3000, sizes to its shown children, and resizes
	    from the visible bounds one frame later (C:233-345, C:162-192). flowMaxPerLine is 5 in the
	    separate-groups modes (EM:483-488). A group's size: member width (+8 with border) by 14 + member
	    height x max(members, 1) (+2 with border) (G:95). UpdateRaidContainerFlow re-flows twice at the
	    current size, then LayoutFrames if ready (EM:477).
	  * On a roster change existing groups re-lay out on their own GROUP_ROSTER_UPDATE (G:8-15) and the
	    container re-lays out on its own; the order isn't fixed (C:266-267), so setRaidRoster can run the
	    groups after the container. The container's OnSizeChanged only updates its border; resizing it
	    doesn't re-flow.
]]

local wow = require("emulator.base")
local World = wow.World

local TITLE_HEIGHT = 14

-- G:95 CompactRaidGroup_UpdateLayout for vertical groups: the title, member 1 always (minUnitFrames
-- = 1), every shown member after it; +8 width / +2 height with the border.
function World:groupSize(group)
	local m = self.raidMember
	local members = self.ws[group].members
	local width = m.width + (m.border and 8 or 0)
	local height = TITLE_HEIGHT + m.height * math.max(members, 1) + (m.border and 2 or 0)
	return width, height
end

function World:createRaidContainer()
	local world = self
	local G = self.G
	local container = self:newWidget("Frame", "CompactRaidFrameContainer", self.UIParent, true)
	self.container = container
	local cs = self.ws[container]
	cs.groupMode = "discrete"
	cs.ready = true
	cs.clampedToScreen = true
	self:bset(container, "flowFrames", {})
	self:bset(container, "flowFrameTypes", {})
	self:bset(container, "flowOrientation", "vertical")
	self:bset(container, "flowMaxPerLine", 5) -- separate groups modes (EM:483-488)
	self:bset(container, "flowVerticalSpacing", 0)
	self:bset(container, "flowHorizontalSpacing", 0)
	self.groups = {}
	self.roster = { 0, 0, 0, 0, 0, 0, 0, 0 }
	self.raidMember = { width = 72, height = 36, border = false }

	self:defineMethod(container, "GetGroupMode", function()
		return cs.groupMode
	end, false)
	self:defineMethod(container, "ReadyToUpdate", function()
		return cs.ready
	end, false)
	-- C:233 LayoutFrames: hide what was flowed, re-add only used groups (C:288-340), flow at
	-- 3000x3000, size to the shown children (ResizeLayoutMixin:Layout), and resize from the visible
	-- bounds one frame later (C:187 RefreshSize).
	self:defineMethod(container, "LayoutFrames", function(this)
		for _, object in ipairs(this.flowFrames) do
			if type(object) == "table" and object.unusedFunc then
				object:unusedFunc()
			end
		end
		this.flowFrames, this.flowFrameTypes = {}, {}
		if this:GetGroupMode() == "discrete" then
			for i = 1, 8 do
				if world.roster[i] > 0 then
					local group = G.CompactRaidGroup_GenerateForGroup(i)
					group.unusedFunc = group.Hide
					group:Show()
					table.insert(this.flowFrames, group)
					table.insert(this.flowFrameTypes, "object")
				end
			end
		end
		this:SetSize(3000, 3000)
		world:blizzardFlow(this)
		world:sizeToChildren(this)
		world.blizzardLayouts = (world.blizzardLayouts or 0) + 1
		if not cs.pendingSizeRefresh then
			cs.pendingSizeRefresh = true
			world:runNextFrame(function()
				this:RefreshSize()
				cs.pendingSizeRefresh = nil
			end)
		end
	end, true)

	-- C:162 GetBounds / C:187 RefreshSize over the visible groups. With none visible (outside a raid, or the raid frames
	-- hidden in Edit Mode) it works out 0 - 100000. The client then reports a size of 0 x -0.002, with the top at the
	-- top of the screen, whatever the container's anchor: seen in game on build 71619.
	self:defineMethod(container, "RefreshSize", function(this)
		local minX, minY, maxX, maxY = world:childExtent(this, true)
		if minX then
			this:SetSize(maxX - minX, maxY - minY)
		else
			this:SetSize(0, -0.002)
		end
	end, true)

	-- G:30: creates the group on first use; a new group lays out its members right away.
	rawset(G, "CompactRaidGroup_GenerateForGroup", function(index)
		if world.depth == 0 then
			world:violation("taint: addon called CompactRaidGroup_GenerateForGroup")
		end
		return world:blizzard(function()
			local existing = world.groups[index]
			if existing then
				return existing, false
			end
			local group = world:newWidget("Frame", "CompactRaidGroup" .. index, container, true)
			local gs = world.ws[group]
			gs.protected = true
			gs.members = world.roster[index]
			group.isFlowGroup = true
			world:defineMethod(group, "updateLayoutFunc", function(this)
				this:SetSize(world:groupSize(this))
			end, true)
			world.groups[index] = group
			group:updateLayoutFunc()
			return group, true
		end)
	end)

	-- Raid frames are an Edit Mode system (UnitFrame / Raid) with unsupported size sliders.
	self:addSystemFrame({
		frame = container,
		system = "UnitFrame",
		index = "Raid",
		systemName = "Raid Frames",
		protected = true,
		alwaysTopLeft = true, -- Blizzard_CompactRaidFrameContainer.xml
		isInDefaultPosition = true,
		anchorInfo = { point = "TOPLEFT", relativeTo = "UIParent", relativePoint = "TOPLEFT", offsetX = 20, offsetY = -200 },
		settings = {
			{ key = "FrameWidth", value = 72, min = 72, max = 144, step = 2 },
			{ key = "FrameHeight", value = 36, min = 36, max = 72, step = 2 },
		},
	})
end

-- FlowContainer_DoLayout for objects and line breaks (no atomic sections, spacers, flagged or target
-- frames): a flow group, and the object after one, starts a new line; a line also wraps at
-- flowMaxPerLine or at the container's current primary size.
function World:blizzardFlow(container)
	local horizontal = container.flowOrientation == "horizontal"
	local primary, secondary = "GetHeight", "GetWidth"
	local primarySpacing = container.flowVerticalSpacing or 0
	local secondarySpacing = container.flowHorizontalSpacing or 0
	if horizontal then
		primary, secondary = "GetWidth", "GetHeight"
		primarySpacing, secondarySpacing = secondarySpacing, primarySpacing
	end
	local limit = container[primary](container)
	local maxPerLine = container.flowMaxPerLine
	local secondaryOffset, primaryOffset, lineMax, line = 0, 0, 0, 1
	local last
	for i, object in ipairs(container.flowFrames) do
		local objectType = container.flowFrameTypes[i]
		if objectType == "linebreak" or (objectType == "object" and (object.isFlowGroup or (last and last.isFlowGroup)
			or (maxPerLine and line > maxPerLine) or secondaryOffset + object[primary](object) > limit)) then
			secondaryOffset = 0
			primaryOffset = primaryOffset + lineMax + secondarySpacing
			lineMax, line = 0, 1
		end
		if objectType == "object" then
			local left, top
			if horizontal then
				left, top = secondaryOffset, primaryOffset
			else
				left, top = primaryOffset, secondaryOffset
			end
			object:ClearAllPoints()
			object:SetPoint("TOPLEFT", container, "TOPLEFT", left, -top)
			secondaryOffset = secondaryOffset + object[primary](object) + primarySpacing
			lineMax = math.max(lineMax, object[secondary](object))
			line = line + 1
			last = object
		end
	end
end

-- Extent of the container's shown children, from its top-left: { right, bottom } or nil.
function World:childExtent(container, visibleOnly)
	local minX, minY, maxX, maxY
	for _, child in ipairs(self.ws[container].children) do
		local cs = self.ws[child]
		local p = cs.points[1]
		local shown = visibleOnly and child:IsVisible() or (not visibleOnly and cs.shown)
		if shown and p and p[1] == "TOPLEFT" and p[2] == container and p[3] == "TOPLEFT" then
			local left, top = p[4], -p[5]
			minX = math.min(minX or left, left)
			minY = math.min(minY or top, top)
			maxX = math.max(maxX or 0, left + cs.width)
			maxY = math.max(maxY or 0, top + cs.height)
		end
	end
	return minX, minY, maxX, maxY
end

-- ResizeLayoutMixin:Layout (LayoutFrame.lua:488): the container takes the extent of its shown children.
function World:sizeToChildren(container)
	local _, _, maxX, maxY = self:childExtent(container, false)
	if maxX and maxX > 0 and maxY > 0 then
		container:SetSize(maxX, maxY)
	end
end

-- Sets the raid roster as members per group (1-8) and runs Blizzard's updates for it. Existing groups
-- handle GROUP_ROSTER_UPDATE themselves (G:8-15) and the container re-lays out on the same event; the
-- order between them isn't fixed (C:266-267). opts.groupsAfter = true runs the groups after the
-- container, so the container flows them at their old size.
function World:setRaidRoster(counts, opts)
	opts = opts or {}
	for i = 1, 8 do
		self.roster[i] = counts[i] or 0
	end
	self:blizzard(function()
		local function updateGroups()
			for i = 1, 8 do
				local group = self.groups[i]
				if group then
					self.ws[group].members = self.roster[i]
					group:updateLayoutFunc()
				end
			end
		end
		if not opts.groupsAfter then
			updateGroups()
		end
		if self.container:ReadyToUpdate() then
			self.container:LayoutFrames()
		end
		if opts.groupsAfter then
			updateGroups()
		end
	end)
end

-- Blizzard re-lays out the members of each group at a new size (the frame width/height settings, the
-- border) without re-flowing the container.
function World:resizeRaidMembers(width, memberHeight, border)
	self.raidMember = { width = width, height = memberHeight, border = border or false }
	self:blizzard(function()
		for i = 1, 8 do
			local group = self.groups[i]
			if group then
				group:updateLayoutFunc()
			end
		end
	end)
end

function World:setRaidGroupMode(mode)
	self.ws[self.container].groupMode = mode
	self:blizzard(function()
		self.container:LayoutFrames()
	end)
end

function World:raidLayout()
	self:blizzard(function()
		self.container:LayoutFrames()
	end)
end

-- Shown group numbers by on-screen position, e.g. "1 2 3 4 / 5 6 7 8"; "." is an empty cell.
function World:raidGrid()
	local xs, ys, at = {}, {}, {}
	local function addUnique(list, v)
		for _, x in ipairs(list) do
			if math.abs(x - v) < 0.01 then
				return x
			end
		end
		list[#list + 1] = v
		return v
	end
	for i = 1, 8 do
		local group = self.groups[i]
		if group and group:IsShown() then
			local point, rel, relPoint, x, y = group:GetPoint(1)
			assert(point == "TOPLEFT" and rel == self.container and relPoint == "TOPLEFT", "group " .. i .. " is not anchored to the container")
			x, y = addUnique(xs, x), addUnique(ys, y)
			at[x .. ":" .. y] = i
		end
	end
	table.sort(xs)
	table.sort(ys, function(a, b)
		return a > b
	end)
	local rows = {}
	for _, y in ipairs(ys) do
		local cells = {}
		for _, x in ipairs(xs) do
			cells[#cells + 1] = tostring(at[x .. ":" .. y] or ".")
		end
		rows[#rows + 1] = table.concat(cells, " ")
	end
	return table.concat(rows, " / ")
end

function World:groupOffset(index)
	local _, _, _, x, y = self.groups[index]:GetPoint(1)
	return x, y
end
