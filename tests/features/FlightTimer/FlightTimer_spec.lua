-- Flight timer: the countdown bar during a flight, the times it learns, the times at flight masters, and the bar's
-- place in Edit Mode.

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.FlightTimer.helpers")

-- Slots on the test's flight map. Bundled Horde times (FlightTimes.lua): Orgrimmar (23) to Crossroads
-- (25), and on to Ratchet (80); 9001 and 9002 are in no table.
local CROSSROADS, UNKNOWN, FAR, OUT_OF_REACH = 2, 3, 4, 5
local MAP = {
	{ 23, "Orgrimmar, Durotar", state = "Current" },
	{ 25, "Crossroads, The Barrens" },
	{ 9001, "New Town, Nowhere" },
	{ 9002, "Far Town, Nowhere", via = { 2, 3 } },
	{ 9003, "Hidden Town, Nowhere", state = "Unreachable" },
}

local function bundled(source, destination)
	local ns = {}
	assert(loadfile("src/features/FlightTimer/FlightTimes.lua"))("TinyTweaks", ns)
	return ns.flightTimes.Horde[source][destination]
end
local TO_CROSSROADS = bundled(23, 25)

local function setup(saved)
	local world = wow.new({ saved = saved })
	world:loadAddon()
	return world
end

local function reload(world)
	return setup({ TinyTweaksDB = wow.deepcopy(world:saved()) })
end

-- The flight bar: the status bar an addon frame on UIParent holds, while it is visible.
local function bar(world)
	for _, frame in ipairs(world.created) do
		local s = world:state(frame)
		if s.kind == "StatusBar" and s.parent == world.UIParent and frame:IsVisible() then
			return frame
		end
	end
end

local function texts(world)
	local out = {}
	for _, obj in ipairs(world:descendants(bar(world))) do
		local s = world:state(obj)
		if s.kind == "FontString" and obj:IsVisible() and s.text and s.text ~= "" then
			out[#out + 1] = s.text
		end
	end
	return out
end

local function wait(world, seconds)
	world:renderFrames(seconds * 4, 0.25)
end

local function clock(seconds)
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function takeOff(world, slot, map)
	world:openTaxiMap(map or MAP)
	world:clickFlight(slot)
	wait(world, 1)
	world:setOnTaxi(true)
	world:renderFrames(1, 0.25)
end

-- The UI comes back `seconds` after it went away, by /reload or, with login, by logging out and in.
local function comeBack(world, seconds, login)
	world:leaveUI()
	local again = wow.new({ saved = { TinyTweaksDB = wow.deepcopy(world:saved()) } })
	again.time = world.time + seconds
	again:loadAddon()
	again:fire("PLAYER_ENTERING_WORLD", login == true, not login)
	return again
end

local function land(world)
	world:setOnTaxi(false)
	world:renderFrames(1, 0.25)
end

local function fly(world, slot, seconds, map)
	takeOff(world, slot, map)
	wait(world, seconds)
	land(world)
end

local function options(world)
	for _, frame in ipairs(world.created) do
		if world:state(frame).parent == world.UIParent and frame:IsVisible() and world:findText(frame, "Show destination") then
			return frame
		end
	end
end

local function selectBar(world)
	world:runScript(bar(world), "OnMouseDown", "LeftButton")
end

local function numberBox(world, label)
	return world:findKind(world:state(world:findText(options(world), label)).parent, "EditBox")
end

-- The Position panel below the options, while it is visible.
local function position(world)
	for _, frame in ipairs(world.created) do
		if world:state(frame).parent == world.UIParent and frame:IsVisible() and frame:GetNumPoints() > 0
			and world:findText(frame, "Pinned to") and select(2, frame:GetPoint(1)) == options(world) then
			return frame
		end
	end
end

local function offsetBox(world, label)
	return world:findKind(world:state(world:findText(position(world), label)).parent, "EditBox")
end

-- The bar's center from the screen's.
local function offset(world)
	local x, y = bar(world):GetCenter()
	local scale = bar(world):GetScale()
	return math.floor(x * scale - 960 + 0.5), math.floor(y * scale - 540 + 0.5)
end

test("given_a_known_route_when_flying_then_the_bar_counts_down_from_takeoff_to_landing", function()
	-- Given
	local world = setup()
	world:openTaxiMap(MAP)
	world:clickFlight(CROSSROADS)
	A.isNil(bar(world), "bar before takeoff")
	-- When
	takeOff(world, CROSSROADS)
	-- Then
	A.eq(texts(world), { "Crossroads", clock(TO_CROSSROADS) })
	wait(world, 30)
	A.eq(texts(world), { "Crossroads", clock(TO_CROSSROADS - 30) })
	A.eq(bar(world):GetValue(), TO_CROSSROADS - 30)
	land(world)
	A.isNil(bar(world), "bar after landing")
end)

test("given_a_flight_when_the_bar_shows_then_it_is_orange_without_the_gold_of_blizzards_art", function()
	-- Given
	local world = setup()
	-- When
	takeOff(world, CROSSROADS)
	-- Then
	local red, green, blue = bar(world):GetStatusBarColor()
	A.truthy(red > green and green > blue, "orange")
	A.truthy(bar(world):IsStatusBarDesaturated(), "the art's own color is removed")
end)

test("given_the_bar_when_it_shows_then_blizzards_art_isnt_enlarged_and_the_text_fits", function()
	-- Given: art drawn larger than Blizzard's cast bar, 11 tall, is blurry
	local world = setup()
	-- When
	takeOff(world, CROSSROADS)
	-- Then
	A.eq(bar(world):GetHeight(), 11)
	local art = 0
	for _, obj in ipairs(world:descendants(bar(world))) do
		local s = world:state(obj)
		if s.kind == "Texture" and s.atlas then
			art = art + 1
			A.eq(s.scale, 1, s.atlas)
		elseif s.kind == "FontString" and s.text then
			A.truthy(s.textScale and s.textScale < 1, "smaller text")
		end
	end
	A.eq(art, 2, "background and border")
end)

test("given_a_flight_longer_than_expected_when_time_runs_out_then_the_countdown_stays_at_zero", function()
	-- Given
	local world = setup()
	takeOff(world, CROSSROADS)
	-- When
	wait(world, TO_CROSSROADS + 10)
	-- Then
	A.eq(texts(world), { "Crossroads", "0:00" })
end)

test("given_an_unknown_route_when_flown_then_it_counts_up_once_and_down_from_then_on", function()
	-- Given
	local world = setup()
	takeOff(world, UNKNOWN)
	wait(world, 45)
	A.eq(texts(world), { "New Town", "0:45" })
	land(world)
	-- When
	world = reload(world)
	takeOff(world, UNKNOWN)
	-- Then
	A.eq(texts(world), { "New Town", "0:45" })
	wait(world, 5)
	A.eq(texts(world), { "New Town", "0:40" })
end)

test("given_a_route_with_stops_and_known_legs_when_flying_then_the_time_is_an_estimate", function()
	-- Given: both legs known, the whole route not
	local world = setup({ TinyTweaksDB = { layouts = {}, flightTimes = { Horde = { [25] = { [9001] = 60 }, [9001] = { [9002] = 40 } } } } })
	-- When
	takeOff(world, FAR)
	-- Then
	A.eq(texts(world), { "Far Town", "~" .. clock(TO_CROSSROADS + 100) })
end)

test("given_routes_the_client_starts_elsewhere_when_flying_a_known_route_then_it_counts_down", function()
	-- Given
	local world = setup()
	local map = wow.deepcopy(MAP)
	map.routeStart = UNKNOWN
	-- When
	takeOff(world, CROSSROADS, map)
	wait(world, 30)
	-- Then
	A.eq(texts(world), { "Crossroads", clock(TO_CROSSROADS - 30) })
end)

test("given_a_route_with_an_unknown_leg_when_flying_then_it_counts_up", function()
	-- Given
	local world = setup()
	-- When
	takeOff(world, FAR)
	wait(world, 3)
	-- Then
	A.eq(texts(world), { "Far Town", "0:03" })
end)

test("given_a_bundled_time_that_is_wrong_when_the_route_is_flown_then_the_measured_time_replaces_it", function()
	-- Given
	local world = setup()
	-- When
	fly(world, CROSSROADS, TO_CROSSROADS + 20)
	-- Then
	A.eq(world:saved().flightTimes, { Horde = { [23] = { [25] = TO_CROSSROADS + 20 } } })
	takeOff(world, CROSSROADS)
	A.eq(texts(world)[2], clock(TO_CROSSROADS + 20))
end)

test("given_a_bundled_time_that_is_right_when_the_route_is_flown_then_nothing_is_stored", function()
	-- Given
	local world = setup()
	-- When
	fly(world, CROSSROADS, TO_CROSSROADS + 1)
	-- Then
	A.isNil(world:saved().flightTimes)
end)

test("given_the_frequent_flier_perk_when_flying_then_times_are_shorter_and_learned_without_it", function()
	-- Given
	local world = setup()
	world.frequentFlier = true
	takeOff(world, CROSSROADS)
	A.eq(texts(world)[2], clock(math.ceil(TO_CROSSROADS / 1.2)))
	land(world)
	-- When
	fly(world, UNKNOWN, 50)
	-- Then
	A.eq(world:saved().flightTimes.Horde[23][9001], 60)
end)

-- Request Stop lands at the next flight master on the way.
local function setupStops()
	return setup({ TinyTweaksDB = { layouts = {}, flightTimes = { Horde = {
		[23] = { [9002] = TO_CROSSROADS + 100 }, [25] = { [9001] = 60 },
	} } } })
end

test("given_a_flight_with_stops_when_requesting_a_stop_then_the_bar_counts_down_to_the_next_one", function()
	-- Given
	local world = setupStops()
	takeOff(world, FAR)
	wait(world, 10)
	-- When
	world:requestEarlyLanding()
	-- Then
	A.eq(texts(world), { "Crossroads", clock(TO_CROSSROADS - 10) })
	wait(world, 2)
	A.eq(texts(world), { "Crossroads", clock(TO_CROSSROADS - 12) })
	local known = wow.deepcopy(world:saved().flightTimes)
	land(world)
	A.eq(world:saved().flightTimes, known)
	A.isNil(bar(world))
end)

test("given_a_stop_already_passed_when_requesting_a_stop_then_the_bar_counts_down_to_the_one_after", function()
	-- Given
	local world = setupStops()
	takeOff(world, FAR)
	wait(world, TO_CROSSROADS + 10)
	-- When
	world:requestEarlyLanding()
	-- Then: an estimate, the sum of two legs
	A.eq(texts(world), { "New Town", "~0:50" })
end)

test("given_no_stop_left_when_requesting_a_stop_then_the_countdown_goes_on_and_the_time_isnt_learned", function()
	-- Given
	local world = setup()
	takeOff(world, CROSSROADS)
	wait(world, 10)
	-- When
	world:requestEarlyLanding()
	wait(world, 2)
	-- Then
	A.eq(texts(world), { "Crossroads", clock(TO_CROSSROADS - 12) })
	land(world)
	A.isNil(world:saved().flightTimes)
end)

test("given_a_next_stop_with_an_unknown_time_when_requesting_a_stop_then_the_bar_counts_up", function()
	-- Given: the whole route known, the way to its second stop not
	local world = setup({ TinyTweaksDB = { layouts = {}, flightTimes = { Horde = { [23] = { [9002] = TO_CROSSROADS + 100 } } } } })
	takeOff(world, FAR)
	wait(world, TO_CROSSROADS + 10)
	-- When
	world:requestEarlyLanding()
	-- Then
	A.eq(texts(world), { "New Town", clock(TO_CROSSROADS + 10) })
end)

test("given_a_reload_during_a_flight_when_requesting_a_stop_then_the_bar_counts_down_to_the_next_one", function()
	-- Given
	local world = setupStops()
	takeOff(world, FAR)
	wait(world, 20)
	local again = comeBack(world, 5)
	again:setOnTaxi(true)
	wait(again, 1)
	-- When
	again:requestEarlyLanding()
	-- Then
	A.eq(texts(again), { "Crossroads", clock(TO_CROSSROADS - 26) })
end)

test("given_a_loading_screen_during_a_flight_when_it_ends_then_the_time_isnt_learned", function()
	-- Given
	local world = setup()
	takeOff(world, UNKNOWN)
	-- When
	world:fire("PLAYER_LEAVING_WORLD")
	land(world)
	-- Then
	A.isNil(world:saved().flightTimes)
	A.isNil(bar(world))
end)

test("given_a_flight_when_the_ui_is_reloaded_then_the_bar_comes_back_with_the_time_left", function()
	-- Given
	local world = setup()
	takeOff(world, CROSSROADS)
	wait(world, 20)
	-- When: the client reports the flight a moment after the UI is back
	local again = comeBack(world, 5)
	wait(again, 2)
	again:setOnTaxi(true)
	wait(again, 1)
	-- Then
	A.eq(texts(again), { "Crossroads", clock(TO_CROSSROADS - 28) })
	land(again)
	A.isNil(bar(again), "bar after landing")
end)

test("given_a_flight_on_a_new_route_when_the_ui_is_reloaded_then_it_counts_on_and_isnt_learned", function()
	-- Given
	local world = setup()
	takeOff(world, UNKNOWN)
	wait(world, 20)
	-- When
	local again = comeBack(world, 5)
	again:setOnTaxi(true)
	wait(again, 1)
	-- Then
	A.eq(texts(again), { "New Town", "0:26" })
	land(again)
	A.isNil(again:saved().flightTimes)
end)

test("given_a_flight_when_the_ui_is_reloaded_twice_then_the_bar_still_shows", function()
	-- Given
	local world = setup()
	takeOff(world, CROSSROADS)
	-- When
	for _ = 1, 2 do
		world = comeBack(world, 5)
		world:setOnTaxi(true)
		wait(world, 1)
	end
	-- Then
	A.eq(texts(world), { "Crossroads", clock(TO_CROSSROADS - 12) })
end)

test("given_a_reload_when_the_flight_ended_meanwhile_then_no_bar_shows_and_nothing_is_kept", function()
	-- Given
	local world = setup()
	takeOff(world, UNKNOWN)
	-- When
	local again = comeBack(world, 5)
	wait(again, 15)
	-- Then
	A.isNil(bar(again))
	again:setOnTaxi(true)
	wait(again, 1)
	A.isNil(bar(again), "bar on a later flight")
	again:leaveUI()
	A.isNil(again:saved().flightInProgress)
	A.isNil(again:saved().flightTimes)
end)

test("given_a_flight_when_logging_out_and_in_then_its_old_time_isnt_shown", function()
	-- Given
	local world = setup()
	takeOff(world, CROSSROADS)
	-- When
	local again = comeBack(world, 60, true)
	again:setOnTaxi(true)
	wait(again, 1)
	-- Then
	A.isNil(bar(again))
	A.isNil(again:saved().flightInProgress)
end)

test("given_a_click_that_starts_no_flight_when_a_later_flight_starts_otherwise_then_no_bar_shows", function()
	-- Given
	local world = setup()
	world:openTaxiMap(MAP)
	world:clickFlight(OUT_OF_REACH)
	world:clickFlight(CROSSROADS)
	-- When
	wait(world, 15)
	world:setOnTaxi(true)
	wait(world, 1)
	-- Then
	A.isNil(bar(world))
end)

test("given_the_flight_timer_off_when_flying_or_editing_then_nothing_shows_or_is_learned", function()
	-- Given
	local world = setup(wow.featuresOff())
	-- When
	fly(world, UNKNOWN, 20)
	world:setEditMode(true)
	-- Then
	A.isNil(bar(world))
	A.isNil(world:saved().flightTimes)
end)

-- At flight masters ---------------------------------------------------------------------------------

test("given_a_known_route_when_pointing_at_it_in_either_window_then_the_tooltip_ends_with_its_time", function()
	for _, flightMap in ipairs({ false, true }) do
		-- Given
		local world = setup()
		world:openTaxiMap(MAP)
		-- When
		local lines = world:hoverFlight(CROSSROADS, flightMap)
		-- Then
		A.eq(lines, { "Crossroads, The Barrens", "1s 10c", "Flight time: " .. clock(TO_CROSSROADS) })
	end
end)

test("given_a_route_with_stops_and_known_legs_when_pointing_at_it_then_the_time_is_an_estimate", function()
	-- Given: both legs known, the whole route not
	local world = setup({ TinyTweaksDB = { layouts = {}, flightTimes = { Horde = { [25] = { [9001] = 60 }, [9001] = { [9002] = 40 } } } } })
	world:openTaxiMap(MAP)
	-- When
	local lines = world:hoverFlight(FAR)
	-- Then
	A.eq(lines[3], "Flight time: ~" .. clock(TO_CROSSROADS + 100))
end)

test("given_a_place_without_a_known_time_when_pointing_at_it_then_the_tooltip_stays_blizzards", function()
	for _, flightMap in ipairs({ false, true }) do
		-- Given
		local world = setup()
		world:openTaxiMap(MAP)
		-- When, Then
		A.eq(world:hoverFlight(1, flightMap), { "Orgrimmar, Durotar", "You are here" })
		A.eq(world:hoverFlight(UNKNOWN, flightMap), { "New Town, Nowhere", "1s 10c" })
		A.eq(world:hoverFlight(OUT_OF_REACH, flightMap), { "Hidden Town, Nowhere", flightMap and "No path" or nil })
	end
end)

test("given_a_known_route_when_pointing_at_it_then_the_tooltip_makes_room_for_its_time", function()
	-- Given
	local world = setup()
	world:openTaxiMap(MAP)
	world:hoverFlight(UNKNOWN)
	local before = world:calls(world.GameTooltip, "Show")
	-- When
	world:hoverFlight(CROSSROADS)
	-- Then: a tooltip gets its size in Show, so once by Blizzard and once after the line is added
	A.eq(world:calls(world.GameTooltip, "Show"), before + 2)
end)

test("given_a_new_route_when_flown_then_its_tooltip_shows_the_time_from_then_on", function()
	-- Given
	local world = setup()
	fly(world, UNKNOWN, 45)
	-- When
	world:openTaxiMap(MAP)
	-- Then
	A.eq(world:hoverFlight(UNKNOWN)[3], "Flight time: 0:45")
end)

test("given_the_frequent_flier_perk_when_pointing_at_a_route_then_its_time_is_shorter", function()
	-- Given
	local world = setup()
	world.frequentFlier = true
	world:openTaxiMap(MAP)
	-- When
	local lines = world:hoverFlight(CROSSROADS)
	-- Then
	A.eq(lines[3], "Flight time: " .. clock(math.ceil(TO_CROSSROADS / 1.2)))
end)

test("given_the_flight_timer_off_when_pointing_at_a_route_then_the_tooltip_stays_blizzards", function()
	for _, flightMap in ipairs({ false, true }) do
		-- Given
		local world = setup(wow.featuresOff())
		world:openTaxiMap(MAP)
		-- When
		local lines = world:hoverFlight(CROSSROADS, flightMap)
		-- Then
		A.eq(lines, { "Crossroads, The Barrens", "1s 10c" })
	end
end)

-- Edit Mode -----------------------------------------------------------------------------------------

test("given_edit_mode_when_opened_and_closed_then_a_highlighted_sample_shows_only_meanwhile", function()
	-- Given
	local world = setup()
	A.isNil(bar(world))
	-- When
	world:setEditMode(true)
	-- Then
	A.truthy(bar(world))
	A.truthy(world:state(bar(world)).mouse, "takes the mouse")
	A.isNil(options(world), "options before a click")
	selectBar(world)
	A.truthy(options(world), "options after a click")
	world:setEditMode(false)
	A.isNil(bar(world))
	A.isNil(options(world))
	takeOff(world, CROSSROADS)
	A.eq(world:state(bar(world)).mouse, false, "clicks go through it during a flight")
end)

test("given_edit_mode_when_the_bar_is_dragged_and_saved_then_its_place_is_kept_per_layout", function()
	-- Given
	local world = setup()
	world:setEditMode(true)
	local x, y = offset(world)
	-- When
	world:dragFrame(bar(world), 100, -50)
	-- Then
	A.eq({ offset(world) }, { x + 100, y - 50 })
	world:saveEditMode()
	world:switchLayout("Other")
	A.eq({ offset(world) }, { x, y }, "place in another layout")
	world:switchLayout("Main")
	A.eq({ offset(world) }, { x + 100, y - 50 }, "place back in the first one")
	local again = reload(world)
	takeOff(again, CROSSROADS)
	A.eq({ offset(again) }, { x + 100, y - 50 }, "place after a reload")
end)

test("given_the_bar_selected_when_options_change_then_they_apply_at_once_and_saving_the_defaults_stores_nothing", function()
	-- Given
	local world = setup()
	world:setEditMode(true)
	selectBar(world)
	-- When
	world:typeInto(numberBox(world, "Scale"), "150")
	world:typeInto(numberBox(world, "Width"), "300")
	-- Then
	A.truthy(world:findText(world:state(numberBox(world, "Scale")).parent, "%"), "Scale's unit")
	A.eq(bar(world):GetScale(), 1.5)
	A.eq(bar(world):GetWidth(), 300)
	world:saveEditMode()
	A.eq(world:saved().layouts["1:Main"].flightTimer, { scale = 150, width = 300 })
	-- And back at the defaults nothing is stored
	selectBar(world)
	world:typeInto(numberBox(world, "Scale"), "100")
	world:typeInto(numberBox(world, "Width"), "220")
	world:saveEditMode()
	A.eq(world:saved().layouts, {})
end)

test("given_the_bar_selected_when_typing_offsets_then_it_moves_from_its_pin", function()
	-- Given: a scaled bar where it is by default
	local world = setup()
	world:setEditMode(true)
	selectBar(world)
	A.truthy(world:findText(position(world), "Default position"))
	A.eq(offsetBox(world, "X Offset"):GetText(), "0")
	A.eq(offsetBox(world, "Y Offset"):GetText(), "0")
	world:typeInto(numberBox(world, "Scale"), "150")
	local x, y = offset(world)
	-- When
	world:typeInto(offsetBox(world, "X Offset"), "30")
	world:typeInto(offsetBox(world, "Y Offset"), "-220")
	-- Then
	A.eq({ offset(world) }, { x + 30, y - 220 })
	world:saveEditMode()
	local again = reload(world)
	again:setEditMode(true)
	A.eq({ offset(again) }, { x + 30, y - 220 }, "place after a reload")
	-- And back at 0 it is at the pin and nothing is stored
	selectBar(world)
	world:typeInto(numberBox(world, "Scale"), "100")
	world:typeInto(offsetBox(world, "X Offset"), "0")
	world:typeInto(offsetBox(world, "Y Offset"), "0")
	A.eq({ offset(world) }, { x, y })
	world:saveEditMode()
	A.eq(world:saved().layouts, {})
end)

test("given_an_offset_when_the_bar_is_dragged_then_it_is_pinned_there_and_the_offset_resets", function()
	-- Given
	local world = setup()
	world:setEditMode(true)
	selectBar(world)
	world:typeInto(offsetBox(world, "X Offset"), "30")
	local x, y = offset(world)
	-- When
	world:dragFrame(bar(world), 40, -10)
	-- Then
	A.eq({ offset(world) }, { x + 40, y - 10 })
	A.eq(offsetBox(world, "X Offset"):GetText(), "0")
	A.truthy(world:findText(position(world), "Nothing (placed freely)"))
end)

test("given_show_destination_unchecked_when_flying_then_only_the_time_shows", function()
	-- Given
	local world = setup()
	world:setEditMode(true)
	selectBar(world)
	local row = world:state(world:findText(options(world), "Show destination")).parent
	world:click(world:findKind(row, "CheckButton"))
	world:saveEditMode()
	world:setEditMode(false)
	-- When
	takeOff(world, CROSSROADS)
	-- Then
	A.eq(texts(world), { clock(TO_CROSSROADS) })
end)

test("given_the_bar_selected_when_a_blizzard_frame_is_selected_then_its_options_close", function()
	-- Given
	local world = setup()
	local target = world:addSystemFrame(wow.frames.target())
	world:setEditMode(true)
	selectBar(world)
	-- When
	world:selectSystem(target)
	-- Then
	A.isNil(options(world))
	A.truthy(bar(world))
end)

test("given_a_flight_in_combat_when_edit_mode_moves_the_bar_then_nothing_is_blocked", function()
	-- Given
	local world = setup()
	takeOff(world, CROSSROADS)
	world:setCombat(true)
	-- When
	world:setEditMode(true)
	world:dragFrame(bar(world), 10, 10)
	-- Then: wow.finish() fails the test on a blocked action
	A.eq(texts(world)[1], "Crossroads")
end)

test("given_the_options_open_when_their_position_values_change_then_the_options_stay_put", function()
	-- Given: they would slide away under the cursor if they followed the bar
	local world = setup()
	world:setEditMode(true)
	selectBar(world)
	local before = { options(world):GetPoint(1) }
	A.eq(before[2], world.UIParent)
	-- When
	world:typeInto(offsetBox(world, "X Offset"), "200")
	world:typeInto(offsetBox(world, "Y Offset"), "-100")
	-- Then
	A.eq({ options(world):GetPoint(1) }, before)
end)

test("given_the_options_open_when_the_layout_changes_then_they_close_and_reopen_with_the_new_values", function()
	-- Given
	local world = setup()
	world:setEditMode(true)
	selectBar(world)
	world:typeInto(numberBox(world, "Scale"), "150")
	-- When
	world:switchLayout("Other")
	-- Then
	A.isNil(options(world))
	selectBar(world)
	A.eq(numberBox(world, "Scale"):GetText(), "100")
end)

test("given_edit_mode_open_when_frames_overlap_then_the_bar_is_above_blizzards_selections", function()
	-- Given
	local world = setup()
	-- When
	world:setEditMode(true)
	-- Then
	A.eq(bar(world):GetFrameStrata(), "HIGH")
	world:setEditMode(false)
	takeOff(world, CROSSROADS)
	A.eq(bar(world):GetFrameStrata(), "MEDIUM", "during a flight")
end)

test("given_a_client_without_the_perk_functions_when_flying_then_the_normal_time_shows", function()
	-- Given
	local world = setup()
	world.G.C_Traits.GetConfigIDByTreeID = nil
	-- When
	takeOff(world, CROSSROADS)
	-- Then
	A.eq(texts(world)[2], clock(TO_CROSSROADS))
end)

test("given_nothing_moved_when_edit_mode_opens_then_its_window_covers_neither_the_bar_nor_the_options", function()
	-- Given: Blizzard's window is 510 wide, centered, from 100 below the top of the screen down, and drawn
	-- above the bar (EditModeManager.xml)
	for _, height in ipairs({ 768, 1024, 1080 }) do
		local world = setup()
		world:state(world.UIParent).height = height
		-- When
		world:setEditMode(true)
		selectBar(world)
		-- Then
		local border = 8
		A.truthy(bar(world):GetBottom() - border >= height - 100, "bar above the window at " .. height)
		A.truthy(bar(world):GetTop() + border <= height, "bar on the screen at " .. height)
		A.truthy(options(world):GetLeft() >= 960 + 255, "options beside the window at " .. height)
	end
end)

test("given_the_bar_on_the_right_when_selected_then_its_options_open_on_the_left", function()
	-- Given
	local world = setup()
	world:setEditMode(true)
	world:dragFrame(bar(world), 600, -300)
	-- When
	selectBar(world)
	-- Then
	A.truthy(options(world):GetRight() <= 960 - 255)
end)

-- The check box in the TinyTweaks section of Edit Mode's window and the section's frame, while visible.
local function editModeCheckbox(world)
	for _, frame in ipairs(world.created) do
		if world:state(frame).parent == world.UIParent and frame:IsVisible() then
			local box = world:findCheckbox(frame, "Flight Timer")
			if box then
				return box, frame
			end
		end
	end
end

test("given_edit_mode_when_open_then_a_tinytweaks_section_shares_one_border_with_blizzards_window", function()
	-- Given
	local world = setup()
	-- When
	world:setEditMode(true)
	-- Then: one frame from the window's top left to below its bottom right, behind the window
	local _, section = editModeCheckbox(world)
	A.truthy(world:findText(section, "TinyTweaks"))
	A.eq({ section:GetPoint(1) }, { "TOPLEFT", world.manager, "TOPLEFT", 0, 0 })
	local point, relativeTo, relativePoint, x, y = section:GetPoint(2)
	A.eq({ point, relativeTo, relativePoint, x }, { "BOTTOMRIGHT", world.manager, "BOTTOMRIGHT", 0 })
	A.truthy(y < 0)
	A.eq(section:GetFrameStrata(), "DIALOG")
	A.truthy(section:GetFrameLevel() <= world.manager:GetFrameLevel())
	A.eq(world.manager.Border:GetAlpha(), 0, "Blizzard's border while the shared one shows")
	world:setEditMode(false)
	A.isNil((editModeCheckbox(world)))
end)

test("given_an_open_map_when_the_flight_timer_is_turned_off_then_the_tooltip_stays_blizzards", function()
	-- Given
	local world = setup()
	world:openTaxiMap(MAP)
	world:setEditMode(true)
	-- When
	world:click((editModeCheckbox(world)))
	-- Then
	A.eq(world:hoverFlight(CROSSROADS), { "Crossroads, The Barrens", "1s 10c" })
end)

test("given_a_new_install_when_edit_mode_opens_then_the_timer_is_on", function()
	-- Given
	local world = setup()
	-- When
	world:setEditMode(true)
	-- Then
	A.truthy(editModeCheckbox(world):GetChecked())
	A.truthy(bar(world))
	A.isNil(world:saved().flightTimer)
end)

test("given_the_timer_unchecked_in_edit_mode_when_flying_then_no_bar_shows_until_checked_again", function()
	-- Given
	local world = setup()
	world:setEditMode(true)
	selectBar(world)
	-- When
	world:click((editModeCheckbox(world)))
	-- Then
	A.isNil(bar(world))
	A.isNil(options(world))
	A.eq(world:saved().flightTimer, { show = false })
	world:setEditMode(false)
	fly(world, UNKNOWN, 20)
	A.isNil(world:saved().flightTimes, "learned while off")
	-- And after a reload it is still off, and can be turned on again
	local again = reload(world)
	takeOff(again, CROSSROADS)
	A.isNil(bar(again))
	land(again)
	again:setEditMode(true)
	local box = editModeCheckbox(again)
	A.eq(box:GetChecked(), false)
	again:click(box)
	A.truthy(bar(again))
	A.isNil(again:saved().flightTimer)
	again:setEditMode(false)
	takeOff(again, CROSSROADS)
	A.truthy(bar(again), "bar during a flight")
end)

test("given_a_flight_when_the_timer_is_unchecked_in_edit_mode_then_its_bar_goes_away", function()
	-- Given
	local world = setup()
	takeOff(world, CROSSROADS)
	world:setEditMode(true)
	-- When
	world:click((editModeCheckbox(world)))
	world:setEditMode(false)
	wait(world, 2)
	-- Then
	A.isNil(bar(world))
end)

test("given_the_settings_window_when_opened_then_the_flight_timer_has_no_second_switch_there", function()
	-- Given
	local world = setup()
	-- When / Then
	A.isNil(world:settingCheckbox("Map & Quests", "Show flight timer"))
end)

test("given_a_blizzard_frame_selected_when_the_bar_is_clicked_then_only_the_bars_options_are_open", function()
	-- Given
	local world = setup()
	local target = world:addSystemFrame(wow.frames.target())
	world:setEditMode(true)
	world:selectSystem(target)
	-- When
	selectBar(world)
	-- Then
	A.eq(world.dialog:IsShown(), false)
	A.truthy(options(world))
	A.truthy(position(world))
end)

test("given_combat_and_a_blizzard_frame_selected_when_the_bar_is_clicked_then_its_options_stay_closed", function()
	-- Given
	local world = setup()
	local target = world:addSystemFrame(wow.frames.target())
	world:setEditMode(true)
	world:selectSystem(target)
	world:setCombat(true)
	-- When
	selectBar(world)
	-- Then
	A.truthy(world.dialog:IsShown())
	A.isNil(options(world))
end)

test("given_a_moved_bar_when_its_position_is_reset_then_it_is_back_at_the_default", function()
	-- Given
	local world = setup()
	world:setEditMode(true)
	local x, y = offset(world)
	selectBar(world)
	local reset = world:findButton(options(world), "Reset To Default Position")
	A.eq(reset:IsEnabled(), false, "nothing to reset")
	world:typeInto(numberBox(world, "Width"), "300")
	world:dragFrame(bar(world), 150, -200)
	world:typeInto(offsetBox(world, "X Offset"), "30")
	A.eq(reset:IsEnabled(), true)
	-- When
	world:click(reset)
	-- Then
	A.eq({ offset(world) }, { x, y })
	A.eq(offsetBox(world, "X Offset"):GetText(), "0")
	A.truthy(world:findText(position(world), "Default position"))
	A.eq(reset:IsEnabled(), false)
	world:saveEditMode()
	A.eq(world:saved().layouts["1:Main"].flightTimer, { width = 300 }, "its other options stay")
end)

-- Opens Edit Mode, selects the bar and drops it with its center at x, y from the screen's.
local function dropAt(world, x, y)
	world:setEditMode(true)
	selectBar(world)
	local fromX, fromY = offset(world)
	local scale = bar(world):GetScale()
	world:dragFrame(bar(world), (x - fromX) / scale, (y - fromY) / scale)
	return offset(world)
end

test("given_the_grid_when_the_bar_is_dropped_near_its_lines_then_it_snaps_to_the_closest", function()
	-- Given
	local world = setup()
	world:setEditModeGrid(100)
	-- When / Then: its center to both
	A.eq({ dropAt(world, 203, -98) }, { 200, -100 })
	A.truthy(world:findText(position(world), "Grid lines"))
	-- Its left side, 110 from its center, to the line at 300; its height matches no line
	A.eq({ dropAt(world, 413, -140) }, { 410, -140 })
	A.truthy(world:findText(position(world), "Grid line"))
	-- And what it is pinned to is kept
	world:saveEditMode()
	local again = reload(world)
	again:setEditMode(true)
	selectBar(again)
	A.eq({ offset(again) }, { 410, -140 })
	A.truthy(again:findText(position(again), "Grid line"))
end)

-- Holds the bar with its center at x, y from the screen's, for a few frames.
local function holdAt(world, x, y)
	local fromX, fromY = offset(world)
	local scale = bar(world):GetScale()
	world:holdFrame(bar(world), (x - fromX) / scale, (y - fromY) / scale)
	world:renderFrames(3)
end

test("given_the_grid_when_the_bar_is_dragged_then_lines_show_what_it_would_snap_to_until_it_is_dropped", function()
	-- Given
	local world = setup()
	world:setEditModeGrid(100)
	world:setEditMode(true)
	selectBar(world)
	A.eq(H.guides(world), {}, "before the drag")
	-- When / Then: its center to a line each way
	holdAt(world, 203, -98)
	A.eq(H.guides(world), { x = 200, y = -100 })
	-- Its left side to the line at 300, and nothing for its height
	holdAt(world, 413, -140)
	A.eq(H.guides(world), { x = 300 })
	holdAt(world, 455, -140)
	A.eq(H.guides(world), {}, "near nothing")
	-- The left edge of the screen, 960 from its center, with the bar's side
	holdAt(world, -845, -140)
	A.eq(H.guides(world), { x = -960 })
	-- And what the lines show is where it goes
	holdAt(world, 203, -98)
	world:dropFrame(bar(world))
	A.eq({ offset(world) }, { 200, -100 })
	world:renderFrames(1)
	A.eq(H.guides(world), {}, "dropped")
end)

test("given_snap_off_when_the_bar_is_dragged_then_no_line_shows", function()
	-- Given
	local world = setup()
	world:setEditModeGrid(100, false)
	world:setEditMode(true)
	selectBar(world)
	-- When
	holdAt(world, 203, -98)
	-- Then
	A.eq(H.guides(world), {})
end)

test("given_the_bar_held_when_edit_mode_closes_then_its_lines_go", function()
	for _, flying in ipairs({ false, true }) do -- in flight the bar stays on screen
		-- Given
		local world = setup()
		if flying then
			takeOff(world, CROSSROADS)
		end
		world:setEditModeGrid(100)
		world:setEditMode(true)
		selectBar(world)
		holdAt(world, 203, -98)
		-- When
		world:setEditMode(false)
		world:renderFrames(1)
		-- Then
		A.eq(H.guides(world), {}, flying and "in flight" or "not in flight")
	end
end)

test("given_a_scaled_bar_when_dropped_near_a_grid_line_then_its_side_on_screen_snaps", function()
	-- Given: 330 wide and 16.5 tall at 150%
	local world = setup()
	world:setEditModeGrid(100)
	world:setEditMode(true)
	selectBar(world)
	world:typeInto(numberBox(world, "Scale"), "150")
	-- When / Then: left side to the line at 100, top to the one at -100
	A.eq({ dropAt(world, 268, -112) }, { 265, -108 })
end)

test("given_no_grid_when_the_bar_is_dropped_near_the_screens_center_or_edge_then_it_snaps_there", function()
	-- Given
	local world = setup()
	-- When / Then
	A.eq({ dropAt(world, 4, -2) }, { 0, 0 })
	A.truthy(world:findText(position(world), "Screen center"))
	A.eq({ dropAt(world, 205, 300) }, { 205, 300 }, "no grid line there")
	A.truthy(world:findText(position(world), "Nothing (placed freely)"))
	A.eq({ dropAt(world, -845, 300) }, { -850, 300 })
	A.truthy(world:findText(position(world), "Screen left edge"))
end)

test("given_snap_unchecked_when_the_bar_is_dropped_near_a_line_then_it_stays_there", function()
	-- Given
	local world = setup()
	world:setEditModeGrid(100, false)
	-- When / Then
	A.eq({ dropAt(world, 205, -97) }, { 205, -97 })
end)
