-- ThreatMeter: who has the most threat on the player's target, next to the Target frame, in combat.

local wow = require("emulator.wow")
local A = require("support.assert")

local THREAT_EVENTS = { "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE" }

local function setup(opts)
	opts = opts or {}
	local world = wow.new({ saved = opts.saved or wow.featuresOff() })
	if opts.recorder then
		world:installAddon("!TinyTweaksDev", opts.recorder)
	end
	world:loadAddon()
	return world
end

local function reload(world)
	return setup({ saved = { TinyTweaksDB = wow.deepcopy(world:saved()) } })
end

-- A setting's row on the Combat tab, with the window open on it.
local function setting(world, label)
	return world:settingRow("Combat", label)
end

local function checkbox(world)
	return world:findKind(setting(world, "Show threat meter"), "CheckButton")
end

local function turnOn(world)
	world:click(checkbox(world))
	world:closeTinyTweaks()
end

-- The meter: the addon's frame on UIParent that holds a status bar, and the status bar in it.
local function meter(world)
	for _, frame in ipairs(world.created) do
		if frame:GetParent() == world.UIParent and world:findKind(frame, "StatusBar") then
			return frame
		end
	end
end

-- The first row's status bar.
local function bar(world)
	return world:findKind(meter(world), "StatusBar")
end

-- The shown rows, top to bottom, as { name, percentage } texts.
local function rows(world)
	local out = {}
	for _, obj in ipairs(world:descendants(meter(world))) do
		if obj:GetObjectType() == "StatusBar" and obj:IsVisible() then
			local texts = world:state(obj).children
			out[#out + 1] = { texts[1]:GetText(), texts[2]:GetText() }
		end
	end
	return out
end

-- The shown row at index (its frame and its status bar).
local function rowFrame(world, index)
	local n = 0
	for _, obj in ipairs(world:descendants(meter(world))) do
		if obj:GetObjectType() == "StatusBar" and obj:IsVisible() then
			n = n + 1
			if n == index then
				return obj:GetParent(), obj
			end
		end
	end
end

-- A row's icon, after its name and percentage on the bar.
local function rowIcon(world, index)
	local _, rowBar = rowFrame(world, index)
	return world:state(rowBar).children[3]
end

-- A row's role icon, after its class icon on the bar.
local function roleIcon(world, index)
	local _, rowBar = rowFrame(world, index)
	return world:state(rowBar).children[4]
end

-- The first row's percentage.
local function meterText(world)
	local first = rows(world)[1]
	return first and first[2]
end

-- Threat events are coalesced to one update per frame.
local function threat(world, values, secret)
	world:setThreat(values, secret)
	world:nextFrame()
end

-- The number settings' typed boxes.
local function paddingBox(world)
	return world:findKind(setting(world, "Padding"), "EditBox")
end

local function widthBox(world)
	return world:findKind(setting(world, "Width"), "EditBox")
end

local function rowsBox(world)
	return world:findKind(setting(world, "Rows"), "EditBox")
end

local function sideButton(world, name)
	return world:findButton(setting(world, "Position"), name)
end

-- Turns the meter on with the window open on it, for the settings that depend on it.
local function openOn(world)
	world:click(checkbox(world))
end

local function place(world)
	local point, relativeTo, relativePoint, x, y = meter(world):GetPoint(1)
	local part
	for name, region in pairs(world.targetParts) do
		if region == relativeTo then
			part = name
		end
	end
	return { point, part or tostring(relativeTo), relativePoint, x, y }
end

local function shown(world)
	local frame = meter(world)
	return frame ~= nil and frame:IsVisible()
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
local function fighting(world, values, secret)
	world:setTarget({ hostile = true, secret = secret })
	world:setCombat(true)
	threat(world, values)
end

-- Off by default ------------------------------------------------------------------------------

test("given_the_meter_off_when_fighting_then_no_meter_shows_and_no_threat_event_is_watched", function()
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

test("given_a_new_install_when_fighting_then_the_meter_shows_and_nothing_is_stored", function()
	-- Given
	local world = setup({ saved = {} })
	-- When
	fighting(world, { false, 1, 87, 70, 7000 })
	-- Then
	A.eq(meterText(world), "87%")
	A.truthy(checkbox(world):GetChecked())
	A.isNil(world:saved().threatMeter)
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
	A.eq(bar(world):GetValue(), 87.4)
	A.eq(rows(world), { { "Tester", "87%" } })
	A.eq(place(world), { "BOTTOM", "name", "TOP", 0, 2 })
	A.eq({ bar(world):GetMinMaxValues() }, { 0, 100 })
	A.eq({ bar(world):GetStatusBarColor() }, { 1, 0.6, 0, 1 })
end)

test("given_the_meter_showing_when_the_players_threat_changes_then_it_follows", function()
	-- Given
	local world = setup()
	turnOn(world)
	fighting(world, { false, 0, 40, 30, 3000 })
	-- When
	threat(world, { true, 3, 100, 120, 12000 })
	-- Then
	A.eq(meterText(world), "100%")
	A.eq(bar(world):GetValue(), 100)
	A.eq({ bar(world):GetStatusBarColor() }, { 1, 0, 0, 1 })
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

test("given_a_target_out_of_combat_when_the_meter_is_turned_on_then_a_preview_shows_until_the_window_closes", function()
	-- Given
	local world = setup()
	world:setTarget({ hostile = false })
	local box = checkbox(world)
	-- When
	world:click(box)
	-- Then: a sample list of the default 5 rows where the meter goes, the player's pet among them,
	-- gone with the window
	A.truthy(shown(world))
	A.eq(rows(world), {
		{ "Tank", "100%" }, { "Tester", "85%" }, { "Pet", "70%" },
		{ "Group member", "60%" }, { "Group member", "54%" },
	})
	A.eq({ bar(world):GetStatusBarColor() }, { 1, 0, 0, 1 })
	A.eq(rowFrame(world, 3):GetHeight(), 14)
	A.truthy(rowIcon(world, 3):GetTexture())
	for i = 1, 5 do
		A.truthy(rowIcon(world, i):IsShown(), "row " .. i .. " has an icon")
	end
	A.eq(world:state(rowFrame(world, 3)).backdropBorderColor, { 1, 0.82, 0, 1 })
	-- The sample tank's role, and the player's own (none here); pets have none
	A.eq(roleIcon(world, 1):GetAtlas(), "roleicon-tiny-tank")
	A.falsy(roleIcon(world, 2):IsShown())
	A.falsy(roleIcon(world, 3):IsShown())
	A.eq(roleIcon(world, 4):GetAtlas(), "roleicon-tiny-dps")
	world:closeTinyTweaks()
	A.falsy(shown(world))
end)

test("given_combat_with_nobody_on_the_threat_list_when_the_combat_tab_is_open_then_there_is_no_preview", function()
	-- Given: the meter on, a target the group isn't fighting yet
	local world = setup()
	turnOn(world)
	world:setTarget({ hostile = true })
	world:setCombat(true)
	-- When
	world:openTinyTweaks("Combat")
	world:nextFrame()
	-- Then: no sample list in combat
	A.falsy(shown(world))
end)

test("given_a_preview_when_combat_starts_then_it_goes", function()
	-- Given
	local world = setup()
	world:setTarget({ hostile = true })
	world:click(checkbox(world))
	A.truthy(shown(world))
	-- When: the fight starts, and the threat list updates
	world:setCombat(true)
	threat(world, nil)
	-- Then
	A.falsy(shown(world))
end)

test("given_a_preview_when_another_tab_is_picked_then_it_goes_and_comes_back_with_the_combat_tab", function()
	-- Given
	local world = setup()
	world:setTarget({ hostile = false })
	world:click(checkbox(world))
	-- When / Then
	world:openTinyTweaks("General")
	A.falsy(shown(world))
	world:openTinyTweaks("Combat")
	A.truthy(shown(world))
end)

test("given_the_meter_on_when_the_settings_window_opens_again_then_the_preview_returns", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setTarget({ hostile = true })
	A.falsy(shown(world))
	-- When
	world:openTinyTweaks("Combat")
	-- Then
	A.truthy(shown(world))
end)

test("given_the_meter_off_when_the_settings_window_is_open_then_there_is_no_preview", function()
	-- Given / When
	local world = setup()
	world:setTarget({ hostile = false })
	world:openTinyTweaks("Combat")
	-- Then
	A.falsy(shown(world))
end)

test("given_no_target_when_the_meter_is_turned_on_with_the_window_open_then_there_is_no_preview", function()
	-- Given
	local world = setup()
	local box = checkbox(world)
	-- When
	world:click(box)
	-- Then
	A.falsy(shown(world))
end)

test("given_the_window_open_with_the_meter_on_when_a_target_is_picked_and_cleared_then_the_preview_follows", function()
	-- Given
	local world = setup()
	world:click(checkbox(world)) -- leaves the window open
	-- When / Then
	world:setTarget({ hostile = false })
	A.truthy(shown(world))
	world:setTarget(nil)
	A.falsy(shown(world))
end)

test("given_a_preview_when_the_meter_is_unchecked_then_it_disappears", function()
	-- Given
	local world = setup()
	world:setTarget({ hostile = false })
	local box = checkbox(world)
	world:click(box)
	-- When
	world:click(box)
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
	threat(world, nil)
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
	threat(world, { false, 2, 95, 80, 8000 })
	-- Then
	A.falsy(shown(world))
	A.falsy(listening(world))
	A.eq(world:saved().threatMeter, { enabled = false })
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
	A.eq(wow.reveal(bar(world):GetValue()), 100)
	local color = { bar(world):GetStatusBarColor() }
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

-- Group list ---------------------------------------------------------------------------------

-- A party: threat is { isTanking, status, scaled, raw, rawThreat }; Frosty isn't on the list.
local function party()
	return {
		{ name = "Tankard", class = "WARRIOR", threat = { true, 3, 100, 100, 10000 } },
		{ name = "Shadow", class = "ROGUE", threat = { false, 0, 64, 70, 7000 } },
		{ name = "Halo", class = "PRIEST", threat = { false, 0, 20, 30, 3000 } },
		{ name = "Frosty", class = "MAGE" },
	}
end

-- Sets Rows with the meter on, as the setting needs.
local function setRows(world, limit)
	local wasOn = checkbox(world):GetChecked()
	if not wasOn then
		world:click(checkbox(world))
	end
	world:typeInto(rowsBox(world), tostring(limit))
	if not wasOn then
		world:click(checkbox(world))
	end
	world:closeTinyTweaks()
end

test("given_a_party_fighting_when_threat_updates_then_the_meter_lists_everyone_on_the_threat_list_most_threat_first", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup(party())
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then: sorted by raw threat; Frosty isn't on the list
	A.eq(rows(world), { { "Tankard", "100%" }, { "Tester", "81%" }, { "Shadow", "64%" }, { "Halo", "20%" } })
	A.eq(meter(world):GetHeight(), 4 * 16 + 2)
end)

test("given_a_party_when_a_members_threat_overtakes_the_players_then_the_rows_reorder", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup(party())
	fighting(world, { false, 1, 81, 90, 9000 })
	-- When
	world:setMemberThreat("Shadow", { false, 1, 86, 95, 9500 })
	world:nextFrame()
	-- Then
	A.eq(rows(world)[2], { "Shadow", "86%" })
	A.eq(rows(world)[3], { "Tester", "81%" })
end)

test("given_a_party_when_the_player_isnt_on_the_threat_list_then_the_others_show_without_a_player_row", function()
	-- Given: a healer who hasn't drawn threat yet
	local world = setup()
	turnOn(world)
	world:setGroup(party())
	-- When
	fighting(world, nil)
	-- Then
	A.eq(rows(world), { { "Tankard", "100%" }, { "Shadow", "64%" }, { "Halo", "20%" } })
end)

test("given_two_rows_when_the_player_is_third_then_the_top_two_show_with_the_player_below_them", function()
	-- Given
	local world = setup()
	turnOn(world)
	setRows(world, 2)
	world:setGroup(party())
	-- When
	fighting(world, { false, 0, 45, 50, 5000 })
	-- Then
	A.eq(rows(world), { { "Tankard", "100%" }, { "Shadow", "64%" }, { "Tester", "45%" } })
end)

test("given_two_rows_when_the_player_is_in_the_top_two_then_only_two_rows_show", function()
	-- Given
	local world = setup()
	turnOn(world)
	setRows(world, 2)
	world:setGroup(party())
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(rows(world), { { "Tankard", "100%" }, { "Tester", "81%" } })
	A.eq(meter(world):GetHeight(), 2 * 16 + 2)
end)

test("given_a_raid_when_fighting_then_the_player_is_listed_once", function()
	-- Given: the player is raid3, between members
	local world = setup()
	turnOn(world)
	world:setGroup(party(), true, 3)
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(rows(world), { { "Tankard", "100%" }, { "Tester", "81%" }, { "Shadow", "64%" }, { "Halo", "20%" } })
end)

test("given_the_list_when_shown_then_names_take_their_class_color_and_the_players_row_has_a_gold_border", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup(party())
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	local tank, tankBar = rowFrame(world, 1)
	local you = rowFrame(world, 2)
	local warrior = world.G.RAID_CLASS_COLORS.WARRIOR
	A.eq({ world:state(tankBar).children[1]:GetTextColor() }, { warrior.r, warrior.g, warrior.b, nil })
	A.eq(world:state(you).backdropBorderColor, { 1, 0.82, 0, 1 })
	A.eq(world:state(tankBar).children[1]:GetFontObject(), "GameFontNormalSmallOutline", "outlined, readable on any bar color")
	A.eq(world:state(tank).backdropBorderColor, { 0.6, 0.6, 0.6, 1 })
end)

test("given_secret_threat_values_in_a_group_when_fighting_then_only_the_players_row_shows", function()
	-- Given: a boss, whose values the client hides, so the list can't be sorted
	local world = setup()
	turnOn(world)
	world:setGroup(party())
	-- When
	fighting(world, { false, 1, 81, 90, 9000 }, true)
	-- Then
	A.eq(rows(world), { { "Tester", "81%" } })
end)

test("given_a_burst_of_threat_events_in_one_frame_when_the_frame_ends_then_the_list_is_read_once", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup(party())
	fighting(world, { false, 1, 81, 90, 9000 })
	local queries = world.threatQueries
	-- When
	for _ = 1, 10 do
		world:fire("UNIT_THREAT_LIST_UPDATE", "target")
	end
	world:nextFrame()
	-- Then: one query for the player, each of the 4 party members and each of their 5 pet slots
	A.eq(world.threatQueries - queries, 10)
end)

test("given_secret_threat_values_in_a_raid_when_threat_updates_then_only_the_player_is_queried", function()
	-- Given: only the player's row can show, so the 39 others aren't asked
	local world = setup()
	turnOn(world)
	local members = {}
	for i = 1, 39 do
		members[i] = { name = "Member" .. i, class = "WARRIOR", threat = { false, 0, i, i, i * 100 } }
	end
	world:setGroup(members, true)
	fighting(world, { false, 1, 81, 90, 9000 }, true)
	local queries = world.threatQueries
	-- When
	world:fire("UNIT_THREAT_LIST_UPDATE", "target")
	world:nextFrame()
	-- Then
	A.eq(world.threatQueries - queries, 1)
	A.eq(rows(world), { { "Tester", "81%" } })
end)

test("given_a_burst_of_roster_changes_in_combat_when_the_frame_ends_then_the_list_is_read_once", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup(party())
	fighting(world, { false, 1, 81, 90, 9000 })
	local queries = world.threatQueries
	-- When
	for _ = 1, 10 do
		world:fire("GROUP_ROSTER_UPDATE")
	end
	world:nextFrame()
	-- Then: the player, 4 members and 5 pet slots, once
	A.eq(world.threatQueries - queries, 10)
end)

local WOLF, IMP = { "Wolf", 1 }, { "Imp", 23 } -- the emulator's Wolf has an icon, its Imp none
local CLASS_ICONS = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"

-- Where a row's name starts on its bar.
local function nameX(world, index)
	local _, rowBar = rowFrame(world, index)
	for i = 1, 2 do
		local point, _, _, x = world:state(rowBar).children[1]:GetPoint(i)
		if point == "LEFT" then
			return x
		end
	end
end

test("given_a_party_fighting_when_listed_then_each_players_row_has_their_class_icon_before_the_name", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup(party())
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then: the warrior's and the player's (a mage's) class icons, as tall as the bar
	A.eq(rows(world)[1][1], "Tankard")
	A.truthy(rowIcon(world, 1):IsShown())
	A.eq(rowIcon(world, 1):GetAtlas(), "classicon-warrior")
	A.eq({ rowIcon(world, 1):GetSize() }, { 12, 12 })
	A.eq(rowIcon(world, 2):GetAtlas(), "classicon-mage")
	A.eq({ select(4, rowIcon(world, 1):GetPoint(1)) }, { 0, 0 }, "flush with the bar's left edge")
	A.eq(nameX(world, 1), 14)
end)

test("given_a_client_without_the_class_icon_atlas_when_listed_then_the_class_icon_comes_from_the_class_texture_with_its_edge_cut_off", function()
	-- Given
	local world = setup()
	turnOn(world)
	world.atlases = {}
	world:setGroup(party())
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then: the warrior's cell, 8% of it cut off on each side like a spell icon's edge
	local cell = world.G.CLASS_ICON_TCOORDS.WARRIOR
	local inset = (cell[2] - cell[1]) * 0.08
	A.eq(rowIcon(world, 1):GetTexture(), CLASS_ICONS)
	A.eq(world:state(rowIcon(world, 1)).texCoord, { cell[1] + inset, cell[2] - inset, cell[3] + inset, cell[4] - inset })
end)

test("given_a_player_whose_class_is_unknown_when_listed_then_their_row_has_no_icon_and_the_name_starts_at_the_edge", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup({ { name = "Stranger", threat = { true, 3, 100, 100, 10000 } } })
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(rows(world)[1][1], "Stranger")
	A.falsy(rowIcon(world, 1):IsShown())
	A.eq(nameX(world, 1), 3)
end)

test("given_pets_on_the_threat_list_when_fighting_then_their_rows_are_like_their_owners_but_shorter_with_smaller_text", function()
	-- Given: the warrior's wolf and the player's imp
	local world = setup()
	turnOn(world)
	local members = party()
	members[1].pet = { name = "Fang", family = WOLF, threat = { false, 0, 50, 60, 6000 } }
	world:setGroup(members)
	world:setPet({ name = "Imp", family = IMP, threat = { false, 0, 30, 40, 4000 } })
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then: sorted with the players, full width, named in the owner's class color, 8 tall instead of 12
	A.eq(rows(world), { { "Tankard", "100%" }, { "Tester", "81%" }, { "Shadow", "64%" }, { "Fang", "50%" }, { "Imp", "30%" } })
	local shadow, shadowBar = rowFrame(world, 3)
	local fang, fangBar = rowFrame(world, 4)
	local imp = rowFrame(world, 5)
	local warrior = world.G.RAID_CLASS_COLORS.WARRIOR
	A.eq({ world:state(fangBar).children[1]:GetTextColor() }, { warrior.r, warrior.g, warrior.b })
	A.eq({ fangBar:GetStatusBarColor() }, { 0.69, 0.69, 0.69, 1 })
	A.eq({ shadow:GetWidth(), shadow:GetHeight() }, { 122, 18 })
	A.eq({ fang:GetWidth(), fang:GetHeight() }, { 122, 14 })
	A.eq({ select(4, shadow:GetPoint(1)) }, { 0, -2 * 16 })
	A.eq({ select(4, fang:GetPoint(1)) }, { 0, -3 * 16 })
	A.eq({ select(4, imp:GetPoint(1)) }, { 0, -(3 * 16 + 12) })
	A.eq(meter(world):GetHeight(), 3 * 16 + 2 * 12 + 2)
	local texts = world:state(fangBar).children
	A.eq({ texts[1]:GetTextScale(), texts[2]:GetTextScale() }, { 0.8, 0.8 })
	A.eq(world:state(shadowBar).children[1]:GetTextScale(), 1)
end)

test("given_pets_on_the_threat_list_when_fighting_then_each_pet_row_has_its_familys_icon", function()
	-- Given
	local world = setup()
	turnOn(world)
	local members = party()
	members[1].pet = { name = "Fang", family = WOLF, threat = { false, 0, 50, 60, 6000 } }
	world:setGroup(members)
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(rows(world)[4][1], "Fang")
	A.truthy(rowIcon(world, 4):IsShown())
	A.eq(rowIcon(world, 4):GetTexture(), 132203)
	A.eq({ rowIcon(world, 4):GetSize() }, { 8, 8 })
	A.eq({ select(4, rowIcon(world, 4):GetPoint(1)) }, { 0, 0 })
	A.eq(nameX(world, 4), 10)
end)

test("given_a_pet_whose_family_has_no_icon_when_listed_then_its_row_shows_its_portrait", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setPet({ name = "Imp", family = IMP, threat = { false, 0, 30, 40, 4000 } })
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.truthy(rowIcon(world, 2):IsShown())
	A.eq(world:state(rowIcon(world, 2)).portrait, "pet")
end)

test("given_a_pets_portrait_when_a_pet_of_another_family_without_an_icon_is_summoned_then_its_portrait_shows", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setPet({ name = "Imp", family = IMP, threat = { false, 0, 30, 40, 4000 } })
	fighting(world, { false, 1, 81, 90, 9000 })
	-- When: the same unit token, now a felhunter
	world:setPet({ name = "Felhunter", family = { "Felhunter", 15 }, threat = { false, 0, 30, 40, 4000 } })
	world:nextFrame()
	-- Then
	A.eq(world:state(rowIcon(world, 2)).portraitOf, "Felhunter")
end)

test("given_a_pet_whose_family_is_secret_when_listed_then_its_row_shows_its_portrait_without_errors", function()
	-- Given: the client hides the pet's identity from addon code
	local world = setup()
	turnOn(world)
	world:setPet({ name = "Fang", family = WOLF, secretFamily = true, threat = { false, 0, 30, 40, 4000 } })
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(world:state(rowIcon(world, 2)).portrait, "pet")
	A.eq(world.familyInfoQueries, nil)
end)

test("given_pets_listed_when_threat_updates_again_then_each_family_is_looked_up_once", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setPet({ name = "Fang", family = WOLF, threat = { false, 0, 30, 40, 4000 } })
	fighting(world, { false, 1, 81, 90, 9000 })
	-- When
	for _ = 1, 3 do
		world:fire("UNIT_THREAT_LIST_UPDATE", "target")
		world:nextFrame()
	end
	-- Then
	A.eq(world.familyInfoQueries, 1)
	A.eq(rowIcon(world, 2):GetTexture(), 132203)
end)

test("given_pets_on_the_threat_list_when_fighting_then_the_players_pet_has_the_players_gold_border_and_others_gray", function()
	-- Given
	local world = setup()
	turnOn(world)
	local members = party()
	members[1].pet = { name = "Fang", family = WOLF, threat = { false, 0, 50, 60, 6000 } }
	world:setGroup(members)
	world:setPet({ name = "Imp", family = IMP, threat = { false, 0, 30, 40, 4000 } })
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(world:state(rowFrame(world, 5)).backdropBorderColor, { 1, 0.82, 0, 1 })
	A.eq(world:state(rowFrame(world, 4)).backdropBorderColor, { 0.6, 0.6, 0.6, 1 })
end)

test("given_a_pets_row_when_a_player_takes_its_place_then_the_row_is_a_players_again", function()
	-- Given: the imp is ahead of the player
	local world = setup()
	turnOn(world)
	world:setPet({ name = "Imp", family = IMP, threat = { true, 3, 100, 100, 9000 } })
	fighting(world, { false, 1, 60, 70, 7000 })
	A.eq(rowFrame(world, 1):GetHeight(), 14)
	-- When: the player overtakes it
	threat(world, { true, 3, 100, 100, 9900 })
	-- Then: full height, full-size text, the player's class icon; the imp's row below follows
	local you, youBar = rowFrame(world, 1)
	A.eq(rows(world)[1][1], "Tester")
	A.eq(you:GetHeight(), 18)
	A.eq(world:state(youBar).children[1]:GetTextScale(), 1)
	A.eq(rowIcon(world, 1):GetAtlas(), "classicon-mage")
	A.eq({ rowIcon(world, 1):GetSize() }, { 12, 12 })
	A.eq({ rowIcon(world, 2):GetSize() }, { 8, 8 })
	A.eq({ select(4, rowFrame(world, 2):GetPoint(1)) }, { 0, -16 })
	A.eq(meter(world):GetHeight(), 16 + 12 + 2)
end)

test("given_a_pets_row_when_the_width_changes_then_it_takes_the_same_width_as_the_players", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setPet({ name = "Imp", family = IMP, threat = { true, 3, 100, 100, 9000 } })
	fighting(world, { false, 1, 60, 70, 7000 })
	-- When
	world:typeInto(widthBox(world), "200")
	-- Then
	A.eq(rowFrame(world, 1):GetWidth(), 206)
	A.eq(rowFrame(world, 2):GetWidth(), 206)
end)

test("given_a_raid_when_the_player_has_a_pet_then_it_is_listed_once", function()
	-- Given: the player's pet is both "pet" and their raidpet unit
	local world = setup()
	turnOn(world)
	world:setGroup(party(), true, 2)
	world:setPet({ name = "Imp", threat = { false, 0, 30, 40, 4000 } })
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	local imps = 0
	for _, row in ipairs(rows(world)) do
		imps = imps + (row[1] == "Imp" and 1 or 0)
	end
	A.eq(imps, 1)
end)

test("given_include_pets_unchecked_when_fighting_then_pets_are_left_out_and_it_is_kept_after_reload", function()
	-- Given
	local world = setup()
	openOn(world)
	-- When
	world:click(world:findKind(setting(world, "Include pets"), "CheckButton"))
	world:closeTinyTweaks()
	world:setPet({ name = "Imp", threat = { false, 0, 30, 40, 4000 } })
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(rows(world), { { "Tester", "81%" } })
	A.eq(world:saved().threatMeter, { pets = false })
	local after = reload(world)
	A.falsy(after:findKind(after:settingRow("Combat", "Include pets"), "CheckButton"):GetChecked())
end)

test("given_the_defaults_when_the_settings_window_opens_then_include_pets_is_checked", function()
	-- Given / When
	local world = setup()
	-- Then
	A.truthy(world:findKind(setting(world, "Include pets"), "CheckButton"):GetChecked())
end)

-- Roles --------------------------------------------------------------------------------------

-- Where a row's name ends on its bar.
local function nameEnd(world, index)
	local _, rowBar = rowFrame(world, index)
	for i = 1, 2 do
		local point, _, _, x = world:state(rowBar).children[1]:GetPoint(i)
		if point == "RIGHT" then
			return x
		end
	end
end

-- The party with group roles: the warrior tanks, the priest heals, the rogue has none.
local function partyWithRoles()
	local members = party()
	members[1].role, members[2].role, members[3].role = "TANK", "NONE", "HEALER"
	return members
end

test("given_a_party_with_roles_when_listed_then_each_players_row_has_their_role_icon_before_the_percentage", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup(partyWithRoles())
	world:setRole("player", "DAMAGER")
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then: tank, the player's damage and the healer, as tall as the bar, left of the percentage
	A.eq(rows(world), { { "Tankard", "100%" }, { "Tester", "81%" }, { "Shadow", "64%" }, { "Halo", "20%" } })
	A.truthy(roleIcon(world, 1):IsShown())
	A.eq(roleIcon(world, 1):GetAtlas(), "roleicon-tiny-tank")
	A.eq(roleIcon(world, 2):GetAtlas(), "roleicon-tiny-dps")
	A.eq(roleIcon(world, 4):GetAtlas(), "roleicon-tiny-healer")
	A.eq({ roleIcon(world, 1):GetSize() }, { 12, 12 })
	A.eq({ roleIcon(world, 1):GetPoint(1) }, { "RIGHT", select(2, rowFrame(world, 1)), "RIGHT", -32, 0 })
	A.eq(nameEnd(world, 1), -46, "the name ends 2 pixels before the role icon")
end)

test("given_a_player_without_a_role_when_listed_then_their_row_has_no_role_icon_and_the_name_reaches_the_percentage", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup(partyWithRoles())
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then: the rogue and the player (no role set) have none
	A.eq(rows(world)[3][1], "Shadow")
	A.falsy(roleIcon(world, 3):IsShown())
	A.eq(nameEnd(world, 3), -32)
	A.falsy(roleIcon(world, 2):IsShown())
end)

test("given_a_role_icon_when_the_row_shows_a_player_without_one_then_the_icon_hides_and_the_name_reaches_the_percentage", function()
	-- Given: the tank at the top
	local world = setup()
	turnOn(world)
	world:setGroup(partyWithRoles())
	fighting(world, { false, 1, 81, 90, 9000 })
	-- When: the rogue takes the top row
	world:setMemberThreat("Shadow", { true, 3, 100, 100, 20000 })
	world:nextFrame()
	-- Then
	A.eq(rows(world)[1][1], "Shadow")
	A.falsy(roleIcon(world, 1):IsShown())
	A.eq(nameEnd(world, 1), -32)
	A.eq(roleIcon(world, 2):GetAtlas(), "roleicon-tiny-tank")
	A.eq(nameEnd(world, 2), -46)
end)

test("given_a_meter_in_combat_when_a_role_is_assigned_then_the_row_shows_it_at_once", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setGroup(partyWithRoles())
	fighting(world, { false, 1, 81, 90, 9000 })
	-- When
	world:setRole("Shadow", "DAMAGER")
	-- Then: without waiting for the throttle
	A.truthy(roleIcon(world, 3):IsShown())
	A.eq(roleIcon(world, 3):GetAtlas(), "roleicon-tiny-dps")
end)

test("given_pets_on_the_threat_list_when_fighting_then_their_rows_have_no_role_icon", function()
	-- Given
	local world = setup()
	turnOn(world)
	world:setRole("player", "DAMAGER")
	world:setPet({ name = "Wolfie", family = WOLF, threat = { false, 0, 30, 40, 4000 } })
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(rows(world), { { "Tester", "81%" }, { "Wolfie", "30%" } })
	A.truthy(roleIcon(world, 1):IsShown())
	A.falsy(roleIcon(world, 2):IsShown())
end)

test("given_a_secret_role_when_listed_then_the_row_has_no_role_icon_and_no_error", function()
	-- Given
	local world = setup()
	turnOn(world)
	local members = partyWithRoles()
	members[1].secretRole = true
	world:setGroup(members)
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(rows(world)[1][1], "Tankard")
	A.falsy(roleIcon(world, 1):IsShown())
	A.eq(world.errors, {})
end)

test("given_a_client_without_the_role_icon_atlas_when_listed_then_rows_have_no_role_icon", function()
	-- Given
	local world = setup()
	turnOn(world)
	world.atlases["roleicon-tiny-tank"] = nil
	world:setGroup(partyWithRoles())
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then: the tank has none, the healer still does
	A.falsy(roleIcon(world, 1):IsShown())
	A.eq(nameEnd(world, 1), -32)
	A.truthy(roleIcon(world, 4):IsShown())
end)

test("given_a_client_without_group_roles_when_listed_then_rows_have_no_role_icon_and_no_error", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff() })
	rawset(world.G, "UnitGroupRolesAssigned", nil)
	world:loadAddon()
	turnOn(world)
	world:setGroup(partyWithRoles())
	-- When
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(rows(world)[1][1], "Tankard")
	A.falsy(roleIcon(world, 1):IsShown())
	A.eq(world.errors, {})
end)

test("given_show_roles_unchecked_when_fighting_then_rows_have_no_role_icon_and_it_is_kept_after_reload", function()
	-- Given
	local world = setup()
	openOn(world)
	-- When
	world:click(world:findKind(setting(world, "Show roles"), "CheckButton"))
	world:closeTinyTweaks()
	world:setGroup(partyWithRoles())
	fighting(world, { false, 1, 81, 90, 9000 })
	-- Then
	A.eq(rows(world)[1][1], "Tankard")
	A.falsy(roleIcon(world, 1):IsShown())
	A.eq(nameEnd(world, 1), -32)
	A.eq(world:saved().threatMeter, { roles = false })
	local after = reload(world)
	A.falsy(after:findKind(after:settingRow("Combat", "Show roles"), "CheckButton"):GetChecked())
end)

test("given_the_defaults_when_the_settings_window_opens_then_show_roles_is_checked", function()
	-- Given / When
	local world = setup()
	-- Then
	A.truthy(world:findKind(setting(world, "Show roles"), "CheckButton"):GetChecked())
end)

test("given_the_show_roles_checkbox_when_hovered_then_the_tooltip_says_what_it_shows", function()
	-- Given
	local world = setup()
	openOn(world)
	-- When
	local lines = world:hover(world:findKind(setting(world, "Show roles"), "CheckButton"))
	-- Then
	A.eq(lines, { "Show roles", "Shows each player's group role (tank, healer or damage) before their threat. Players without a role show none." })
end)

test("given_the_rows_setting_when_set_then_it_stays_within_1_to_10_and_is_kept_after_reload", function()
	-- Given
	local world = setup()
	openOn(world)
	local box = rowsBox(world)
	-- When / Then
	world:typeInto(box, "0")
	A.eq(box:GetText(), "1")
	world:dragSlider(world:findSlider(setting(world, "Rows")), 12)
	A.eq(box:GetText(), "10")
	A.eq(world:saved().threatMeter, { rows = 10 })
	local after = reload(world)
	A.eq(after:findKind(after:settingRow("Combat", "Rows"), "EditBox"):GetText(), "10")
end)

test("given_one_row_and_a_target_when_the_settings_window_is_open_then_the_preview_shows_the_tank_and_the_player", function()
	-- Given
	local world = setup()
	turnOn(world)
	setRows(world, 1)
	world:setTarget({ hostile = false })
	-- When
	world:openTinyTweaks("Combat")
	-- Then
	A.eq(rows(world), { { "Tank", "100%" }, { "Tester", "85%" } })
end)

-- Position -----------------------------------------------------------------------------------

test("given_the_defaults_when_the_meter_shows_then_it_sits_2_above_the_name_strip_centered_on_the_bars", function()
	-- Given / When
	local world = setup()
	-- Then
	A.eq(place(world), { "BOTTOM", "name", "TOP", 0, 2 })
	A.eq(paddingBox(world):GetText(), "2")
end)

test("given_each_side_when_picked_then_the_meter_anchors_to_the_visible_part_on_that_side", function()
	-- Given
	local world = setup()
	openOn(world)
	-- When / Then
	world:click(sideButton(world, "Below"))
	A.eq(place(world), { "TOP", "manaBar", "BOTTOM", 0, -2 })
	world:click(sideButton(world, "Left"))
	A.eq(place(world), { "RIGHT", "healthBars", "LEFT", -2, 0 })
	world:click(sideButton(world, "Right"))
	A.eq(place(world), { "LEFT", "art", "RIGHT", 2, 0 })
	world:click(sideButton(world, "Above"))
	A.eq(place(world), { "BOTTOM", "name", "TOP", 0, 2 })
	A.isNil(world:saved().threatMeter)
end)

test("given_a_typed_padding_when_entered_then_the_meter_moves_that_far_from_the_frame", function()
	-- Given
	local world = setup()
	openOn(world)
	world:click(sideButton(world, "Below"))
	-- When
	world:typeInto(paddingBox(world), "24")
	-- Then
	A.eq(place(world), { "TOP", "manaBar", "BOTTOM", 0, -24 })
	A.eq(world:saved().threatMeter, { side = "BOTTOM", padding = 24 })
end)

test("given_a_negative_padding_when_entered_then_the_meter_overlaps_the_frame_by_that_much", function()
	-- Given
	local world = setup()
	openOn(world)
	local box = paddingBox(world)
	-- When / Then: on every side the meter moves toward and over the frame
	world:typeInto(box, "-8")
	A.eq(place(world), { "BOTTOM", "name", "TOP", 0, -8 })
	world:click(sideButton(world, "Left"))
	A.eq(place(world), { "RIGHT", "healthBars", "LEFT", 8, 0 })
	world:typeInto(box, "-100")
	A.eq(place(world), { "RIGHT", "healthBars", "LEFT", 100, 0 })
	A.eq(world:saved().threatMeter, { side = "LEFT", padding = -100 })
end)

test("given_a_padding_out_of_range_or_not_a_number_when_entered_then_it_is_clamped_or_ignored", function()
	-- Given
	local world = setup()
	openOn(world)
	local box = paddingBox(world)
	-- When / Then
	world:typeInto(box, "250")
	A.eq(place(world), { "BOTTOM", "name", "TOP", 0, 100 })
	A.eq(box:GetText(), "100")
	world:typeInto(box, "-250")
	A.eq(place(world), { "BOTTOM", "name", "TOP", 0, -100 })
	world:typeInto(box, "abc")
	A.eq(place(world), { "BOTTOM", "name", "TOP", 0, -100 })
	A.eq(box:GetText(), "-100")
end)

test("given_a_typed_width_when_entered_then_the_meter_and_every_row_take_it_and_it_is_kept_after_reload", function()
	-- Given
	local world = setup()
	openOn(world)
	-- When
	world:typeInto(widthBox(world), "180")
	-- Then: the bar's width plus its 3-pixel border on each side
	A.eq(meter(world):GetWidth(), 186)
	A.eq(bar(world):GetParent():GetWidth(), 186)
	A.eq(world:saved().threatMeter, { width = 180 })
	local after = reload(world)
	A.eq(meter(after):GetWidth(), 186)
	A.eq(widthBox(after):GetText(), "180")
end)

test("given_a_width_out_of_range_when_entered_then_it_is_clamped_to_100_to_300", function()
	-- Given
	local world = setup()
	openOn(world)
	local box = widthBox(world)
	-- When / Then: at 100 the name keeps 40 pixels between the class and role icons
	world:typeInto(box, "20")
	A.eq(meter(world):GetWidth(), 106)
	A.eq(box:GetText(), "100")
	world:typeInto(box, "999")
	A.eq(meter(world):GetWidth(), 306)
	A.eq(box:GetText(), "300")
end)

test("given_a_saved_width_below_the_minimum_when_loaded_then_the_bars_take_the_minimum", function()
	-- Given / When: a width saved while 60 was the minimum
	local world = setup({ saved = { TinyTweaksDB = { threatMeter = { width = 80 } } } })
	-- Then
	A.eq(meter(world):GetWidth(), 106)
	A.eq(widthBox(world):GetText(), "100")
end)

test("given_the_defaults_when_loaded_then_the_bars_are_116_wide_2_above_the_frame", function()
	-- Given / When
	local world = setup()
	-- Then: the bar's width plus its 3-pixel border on each side
	A.eq(meter(world):GetWidth(), 122)
	A.eq(widthBox(world):GetText(), "116")
	A.eq(paddingBox(world):GetText(), "2")
end)

test("given_a_custom_position_when_the_ui_reloads_or_the_meter_is_turned_off_then_it_is_kept", function()
	-- Given
	local world = setup()
	openOn(world)
	world:click(sideButton(world, "Left"))
	world:typeInto(paddingBox(world), "10")
	-- When
	world:click(checkbox(world))
	local after = reload(world)
	-- Then
	A.eq(world:saved().threatMeter, { enabled = false, side = "LEFT", padding = 10 })
	A.eq(place(after), { "RIGHT", "healthBars", "LEFT", -10, 0 })
end)

-- Setting and page ---------------------------------------------------------------------------

test("given_the_meter_turned_on_when_the_ui_reloads_then_it_is_still_on", function()
	-- Given
	local world = setup()
	turnOn(world)
	-- When
	local after = reload(world)
	-- Then
	A.isNil(world:saved().threatMeter)
	A.truthy(checkbox(after):GetChecked())
	fighting(after, { false, 1, 87, 70, 7000 })
	A.truthy(shown(after))
end)

test("given_the_settings_window_when_opened_on_combat_then_the_threat_meter_section_lists_its_settings_in_order", function()
	-- Given
	local world = setup()
	-- When
	local window = world:openTinyTweaks("Combat")
	-- Then: under its title, each row below the one before
	local title = world:findText(window, "Threat Meter")
	A.truthy(title and title:IsVisible())
	local labels = { "Show threat meter", "Rows", "Width", "Position", "Padding", "Include pets", "Show roles" }
	local last = 0
	for _, label in ipairs(labels) do
		local _, _, _, _, y = setting(world, label):GetPoint(1)
		A.truthy(y < last, label .. " is below the row before it")
		last = y
	end
end)

test("given_the_meter_off_when_the_window_is_open_then_its_other_settings_are_disabled_and_say_why", function()
	-- Given / When
	local world = setup()
	-- Then
	A.falsy(paddingBox(world):IsEnabled())
	A.falsy(sideButton(world, "Below"):IsEnabled())
	A.falsy(world:findKind(setting(world, "Include pets"), "CheckButton"):IsEnabled())
	A.falsy(world:findKind(setting(world, "Show roles"), "CheckButton"):IsEnabled())
	A.eq(world:hover(sideButton(world, "Below")), {
		"Position", "The side of the Target frame the meter sits on.", 'Turn on "Show threat meter" first.',
	})
	-- And turning the meter on enables them
	world:click(checkbox(world))
	A.truthy(paddingBox(world):IsEnabled())
	A.truthy(sideButton(world, "Below"):IsEnabled())
end)

test("given_a_client_without_the_threat_api_when_loaded_then_it_has_no_settings_and_no_error", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff() })
	rawset(world.G, "UnitDetailedThreatSituation", nil)
	-- When
	world:loadAddon()
	-- Then
	A.isNil(setting(world, "Show threat meter"), "the setting")
	A.isNil(meter(world))
end)

test("given_the_threat_meter_checkbox_when_hovered_then_the_tooltip_says_what_it_shows", function()
	-- Given
	local world = setup()
	-- When
	local lines = world:hover(checkbox(world))
	-- Then
	A.eq(lines, { "Show threat meter", "Lists who has the most threat on your target, and your own threat, next to the Target frame while you're in combat." })
end)
