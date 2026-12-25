-- Options: the TinyTweaks page in the game's AddOns settings and the minimap button that opens it.

local wow = require("support.wow")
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
	A.eq(world:saved().threatMeter, { enabled = true })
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
