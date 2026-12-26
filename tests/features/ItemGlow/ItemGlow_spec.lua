-- ItemGlow: a glow in the item's quality color inside the border Blizzard draws on item icons, from
-- a setting on the Items tab.

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.ItemGlow.helpers")

local LABEL = "Show quality glow"

local function setup(opts)
	local world = wow.new(opts or { saved = wow.featuresOff() })
	world:loadAddon()
	return world
end

local function toggle(world)
	world:click(world:settingCheckbox("Items", LABEL))
	world:closeTinyTweaks()
end

local function glowing(world, button)
	local glow = H.addonTexture(world, button)
	return glow ~= nil and glow:IsShown()
end

local function item(world, quality)
	local button = world:addItemButton()
	world:setItemQuality(button, quality)
	return button
end

test("given_the_glow_off_when_a_rare_item_shows_then_nothing_is_added_to_its_button", function()
	-- Given
	local world = setup()
	-- When
	local button = item(world, "Rare")
	-- Then
	A.isNil(H.addonTexture(world, button))
end)

test("given_a_new_install_when_a_rare_item_shows_then_it_glows_and_nothing_is_stored", function()
	-- Given
	local world = setup({})
	-- When
	local button = item(world, "Rare")
	-- Then
	A.truthy(glowing(world, button))
	A.truthy(world:settingCheckbox("Items", LABEL):GetChecked())
	A.isNil(world:saved().itemGlow)
end)

test("given_the_glow_on_when_a_rare_item_shows_then_it_glows_in_the_borders_color", function()
	-- Given
	local world = setup()
	toggle(world)
	-- When
	local button = item(world, "Rare")
	-- Then
	A.truthy(glowing(world, button))
	A.eq({ H.addonTexture(world, button):GetVertexColor() }, { button.IconBorder:GetVertexColor() })
end)

-- Held by two corners of the border, the glow has the border's size at any time, whatever Blizzard makes it.
test("given_icons_of_any_size_when_they_glow_then_the_glow_stays_inside_the_border", function()
	-- Given
	local world = setup()
	toggle(world)
	for name, button in pairs({ bag = world:addItemButton(), large = world:addItemButton(nil, 74),
		reward = world:addRewardButton() }) do
		-- When
		world:setItemQuality(button, "Rare")
		-- Then
		local glow, border = H.addonTexture(world, button), button.IconBorder
		A.eq(glow:GetNumPoints(), 2, name)
		A.eq({ glow:GetPoint(1) }, { "TOPLEFT", border, "TOPLEFT", 1, -1 }, name)
		A.eq({ glow:GetPoint(2) }, { "BOTTOMRIGHT", border, "BOTTOMRIGHT", -1, 1 }, name)
	end
end)

test("given_the_glow_on_when_poor_and_common_items_show_then_they_dont_glow", function()
	-- Given
	local world = setup()
	toggle(world)
	-- When / Then
	A.falsy(glowing(world, item(world, "Poor")), "poor")
	A.falsy(glowing(world, item(world, "Common")), "common")
end)

test("given_a_glowing_button_when_its_item_changes_then_the_glow_follows", function()
	-- Given
	local world = setup()
	toggle(world)
	local button = item(world, "Rare")
	-- When / Then
	world:setItemQuality(button, "Epic")
	A.eq({ H.addonTexture(world, button):GetVertexColor() }, { button.IconBorder:GetVertexColor() })
	world:setItemQuality(button, "Common")
	A.falsy(glowing(world, button), "common")
	world:setItemQuality(button, "Uncommon")
	A.truthy(glowing(world, button), "uncommon")
	world:setItemQuality(button, nil)
	A.falsy(glowing(world, button), "empty")
end)

test("given_the_glow_on_when_blizzard_calls_the_buttons_own_method_as_the_merchant_does_then_it_glows", function()
	-- Given
	local world = setup()
	toggle(world)
	local button = world:addItemButton()
	-- When
	world:blizzard(function()
		button:SetItemButtonQuality(world.Enum.ItemQuality.Epic)
	end)
	-- Then
	A.truthy(glowing(world, button))
end)

test("given_a_glowing_button_when_blizzard_hides_or_grays_the_border_itself_then_the_glow_goes", function()
	-- Given
	local world = setup()
	toggle(world)
	local inspect, mail = item(world, "Rare"), item(world, "Rare")
	-- When
	world:blizzard(function()
		inspect.IconBorder:Hide()
		mail.IconBorder:SetVertexColor(0.5, 0.5, 0.5)
	end)
	-- Then
	A.falsy(glowing(world, inspect), "hidden border")
	A.falsy(glowing(world, mail), "gray border")
end)

test("given_items_already_showing_when_the_glow_is_turned_on_off_and_on_then_they_follow_at_once", function()
	-- Given
	local world = setup()
	local rare, common, empty = item(world, "Rare"), item(world, "Common"), world:addItemButton()
	-- When / Then
	toggle(world)
	A.truthy(glowing(world, rare), "on")
	A.falsy(glowing(world, common), "common")
	A.falsy(glowing(world, empty), "empty")
	A.isNil(world:saved().itemGlow)
	toggle(world)
	A.falsy(glowing(world, rare), "off")
	A.eq(world:saved().itemGlow, { show = false })
	world:setItemQuality(rare, "Epic")
	A.falsy(glowing(world, rare), "still off")
	toggle(world)
	A.truthy(glowing(world, rare), "on again")
	A.eq({ H.addonTexture(world, rare):GetVertexColor() }, { rare.IconBorder:GetVertexColor() })
end)

-- An item button's icon is in BORDER and its stack count in ARTWORK at sublevel 0; mail has its icons in ARTWORK.
test("given_the_glow_on_when_an_item_glows_then_the_glow_is_above_the_icon_and_below_the_count_if_it_can_be", function()
	-- Given
	local world = setup()
	toggle(world)
	for name, case in pairs({
		bag = { world:addItemButton(), "ARTWORK" },
		reward = { world:addRewardButton(), "ARTWORK" },
		inbox = { world:addMailButton(), "OVERLAY" },
		attachment = { world:addMailButton(true), "OVERLAY" },
	}) do
		-- When
		world:setItemQuality(case[1], "Rare")
		-- Then
		A.eq({ H.addonTexture(world, case[1]):GetDrawLayer() }, { case[2], -1 }, name)
	end
end)

test("given_the_glow_on_when_the_addon_loads_then_it_doesnt_search_the_clients_frames", function()
	-- Given
	local world = wow.new()
	local searches = 0
	rawset(world.G, "EnumerateFrames", function()
		searches = searches + 1
	end)
	-- When
	world:loadAddon()
	-- Then
	A.eq(searches, 0)
	A.truthy(glowing(world, item(world, "Rare")), "hooked all the same")
end)

test("given_a_forbidden_frame_when_the_glow_is_turned_on_then_it_is_left_alone", function()
	-- Given
	local world = setup()
	local button = item(world, "Rare")
	world:state(button).forbidden = true
	-- When
	toggle(world)
	-- Then
	A.isNil(H.addonTexture(world, button))
end)

test("given_the_glow_on_when_the_ui_reloads_in_combat_then_items_glow", function()
	-- Given
	local world = setup()
	toggle(world)
	local after = wow.new({ saved = { TinyTweaksDB = wow.deepcopy(world:saved()) } })
	after:setCombat(true)
	-- When
	after:loadAddon()
	-- Then
	A.truthy(glowing(after, item(after, "Uncommon")))
end)

test("given_the_glow_setting_when_hovered_then_its_tooltip_says_what_glows", function()
	-- Given
	local world = setup()
	-- When
	local tip = world:hover(world:settingCheckbox("Items", LABEL))
	-- Then
	A.eq(tip[1], LABEL)
	A.contains(tip[2], "uncommon")
end)

test("given_a_client_without_item_borders_when_the_addon_loads_then_there_is_no_setting", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "SetItemButtonBorder", nil)
	-- When
	world:loadAddon()
	-- Then
	A.isNil(world:findText(world:openTinyTweaks(), LABEL))
end)
