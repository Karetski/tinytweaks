-- Physical properties the design depends on: work that must not happen, and allocation budgets.
-- A failing invariant means the change broke a performance property, not that the number is wrong;
-- re-measure and raise a budget only with a stated reason.

local wow = require("support.wow")
local A = require("support.assert")

local FULL = { 5, 5, 5, 5, 5, 5, 5, 5 }

local function raidWorld(gridEnabled)
	local world = wow.new()
	world:loadAddon()
	world:setRaidRoster(FULL)
	world:selectSystem(world.container)
	if gridEnabled then
		world:click(world:findKind(world:findPanel("Group Layout"), "CheckButton"))
	end
	world:closeDialog()
	world:nextFrame()
	return world
end

local function groupMoves(world)
	local n = 0
	for i = 1, 8 do
		n = n + world:calls(world.groups[i], "SetPoint")
	end
	return n
end

-- KB allocated by fn per call, averaged over `runs`, with the collector stopped.
local function allocatedKB(fn, runs)
	for _ = 1, 5 do
		fn()
	end
	collectgarbage("collect")
	collectgarbage("stop")
	local before = collectgarbage("count")
	for _ = 1, runs do
		fn()
	end
	local kb = (collectgarbage("count") - before) / runs
	collectgarbage("restart")
	return kb
end

test("given_a_grid_when_group_layouts_update_without_a_size_change_then_nothing_is_re_flowed", function()
	-- Given
	local world = raidWorld(true)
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
	local world = raidWorld(false)
	local moves = groupMoves(world)
	-- When
	world:raidLayout()
	-- Then: exactly Blizzard's one SetPoint per group
	A.eq(groupMoves(world) - moves, 8)
end)

test("given_a_grid_when_blizzard_re_flows_then_each_group_is_placed_once_more_by_tinytweaks", function()
	-- Given
	local world = raidWorld(true)
	local moves = groupMoves(world)
	-- When
	world:raidLayout()
	-- Then: Blizzard's 8 plus the grid's 8, and nothing re-placed next frame
	A.eq(groupMoves(world) - moves, 16)
	local placed = groupMoves(world)
	A.eq(world:nextFrame(), 1, "only Blizzard's container size refresh")
	A.eq(groupMoves(world), placed)
end)

test("given_frames_and_layouts_when_only_viewed_then_nothing_is_written_to_saved_variables", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local frames = {
		world:addSystemFrame(wow.frames.target()),
		world:addSystemFrame(wow.frames.bags()),
		world:addSystemFrame(wow.frames.auras()),
	}
	world:setRaidRoster(FULL)
	-- When
	for _, frame in ipairs(frames) do
		world:selectSystem(frame)
	end
	world:selectSystem(world.container)
	world:switchLayout("Other")
	world:nextFrame()
	world:closeDialog()
	-- Then
	A.eq(world:saved(), { layouts = {} })
end)

-- Budget: measured 4.5 KB/reflow for the grid (8 groups) on top of the emulator's own 2.6 KB
-- (LuaJIT 2.1, the grid rebuilds its cell table, group index and block closures every reflow).
-- 8 KB gives ~1.8x headroom; a regression to per-member or per-frame work would exceed it.
test("given_a_grid_when_blizzard_re_flows_then_tinytweaks_allocates_under_8_kb", function()
	-- Given
	local off, on = raidWorld(false), raidWorld(true)
	-- When
	local baseline = allocatedKB(function()
		off:raidLayout()
	end, 200)
	local withGrid = allocatedKB(function()
		on:raidLayout()
	end, 200)
	-- Then
	A.truthy(withGrid - baseline < 8, string.format("grid reflow allocated %.2f KB over Blizzard's", withGrid - baseline))
end)

-- The minimap button follows the cursor with an OnUpdate (T3, decision D9). It exists only during a
-- drag and moves the button only when the cursor's angle changes.
test("given_the_minimap_button_when_at_rest_after_a_drop_or_hidden_mid_drag_then_it_has_no_on_update", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button = world:minimapButton()
	A.isNil(button:GetScript("OnUpdate"), "at rest")
	-- When
	world:dragAroundMinimap(button, 90)
	-- Then
	A.isNil(button:GetScript("OnUpdate"), "after a drop")
	-- And when hidden mid-drag
	world:runScript(button, "OnDragStart", "LeftButton")
	A.truthy(button:GetScript("OnUpdate"), "while dragging")
	button:Hide()
	A.isNil(button:GetScript("OnUpdate"), "after hiding mid-drag")
end)

test("given_a_drag_when_the_cursor_holds_still_then_the_button_is_not_moved_again", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button = world:minimapButton()
	world:runScript(button, "OnDragStart", "LeftButton")
	world:runScript(button, "OnUpdate", 0.016)
	local moves = world:calls(button, "SetPoint")
	-- When
	for _ = 1, 100 do
		world:runScript(button, "OnUpdate", 0.016)
	end
	-- Then
	A.eq(world:calls(button, "SetPoint"), moves)
	world:runScript(button, "OnDragStop")
end)

test("given_the_threat_meter_showing_when_threat_updates_then_tinytweaks_allocates_under_0_2_kb", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:click(world:findCheckbox(world:openSettings("TinyTweaks"), "Show threat meter"))
	world:setTarget({ hostile = true })
	world:setCombat(true)
	world:setThreat({ false, 1, 50, 40, 4000 })
	local bar = world:findAnchoredTo(world.UIParent, world.G.TargetFrame, "StatusBar")
	-- When: one threat event (T2 in combat), straight to the meter's handler
	local kb = allocatedKB(function()
		world:runScript(bar, "OnEvent", "UNIT_THREAT_LIST_UPDATE", "target")
	end, 1000)
	-- Then: measured 0.10-0.12 KB on LuaJIT, all of it the emulator's SetFormattedText (its varargs
	-- table); the meter's own code allocates nothing, so a table or new string per update pushes it
	-- toward the ceiling
	A.truthy(kb < 0.2, string.format("%.2f KB per threat update", kb))
end)
