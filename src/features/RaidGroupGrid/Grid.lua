-- Where each raid group goes in the grid, and the grid as one block that moves its groups.

local _, ns = ...

local M = ns.RaidGroupGrid

-- Returns the grid's column and row count.
function M.GetGridSize(columns)
	local count = NUM_RAID_GROUPS
	columns = math.max(1, math.min(count, math.floor(columns or 4)))
	return columns, math.ceil(count / columns)
end

-- Returns group index -> { row, col } (0-based).
function M.GetCells(cfg)
	local cols, rows = M.GetGridSize(cfg.columns)
	local corner = cfg.corner or "TOPLEFT"
	-- Down: the first `extra` columns hold one group more than the rest, so every column count
	-- gives its own grid (equal columns can't make 5 to 7 columns from 8 groups).
	local base, extra = math.floor(NUM_RAID_GROUPS / cols), NUM_RAID_GROUPS % cols
	local tall = extra * (base + 1)
	local cells = {}
	for group = 1, NUM_RAID_GROUPS do
		local index = group - 1
		local row, col
		if cfg.order == "down" then
			if index < tall then
				row, col = index % (base + 1), math.floor(index / (base + 1))
			else
				row, col = (index - tall) % base, extra + math.floor((index - tall) / base)
			end
		else
			row, col = math.floor(index / cols), index % cols
		end
		if corner:find("RIGHT$") then
			col = cols - 1 - col
		end
		if corner:find("^BOTTOM") then
			row = rows - 1 - row
		end
		cells[group] = { row, col }
	end
	return cells
end

local function GetGroupIndexes()
	local indexes = {}
	for i = 1, NUM_RAID_GROUPS do
		local group = _G["CompactRaidGroup" .. i]
		if group then
			indexes[group] = i
		end
	end
	return indexes
end

-- Group sizes at the last grid placement, to skip re-placing when nothing changed.
local lastSizes = {}

local function GetGroupSizes()
	local sizes = {}
	for i = 1, NUM_RAID_GROUPS do
		local group = _G["CompactRaidGroup" .. i]
		if group then
			local w, h = group:GetSize()
			sizes[i] = w .. "x" .. h
		end
	end
	return sizes
end

function M:GroupSizesChanged()
	for i, size in pairs(GetGroupSizes()) do
		if lastSizes[i] ~= size then
			return true
		end
	end
	return false
end

-- The grid as an object the container can flow: SetPoint places every group in it. nil when the container shows
-- no group.
function M.BuildGridBlock(container)
	lastSizes = GetGroupSizes()
	local cfg = M.GetConfig()
	local cells = M.GetCells(cfg)
	local indexes = GetGroupIndexes()
	local members = {}
	local first
	local cellW, cellH, maxRow, maxCol = 0, 0, 0, 0
	for i, object in ipairs(container.flowFrames) do
		local index = container.flowFrameTypes[i] == "object" and indexes[object]
		if index then
			local cell = cells[index]
			members[object] = cell
			first = first or object
			cellW = math.max(cellW, object:GetWidth())
			cellH = math.max(cellH, object:GetHeight())
			maxRow = math.max(maxRow, cell[1])
			maxCol = math.max(maxCol, cell[2])
		end
	end
	if not first then
		return nil
	end

	local hSpacing, vSpacing = cfg.hSpacing or 0, cfg.vSpacing or 0
	local width = (maxCol + 1) * cellW + maxCol * hSpacing
	local height = (maxRow + 1) * cellH + maxRow * vSpacing

	local block = { members = members, isFlowGroup = first.isFlowGroup }
	function block.GetWidth()
		return width
	end
	function block.GetHeight()
		return height
	end
	function block.IsShown()
		return true
	end
	function block.ClearAllPoints() end
	function block.SetPoint(_, point, relativeTo, relativePoint, left, top)
		for frame, cell in pairs(members) do
			frame:ClearAllPoints()
			frame:SetPoint(point, relativeTo, relativePoint,
				left + cell[2] * (cellW + hSpacing), top - cell[1] * (cellH + vSpacing))
		end
	end
	return block
end
