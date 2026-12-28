-- Options: the TinyTweaks page in the game's AddOns settings and the minimap button that opens it.

local wow = require("emulator.wow")
local A = require("support.assert")

local RECORDER = "!TinyTweaksDev"

local function setup(opts)
	opts = opts or {}
	local world = wow.new({ saved = opts.saved })
	if opts.recorder then
		world:installAddon(RECORDER, opts.recorder)
	end
	world:loadAddon()
	return world
end

local function reload(world, opts)
	opts = opts or {}
	opts.saved = { TinyTweaksDB = wow.deepcopy(world:saved()) }
	return setup(opts)
end

local function page(world)
	return world:openSettings("TinyTweaks")
end

-- Page and button ------------------------------------------------------------------------------

test("given_the_addon_when_loaded_then_a_tinytweaks_page_under_addons_settings_opens_the_settings_window", function()
	-- Given
	local world = setup()
	A.eq(#world.addonCategories, 1)
	A.eq(world.addonCategories[1]:GetName(), "TinyTweaks")
	local p = page(world)
	A.truthy(world:findText(p, "TinyTweaks"))
	A.truthy(world:findText(p, "Version " .. wow.tocField("Version")))
	-- When
	world:click(world:findButton(p, "Open Settings"))
	-- Then: the window, above the settings panel
	local window = world:settingsWindow()
	A.truthy(window:IsVisible())
	A.eq(window.TitleContainer.TitleText:GetText(), "TinyTweaks")
	A.eq(window:GetFrameStrata(), "DIALOG")
end)

test("given_the_minimap_button_when_clicked_then_the_settings_window_opens_and_a_second_click_closes_it", function()
	-- Given
	local world = setup()
	local button = world:minimapButton()
	-- When / Then
	world:click(button)
	A.truthy(world:settingsWindow():IsVisible())
	A.falsy(world.settingsPanel:IsShown(), "the game's settings stay closed")
	world:click(button)
	A.falsy(world:settingsWindow():IsShown())
end)

test("given_combat_when_the_minimap_button_is_clicked_then_the_settings_window_opens_and_works", function()
	-- Given
	local world = setup()
	world:setCombat(true)
	-- When
	world:click(world:minimapButton())
	world:click(world:findKind(world:settingRow("Combat", "Show threat meter"), "CheckButton"))
	-- Then: no blocked action or error (the emulator would record one)
	A.truthy(world:settingsWindow():IsVisible())
	A.eq(world:saved().threatMeter, { enabled = false })
	A.eq(world.uiErrors, {})
end)

test("given_the_minimap_button_when_hovered_then_the_tooltip_says_what_it_does", function()
	-- Given
	local world = setup()
	-- When
	local lines = world:hover(world:minimapButton())
	-- Then
	A.eq(lines, { "TinyTweaks", "Click to open or close settings. Drag to move." })
end)

test("given_no_saved_position_when_loaded_then_the_button_sits_on_the_minimap_edge_at_the_bottom_left", function()
	-- Given / When
	local world = setup()
	-- Then
	local button = world:minimapButton()
	A.truthy(button:IsVisible())
	local angle, distance = world:minimapAngle(button)
	A.near(angle, 225, 0.01)
	A.near(distance, 75, 0.01)
	A.isNil(world:saved().minimap)
end)

test("given_the_button_when_dragged_around_the_minimap_then_it_follows_and_keeps_its_place_after_reload", function()
	-- Given
	local world = setup()
	-- When
	world:dragAroundMinimap(world:minimapButton(), 30)
	-- Then
	A.near((world:minimapAngle(world:minimapButton())), 30, 0.01)
	A.eq(world:saved().minimap, { angle = 30 })
	local after = reload(world)
	local angle, distance = after:minimapAngle(after:minimapButton())
	A.near(angle, 30, 0.01)
	A.near(distance, 75, 0.01)
end)

test("given_a_scaled_minimap_when_the_button_is_dragged_then_the_angle_follows_the_cursor", function()
	-- Given
	local world = setup()
	world:state(world.minimap).scale = 1.5
	-- When
	world:dragAroundMinimap(world:minimapButton(), 120)
	-- Then
	A.near((world:minimapAngle(world:minimapButton())), 120, 0.01)
end)

test("given_the_button_when_dropped_back_at_its_default_place_then_nothing_is_stored", function()
	-- Given
	local world = setup()
	world:dragAroundMinimap(world:minimapButton(), 30)
	-- When
	world:dragAroundMinimap(world:minimapButton(), 225)
	-- Then
	A.isNil(world:saved().minimap)
	A.near((world:minimapAngle(world:minimapButton())), 225, 0.01)
end)

test("given_show_minimap_button_when_unchecked_then_the_button_hides_and_stays_hidden_after_reload", function()
	-- Given
	local world = setup()
	local show = world:findKind(world:settingRow("General", "Show minimap button"), "CheckButton")
	A.truthy(show:GetChecked())
	-- When
	world:click(show)
	-- Then
	A.falsy(world:minimapButton():IsShown())
	A.eq(world:saved().minimap, { hide = true })
	local after = reload(world)
	A.falsy(after:minimapButton():IsShown())
	A.falsy(after:findKind(after:settingRow("General", "Show minimap button"), "CheckButton"):GetChecked())
end)

test("given_a_hidden_button_when_show_minimap_button_is_checked_then_it_returns_and_nothing_is_stored", function()
	-- Given
	local world = setup({ saved = { TinyTweaksDB = { layouts = {}, minimap = { hide = true } } } })
	-- When
	world:click(world:findKind(world:settingRow("General", "Show minimap button"), "CheckButton"))
	-- Then
	A.truthy(world:minimapButton():IsShown())
	A.isNil(world:saved().minimap)
end)

-- Window ---------------------------------------------------------------------------------------

-- The window's tab names, in order: the buttons of its TabSystemTemplate frame.
local function tabNames(world)
	local window = world:openTinyTweaks()
	for _, obj in ipairs(world:descendants(window)) do
		if obj.AddTab then
			local names = {}
			for i, tab in ipairs(world:state(obj).children) do
				names[i] = tab:GetText()
			end
			return names
		end
	end
end

test("given_the_addon_loaded_when_the_settings_were_never_opened_then_the_window_isnt_built", function()
	-- Given / When
	local world = setup()
	-- Then
	A.isNil(world:settingsWindow())
end)

test("given_the_settings_window_when_opened_then_its_tabs_are_general_combat_map_and_quests_and_items_with_general_selected", function()
	-- Given
	local world = setup()
	-- When
	local window = world:openTinyTweaks()
	-- Then
	A.eq(tabNames(world), { "General", "Combat", "Map & Quests", "Items" })
	A.falsy(world:findButton(window, "General"):IsEnabled(), "General is the selected tab")
	A.truthy(world:findText(window, "Show minimap button"):IsVisible())
	A.falsy(world:findText(window, "Show threat meter"):IsVisible())
end)

test("given_the_recorder_installed_when_the_settings_window_opens_then_it_has_a_debug_tab_last", function()
	-- Given / When
	local world = setup({ recorder = { enabled = true, loaded = true } })
	-- Then
	A.eq(tabNames(world), { "General", "Combat", "Map & Quests", "Items", "Debug" })
end)

test("given_every_tab_shown_when_the_settings_window_opens_then_the_tabs_end_within_its_right_edge", function()
	-- Given
	local world = setup({ recorder = { enabled = true, loaded = true } })
	-- When
	local window = world:openTinyTweaks()
	-- Then: tabs are 1 apart, and the last one's art reaches 7 past it (TabSystemTemplates.xml)
	local names = tabNames(world)
	local row = world:state(world:findButton(window, names[1])).parent
	local right = select(4, row:GetPoint(1)) + #names - 1 + 7
	for _, name in ipairs(names) do
		right = right + world:findButton(window, name):GetWidth()
	end
	A.eq(#names, 5)
	A.truthy(right <= window:GetWidth(), "tabs end at " .. right)
end)

test("given_a_tab_picked_when_the_window_is_closed_and_opened_again_then_it_is_still_on_that_tab", function()
	-- Given
	local world = setup()
	world:openTinyTweaks("Combat")
	world:closeTinyTweaks()
	-- When
	local window = world:openTinyTweaks()
	-- Then
	A.truthy(world:findText(window, "Show threat meter"):IsVisible())
end)

test("given_the_window_open_when_escape_is_pressed_then_it_closes_and_the_game_menu_stays_closed", function()
	-- Given
	local world = setup()
	world:openTinyTweaks()
	-- When
	local closed = world:pressEscape()
	-- Then
	A.truthy(closed)
	A.falsy(world:settingsWindow():IsShown())
	A.falsy(world.gameMenuShown)
	-- And the next Escape opens the game menu as usual
	A.falsy(world:pressEscape())
	A.truthy(world.gameMenuShown)
end)

test("given_combat_when_escape_is_pressed_with_the_window_open_then_it_closes", function()
	-- Given
	local world = setup()
	world:setCombat(true)
	world:openTinyTweaks()
	-- When
	world:pressEscape()
	-- Then
	A.falsy(world:settingsWindow():IsShown())
end)

test("given_the_window_open_when_its_close_button_is_clicked_then_it_closes", function()
	-- Given
	local world = setup()
	local window = world:openTinyTweaks()
	local close
	for _, child in ipairs(world:state(window).children) do
		local _, _, relativePoint = child:GetPoint(1)
		if world:state(child).kind == "Button" and relativePoint == "TOPRIGHT" then
			close = child
		end
	end
	-- When
	world:click(close)
	-- Then
	A.falsy(window:IsShown())
end)

local function windowOffset(world)
	local point, relativeTo, relativePoint, x, y = world:settingsWindow():GetPoint(1)
	A.eq({ point, relativeTo, relativePoint }, { "CENTER", world.UIParent, "CENTER" })
	return x, y
end

test("given_the_window_when_dragged_then_it_stays_there_after_reload", function()
	-- Given
	local world = setup()
	local window = world:openTinyTweaks()
	-- When
	world:dragFrame(window, 300, -120)
	-- Then
	A.eq({ windowOffset(world) }, { 300, -120 })
	A.eq(world:saved().window, { x = 300, y = -120 })
	local after = reload(world)
	after:openTinyTweaks()
	A.eq({ windowOffset(after) }, { 300, -120 })
end)

test("given_combat_when_the_window_is_dragged_then_it_moves", function()
	-- Given
	local world = setup()
	world:setCombat(true)
	local window = world:openTinyTweaks()
	-- When
	world:dragFrame(window, -50, 40)
	-- Then
	A.eq({ windowOffset(world) }, { -50, 40 })
end)

test("given_a_moved_window_when_reset_is_clicked_then_it_returns_to_the_middle_and_nothing_is_stored", function()
	-- Given
	local world = setup()
	world:dragFrame(world:openTinyTweaks(), 300, -120)
	local reset = world:findButton(world:settingRow("General", "Window position"), "Reset")
	A.truthy(reset:IsEnabled())
	-- When
	world:click(reset)
	-- Then
	A.eq({ windowOffset(world) }, { 0, 0 })
	A.isNil(world:saved().window)
	A.falsy(reset:IsEnabled())
end)

test("given_the_window_in_the_middle_when_reset_is_hovered_then_it_is_disabled_and_says_why", function()
	-- Given
	local world = setup()
	-- When
	local reset = world:findButton(world:settingRow("General", "Window position"), "Reset")
	-- Then
	A.falsy(reset:IsEnabled())
	A.eq(world:hover(reset), { "Window position", "Puts this window back in the middle of the screen.",
		"The window is in the middle of the screen." })
end)

test("given_a_number_setting_when_its_slider_or_steppers_are_hovered_then_they_show_its_tooltip", function()
	-- Given
	local world = setup()
	local slider = world:findSlider(world:settingRow("Combat", "Width"))
	-- When / Then: the template's parts cover it, so each shows the tooltip
	for _, part in ipairs({ slider.Slider, slider.Back, slider.Forward }) do
		A.eq(world:hover(part)[1], "Width")
	end
end)

test("given_a_moved_window_when_dragged_back_to_the_middle_then_nothing_is_stored", function()
	-- Given
	local world = setup()
	local window = world:openTinyTweaks()
	world:dragFrame(window, 300, -120)
	-- When
	world:dragFrame(window, -300, 120)
	-- Then
	A.isNil(world:saved().window)
end)

-- Resets ---------------------------------------------------------------------------------------

-- Saved data with something changed on every tab and in Edit Mode.
local function changed()
	return { TinyTweaksDB = {
		layouts = { ["1:Mine"] = { groupGrid = { enabled = true, columns = 3, order = "across",
			corner = "TOPLEFT", hSpacing = 0, vSpacing = 0 } } },
		minimap = { hide = true, angle = 30 },
		window = { x = 300, y = -120 },
		threatMeter = { enabled = false, side = "LEFT", padding = 10, rows = 3, width = 200, pets = false, roles = false },
		petFrame = { buffs = false, castBar = false, barAbove = true, perRow = 4, iconSize = 20, spacing = 5,
			barWidth = 150, barGap = 8, padding = 6 },
		questTracker = { compact = false, completed = false, count = false, scroll = false, zones = true, collapsed = { Westfall = true } },
		waypointMarker = { show = false, hideWithin = 0 },
		itemGlow = { show = false },
		lootInfo = { show = false, icons = false, onePrice = false, tooltip = false, bind = false, type = false, level = false, price = false },
	} }
end

local function sectionReset(world, tab, title)
	local section = world:settingRow(tab, title)
	return world:findButton(section, "Reset") or world:findButton(section, "Confirm?")
end

local function tabReset(world, tab)
	local window = world:openTinyTweaks(tab)
	for _, obj in ipairs(world:descendants(window)) do
		if world:state(obj).kind == "Button" and obj:IsVisible() and world:state(obj).scripts.OnEnter
			and world:hover(obj)[1] == "Reset " .. tab then
			return obj
		end
	end
end

local function resetAll(world)
	return world:findKind(world:settingRow("General", "Reset all settings"), "Button")
end

local function confirm(world, button)
	world:click(button)
	world:click(button)
end

test("given_changed_settings_when_a_section_is_reset_then_only_that_section_returns_to_its_defaults", function()
	-- Given
	local world = setup({ saved = changed() })
	local rows = world:findKind(world:settingRow("Combat", "Rows"), "EditBox")
	A.eq(rows:GetText(), "3")
	-- When
	confirm(world, sectionReset(world, "Combat", "Threat Meter"))
	-- Then
	local expected = changed().TinyTweaksDB
	expected.threatMeter = nil
	A.eq(world:saved(), expected)
	A.eq(rows:GetText(), "5")
	A.truthy(world:settingCheckbox("Combat", "Show threat meter"):GetChecked())
end)

test("given_changed_settings_when_a_tab_is_reset_then_only_its_sections_return_to_their_defaults", function()
	-- Given
	local world = setup({ saved = changed() })
	-- When
	confirm(world, tabReset(world, "Combat"))
	-- Then
	local expected = changed().TinyTweaksDB
	expected.threatMeter, expected.petFrame = nil, nil
	A.eq(world:saved(), expected)
end)

test("given_changed_settings_when_the_general_tab_is_reset_then_the_minimap_button_and_the_window_return_too", function()
	-- Given
	local world = setup({ saved = changed() })
	-- When
	confirm(world, tabReset(world, "General"))
	-- Then
	local expected = changed().TinyTweaksDB
	expected.minimap, expected.window = nil, nil
	A.eq(world:saved(), expected)
	A.truthy(world:minimapButton():IsShown())
	A.near((world:minimapAngle(world:minimapButton())), 225, 0.01)
	A.eq({ windowOffset(world) }, { 0, 0 })
end)

test("given_every_setting_changed_when_all_are_reset_then_only_edit_mode_data_is_left", function()
	-- Given
	local world = setup({ saved = changed() })
	-- When
	confirm(world, resetAll(world))
	-- Then
	A.eq(world:saved(), { layouts = changed().TinyTweaksDB.layouts })
	A.falsy(resetAll(world):IsEnabled())
end)

test("given_combat_when_all_settings_are_reset_then_nothing_is_blocked", function()
	-- Given
	local world = setup({ saved = changed() })
	world:setCombat(true)
	-- When
	confirm(world, resetAll(world))
	-- Then: no blocked action or error (the emulator would record one)
	A.eq(world:saved(), { layouts = changed().TinyTweaksDB.layouts })
end)

test("given_a_reset_clicked_once_when_no_second_click_follows_in_time_then_nothing_is_reset", function()
	-- Given
	local world = setup({ saved = changed() })
	local reset = sectionReset(world, "Combat", "Threat Meter")
	world:click(reset)
	A.eq(reset:GetText(), "Confirm?")
	A.eq(world:saved(), changed().TinyTweaksDB)
	-- When: the timer runs out
	world:nextFrame()
	-- Then: the next click asks again
	A.eq(reset:GetText(), "Reset")
	world:click(reset)
	A.eq(world:saved(), changed().TinyTweaksDB)
end)

test("given_a_reset_waiting_for_its_second_click_when_another_reset_is_clicked_then_the_first_is_called_off", function()
	-- Given
	local world = setup({ saved = changed() })
	local threat = sectionReset(world, "Combat", "Threat Meter")
	local pet = sectionReset(world, "Combat", "Pet Frame")
	world:click(threat)
	-- When
	world:click(pet)
	-- Then
	A.eq(threat:GetText(), "Reset")
	A.eq(pet:GetText(), "Confirm?")
	A.eq(world:saved(), changed().TinyTweaksDB)
end)

test("given_a_reset_waiting_for_its_second_click_when_the_tab_changes_then_it_is_called_off", function()
	-- Given
	local world = setup({ saved = changed() })
	world:click(resetAll(world))
	-- When
	world:openTinyTweaks("Combat")
	-- Then
	A.eq(resetAll(world):GetText(), "Reset All")
	A.eq(world:saved(), changed().TinyTweaksDB)
end)

test("given_a_new_install_when_the_resets_are_hovered_then_they_are_disabled_and_say_why", function()
	-- Given
	local world = setup()
	for _, reset in ipairs({ sectionReset(world, "Combat", "Threat Meter"), tabReset(world, "Combat"), resetAll(world) }) do
		-- When
		local lines = world:hover(reset)
		-- Then
		A.falsy(reset:IsEnabled())
		A.eq(lines[3], "Everything is at its default.")
	end
end)

test("given_a_default_setting_when_it_is_changed_then_its_resets_become_available", function()
	-- Given
	local world = setup()
	-- When
	world:click(world:settingCheckbox("Combat", "Show threat meter"))
	-- Then
	A.truthy(sectionReset(world, "Combat", "Threat Meter"):IsEnabled())
	A.falsy(sectionReset(world, "Combat", "Pet Frame"):IsEnabled())
	A.truthy(tabReset(world, "Combat"):IsEnabled())
	A.truthy(resetAll(world):IsEnabled())
end)

test("given_the_open_window_when_the_minimap_button_is_dragged_then_reset_all_becomes_available", function()
	-- Given
	local world = setup()
	local reset = resetAll(world)
	A.falsy(reset:IsEnabled())
	-- When
	world:dragAroundMinimap(world:minimapButton(), 30)
	-- Then
	A.truthy(reset:IsEnabled())
end)

test("given_the_recorder_enabled_when_all_settings_are_reset_then_debug_recording_stays_and_its_tab_has_no_reset", function()
	-- Given
	local world = setup({ saved = changed(), recorder = { enabled = true, loaded = true } })
	-- When
	confirm(world, resetAll(world))
	-- Then
	A.truthy(world.addons[RECORDER].enabled)
	A.isNil(tabReset(world, "Debug"))
end)

-- Every setting a module adds has to say what a reset puts it back to.
test("given_a_new_install_when_settings_are_declared_then_each_is_at_its_declared_default", function()
	-- Given / When
	local world = setup()
	-- Then
	for _, section in ipairs(world.ns.settingsSections) do
		for _, control in ipairs(section.controls) do
			if control.kind ~= "button" then
				A.eq(control.default, control.get(), control.label)
			end
		end
	end
end)

-- Debug ----------------------------------------------------------------------------------------

local function debugBox(world)
	return world:findKind(world:settingRow("Debug", "Record debug sessions"), "CheckButton")
end

local function reloadButton(world)
	return world:findButton(world:settingRow("Debug", "Apply"), "Reload UI")
end

test("given_the_recorder_running_when_the_debug_tab_opens_then_debug_recording_is_checked_with_nothing_to_reload", function()
	-- Given / When
	local world = setup({ recorder = { enabled = true, loaded = true } })
	-- Then
	A.truthy(debugBox(world):GetChecked())
	A.falsy(reloadButton(world):IsEnabled())
	A.eq(world:hover(reloadButton(world))[3], "Nothing to apply.")
end)

test("given_the_recorder_running_when_debug_recording_is_unchecked_then_it_is_disabled_taint_logging_stops_and_a_reload_is_offered", function()
	-- Given
	local world = setup({ recorder = { enabled = true, loaded = true } })
	world.cvars.taintLog = "1"
	-- When
	world:click(debugBox(world))
	-- Then
	A.falsy(world.addons[RECORDER].enabled)
	A.eq(world.cvars.taintLog, "0")
	A.truthy(reloadButton(world):IsEnabled())
end)

test("given_the_recorder_disabled_when_debug_recording_is_checked_then_it_is_enabled_and_a_reload_is_offered", function()
	-- Given
	local world = setup({ recorder = { enabled = false } })
	A.falsy(debugBox(world):GetChecked())
	-- When
	world:click(debugBox(world))
	-- Then
	A.truthy(world.addons[RECORDER].enabled)
	A.truthy(reloadButton(world):IsEnabled())
	-- And unchecking returns to what is loaded, so nothing needs a reload
	world:click(debugBox(world))
	A.falsy(reloadButton(world):IsEnabled())
end)

test("given_a_pending_debug_change_when_reload_ui_is_clicked_then_the_ui_reloads", function()
	-- Given
	local world = setup({ recorder = { enabled = false } })
	world:click(debugBox(world))
	-- When
	world:click(reloadButton(world))
	-- Then
	A.eq(world.reloads, 1)
end)

test("given_debug_recording_unchecked_when_the_addon_list_closes_without_okay_then_the_change_stays", function()
	-- Given
	local world = setup({ recorder = { enabled = true, loaded = true } })
	world:click(debugBox(world))
	-- When
	world:closeAddonList(false)
	-- Then
	A.falsy(world.addons[RECORDER].enabled)
end)

test("given_the_recorder_toggled_in_the_addon_list_when_the_window_is_opened_again_then_it_shows_the_new_state", function()
	-- Given
	local world = setup({ recorder = { enabled = true, loaded = true } })
	world:openTinyTweaks("Debug")
	world:closeTinyTweaks()
	world.addons[RECORDER].enabled = false
	-- When
	world:click(world:minimapButton())
	-- Then
	A.falsy(debugBox(world):GetChecked())
	A.truthy(reloadButton(world):IsEnabled())
end)

-- Missing capabilities ------------------------------------------------------------------------

test("given_a_client_without_the_settings_api_when_loaded_then_there_is_no_page_but_the_button_opens_the_window", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "Settings", nil)
	-- When
	world:loadAddon()
	world:click(world:minimapButton())
	-- Then
	A.eq(#world.addonCategories, 0)
	A.truthy(world:settingsWindow():IsVisible())
end)
