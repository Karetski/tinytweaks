-- Blizzard's Edit Mode frames: visiting them, telling them apart, and saying in words what they snap to.

local _, ns = ...

-- Calls fn(frame) for every Edit Mode system frame: those already registered, and each one Blizzard
-- registers later. Requires Blizzard_EditMode to be loaded.
function ns:ForEachSystemFrame(fn)
	for _, frame in ipairs(EditModeManagerFrame.registeredSystemFrames) do
		fn(frame)
	end
	hooksecurefunc(EditModeManagerFrame, "RegisterSystemFrame", function(_, frame)
		fn(frame)
	end)
end

-- An Edit Mode system frame's key in per-layout storage. Blizzard sets both fields once, as the frame loads.
local systemKeys = setmetatable({}, { __mode = "k" })

function ns.SystemKey(frame)
	local key = systemKeys[frame]
	if not key then
		key = tostring(frame.system) .. ":" .. tostring(frame.systemIndex or 0)
		systemKeys[frame] = key
	end
	return key
end

-- What a frame is pinned to, in words.
local REGION_NAMES = {
	CENTER = "center",
	TOP = "top edge",
	BOTTOM = "bottom edge",
	LEFT = "left edge",
	RIGHT = "right edge",
	TOPLEFT = "top-left corner",
	TOPRIGHT = "top-right corner",
	BOTTOMLEFT = "bottom-left corner",
	BOTTOMRIGHT = "bottom-right corner",
}

function ns:RegionName(point)
	return REGION_NAMES[point] or point:lower()
end

-- One snap to the screen or the grid, as Blizzard's EditModeMagnetismManager describes it: the frame's
-- `point` at `relativePoint` of the screen, or at a grid line `offset` from there.
function ns:DescribeScreenSnap(info)
	if (info.offset or 0) ~= 0 then
		return "Grid line"
	end
	if info.point ~= info.relativePoint then
		return "Screen center line"
	end
	return "Screen " .. ns:RegionName(info.relativePoint)
end

-- What a position snapped to on both axes, from one label for each.
function ns:JoinSnapLabels(labels)
	local unique, seen = {}, {}
	for _, label in ipairs(labels) do
		if not seen[label] then
			seen[label] = true
			unique[#unique + 1] = label
		end
	end
	if #unique == 0 then
		return "Nothing (placed freely)"
	end
	if #unique == 1 and labels[2] == "Grid line" then
		return "Grid lines"
	end
	return table.concat(unique, " and ")
end
