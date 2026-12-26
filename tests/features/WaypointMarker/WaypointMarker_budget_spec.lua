-- What the waypoint marker may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")
local measure = require("support.measure")
local H = require("features.WaypointMarker.helpers")

test("given_a_tracked_quest_when_a_burst_of_quest_updates_comes_then_its_place_is_looked_up_once", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:superTrack("UserWaypoint")
	world:nextFrame()
	local lookups, getMapInfo = 0, world.G.C_Map.GetMapInfo
	rawset(world.G.C_Map, "GetMapInfo", function(...)
		lookups = lookups + 1
		return getMapInfo(...)
	end)
	-- When
	for _ = 1, 5 do
		world:fire("QUEST_LOG_UPDATE")
		world:fire("QUEST_POI_UPDATE")
	end
	world:nextFrame()
	-- Then
	A.eq(lookups, 1)
end)

test("given_the_waypoint_marker_never_on_when_frames_render_then_tinytweaks_makes_no_call_on_the_marker", function()
	-- Given
	local world, reference = H.markerWorld(true), H.markerWorld(false)
	-- When
	world:renderFrames(60)
	reference:renderFrames(60)
	-- Then
	A.eq(world:calls(world.superTrackedFrame, "SetAlpha"), reference:calls(reference.superTrackedFrame, "SetAlpha"))
end)

test("given_the_waypoint_marker_on_when_frames_render_then_tinytweaks_adds_one_set_alpha_per_frame", function()
	for _, kind in ipairs({ "UserWaypoint", "Quest" }) do
		-- Given
		local world = H.markerWorld(true, true, kind)
		local before = world:calls(world.superTrackedFrame, "SetAlpha")
		-- When
		world:renderFrames(60)
		-- Then: Blizzard's own call and TinyTweaks' each frame
		A.eq(world:calls(world.superTrackedFrame, "SetAlpha") - before, 120, kind)
	end
end)

-- Against a world where the hook is installed but the setting is off, so the emulator's
-- hooksecurefunc wrapper allocates the same in both and only TinyTweaks' work differs.
test("given_the_waypoint_marker_on_when_frames_render_then_tinytweaks_allocates_nothing", function()
	for _, kind in ipairs({ "UserWaypoint", "Quest" }) do
		-- Given
		local on, off = H.markerWorld(true, true, kind), H.markerWorld(true, false, kind)
		-- When
		local onKB = measure.allocatedKB(function()
			on:renderFrames(1)
		end, 200)
		local offKB = measure.allocatedKB(function()
			off:renderFrames(1)
		end, 200)
		-- Then
		A.truthy(onKB - offKB < 0.01, string.format("%s: on %.3f KB, off %.3f KB per frame", kind, onKB, offKB))
	end
end)

test("given_a_tracked_pin_when_the_player_stays_at_it_then_it_is_removed_once", function()
	-- Given
	local world = H.markerWorld(true, true)
	local clears, clear = 0, world.G.C_Map.ClearUserWaypoint
	rawset(world.G.C_Map, "ClearUserWaypoint", function()
		clears = clears + 1
		clear()
	end)
	local timers, after = 0, world.G.C_Timer.After
	rawset(world.G.C_Timer, "After", function(...)
		timers = timers + 1
		after(...)
	end)
	-- When
	world.nav.distance = 5
	world:renderFrames(60)
	-- Then
	A.eq(clears, 1, "pins removed")
	A.eq(timers, 1, "timers started")
end)

test("given_the_waypoint_marker_turned_on_off_and_on_when_frames_render_then_its_hook_runs_once_per_frame", function()
	-- Given
	local world = H.markerWorld(true, false) -- on, then off
	world:click(world:settingCheckbox("Map & Quests", "Show waypoint marker"))
	world:closeTinyTweaks()
	local before = world:calls(world.superTrackedFrame, "SetAlpha")
	-- When
	world:renderFrames(60)
	-- Then: Blizzard's own call and one from TinyTweaks each frame
	A.eq(world:calls(world.superTrackedFrame, "SetAlpha") - before, 120)
end)
