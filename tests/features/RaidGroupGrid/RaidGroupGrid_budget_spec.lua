-- What the raid group grid may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local A = require("support.assert")
local measure = require("support.measure")
local H = require("features.RaidGroupGrid.helpers")

local function groupMoves(world)
	local n = 0
	for i = 1, 8 do
		n = n + world:calls(world.groups[i], "SetPoint")
	end
	return n
end

test("given_a_grid_when_group_layouts_update_without_a_size_change_then_nothing_is_re_flowed", function()
	-- Given
	local world = H.raidWorld(true)
	local moves, resizes = groupMoves(world), world:calls(world.container, "SetSize")
	-- When
	world:blizzard(function()
		for i = 1, 8 do
			world.groups[i]:updateLayoutFunc()
		end
	end)
	world:nextFrame()
	-- Then
	A.eq(groupMoves(world), moves, "group SetPoint calls")
	A.eq(world:calls(world.container, "SetSize"), resizes, "container SetSize calls")
end)

test("given_the_grid_is_off_when_blizzard_re_flows_then_tinytweaks_moves_no_group", function()
	-- Given
	local world = H.raidWorld(false)
	local moves = groupMoves(world)
	-- When
	world:raidLayout()
	-- Then: exactly Blizzard's one SetPoint per group
	A.eq(groupMoves(world) - moves, 8)
end)

test("given_a_grid_when_blizzard_re_flows_then_each_group_is_placed_once_more_by_tinytweaks", function()
	-- Given
	local world = H.raidWorld(true)
	local moves = groupMoves(world)
	-- When
	world:raidLayout()
	-- Then: Blizzard's 8 plus the grid's 8, and nothing re-placed next frame
	A.eq(groupMoves(world) - moves, 16)
	local placed = groupMoves(world)
	A.eq(world:nextFrame(), 1, "only Blizzard's container size refresh")
	A.eq(groupMoves(world), placed)
end)

-- Budget: measured 4.5 KB/reflow for the grid (8 groups) on top of the emulator's own 2.6 KB
-- (LuaJIT 2.1, the grid rebuilds its cell table, group index and block closures every reflow).
-- 8 KB gives ~1.8x headroom; a regression to per-member or per-frame work would exceed it.
test("given_a_grid_when_blizzard_re_flows_then_tinytweaks_allocates_under_8_kb", function()
	-- Given
	local off, on = H.raidWorld(false), H.raidWorld(true)
	-- When
	local baseline = measure.allocatedKB(function()
		off:raidLayout()
	end, 200)
	local withGrid = measure.allocatedKB(function()
		on:raidLayout()
	end, 200)
	-- Then
	A.truthy(withGrid - baseline < 8, string.format("grid reflow allocated %.2f KB over Blizzard's", withGrid - baseline))
end)

test("given_the_grid_is_off_when_blizzard_re_flows_then_tinytweaks_allocates_nothing", function()
	-- Given
	local bare, loaded = measure.idleWorlds()
	local cost = {}
	for i, world in ipairs({ bare, loaded }) do
		world:setRaidRoster(H.FULL)
		if world == bare then
			world.G.hooksecurefunc(world.container, "LayoutFrames", function() end)
			world.G.hooksecurefunc("CompactRaidGroup_GenerateForGroup", function() end)
		end
		-- When
		cost[i] = measure.allocatedKB(function()
			world:raidLayout()
		end, 200)
	end
	-- Then
	A.near(cost[2], cost[1], 0.01, "KB per re-flow")
end)
