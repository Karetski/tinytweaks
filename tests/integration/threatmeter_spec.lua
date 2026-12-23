-- ThreatMeter: the player's threat on their target, above the Target frame, in combat.

local wow = require("support.wow")
local A = require("support.assert")

local THREAT_EVENTS = { "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE" }

local function setup(opts)
	opts = opts or {}
	local world = wow.new({ saved = opts.saved })
	if opts.recorder then
		world:installAddon("!TinyTweaksDev", opts.recorder)
	end
	world:loadAddon()
	return world
end

local function reload(world)
	return setup({ saved = { TinyTweaksDB = wow.deepcopy(world:saved()) } })
end

local function checkbox(world)
	return world:findCheckbox(world:openSettings("TinyTweaks"), "Show threat meter")
end

local function turnOn(world)
	world:click(checkbox(world))
	world:closeSettings()
end

-- The meter: the addon's status bar anchored to the Target frame.
local function meter(world)
	return world:findAnchoredTo(world.UIParent, world.G.TargetFrame, "StatusBar")
end

local function meterText(world)
	return world:findKind(meter(world), "FontString"):GetText()
end

local function section(world)
	return checkbox(world):GetParent()
end

local function place(world)
	local point, relativeTo, relativePoint, x, y = meter(world):GetPoint(1)
	A.eq(relativeTo, world.G.TargetFrame)
	return { point, relativePoint, x, y }
end

local function shown(world)
	local bar = meter(world)
	return bar ~= nil and bar:IsVisible()
end

local function listening(world)
	for _, frame in ipairs(world.created) do
		for _, event in ipairs(THREAT_EVENTS) do
			if frame.IsEventRegistered and frame:IsEventRegistered(event) then
				return true
			end
		end
	end
	return false
end

-- In combat with a hostile target, at this threat: { isTanking, status, scaled, raw, rawThreat }.
local function fighting(world, threat, secret)
	world:setTarget({ hostile = true, secret = secret })
	world:setCombat(true)
	world:setThreat(threat)
end

-- Off by default ------------------------------------------------------------------------------

test("given_a_new_install_when_fighting_then_no_meter_shows_and_no_threat_event_is_watched", function()
	-- Given
	local world = setup()
	-- When
	fighting(world, { false, 1, 87, 70, 7000 })
	-- Then
	A.falsy(shown(world))
	A.falsy(listening(world))
	A.eq(world.threatQueries, nil)
	A.falsy(checkbox(world):GetChecked())
end)

-- Showing threat -------------------------------------------------------------------------------

test("given_the_meter_on_when_fighting_a_hostile_target_then_it_shows_the_players_threat_above_the_target_frame", function()
	-- Given
	local world = setup()
	turnOn(world)
	-- When
	fighting(world, { false, 2, 87.4, 70, 7000 })
	-- Then
	A.truthy(shown(world))
	A.eq(meterText(world), "87%")
	A.eq(meter(world):GetValue(), 87.4)
	A.eq(place(world), { "BOTTOM", "TOP", 0, 2 })
	A.eq({ meter(world):GetMinMaxValues() }, { 0, 100 })
	A.eq({ meter(world):GetStatusBarColor() }, { 1, 0.6, 0, 1 })
end)

test("given_the_meter_showing_when_the_players_threat_changes_then_it_follows", function()
	-- Given
	local world = setup()
	turnOn(world)
	fighting(world, { false, 0, 40, 30, 3000 })
	-- When
	world:setThreat({ true, 3, 100, 120, 12000 })
	-- Then
	A.eq(meterText(world), "100%")
	A.eq(meter(world):GetValue(), 100)
	A.eq({ meter(world):GetStatusBarColor() }, { 1, 0, 0, 1 })
end)

test("given_the_meter_on_and_a_fight_under_way_when_the_target_changes_then_it_shows_threat_on_the_new_target", function()
	-- Given
	local world = setup()
	turnOn(world)
	fighting(world, { false, 1, 60, 50, 5000 })
	-- When
	world:setTarget({ hostile = true, threat = { false, 0, 15, 12, 1200 } })
	-- Then
	A.eq(meterText(world), "15%")
end)

test("given_the_meter_turned_on_during_a_fight_when_checked_then_it_shows_at_once", function()
	-- Given
	local world = setup()
	fighting(world, { false, 1, 55, 45, 4500 })
	-- When
	world:click(checkbox(world))
	-- Then
	A.truthy(shown(world))
	A.eq(meterText(world), "55%")
end)

test("given_a_reload_in_combat_when_the_meter_is_on_then_it_shows_without_waiting_for_an_event", function()
	-- Given
	local world = setup()
	turnOn(world)
	local saved = wow.deepcopy(world:saved())
	-- When: the UI reloads mid-fight; no combat or threat event fires after the load
	local after = wow.new({ saved = { TinyTweaksDB = saved } })
	after.combat = true
	after.target = { hostile = true, threat = { false, 1, 72, 60, 6000 } }
	after:loadAddon()
	-- Then
	A.truthy(shown(after))
	A.eq(meterText(after), "72%")
end)

-- Hidden -------------------------------------------------------------------------------------

test("given_the_meter_showing_when_combat_ends_then_it_hides", function()
	-- Given
	local world = setup()
	turnOn(world)
	fighting(world, { false, 1, 87, 70, 7000 })
	-- When
	world:setCombat(false)
	-- Then
	A.falsy(shown(world))
end)

test("given_the_meter_on_when_out_of_combat_with_a_hostile_target_then_it_stays_hidden", function()
	-- Given
	local world = setup()
	turnOn(world)
	-- When
	world:setTarget({ hostile = true, threat = { false, 1, 87, 70, 7000 } })
	-- Then
	A.falsy(shown(world))
end)

test("given_the_meter_showing_when_the_target_is_cleared_or_friendly_then_it_hides", function()
	-- Given
	local world = setup()
	turnOn(world)
	fighting(world, { false, 1, 87, 70, 7000 })
	-- When / Then
	world:setTarget(nil)
	A.falsy(shown(world))
	world:setTarget({ hostile = false })
	A.falsy(shown(world))
end)

test("given_the_meter_on_when_the_player_isnt_on_the_targets_threat_list_then_it_hides", function()
	-- Given
	local world = setup()
	turnOn(world)
	fighting(world, { false, 1, 87, 70, 7000 })
	-- When
	world:setThreat(nil)
	-- Then
	A.falsy(shown(world))
end)

test("given_the_meter_showing_when_unchecked_then_it_hides_and_stops_watching_threat", function()
	-- Given
	local world = setup()
	turnOn(world)
	fighting(world, { false, 1, 87, 70, 7000 })
	-- When
	world:click(checkbox(world))
	world:setThreat({ false, 2, 95, 80, 8000 })
	-- Then
	A.falsy(shown(world))
	A.falsy(listening(world))
	A.isNil(world:saved().threatMeter)
end)

-- Secret values ------------------------------------------------------------------------------

test("given_secret_threat_values_when_fighting_then_the_meter_shows_them_in_a_color_no_threat_status_has_without_errors", function()
	-- Given
	local world = setup()
	turnOn(world)
	-- When: a boss, whose values the client hides from addon code
	fighting(world, { true, 3, 100, 130, 13000 }, true)
	-- Then: shown through the widgets that take secrets; no arithmetic or status color on them
	A.truthy(shown(world))
	A.eq(meterText(world), "100%")
	A.eq(wow.reveal(meter(world):GetValue()), 100)
	local color = { meter(world):GetStatusBarColor() }
	for status = 0, 3 do
		local r, g, b = world.G.GetThreatStatusColor(status)
		A.truthy(color[1] ~= r or color[2] ~= g or color[3] ~= b, "differs from status " .. status)
	end
end)

-- Text, events ---------------------------------------------------------------------------------

test("given_the_meter_showing_when_threat_is_just_under_100_then_it_reads_99_not_100", function()
	-- Given
	local world = setup()
	turnOn(world)
	-- When
	fighting(world, { false, 1, 99.6, 90, 9000 })
	-- Then: 100% means the target attacks you
	A.eq(meterText(world), "99%")
end)

test("given_the_meter_showing_when_another_units_threat_list_changes_then_it_doesnt_update", function()
	-- Given
	local world = setup()
	turnOn(world)
	fighting(world, { false, 1, 40, 30, 3000 })
	local queries = world.threatQueries
	-- When: a nameplate mob's list and a party member's situation change
	world:fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
	world:fire("UNIT_THREAT_SITUATION_UPDATE", "party1")
	-- Then
	A.eq(world.threatQueries, queries)
end)

-- Position -----------------------------------------------------------------------------------

test("given_the_defaults_when_the_meter_shows_then_it_sits_2_above_the_target_frame", function()
	-- Given / When
	local world = setup()
	-- Then
	A.eq(place(world), { "BOTTOM", "TOP", 0, 2 })
	A.eq(world:findKind(section(world), "EditBox"):GetText(), "2")
end)

test("given_each_side_when_picked_then_the_meter_moves_to_that_side_of_the_target_frame", function()
	-- Given
	local world = setup()
	local page = world:openSettings("TinyTweaks")
	-- When / Then
	world:click(world:findButton(page, "Below"))
	A.eq(place(world), { "TOP", "BOTTOM", 0, -2 })
	world:click(world:findButton(page, "Left"))
	A.eq(place(world), { "RIGHT", "LEFT", -2, 0 })
	world:click(world:findButton(page, "Right"))
	A.eq(place(world), { "LEFT", "RIGHT", 2, 0 })
	world:click(world:findButton(page, "Above"))
	A.eq(place(world), { "BOTTOM", "TOP", 0, 2 })
	A.isNil(world:saved().threatMeter)
end)

test("given_a_typed_padding_when_entered_then_the_meter_moves_that_far_from_the_frame", function()
	-- Given
	local world = setup()
	local page = world:openSettings("TinyTweaks")
	world:click(world:findButton(page, "Below"))
	-- When
	world:typeInto(world:findKind(section(world), "EditBox"), "24")
	-- Then
	A.eq(place(world), { "TOP", "BOTTOM", 0, -24 })
	A.eq(world:saved().threatMeter, { side = "BOTTOM", padding = 24 })
end)

test("given_a_padding_out_of_range_or_not_a_number_when_entered_then_it_is_clamped_or_ignored", function()
	-- Given
	local world = setup()
	local box = world:findKind(section(world), "EditBox")
	-- When / Then
	world:typeInto(box, "250")
	A.eq(place(world), { "BOTTOM", "TOP", 0, 100 })
	A.eq(box:GetText(), "100")
	world:typeInto(box, "-5")
	A.eq(place(world), { "BOTTOM", "TOP", 0, 0 })
	world:typeInto(box, "abc")
	A.eq(place(world), { "BOTTOM", "TOP", 0, 0 })
	A.eq(box:GetText(), "0")
end)

test("given_a_custom_position_when_the_ui_reloads_or_the_meter_is_turned_off_then_it_is_kept", function()
	-- Given
	local world = setup()
	local page = world:openSettings("TinyTweaks")
	world:click(world:findCheckbox(page, "Show threat meter"))
	world:click(world:findButton(page, "Left"))
	world:typeInto(world:findKind(section(world), "EditBox"), "10")
	-- When
	world:click(world:findCheckbox(page, "Show threat meter"))
	local after = reload(world)
	-- Then
	A.eq(world:saved().threatMeter, { side = "LEFT", padding = 10 })
	A.eq(place(after), { "RIGHT", "LEFT", -10, 0 })
end)

test("given_the_meter_on_when_the_settings_page_is_open_then_a_sample_shows_where_it_goes_until_the_page_closes", function()
	-- Given
	local world = setup()
	turnOn(world)
	A.falsy(shown(world))
	-- When
	world:openSettings("TinyTweaks")
	-- Then
	A.truthy(shown(world))
	A.eq(meterText(world), "Threat")
	world:closeSettings()
	A.falsy(shown(world))
end)

test("given_the_meter_off_when_the_settings_page_is_open_then_no_sample_shows", function()
	-- Given / When
	local world = setup()
	world:openSettings("TinyTweaks")
	-- Then
	A.falsy(shown(world))
end)

-- Setting and page ---------------------------------------------------------------------------

test("given_the_meter_turned_on_when_the_ui_reloads_then_it_is_still_on", function()
	-- Given
	local world = setup()
	turnOn(world)
	-- When
	local after = reload(world)
	-- Then
	A.eq(world:saved().threatMeter, { enabled = true })
	A.truthy(checkbox(after):GetChecked())
	fighting(after, { false, 1, 87, 70, 7000 })
	A.truthy(shown(after))
end)

test("given_the_settings_page_when_opened_then_show_threat_meter_sits_between_the_minimap_checkbox_and_debug", function()
	-- Given
	local world = setup({ recorder = { enabled = true, loaded = true } })
	-- When
	local page = world:openSettings("TinyTweaks")
	-- Then: each is anchored below the one before it
	local minimap = world:findCheckbox(page, "Show minimap button")
	local threat = world:findCheckbox(page, "Show threat meter")
	local debug = world:findText(page, "Debug"):GetParent()
	local function anchorOf(frame)
		local _, relativeTo = frame:GetPoint(1)
		return relativeTo
	end
	A.eq(anchorOf(threat:GetParent()), minimap)
	A.eq(anchorOf(debug), threat:GetParent())
end)

test("given_a_client_without_the_threat_api_when_loaded_then_there_is_no_threat_meter_setting_and_no_error", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "UnitDetailedThreatSituation", nil)
	-- When
	world:loadAddon()
	-- Then
	A.isNil(world:findCheckbox(world:openSettings("TinyTweaks"), "Show threat meter"))
	A.isNil(meter(world))
end)

test("given_the_threat_meter_checkbox_when_hovered_then_the_tooltip_says_what_it_shows", function()
	-- Given
	local world = setup()
	-- When
	local lines = world:hover(checkbox(world))
	-- Then
	A.eq(lines, { "Show threat meter", "Shows your threat on your target next to the Target frame while you're in combat." })
end)
