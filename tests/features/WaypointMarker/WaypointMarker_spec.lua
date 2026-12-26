-- WaypointMarker: Blizzard's in-world marker for what the player super-tracks (a map pin, a quest),
-- which the Forever client leaves at alpha 0, shown from a setting on the Map & Quests tab.

local wow = require("emulator.wow")
local A = require("support.assert")

local LABEL = "Show waypoint marker"
local FAR = 400 -- yards, beyond the default hide range
local UNDERCITY, TIRISFAL, TANARIS, ZUL_FARRAK = 1458, 1420, 1446, 219 -- the player starts in Undercity

local function setup(opts)
	opts = opts or {}
	local world = wow.new({ saved = opts.saved or wow.featuresOff() })
	world:loadAddon()
	world.nav.distance = FAR
	return world
end

local function reload(world)
	return setup({ saved = { TinyTweaksDB = wow.deepcopy(world:saved()) } })
end

local function setting(world, label)
	return world:settingRow("Map & Quests", label)
end

local function checkbox(world)
	return world:findKind(setting(world, LABEL), "CheckButton")
end

local function setShown(world, on)
	local box = checkbox(world)
	if box:GetChecked() ~= on then
		world:click(box)
	end
	world:closeTinyTweaks()
end

-- Tracks something and renders past Blizzard's 0.2 s of transparency after a tracking change.
local function track(world, kind, map)
	world:superTrack(kind or "UserWaypoint", map)
	world:renderFrames(20)
end

-- The hide range's slider and the box showing its value.
local function hideRange(world)
	local row = setting(world, "Hide within")
	return world:findSlider(row), world:findKind(row, "EditBox")
end

local function setHideRange(world, yards)
	world:dragSlider(hideRange(world), yards)
	world:closeTinyTweaks()
end

local function alpha(world)
	return world.superTrackedFrame:GetAlpha()
end

local function visible(world)
	return world.superTrackedFrame:IsShown() and alpha(world) > 0.99
end

test("given_the_marker_off_when_a_pin_is_tracked_then_it_stays_hidden_as_blizzard_leaves_it", function()
	-- Given
	local world = setup()
	-- When
	track(world)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_a_new_install_when_a_pin_is_tracked_then_the_marker_shows_and_nothing_is_stored", function()
	-- Given
	local world = setup({ saved = {} })
	-- When
	track(world)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
	A.isNil(world:saved().waypointMarker, "saved setting")
end)

test("given_the_checkbox_on_when_a_pin_is_tracked_then_the_marker_shows", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	track(world)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_the_checkbox_on_when_a_quest_is_tracked_then_the_marker_shows", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	track(world, "Quest")
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_the_checkbox_on_and_a_pin_tracked_when_frames_keep_rendering_then_the_marker_stays_shown", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	-- When
	world:renderFrames(300)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_the_checkbox_on_when_tracking_changes_then_the_marker_keeps_blizzards_brief_hide", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	-- When
	world:superTrack("Quest")
	world:renderFrames(6) -- 0.1 s, inside Blizzard's 0.2 s
	local during = alpha(world)
	world:renderFrames(14)
	-- Then
	A.eq(during, 0, "alpha within Blizzard's transparency window")
	A.truthy(visible(world), "marker shown after it")
end)

test("given_the_checkbox_on_when_tracking_stops_then_the_marker_hides", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	-- When
	world:superTrack(nil)
	world:renderFrames(20)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_checkbox_on_when_the_target_has_no_screen_position_then_the_marker_hides", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	-- When
	world.nav.valid = false
	world:renderFrames(1)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_checkbox_on_when_the_client_reports_a_real_navigation_state_then_blizzards_alpha_stands", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	-- When
	world.nav.state = world.Enum.NavigationState.Disabled
	world:renderFrames(120)
	-- Then
	A.eq(alpha(world), 0, "marker faded out as Blizzard has it")
end)

test("given_the_marker_shown_when_the_checkbox_is_turned_off_then_it_fades_out_as_blizzard_has_it", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	-- When
	setShown(world, false)
	world:renderFrames(1)
	local fading = alpha(world)
	world:renderFrames(120)
	-- Then
	A.truthy(fading > 0 and fading < 1, "marker fading, alpha " .. fading)
	A.eq(alpha(world), 0, "marker faded out fully")
	A.eq(world:saved().waypointMarker, { show = false }, "saved setting")
end)

test("given_the_checkbox_on_when_the_game_reloads_then_the_marker_shows_without_touching_it", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	local after = reload(world)
	track(after)
	-- Then
	A.truthy(visible(after), "marker shown at full alpha")
	A.truthy(checkbox(after):GetChecked(), "checkbox checked")
	after:closeTinyTweaks()
end)

test("given_the_checkbox_on_when_in_combat_then_the_marker_still_shows", function()
	-- Given
	local world = setup()
	setShown(world, true)
	world:setCombat(true)
	-- When
	track(world)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_the_settings_window_when_hovering_the_checkbox_then_it_says_how_to_track_a_pin", function()
	-- Given
	local world = setup()
	local box = checkbox(world)
	-- When
	local tooltip = world:hover(box)
	-- Then
	A.eq(box:GetChecked(), false, "checkbox state")
	A.eq(tooltip[1], LABEL)
	A.truthy(tooltip[2] and tooltip[2]:find("Ctrl-click", 1, true), "says how to place a pin")
	world:closeTinyTweaks()
end)

test("given_a_client_without_the_navigation_marker_when_the_window_opens_then_there_is_no_marker_setting", function()
	-- Given
	local world = wow.new()
	world.loaded.Blizzard_QuestNavigation = true -- reported loaded, but its frame isn't there
	-- When
	world:loadAddon()
	-- Then
	A.eq(world:findText(world:openTinyTweaks("Map & Quests"), LABEL), nil, "setting")
	world:closeTinyTweaks()
end)

test("given_the_marker_shown_when_the_player_comes_within_20_yards_then_it_fades_out_as_blizzard_has_it", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world, "Quest")
	-- When
	world.nav.distance = 19
	world:renderFrames(1)
	local fading = alpha(world)
	world:renderFrames(120)
	-- Then
	A.truthy(fading > 0 and fading < 1, "marker fading, alpha " .. fading)
	A.eq(alpha(world), 0, "marker faded out fully")
end)

test("given_the_marker_shown_at_240_fps_when_the_player_comes_within_20_yards_then_it_fades_out_fully", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world, "Quest")
	-- When
	world.nav.distance = 19
	world:renderFrames(480, 1 / 240)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_player_near_the_target_when_moving_beyond_the_hide_range_then_the_marker_shows_again", function()
	-- Given
	local world = setup()
	setShown(world, true)
	world.nav.distance = 19
	track(world, "Quest")
	-- When
	world.nav.distance = 20
	world:renderFrames(1)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_the_settings_window_when_opened_then_the_hide_range_shows_20_yards_and_waits_for_the_marker", function()
	-- Given
	local world = setup()
	-- When
	local slider, box = hideRange(world)
	-- Then
	A.eq(slider:GetValue(), 20, "slider value")
	A.eq(box:GetText(), "20", "typed value")
	A.truthy(world:findText(setting(world, "Hide within"), "yd"), "unit")
	A.falsy(slider:IsEnabled(), "disabled while the marker is off")
	world:closeTinyTweaks()
end)

test("given_a_hide_range_of_50_yards_when_60_yards_away_then_the_marker_shows_and_the_range_is_saved", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	setHideRange(world, 50)
	world.nav.distance = 60
	track(world, "Quest")
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
	A.eq(world:saved().waypointMarker, { hideWithin = 50 })
end)

test("given_a_hide_range_of_0_when_at_the_target_then_the_marker_never_hides", function()
	-- Given
	local world = setup()
	setShown(world, true)
	setHideRange(world, 0)
	-- When
	world.nav.distance = 0.2
	track(world, "Quest")
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
	local _, box = hideRange(world)
	A.eq(box:GetText(), "0", "typed value")
	world:closeTinyTweaks()
end)

test("given_a_hide_range_set_when_the_game_reloads_then_it_is_kept", function()
	-- Given
	local world = setup()
	setShown(world, true)
	setHideRange(world, 300)
	-- When
	local after = reload(world)
	local slider = hideRange(after)
	-- Then
	A.eq(slider:GetValue(), 300, "slider value")
	after:closeTinyTweaks()
end)

test("given_the_hide_range_back_at_20_when_saved_then_nothing_is_stored", function()
	-- Given
	local world = setup()
	setShown(world, true)
	setHideRange(world, 60)
	-- When
	setHideRange(world, 20)
	-- Then
	A.isNil(world:saved().waypointMarker)
end)

test("given_a_typed_hide_range_when_entered_then_it_snaps_to_10_yards_and_moves_the_slider", function()
	-- Given
	local world = setup()
	setShown(world, true)
	local slider, box = hideRange(world)
	-- When
	world:typeInto(box, "84")
	-- Then
	A.eq(box:GetText(), "80")
	A.eq(slider:GetValue(), 80)
	A.eq(world:saved().waypointMarker, { hideWithin = 80 })
end)

test("given_the_checkbox_on_when_the_tracked_quest_is_on_another_continent_then_the_marker_stays_hidden", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	track(world, "Quest", TANARIS)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_checkbox_on_when_the_tracked_pin_is_on_another_continent_then_the_marker_stays_hidden", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	track(world, "UserWaypoint", TANARIS)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_checkbox_on_when_the_target_is_in_another_zone_of_the_continent_then_the_marker_shows", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	track(world, "Quest", TIRISFAL)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_a_quest_tracked_on_another_continent_when_the_player_arrives_there_then_the_marker_shows", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world, "Quest", TANARIS)
	-- When
	world:travel(TANARIS)
	world:renderFrames(1)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_the_marker_shown_when_the_player_leaves_the_continent_then_it_fades_out", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world, "Quest", UNDERCITY)
	-- When
	world:travel(TANARIS)
	world:renderFrames(120)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_a_quest_on_another_continent_tracked_when_the_checkbox_is_turned_on_then_the_marker_stays_hidden", function()
	-- Given
	local world = setup()
	track(world, "Quest", TANARIS)
	-- When
	setShown(world, true)
	world:renderFrames(20)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_checkbox_on_when_the_tracked_quest_is_on_a_dungeon_map_then_the_marker_shows", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	track(world, "Quest", ZUL_FARRAK)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_the_checkbox_on_when_the_targets_map_is_unknown_then_the_marker_shows", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	track(world, "Quest", 0)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_the_marker_shown_for_a_quest_when_the_player_enters_its_area_then_it_fades_out", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world, "Quest")
	-- When
	world:setInQuestArea(true)
	world:renderFrames(120)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_player_in_the_quests_area_when_they_leave_it_then_the_marker_shows_again", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world, "Quest")
	world:setInQuestArea(true)
	world:renderFrames(120)
	-- When
	world:setInQuestArea(false)
	world:renderFrames(1)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_the_player_in_the_quests_area_when_the_quest_is_tracked_then_the_marker_stays_hidden", function()
	-- Given
	local world = setup()
	setShown(world, true)
	world:setInQuestArea(true)
	-- When
	track(world, "Quest")
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_marker_shown_for_a_quest_when_the_player_enters_another_quests_area_then_it_stays", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world, "Quest")
	-- When
	world:setInQuestArea(true, 202)
	world:renderFrames(20)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_a_hide_range_of_0_when_in_the_quests_area_then_the_marker_never_hides", function()
	-- Given
	local world = setup()
	setShown(world, true)
	setHideRange(world, 0)
	track(world, "Quest")
	-- When
	world:setInQuestArea(true)
	world:renderFrames(20)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_a_quest_on_another_continent_tracked_when_the_ui_loads_at_240_fps_then_the_marker_fades_out_fully", function()
	-- Given
	local before = setup()
	setShown(before, true)
	local world = reload(before)
	-- When
	world:enterWorldTracking(TANARIS)
	world:renderFrames(1200, 1 / 240)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_player_in_the_tracked_quests_area_when_the_ui_loads_at_240_fps_then_the_marker_fades_out_fully", function()
	-- Given
	local before = setup()
	setShown(before, true)
	local world = reload(before)
	world:setInQuestArea(true)
	-- When
	world:enterWorldTracking(UNDERCITY)
	world:renderFrames(1200, 1 / 240)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_player_in_the_quests_area_when_its_destination_moves_to_another_continent_then_the_marker_stays_hidden", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world, "Quest", UNDERCITY)
	world:setInQuestArea(true)
	-- When
	world:moveQuestTarget(TANARIS)
	world:renderFrames(120)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_the_player_outside_the_quests_area_when_its_destination_moves_to_another_continent_then_the_marker_stays_hidden", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world, "Quest", UNDERCITY)
	-- When
	world:moveQuestTarget(TANARIS)
	world:renderFrames(120)
	-- Then
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_a_pin_tracked_when_the_player_is_just_outside_the_hide_range_then_the_marker_stays_shown", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	-- When
	world.nav.distance = 20
	world:renderFrames(60)
	-- Then
	A.truthy(visible(world), "marker shown at full alpha")
	A.truthy(world.pin, "pin")
end)

test("given_a_pin_tracked_when_the_player_comes_within_20_yards_then_it_is_removed_and_the_marker_hides", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	-- When
	world.nav.distance = 19
	world:renderFrames(20)
	-- Then
	A.isNil(world.pin, "pin")
	A.isNil(world.tracked, "tracking")
	A.eq(alpha(world), 0, "marker alpha")
end)

test("given_a_pin_reached_when_it_is_replaced_before_it_is_removed_then_the_new_one_stays", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	world.nav.distance = 19
	world:renderFrames(1)
	-- When
	world.G.C_Map.SetUserWaypoint({ uiMapID = TIRISFAL, position = { x = 0.2, y = 0.3 } })
	world.nav.distance = FAR
	world:renderFrames(20)
	-- Then
	A.eq(world.pin and world.pin.uiMapID, TIRISFAL, "map of the pin")
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_a_pin_not_tracked_when_the_player_reaches_a_tracked_quest_then_the_pin_stays", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	track(world, "Quest")
	-- When
	world.nav.distance = 5
	world:renderFrames(20)
	-- Then
	A.truthy(world.pin, "pin")
end)

test("given_a_pin_on_another_continent_when_the_client_reports_it_near_then_it_stays", function()
	-- Given
	local world = setup()
	setShown(world, true)
	-- When
	world.nav.distance = 5
	track(world, "UserWaypoint", TANARIS)
	-- Then
	A.truthy(world.pin, "pin")
end)

test("given_the_marker_off_when_the_player_reaches_a_tracked_pin_then_it_stays", function()
	-- Given
	local world = setup()
	-- When
	world.nav.distance = 5
	track(world)
	-- Then
	A.truthy(world.pin, "pin")
end)

test("given_a_tracked_pin_when_reached_with_the_world_map_open_then_it_is_removed_once_the_map_closes", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	world:blizzard(world.worldMap.Show, world.worldMap)
	-- When
	world.nav.distance = 5
	world:renderFrames(20)
	A.truthy(world.pin, "pin while the map is open")
	world:blizzard(world.worldMap.Hide, world.worldMap)
	world:renderFrames(20)
	-- Then
	A.isNil(world.pin, "pin")
end)

test("given_a_tracked_pin_when_flying_over_it_then_it_stays", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	rawset(world.G, "UnitOnTaxi", function(unit)
		return unit == "player"
	end)
	-- When
	world.nav.distance = 5
	world:renderFrames(20)
	-- Then
	A.truthy(world.pin, "pin")
end)

test("given_a_pin_set_within_20_yards_when_the_player_leaves_and_returns_then_it_is_removed_only_then", function()
	-- Given
	local world = setup()
	setShown(world, true)
	world.nav.distance = 5
	track(world)
	A.truthy(visible(world), "marker shown at full alpha")
	A.truthy(world.pin, "pin where the player stands")
	-- When
	world.nav.distance = 30
	world:renderFrames(20)
	world.nav.distance = 5
	world:renderFrames(20)
	-- Then
	A.isNil(world.pin, "pin")
end)

test("given_a_hide_range_of_50_yards_when_the_player_comes_within_it_then_the_tracked_pin_is_removed", function()
	-- Given
	local world = setup()
	setShown(world, true)
	setHideRange(world, 50)
	track(world)
	-- When
	world.nav.distance = 49
	world:renderFrames(20)
	-- Then
	A.isNil(world.pin, "pin")
end)

test("given_a_hide_range_of_0_when_the_player_reaches_a_tracked_pin_then_it_stays", function()
	-- Given
	local world = setup()
	setShown(world, true)
	setHideRange(world, 0)
	track(world)
	-- When
	world.nav.distance = 0
	world:renderFrames(20)
	-- Then
	A.truthy(world.pin, "pin")
	A.truthy(visible(world), "marker shown at full alpha")
end)

test("given_a_tracked_pin_when_the_hide_range_is_raised_past_it_then_it_stays_until_the_player_returns", function()
	-- Given
	local world = setup()
	setShown(world, true)
	track(world)
	world.nav.distance = 100
	world:renderFrames(20)
	-- When
	setHideRange(world, 200)
	world:renderFrames(20)
	A.truthy(world.pin, "pin right after the change")
	world.nav.distance = 210
	world:renderFrames(20)
	world.nav.distance = 190
	world:renderFrames(20)
	-- Then
	A.isNil(world.pin, "pin")
end)
