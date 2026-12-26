-- What the flight timer may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")
local measure = require("support.measure")
local H = require("features.FlightTimer.helpers")

-- The flight timer's OnUpdate runs while the player is on a flight path (T3).
test("given_a_flight_when_frames_render_then_the_bar_updates_at_most_5_times_a_second_and_stops_on_landing", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:openTaxiMap({ { 23, "Orgrimmar", state = "Current" }, { 25, "Crossroads" } })
	world:clickFlight(2)
	world:setOnTaxi(true)
	world:renderFrames(60)
	local bar = H.bar(world)
	local updates = 0
	local setValue = bar.SetValue
	bar.SetValue = function(...)
		updates = updates + 1
		return setValue(...)
	end
	-- When
	world:renderFrames(600)
	-- Then
	A.truthy(updates > 0 and updates <= 50, "updates in 10 seconds: " .. updates)
	world:setOnTaxi(false)
	world:renderFrames(60)
	for _, frame in ipairs(world.created) do
		local s = world:state(frame)
		A.falsy(not s.blizzard and s.scripts.OnUpdate and frame:IsVisible(), "an OnUpdate still running")
	end
end)

-- The lines that show what a dragged bar snaps to follow it every frame (T3, decision D25), only during a drag.
local function heldBar()
	local world = wow.new()
	world:loadAddon()
	world:setEditModeGrid(20) -- fine: many lines to compare with
	world:setEditMode(true)
	local bar = H.bar(world)
	A.isNil(bar:GetScript("OnUpdate"), "at rest")
	world:holdFrame(bar, 3, -100)
	world:renderFrames(2)
	return world, bar
end

test("given_the_bar_held_still_when_frames_render_then_its_lines_are_left_alone_and_a_drop_ends_the_updates", function()
	-- Given
	local world, bar = heldBar()
	local lines = {}
	for _, frame in ipairs(world.created) do
		for _, child in ipairs(world:state(frame).children) do
			lines[#lines + 1] = child
		end
	end
	local function count()
		local n = 0
		for _, line in ipairs(lines) do
			n = n + world:calls(line, "SetPoint")
		end
		return n
	end
	local moves = count()
	-- When
	world:renderFrames(60)
	-- Then
	A.eq(count(), moves)
	world:dropFrame(bar)
	A.isNil(bar:GetScript("OnUpdate"), "after a drop")
end)

test("given_the_bar_dragged_along_when_frames_render_then_tinytweaks_allocates_nothing", function()
	-- Given
	local world, bar = heldBar()
	local update, points = bar:GetScript("OnUpdate"), world:state(bar).points[1]
	local step = 0
	-- When: each frame finds it somewhere else, near other lines
	local kb = measure.allocatedKB(function()
		step = (step + 1) % 50
		points[4] = 700 + step
		update(bar, 0.016)
	end, 500)
	-- Then
	A.truthy(kb < 0.02, string.format("%.3f KB per frame", kb))
end)
