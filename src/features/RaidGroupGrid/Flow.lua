-- Read-only port of FlowContainer_DoLayout. When the grid is active, all raid groups are replaced
-- by one virtual block (the grid) at the position of the first group, so flagged members, pets
-- etc. still flow around it. Without the grid this reproduces Blizzard's own layout.
--
-- Frames follow each other along a line, and lines follow each other across it. For a horizontal container
-- a line is a row; for a vertical one it is a column.

local _, ns = ...

local M = ns.RaidGroupGrid

-- Blizzard always flows at 3000x3000 (LayoutFrames), then shrinks the container to fit.
local LINE_LENGTH = 3000
local GAMEPAD_SHIFT = 14 -- of flagged members

-- Where the layout has got to, and the container's settings for it.
local function NewFlow(container)
	local horizontal = container.flowOrientation == "horizontal"
	local hSpacing, vSpacing = container.flowHorizontalSpacing or 0, container.flowVerticalSpacing or 0
	local along, across = container.startingSecondaryOffset or 0, container.startingPrimaryOffset or 0
	return {
		container = container,
		horizontal = horizontal,
		length = horizontal and "GetWidth" or "GetHeight", -- a frame's size along the line
		thickness = horizontal and "GetHeight" or "GetWidth", -- and across it
		spacing = horizontal and hSpacing or vSpacing,
		lineSpacing = horizontal and vSpacing or hSpacing,
		maxPerLine = container.flowMaxPerLine,
		gamepad = InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil:IsGamepadUIEnabled(),
		start = along,
		along = along, across = across, -- where the next frame goes
		count = 1, -- that frame's place in the line
		lineThickness = 0,
		width = 0, height = 0, -- of everything shown so far
		-- last: the object before this one, or nil after a marker.
		-- targetHeight: the height of a target frame that the next frame goes below.
		-- sectionStart, sectionFirst: the first item of a section kept together, while in one, and whether the
		-- section starts its line.
	}
end

local function StartsLine(flow, object, kind)
	if kind ~= "object" then
		return kind == "linebreak"
	end
	return object.isFlowGroup or (flow.last and flow.last.isFlowGroup)
		or (flow.maxPerLine and flow.count > flow.maxPerLine)
		or flow.along + object[flow.length](object) > LINE_LENGTH
end

-- Goes to the next line, unless that wouldn't make room: a section kept together that starts its line
-- runs on past the end. Returns whether the section has to be laid out again, from its start.
local function BreakLine(flow)
	if flow.sectionStart and flow.sectionFirst then
		return false
	end
	flow.along, flow.count = flow.start, 1
	flow.across = flow.across + flow.lineThickness + flow.lineSpacing
	flow.lineThickness = 0
	if flow.sectionStart then
		flow.sectionFirst = true
		return true
	end
	return false
end

-- The object's place from the container's top left. In rows, a target frame has the next one below it.
local function Place(flow, object)
	local along = flow.along
	if flow.gamepad and object.frameType == "flagged" then
		along = along + GAMEPAD_SHIFT
	end
	if not flow.horizontal then
		return flow.across, along
	end
	local top = flow.across + (flow.targetHeight or 0)
	flow.targetHeight = object.frameType == "target" and not flow.targetHeight and object[flow.thickness](object) or nil
	return along, top
end

local function AddObject(flow, object)
	local left, top = Place(flow, object)
	object:ClearAllPoints()
	object:SetPoint("TOPLEFT", flow.container, "TOPLEFT", left, -top)
	if object:IsShown() then
		flow.width = math.max(flow.width, left + object:GetWidth())
		flow.height = math.max(flow.height, top + object:GetHeight())
	end
	if not flow.targetHeight then
		flow.along = flow.along + object[flow.length](object) + flow.spacing
	end
	if object.frameType ~= "flagged" and object.frameType ~= "target" then
		flow.count = flow.count + 1
	end
	flow.lineThickness = math.max(flow.lineThickness, object[flow.thickness](object))
end

-- What each kind of item in the container's flowFrames does: ADD[kind](flow, item, its index).
local ADD = {
	object = AddObject,
	linebreak = function() end, -- see StartsLine
	spacer = function(flow, size)
		flow.along = flow.along + size
	end,
	primarySpacer = function(flow, size)
		flow.across = flow.across + size
	end,
	beginatomic = function(flow, _, i)
		flow.sectionFirst = flow.along == 0 or flow.sectionFirst
		flow.sectionStart = i + 1
	end,
	endatomic = function(flow)
		flow.sectionStart, flow.sectionFirst = nil, nil
	end,
}

-- Lays out the container's items, with `block` in place of the frames in block.members.
local function LayOut(flow, items, kinds, block)
	local blockIndex -- the item the block took the place of, once it has been placed
	local i = 1
	while i <= #items do
		local item, kind = items[i], kinds[i]
		local inBlock = block and kind == "object" and block.members[item]
		if inBlock then
			item = block
		end
		if inBlock and blockIndex then
			i = i + 1 -- already placed as part of the block
		elseif StartsLine(flow, item, kind) and BreakLine(flow) then
			i = flow.sectionStart
			if blockIndex and blockIndex >= i then
				blockIndex = nil -- the block is laid out again with the section
			end
		else
			if inBlock then
				blockIndex = i
			end
			if ADD[kind] then
				ADD[kind](flow, item, i)
			end
			i = i + 1
		end
		flow.last = kind == "object" and item or nil
	end
end

function M.ReflowContainer(useGrid)
	local container = CompactRaidFrameContainer
	if container.flowPauseUpdates or not container.flowFrames then
		return
	end
	local flow = NewFlow(container)
	LayOut(flow, container.flowFrames, container.flowFrameTypes, useGrid and M.BuildGridBlock(container))
	-- Keep the Edit Mode selection box roughly matching the content.
	if flow.width > 0 and flow.height > 0 then
		container:SetSize(flow.width, flow.height)
	end
end
