-- AddonToggle: /addon, which turns another addon on or off for this character and reloads the UI.

local wow = require("emulator.wow")
local A = require("support.assert")

local function setup(addons)
	local world = wow.new()
	for name, opts in pairs(addons or {}) do
		world:installAddon(name, opts)
	end
	world:loadAddon()
	world:login()
	return world
end

local function assertUnchanged(world, name)
	A.eq(world.reloads, 0, "reloads")
	A.truthy(world.addons[name].enabled, name .. " enabled")
end

test("given_an_enabled_addon_when_toggled_then_it_is_saved_as_disabled_and_the_ui_reloads", function()
	-- Given
	local world = setup({ Questie = { loaded = true }, Auctionator = { loaded = true } })
	-- When
	world:slash("/addon Questie")
	-- Then
	A.eq(world.addons.Questie.saved, false, "Questie")
	A.eq(world.addons.Auctionator.saved, true, "Auctionator")
	A.eq(world.reloads, 1, "reloads")
end)

test("given_a_disabled_addon_when_toggled_then_it_is_saved_as_enabled_and_the_ui_reloads", function()
	-- Given
	local world = setup({ Questie = { enabled = false } })
	-- When
	world:slash("/addon Questie")
	-- Then
	A.eq(world.addons.Questie.saved, true, "Questie")
	A.eq(world.reloads, 1, "reloads")
end)

test("given_other_characters_when_an_addon_is_toggled_then_they_keep_their_state", function()
	for _, enabled in ipairs({ true, false }) do
		-- Given
		local world = setup({ Questie = { enabled = enabled } })
		-- When
		world:slash("/addon Questie")
		-- Then
		A.eq(world.addons.Questie.saved, not enabled, "this character")
		A.eq(world.addons.Questie.savedElsewhere, enabled, "other characters")
	end
end)

test("given_an_addon_disabled_only_on_this_character_when_toggled_then_it_is_enabled", function()
	-- Given
	local world = setup({ Questie = {} })
	world.addons.Questie.enabled = false
	-- When
	world:slash("/addon Questie")
	-- Then
	A.eq(world.addons.Questie.saved, true)
end)

test("given_a_folder_name_in_another_case_or_with_spaces_when_toggled_then_the_addon_is_found", function()
	for command, name in pairs({ ["/addon dbm-core"] = "DBM-Core", ["/ADDON My Addon "] = "My Addon" }) do
		-- Given
		local world = setup({ [name] = {} })
		-- When
		world:slash(command)
		-- Then
		A.eq(world.addons[name].saved, false, name)
	end
end)

test("given_an_unknown_name_when_toggled_then_chat_says_so_and_nothing_changes", function()
	-- Given
	local world = setup({ Questie = {} })
	-- When: part of a name isn't enough
	world:slash("/addon Quest")
	-- Then
	assertUnchanged(world, "Questie")
	A.eq(#world.printed, 1, "messages")
	A.truthy(world.printed[1]:find('There\'s no addon called "Quest".', 1, true), world.printed[1])
end)

test("given_no_name_when_the_command_is_typed_then_chat_explains_it_and_nothing_changes", function()
	-- Given
	local world = setup({ Questie = {} })
	-- When
	world:slash("/addon")
	-- Then
	assertUnchanged(world, "Questie")
	A.eq(#world.printed, 1, "messages")
	A.truthy(world.printed[1]:find("Type /addon", 1, true), world.printed[1])
end)

test("given_tinytweaks_itself_when_toggled_then_chat_says_why_not_and_the_ui_does_not_reload", function()
	-- Given
	local world = setup()
	-- When
	world:slash("/addon tinytweaks")
	-- Then
	A.eq(world.reloads, 0, "reloads")
	A.eq(#world.printed, 1, "messages")
	A.truthy(world.printed[1]:find("can't turn itself off", 1, true), world.printed[1])
end)

test("given_a_client_without_the_addon_calls_when_loading_then_there_is_no_command", function()
	-- Given
	local world = wow.new()
	world.G.C_AddOns.SaveAddOns = nil
	-- When
	world:loadAddon()
	-- Then
	A.falsy(world:slash("/addon Questie"), "TinyTweaks has /addon")
	A.eq(world.errors, {})
end)
