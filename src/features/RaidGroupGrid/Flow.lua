-- Read-only port of FlowContainer_DoLayout. When the grid is active, all raid groups are replaced
-- by one virtual block (the grid) at the position of the first group, so flagged members, pets
-- etc. still flow around it. Without the grid this reproduces Blizzard's own layout.

local _, ns = ...

local M = ns.RaidGroupGrid

function M.ReflowContainer(useGrid)
	local container = CompactRaidFrameContainer
	if container.flowPauseUpdates or not container.flowFrames then
		return
	end

	local block = useGrid and M.BuildGridBlock(container)
	local blockPlaced, blockIndex = false, nil

	local horizontal = container.flowOrientation == "horizontal"
	local primary, secondary = "GetHeight", "GetWidth"
	local primarySpacing = container.flowVerticalSpacing or 0
	local secondarySpacing = container.flowHorizontalSpacing or 0
	if horizontal then
		primary, secondary = "GetWidth", "GetHeight"
		primarySpacing, secondarySpacing = secondarySpacing, primarySpacing
	end

	local startSecondary = container.startingSecondaryOffset or 0
	local startPrimary = container.startingPrimaryOffset or 0
	local maxPerLine = container.flowMaxPerLine
	-- Blizzard always flows at 3000x3000 (LayoutFrames), then shrinks the container to fit.
	local containerPrimarySize = 3000
	local gamepad = InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil:IsGamepadUIEnabled()

	local primaryLine = 1
	local secondaryOffset, primaryOffset = startSecondary, startPrimary
	local lineMaxSize = 0
	local atomicStart, atomicAtBeginning
	local targetVerticalOffset
	local lastObject, lastObjectType
	local maxX, maxY = 0, 0

	local i = 1
	while i <= #container.flowFrames do
		local object = container.flowFrames[i]
		local objectType = container.flowFrameTypes[i]
		local skip, restart = false, false

		if block and objectType == "object" and block.members[object] then
			if blockPlaced then
				skip = true -- already placed as part of the grid
			else
				blockIndex = i
			end
			object, blockPlaced = block, true
		end

		if skip then
			i = i + 1
		else
			if objectType == "linebreak" or (objectType == "object" and (
				object.isFlowGroup
				or (lastObject and lastObjectType == "object" and lastObject.isFlowGroup)
				or (maxPerLine and primaryLine > maxPerLine)
				or secondaryOffset + object[primary](object) > containerPrimarySize))
			then
				if not (atomicStart and atomicAtBeginning) then
					secondaryOffset = startSecondary
					primaryLine = 1
					primaryOffset = primaryOffset + lineMaxSize + secondarySpacing
					lineMaxSize = 0
					if atomicStart then
						i = atomicStart
						atomicAtBeginning = true
						restart = true
						if blockIndex and blockIndex >= atomicStart then
							blockPlaced = false -- the grid is inside the restarted section
						end
					end
				end
			end

			if not restart then
				if objectType == "object" then
					local xOffset = secondaryOffset
					if gamepad and object.frameType == "flagged" then
						xOffset = xOffset + 14
					end

					local left, top
					if horizontal then
						left, top = xOffset, primaryOffset + (targetVerticalOffset or 0)
						if object.frameType == "target" and not targetVerticalOffset then
							targetVerticalOffset = object[secondary](object)
						else
							targetVerticalOffset = nil
						end
					else
						left, top = primaryOffset, xOffset
					end
					object:ClearAllPoints()
					object:SetPoint("TOPLEFT", container, "TOPLEFT", left, -top)
					if object:IsShown() then
						maxX = math.max(maxX, left + object:GetWidth())
						maxY = math.max(maxY, top + object:GetHeight())
					end

					if not targetVerticalOffset then
						secondaryOffset = secondaryOffset + object[primary](object) + primarySpacing
					end
					if object.frameType ~= "flagged" and object.frameType ~= "target" then
						primaryLine = primaryLine + 1
					end
					lineMaxSize = math.max(lineMaxSize, object[secondary](object))
				elseif objectType == "spacer" then
					secondaryOffset = secondaryOffset + object
				elseif objectType == "primarySpacer" then
					primaryOffset = primaryOffset + object
				elseif objectType == "beginatomic" then
					if secondaryOffset == 0 then
						atomicAtBeginning = true
					end
					atomicStart = i + 1
				elseif objectType == "endatomic" then
					atomicStart, atomicAtBeginning = nil, nil
				end
				i = i + 1
			end
		end

		lastObject, lastObjectType = object, objectType
	end

	-- Keep the Edit Mode selection box roughly matching the content.
	if maxX > 0 and maxY > 0 then
		container:SetSize(maxX, maxY)
	end
end
