-- What the flight timer may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")

-- The flight timer's OnUpdate runs while the player is on a flight path (T3).
local function flightBar(world)
	for _, frame in ipairs(world.created) do
		if world:state(frame).kind == "StatusBar" and world:state(frame).parent == world.UIParent then
			return frame
		end
	end
end

test("given_a_flight_when_frames_render_then_the_bar_updates_at_most_5_times_a_second_and_stops_on_landing", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:openTaxiMap({ { 23, "Orgrimmar", state = "Current" }, { 25, "Crossroads" } })
	world:clickFlight(2)
	world:setOnTaxi(true)
	world:renderFrames(60)
	local bar = flightBar(world)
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
