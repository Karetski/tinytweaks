-- Waypoints: /way and the TomTom stand-in, which set, track and remove the player's own map pin.

local wow = require("emulator.wow")
local A = require("support.assert")

local UNDERCITY, BARRENS, TANARIS, ZUL_FARRAK = 1458, 1413, 1446, 219 -- the player starts in Undercity

local function setup()
	local world = wow.new()
	world:loadAddon()
	world:login()
	world.nav.distance = 400
	return world
end

local function assertPin(world, map, x, y)
	A.truthy(world.pin, "pin")
	A.eq(world.pin.uiMapID, map, "map")
	A.near(world.pin.position.x, x, 1e-9, "x")
	A.near(world.pin.position.y, y, 1e-9, "y")
	A.eq(world.tracked and world.tracked.kind, "UserWaypoint", "tracked")
end

-- What each way of writing the coordinates sets, as { command, map, x, y }.
local COMMANDS = {
	{ "/way 49 50", UNDERCITY, 0.49, 0.50 },
	{ "/way 49.5 50.2", UNDERCITY, 0.495, 0.502 },
	{ "/way 49.5, 50.2", UNDERCITY, 0.495, 0.502 },
	{ "/way 49.5,50.2", UNDERCITY, 0.495, 0.502 },
	{ "/way 49,5 50,2", UNDERCITY, 0.495, 0.502 },
	{ "/way 49,50", UNDERCITY, 0.49, 0.50 },
	{ "/way 0 100", UNDERCITY, 0, 1 },
	{ "/way 49 50 Mankrik's Wife", UNDERCITY, 0.49, 0.50 },
	{ "/way The Barrens 49 50", BARRENS, 0.49, 0.50 },
	{ "/way the barrens 49, 50 Mankrik's Wife", BARRENS, 0.49, 0.50 },
	{ "/way #1446 49 50", TANARIS, 0.49, 0.50 },
	{ "/WAY Tanaris 49 50", TANARIS, 0.49, 0.50 },
}

test("given_coordinates_when_typed_after_way_then_a_tracked_pin_is_set_there", function()
	for _, case in ipairs(COMMANDS) do
		-- Given
		local world = setup()
		-- When
		world:slash(case[1])
		-- Then
		assertPin(world, case[2], case[3], case[4])
		A.eq(world.printed, {}, "chat after " .. case[1])
	end
end)

test("given_a_new_install_when_a_waypoint_is_set_then_the_marker_shows_and_nothing_is_stored", function()
	-- Given
	local world = setup()
	-- When
	world:slash("/way 49 50")
	world:renderFrames(20)
	-- Then
	A.truthy(world.superTrackedFrame:GetAlpha() > 0.99, "marker shown")
	A.eq(world:saved(), { layouts = {} }, "saved data")
end)

test("given_a_waypoint_when_another_is_set_then_it_replaces_the_first", function()
	-- Given
	local world = setup()
	world:slash("/way 49 50")
	-- When
	world:slash("/way Tanaris 10 20")
	-- Then
	assertPin(world, TANARIS, 0.10, 0.20)
end)

test("given_a_waypoint_when_typing_way_clear_then_it_is_removed", function()
	-- Given
	local world = setup()
	world:slash("/way 49 50")
	-- When
	world:slash("/way clear")
	-- Then
	A.isNil(world.pin, "pin")
	A.isNil(world.tracked, "tracking")
end)

test("given_a_tracked_quest_when_typing_way_clear_then_it_stays_tracked", function()
	-- Given
	local world = setup()
	world:superTrack("Quest")
	-- When
	world:slash("/way clear")
	-- Then
	A.eq(world.tracked and world.tracked.kind, "Quest", "tracked")
end)

test("given_a_command_it_cant_read_when_typed_then_it_says_how_to_write_it_and_the_pin_stays", function()
	for _, command in ipairs({ "/way", "/way 49", "/way 101 50", "/way 49 -5", "/way Tanaris", "/way inf 5" }) do
		-- Given
		local world = setup()
		world:slash("/way 10 20")
		-- When
		world:slash(command)
		-- Then
		assertPin(world, UNDERCITY, 0.10, 0.20)
		A.eq(#world.printed, 1, "chat lines after " .. command)
		A.contains(world.printed[1], "/way The Barrens 49 50", "chat after " .. command)
	end
end)

test("given_an_unknown_zone_when_typed_then_it_says_so", function()
	-- Given
	local world = setup()
	-- When
	world:slash("/way Barens 49 50")
	-- Then
	A.isNil(world.pin, "pin")
	A.contains(world.printed[1], "Barens")
end)

test("given_a_map_without_pins_when_a_waypoint_is_set_there_then_it_says_so", function()
	-- Given
	local world = setup()
	-- When
	world.playerMap = ZUL_FARRAK
	world:slash("/way 49 50")
	world.playerMap = nil -- an instance without a map
	world:slash("/way 49 50")
	world:slash("/way #99999 49 50")
	-- Then
	A.isNil(world.pin, "pin")
	A.eq(#world.printed, 3, "chat lines")
	A.contains(world.printed[1], "map")
end)

-- Other addons --------------------------------------------------------------------------------------

test("given_another_addon_when_it_adds_a_tomtom_waypoint_then_a_tracked_pin_is_set_there", function()
	-- Given
	local world = setup()
	-- When
	local uid = world.G.TomTom:AddWaypoint(BARRENS, 0.49, 0.50, { title = "Mankrik's Wife", from = "Questie" })
	-- Then
	assertPin(world, BARRENS, 0.49, 0.50)
	A.eq(uid, { BARRENS, 0.49, 0.50, title = "Mankrik's Wife", from = "Questie" }, "what Questie compares")
end)

test("given_another_addon_when_it_removes_its_waypoint_then_the_pin_is_removed", function()
	-- Given
	local world = setup()
	world.G.TomTom:AddWaypoint(BARRENS, 0.49, 0.50)
	-- When: Questie keeps the waypoint in its saved data, so after a reload it is another table
	world.G.TomTom:RemoveWaypoint({ BARRENS, 0.49, 0.50 })
	-- Then
	A.isNil(world.pin, "pin")
end)

test("given_the_pin_moved_since_when_another_addon_removes_its_waypoint_then_the_pin_stays", function()
	-- Given
	local world = setup()
	local uid = world.G.TomTom:AddWaypoint(BARRENS, 0.49, 0.50)
	world:slash("/way The Barrens 49 60")
	-- When
	world.G.TomTom:RemoveWaypoint(uid)
	-- Then
	assertPin(world, BARRENS, 0.49, 0.60)
end)

test("given_a_map_without_pins_when_another_addon_adds_a_waypoint_there_then_it_says_so", function()
	-- Given
	local world = setup()
	-- When
	local uid = world.G.TomTom:AddWaypoint(ZUL_FARRAK, 0.49, 0.50)
	-- Then
	A.isNil(uid)
	A.isNil(world.pin, "pin")
	A.eq(#world.printed, 1, "chat lines")
end)

test("given_tomtom_installed_when_logging_in_then_it_keeps_its_global_and_way", function()
	-- Given: TomTom loads after TinyTweaks, in alphabetical order
	local world = wow.new()
	world:loadAddon()
	local tomTom = {}
	rawset(world.G, "TomTom", tomTom)
	-- When
	world:login()
	-- Then
	A.truthy(world.G.TomTom == tomTom, "TomTom's own global")
	A.falsy(world:slash("/way 49 50"), "TinyTweaks has /way")
end)

test("given_a_client_without_map_pins_when_logging_in_then_there_is_no_way_command", function()
	-- Given
	local world = wow.new()
	rawset(world.G.C_Map, "SetUserWaypoint", nil)
	world:loadAddon()
	-- When
	world:login()
	-- Then
	A.falsy(world:slash("/way 49 50"), "TinyTweaks has /way")
	A.isNil(world.G.TomTom, "stand-in")
end)

test("given_the_addon_when_logging_in_then_the_command_and_the_stand_in_are_the_only_globals_added", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	-- When
	world:login()
	-- Then: decision D22
	A.eq(world.globalWrites, { TinyTweaksDB = true, SLASH_TINYTWEAKS_WAY1 = true, TomTom = true })
end)
