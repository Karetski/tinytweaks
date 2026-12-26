-- Core: the namespace services every module builds on (events, addon-load waits, per-layout storage).

local wow = require("emulator.wow")
local A = require("support.assert")

local function loaded(opts)
	local world = wow.new(opts)
	local ns = world:loadAddon()
	return world, ns
end

test("given_no_saved_variables_when_the_addon_loads_then_an_empty_db_with_layouts_is_created", function()
	-- Given
	local world = wow.new()
	-- When
	local ns = world:loadAddon()
	-- Then
	A.eq(world:saved(), { layouts = {} })
	A.truthy(ns.db == world:saved(), "ns.db is the SavedVariables table")
end)

test("given_existing_saved_variables_when_the_addon_loads_then_they_are_kept", function()
	-- Given
	local world = wow.new({ saved = { TinyTweaksDB = { layouts = { ["1:Main"] = { custom = 1 } }, other = true } } })
	-- When
	local ns = world:loadAddon()
	-- Then
	A.eq(ns.db.layouts["1:Main"].custom, 1)
	A.eq(ns.db.other, true)
end)

test("given_two_handlers_for_an_event_when_it_fires_then_both_run_in_registration_order_with_args", function()
	-- Given
	local world, ns = loaded()
	local seen = {}
	ns:On("PLAYER_ENTERING_WORLD", function(event, a, b)
		seen[#seen + 1] = { "first", event, a, b }
	end)
	ns:On("PLAYER_ENTERING_WORLD", function(event, a)
		seen[#seen + 1] = { "second", event, a }
	end)
	-- When
	world:fire("PLAYER_ENTERING_WORLD", true, false)
	-- Then
	A.eq(seen, {
		{ "first", "PLAYER_ENTERING_WORLD", true, false },
		{ "second", "PLAYER_ENTERING_WORLD", true },
	})
end)

test("given_an_addon_already_loaded_when_waiting_for_it_then_the_callback_runs_immediately", function()
	-- Given
	local _, ns = loaded()
	local ran = 0
	-- When
	ns:WhenLoaded("Blizzard_EditMode", function()
		ran = ran + 1
	end)
	-- Then
	A.eq(ran, 1)
end)

test("given_an_addon_not_loaded_yet_when_it_loads_twice_then_the_callback_runs_once", function()
	-- Given
	local world = wow.new()
	local ns = world:loadAddon({ blizzardFirst = false })
	local ran = 0
	ns:WhenLoaded("Blizzard_EditMode", function()
		ran = ran + 1
	end)
	A.eq(ran, 0, "not before the addon loads")
	-- When
	world:loadBlizzardAddon("Blizzard_EditMode")
	world:fire("ADDON_LOADED", "Blizzard_EditMode")
	-- Then
	A.eq(ran, 1)
end)

test("given_an_account_layout_when_getting_the_layout_key_then_it_is_type_and_name", function()
	-- Given
	local world, ns = loaded()
	-- When
	local key = ns:GetLayoutKey()
	-- Then
	A.eq(key, tostring(world.Enum.EditModeLayoutType.Account) .. ":Main")
end)

test("given_a_character_layout_when_getting_the_layout_key_then_it_includes_the_character_and_realm", function()
	-- Given
	local world = wow.new({ player = "Thrall", realm = "Durotan" })
	world.layout.layoutType = world.Enum.EditModeLayoutType.Character
	world.layout.layoutName = "Raid"
	local ns = world:loadAddon()
	-- When
	local key = ns:GetLayoutKey()
	-- Then
	A.eq(key, tostring(world.Enum.EditModeLayoutType.Character) .. ":Raid:Thrall-Durotan")
end)

test("given_edit_mode_not_loaded_when_getting_layout_storage_then_there_is_none", function()
	-- Given
	local world = wow.new()
	local ns = world:loadAddon({ blizzardFirst = false })
	-- When
	local key, layout = ns:GetLayoutKey(), ns:GetLayoutDB(true)
	-- Then
	A.isNil(key)
	A.isNil(layout)
end)

test("given_no_storage_for_the_layout_when_reading_without_create_then_nothing_is_written", function()
	-- Given
	local world, ns = loaded()
	-- When
	local layout = ns:GetLayoutDB(false)
	-- Then
	A.isNil(layout)
	A.eq(world:saved().layouts, {})
end)

test("given_no_storage_for_the_layout_when_reading_with_create_then_one_table_per_layout_is_kept", function()
	-- Given
	local world, ns = loaded()
	-- When
	local first = ns:GetLayoutDB(true)
	local second = ns:GetLayoutDB(true)
	world:switchLayout("Other")
	local other = ns:GetLayoutDB(true)
	-- Then
	A.truthy(first == second, "same table for the same layout")
	A.truthy(first ~= other, "a different table for another layout")
	A.eq(world:saved().layouts, { [ns:GetLayoutKey()] = {}, ["1:Main"] = {} })
end)

test("given_the_addon_when_it_prints_then_the_message_has_the_addon_prefix", function()
	-- Given
	local world, ns = loaded()
	-- When
	ns:Print("hello", 1)
	-- Then
	A.eq(world.printed, { "|cff66ccffTinyTweaks|r: hello 1" })
end)

test("given_work_queued_in_combat_when_combat_ends_then_each_pair_runs_once_in_queue_order", function()
	-- Given
	local world, ns = loaded()
	local ran = {}
	local function record(arg)
		ran[#ran + 1] = arg
	end
	world:setCombat(true)
	ns:RunAfterCombat(record, "a")
	ns:RunAfterCombat(record, "b")
	ns:RunAfterCombat(record, "a")
	-- When
	world:setCombat(false)
	-- Then
	A.eq(ran, { "a", "b" })
end)

test("given_queued_work_ran_when_combat_ends_again_then_nothing_runs_twice", function()
	-- Given
	local world, ns = loaded()
	local count = 0
	world:setCombat(true)
	ns:RunAfterCombat(function()
		count = count + 1
	end, "x")
	world:setCombat(false)
	-- When
	world:setCombat(true)
	world:setCombat(false)
	-- Then
	A.eq(count, 1)
end)

test("given_registered_system_frames_when_iterating_them_then_existing_and_later_frames_are_visited", function()
	-- Given
	local world, ns = loaded()
	local first = world:addSystemFrame(wow.frames.target())
	local seen = {}
	-- When
	ns:ForEachSystemFrame(function(frame)
		seen[frame] = (seen[frame] or 0) + 1
	end)
	local later = world:addSystemFrame(wow.frames.focus())
	-- Then
	A.eq(seen[first], 1, "an already registered frame is visited once")
	A.eq(seen[later], 1, "a frame registered later is visited once")
end)

test("given_a_module_that_fails_to_start_when_the_addon_loads_then_the_error_is_reported_and_the_others_start", function()
	-- Given
	local world = wow.new()
	local function brokenModule(_, ns)
		table.insert(ns.modules, {
			Init = function()
				error("broken module")
			end,
		})
	end
	-- When
	world:loadAddon({ replace = { ["src/features/EditModeFineTune/EditModeFineTune.lua"] = brokenModule } })
	-- Then
	local errors = world:takeErrors()
	A.eq(#errors, 1)
	A.truthy(errors[1]:find("broken module", 1, true), errors[1])
	A.truthy(world:settingCheckbox("General", "Show minimap button"), "the last module started")
end)

test("given_a_handler_that_fails_when_its_event_fires_then_the_error_is_reported_and_the_next_handler_runs", function()
	-- Given
	local world, ns = loaded()
	local ran = 0
	ns:On("PLAYER_ENTERING_WORLD", function()
		error("broken handler")
	end)
	ns:On("PLAYER_ENTERING_WORLD", function()
		ran = ran + 1
	end)
	-- When
	world:fire("PLAYER_ENTERING_WORLD")
	-- Then
	A.eq(ran, 1)
	A.eq(#world:takeErrors(), 1)
end)

test("given_queued_work_that_fails_when_combat_ends_then_the_error_is_reported_and_the_rest_runs", function()
	-- Given
	local world, ns = loaded()
	local ran = {}
	world:setCombat(true)
	ns:RunAfterCombat(function()
		error("broken work")
	end, "x")
	ns:RunAfterCombat(function(arg)
		ran[#ran + 1] = arg
	end, "y")
	-- When
	world:setCombat(false)
	-- Then
	A.eq(ran, { "y" })
	A.eq(#world:takeErrors(), 1)
end)

test("given_typed_text_when_parsed_then_only_plain_decimal_numbers_are_read", function()
	-- Given
	local _, ns = loaded()
	local cases = {
		["12"] = 12, ["-3.5"] = -3.5, ["+4"] = 4, [" 1 200 "] = 1200, ["87,5"] = 87.5, ["90%"] = 90, [".5"] = 0.5, ["5."] = 5,
		[""] = false, ["abc"] = false, ["-"] = false, ["."] = false, ["1.2.3"] = false,
		["inf"] = false, ["-inf"] = false, ["nan"] = false, ["0x10"] = false, ["1e9"] = false,
	}
	for text, expected in pairs(cases) do
		-- When / Then
		A.eq(ns.ParseNumber(text) or false, expected, '"' .. text .. '"')
	end
end)

-- A module of the test's own with account-wide settings, loaded in place of a TOC file.
local function withSettings(saved)
	local world = wow.new({ saved = saved and { TinyTweaksDB = saved } })
	local get, set
	world:loadAddon({ replace = { ["src/features/ItemGlow/ItemGlow.lua"] = function(_, ns)
		get, set = ns.AccountSettings("sample", { on = true, extra = false, size = 5 })
	end } })
	return world, get, set
end

test("given_nothing_stored_when_reading_account_settings_then_they_are_at_their_defaults", function()
	-- Given / When
	local world, get = withSettings()
	-- Then
	A.eq({ get("on"), get("extra"), get("size") }, { true, false, 5 })
	A.isNil(world:saved().sample)
end)

test("given_account_settings_when_they_change_then_only_what_differs_from_the_defaults_is_stored", function()
	-- Given
	local world, get, set = withSettings()
	-- When
	set("on", false)
	set("extra", true)
	set("size", 8)
	-- Then
	A.eq({ get("on"), get("extra"), get("size") }, { false, true, 8 })
	A.eq(world:saved().sample, { on = false, extra = true, size = 8 })
	-- And back at a default nothing is stored for it
	set("on", true)
	set("size", 5)
	A.eq(world:saved().sample, { extra = true })
	set("extra", false)
	A.isNil(world:saved().sample)
end)

test("given_defaults_stored_by_an_earlier_version_when_the_addon_loads_then_they_are_dropped", function()
	-- Given / When
	local world, get = withSettings({ sample = { on = true, size = 8 }, layouts = {} })
	local onlyDefaults = withSettings({ sample = { on = true }, layouts = {} })
	-- Then
	A.eq(world:saved().sample, { size = 8 })
	A.eq({ get("on"), get("size") }, { true, 8 })
	A.isNil(onlyDefaults:saved().sample)
end)
