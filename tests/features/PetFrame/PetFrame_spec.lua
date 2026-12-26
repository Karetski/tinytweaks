-- PetFrame: the pet's buffs and debuffs and a cast bar under Blizzard's pet frame.

local wow = require("emulator.wow")
local A = require("support.assert")

local HOWL = { icon = 132203, startTime = 100, endTime = 110 }
local MARK = { icon = 136078 }
local FRENZY = { icon = 134296, stacks = 3, startTime = 100, endTime = 108 }
local POISON = { icon = 136230, harmful = true }
local FIREBOLT = { name = "Firebolt", icon = 135809, startTime = 100, endTime = 102 }

local function setup(saved)
	local world = wow.new({ saved = saved or wow.featuresOff() })
	world:loadAddon()
	return world
end

local function reload(world)
	return setup({ TinyTweaksDB = wow.deepcopy(world:saved()) })
end

local function toggle(world, label)
	world:click(world:settingCheckbox("Combat", label))
	world:closeTinyTweaks()
end

-- A world with a pet and the named settings on.
local function withPet(...)
	local world = setup()
	for _, label in ipairs({ ... }) do
		toggle(world, label)
	end
	world:setPet({ name = "Fang" })
	return world
end

local BUFFS, CAST_BAR = "Show pet buffs/debuffs", "Show pet cast bar"

-- The addon's frame that holds the buffs and the cast bar.
local function holder(world)
	return world:findAnchoredTo(world.UIParent, world.petFrame, "Frame")
end

-- What each visible aura icon shows, left to right: { icon file, stack count, timer }.
local function buffs(world)
	local out = {}
	for _, obj in ipairs(holder(world) and world:descendants(holder(world)) or {}) do
		if obj:GetObjectType() == "AuraButton" and obj:IsVisible() then
			local parts = world:state(obj)
			out[#out + 1] = { parts.icon:GetTexture(), parts.count:GetText(), world:state(parts.cooldown).timer or false }
		end
	end
	return out
end

local function debuffsAlpha(world)
	return world.petFrame.AuraFrameContainer:GetAlpha()
end

local function castBar(world)
	local bar = holder(world) and world:findKind(holder(world), "StatusBar")
	return bar and bar:IsVisible() and bar or nil
end

local function setBuffs(world, list)
	world:setPetAuras(list)
end

test("given_both_off_when_the_pet_gets_a_buff_and_casts_then_nothing_is_added", function()
	-- Given
	local world = withPet()
	-- When
	setBuffs(world, { HOWL })
	world:startPetCast(FIREBOLT)
	-- Then
	A.isNil(holder(world), "a frame on the pet frame")
end)

test("given_a_new_install_when_the_pet_gets_a_buff_and_casts_then_both_show_and_nothing_is_stored", function()
	-- Given
	local world = setup({})
	world:setPet({ name = "Fang" })
	-- When
	setBuffs(world, { HOWL })
	world:startPetCast(FIREBOLT)
	-- Then
	A.eq(#buffs(world), 1)
	A.truthy(castBar(world), "cast bar")
	A.isNil(world:saved().petFrame, "stored settings")
end)

test("given_pet_buffs_on_when_the_pet_has_buffs_then_each_shows_its_icon_stacks_and_time", function()
	-- Given
	local world = withPet(BUFFS)
	-- When
	setBuffs(world, { HOWL, MARK, FRENZY })
	-- Then
	A.eq(buffs(world), { { 132203, "", { 100, 110 } }, { 136078, "", false }, { 134296, "3", { 100, 108 } } })
	A.isNil(castBar(world), "cast bar")
end)

test("given_buffs_showing_when_some_end_then_the_rest_move_up", function()
	-- Given
	local world = withPet(BUFFS)
	setBuffs(world, { HOWL, MARK })
	-- When
	setBuffs(world, { MARK })
	-- Then
	A.eq(buffs(world), { { 136078, "", false } })
end)

test("given_pet_buffs_on_when_auras_change_in_combat_then_they_still_show", function()
	-- Given: the client refuses aura reads by addon code in combat
	local world = withPet(BUFFS)
	world:setCombat(true)
	-- When
	setBuffs(world, { FRENZY })
	-- Then
	A.eq(buffs(world), { { 134296, "3", { 100, 108 } } })
end)

test("given_the_row_on_when_the_pet_has_debuffs_then_they_follow_the_buffs_and_blizzards_icons_are_invisible", function()
	-- Given
	local world = withPet(BUFFS)
	-- When
	setBuffs(world, { POISON, MARK })
	-- Then
	A.eq(buffs(world), { { 136078, "", false }, { 136230, "", false } })
	A.eq(debuffsAlpha(world), 0, "Blizzard's debuffs")
	-- And turning the row off gives them back
	toggle(world, BUFFS)
	A.eq(debuffsAlpha(world), 1, "Blizzard's debuffs")
end)

test("given_only_the_cast_bar_on_when_the_pet_has_debuffs_then_blizzards_icons_stay", function()
	-- Given
	local world = withPet(CAST_BAR)
	-- When
	setBuffs(world, { POISON })
	-- Then
	A.eq(debuffsAlpha(world), 1, "Blizzard's debuffs")
end)

test("given_the_cast_bar_on_when_the_pet_casts_then_it_fills_until_the_cast_ends", function()
	-- Given
	local world = withPet(CAST_BAR)
	-- When
	world:startPetCast(FIREBOLT)
	-- Then
	local bar = castBar(world)
	A.truthy(world:findText(bar, "Firebolt"), "the spell's name")
	A.eq(world:state(bar).timer, { 100, 102, world.Enum.StatusBarTimerDirection.ElapsedTime })
	world:stopPetCast()
	A.isNil(castBar(world), "cast bar after the cast")
end)

test("given_the_cast_bar_on_when_the_pet_channels_then_it_empties", function()
	-- Given
	local world = withPet(CAST_BAR)
	-- When
	world:startPetCast({ name = "Consume Shadows", icon = 136121, startTime = 100, endTime = 110, channel = true })
	-- Then
	A.eq(world:state(castBar(world)).timer, { 100, 110, world.Enum.StatusBarTimerDirection.RemainingTime })
	world:stopPetCast()
	A.isNil(castBar(world), "cast bar after the channel")
end)

test("given_a_spell_with_hidden_details_when_the_pet_casts_it_then_the_bar_shows_full", function()
	-- Given
	local world = withPet(CAST_BAR)
	-- When
	world:startPetCast({ name = "Firebolt", icon = 135809, startTime = 100, endTime = 102, secret = true })
	-- Then
	local bar = castBar(world)
	A.truthy(world:findText(bar, "Firebolt"), "the spell's name")
	A.eq(bar:GetValue(), 1)
	A.isNil(world:state(bar).timer, "timer")
end)

test("given_a_possessed_creature_when_it_casts_then_blizzards_own_bar_is_left_alone", function()
	-- Given
	local world = setup()
	toggle(world, CAST_BAR)
	world:setPet({ name = "Ogre", possessed = true })
	-- When
	world:startPetCast(FIREBOLT)
	-- Then
	A.isNil(castBar(world), "cast bar")
end)

test("given_both_on_when_the_pet_is_dismissed_and_summoned_again_then_both_hide_and_start_over", function()
	-- Given
	local world = withPet(BUFFS, CAST_BAR)
	setBuffs(world, { HOWL })
	world:startPetCast(FIREBOLT)
	-- When
	world:setPet(nil)
	-- Then
	A.falsy(holder(world):IsVisible(), "shown without a pet")
	world.petAuras, world.petCasting = { MARK }, nil
	world:setPet({ name = "Fang" })
	A.eq(buffs(world), { { 136078, "", false } })
	A.isNil(castBar(world), "cast bar")
end)

test("given_a_pet_with_buffs_when_the_setting_is_turned_on_and_off_then_it_applies_at_once", function()
	-- Given
	local world = withPet()
	setBuffs(world, { HOWL })
	-- When
	toggle(world, BUFFS)
	-- Then
	A.eq(#buffs(world), 1)
	toggle(world, BUFFS)
	A.eq(#buffs(world), 0)
	A.eq(world:saved().petFrame, { buffs = false, castBar = false }, "stored settings")
end)

test("given_both_on_when_reloaded_with_a_pet_then_they_still_show", function()
	-- Given
	local before = withPet(BUFFS, CAST_BAR)
	A.isNil(before:saved().petFrame, "both at their defaults")
	-- When
	local world = reload(before)
	world:setPet({ name = "Fang" })
	setBuffs(world, { HOWL })
	world:startPetCast(FIREBOLT)
	-- Then
	A.eq(#buffs(world), 1)
	A.truthy(castBar(world), "cast bar")
end)

test("given_a_resized_pet_frame_when_edit_mode_closes_then_the_buffs_take_its_scale", function()
	-- Given
	local world = withPet(BUFFS)
	world:blizzard(function()
		world.petFrame:SetScale(1.5)
	end)
	-- When
	world:runScript(world.G.EditModeManagerFrame, "OnHide")
	-- Then
	A.eq(holder(world):GetEffectiveScale(), 1.5)
end)

test("given_only_the_cast_bar_on_when_the_pet_frame_is_resized_then_the_next_cast_takes_its_scale", function()
	-- Given
	local world = withPet(CAST_BAR)
	world:blizzard(function()
		world.petFrame:SetScale(1.5)
	end)
	-- When
	world:startPetCast(FIREBOLT)
	-- Then
	A.eq(holder(world):GetEffectiveScale(), 1.5)
end)

test("given_buffs_showing_when_blizzard_hides_and_shows_the_pet_frame_then_they_follow", function()
	-- Given
	local world = withPet(BUFFS)
	setBuffs(world, { HOWL })
	-- When: the same pet, out of sight
	world:blizzard(function()
		world.petFrame:Hide()
	end)
	-- Then
	A.eq(#buffs(world), 0)
	world:blizzard(function()
		world.petFrame:Show()
	end)
	A.eq(#buffs(world), 1)
end)

test("given_buffs_showing_when_another_pet_takes_the_pets_place_then_its_buffs_show", function()
	-- Given: Blizzard's frame stays shown through the swap
	local world = withPet(BUFFS)
	setBuffs(world, { HOWL })
	world.petAuras = { MARK }
	-- When
	world:setPet({ name = "Bear" })
	-- Then
	A.eq(buffs(world), { { 136078, "", false } })
end)

test("given_a_cast_showing_when_it_is_delayed_then_the_bar_ends_later", function()
	-- Given
	local world = withPet(CAST_BAR)
	world:startPetCast(FIREBOLT)
	world.petCasting = { name = "Firebolt", icon = 135809, startTime = 100.5, endTime = 102.5 }
	-- When
	world:fire("UNIT_SPELLCAST_DELAYED", "pet")
	-- Then
	A.eq(world:state(castBar(world)).timer, { 100.5, 102.5, world.Enum.StatusBarTimerDirection.ElapsedTime })
end)

test("given_both_on_when_buffs_are_turned_off_then_the_cast_bar_takes_their_place", function()
	-- Given
	local world = withPet(BUFFS, CAST_BAR)
	world:startPetCast(FIREBOLT)
	-- When
	toggle(world, BUFFS)
	-- Then
	local _, target = castBar(world):GetPoint(1)
	A.eq(target, holder(world), "what the cast bar hangs from")
end)

-- Sets a number setting on the Combat tab.
local function setNumber(world, label, value)
	world:typeInto(world:findKind(world:settingRow("Combat", label), "EditBox"), tostring(value))
	world:closeTinyTweaks()
end

-- The places of the visible icons, from the container's top left.
local function places(world)
	local out = {}
	for _, obj in ipairs(world:descendants(holder(world))) do
		if obj:GetObjectType() == "AuraButton" and obj:IsVisible() then
			out[#out + 1] = { world:state(obj).x, world:state(obj).y }
		end
	end
	return out
end

local function offsetY(frame)
	local _, _, _, _, y = frame:GetPoint(1)
	return y
end

test("given_the_defaults_when_the_pet_has_many_auras_then_all_show_6_a_row", function()
	-- Given
	local world = withPet(BUFFS)
	local many = {}
	for i = 1, 18 do
		many[i] = { icon = i }
	end
	many[19] = POISON
	-- When
	setBuffs(world, many)
	-- Then
	local at = places(world)
	A.eq(#at, 19)
	A.eq({ at[6], at[7], at[13] }, { { 90, 0 }, { 0, 18 }, { 0, 36 } })
end)

test("given_two_icons_per_row_when_the_pet_has_three_auras_then_the_third_starts_a_row", function()
	-- Given
	local world = withPet(BUFFS)
	setNumber(world, "Icons per row", 2)
	setNumber(world, "Spacing", 5)
	-- When
	setBuffs(world, { HOWL, MARK, POISON })
	-- Then
	A.eq(places(world), { { 0, 0 }, { 21, 0 }, { 0, 21 } })
end)

test("given_the_cast_bar_below_when_showing_then_it_hangs_from_the_last_row", function()
	-- Given
	local world = withPet(BUFFS, CAST_BAR)
	-- When
	world:startPetCast(FIREBOLT)
	-- Then
	local point, target, relativePoint = castBar(world):GetPoint(1)
	A.eq({ point, relativePoint }, { "TOPLEFT", "BOTTOMLEFT" })
	A.eq(target, world:findKind(holder(world), "AuraContainer"))
end)

test("given_the_cast_bar_above_when_chosen_then_the_icons_go_below_it", function()
	-- Given
	local world = withPet(BUFFS, CAST_BAR)
	world:startPetCast(FIREBOLT)
	setNumber(world, "Icon size", 32)
	-- When
	world:click(world:findButton(world:settingRow("Combat", "Cast bar position"), "Above"))
	-- Then
	local container = world:findKind(holder(world), "AuraContainer")
	local barY = offsetY(castBar(world))
	A.truthy(barY > -5, "the cast bar right under the pet frame")
	A.truthy(offsetY(container) * container:GetScale() <= barY - 8, "the icons under the 8 px bar")
	A.eq(world:saved().petFrame.barAbove, true)
end)

test("given_a_cast_bar_width_and_padding_when_set_then_the_bar_takes_them", function()
	-- Given
	local world = withPet(BUFFS, CAST_BAR)
	world:startPetCast(FIREBOLT)
	local bar = castBar(world)
	local width, y = bar:GetWidth(), offsetY(bar)
	-- When
	setNumber(world, "Cast bar width", 150)
	setNumber(world, "Cast bar padding", 10)
	-- Then
	A.eq(bar:GetWidth() - width, 150 - 100)
	A.eq(offsetY(bar) - y, -(10 - 4))
	A.eq({ world:saved().petFrame.barWidth, world:saved().petFrame.barGap }, { 150, 10 })
end)

test("given_a_wider_cast_bar_when_set_then_the_icons_start_further_left_and_the_right_end_stays", function()
	-- Given
	local world = withPet(BUFFS, CAST_BAR)
	local function left()
		local _, _, _, x = holder(world):GetPoint(1)
		return x
	end
	local before = left()
	-- When
	setNumber(world, "Cast bar width", 130)
	-- Then
	A.eq(left(), before - 30)
end)

local function sampleIcons(world)
	local n = 0
	for _, obj in ipairs(world:descendants(holder(world))) do
		local texture = obj:GetObjectType() == "Texture" and obj:IsVisible() and obj:GetTexture()
		if type(texture) == "string" and texture:find("Interface\\Icons\\", 1, true) then
			n = n + 1
		end
	end
	return n
end

test("given_both_on_when_the_settings_open_then_a_sample_shows_until_they_close", function()
	-- Given
	local world = withPet(BUFFS, CAST_BAR)
	setBuffs(world, { HOWL })
	-- When
	world:openTinyTweaks("Combat")
	-- Then
	A.truthy(sampleIcons(world) > 0, "sample icons")
	A.truthy(castBar(world), "sample cast")
	A.eq(#buffs(world), 0, "real icons")
	world:closeTinyTweaks()
	A.eq(sampleIcons(world), 0, "sample icons after closing")
	A.isNil(castBar(world), "sample cast after closing")
	A.eq(#buffs(world), 1, "real icons after closing")
end)

test("given_the_preview_showing_when_combat_starts_then_the_real_auras_show", function()
	-- Given
	local world = withPet(BUFFS, CAST_BAR)
	setBuffs(world, { HOWL })
	world:openTinyTweaks("Combat")
	-- When
	world:setCombat(true)
	-- Then
	A.eq(sampleIcons(world), 0, "sample icons")
	A.isNil(castBar(world), "sample cast")
	A.eq(#buffs(world), 1, "real icons")
	world:setCombat(false)
	A.truthy(sampleIcons(world) > 0, "sample icons after combat")
end)

test("given_the_preview_showing_when_the_pet_casts_then_the_real_cast_shows", function()
	-- Given
	local world = withPet(CAST_BAR)
	world:openTinyTweaks("Combat")
	-- When
	world:startPetCast(FIREBOLT)
	-- Then
	A.truthy(world:findText(castBar(world), "Firebolt"), "the spell's name")
	world:stopPetCast()
	A.isNil(world:findText(castBar(world), "Firebolt"), "the spell's name after the cast")
end)

test("given_no_pet_when_the_settings_open_then_no_sample_shows", function()
	-- Given
	local world = withPet(BUFFS, CAST_BAR)
	world:setPet(nil)
	-- When
	world:openTinyTweaks("Combat")
	-- Then
	A.eq(sampleIcons(world), 0)
	A.isNil(castBar(world))
end)

test("given_a_padding_when_set_then_everything_moves_away_from_the_pet_frame", function()
	-- Given
	local world = withPet(BUFFS)
	local before = offsetY(holder(world))
	-- When
	setNumber(world, "Pet frame padding", 10)
	-- Then
	A.eq(offsetY(holder(world)), before - (10 - 2))
end)

test("given_a_debuff_when_shown_then_it_has_the_games_border_whatever_its_type", function()
	-- Given
	local world = withPet(BUFFS)
	-- When
	setBuffs(world, { POISON })
	-- Then
	for _, obj in ipairs(world:descendants(holder(world))) do
		if obj:GetObjectType() == "AuraButton" and obj:IsVisible() then
			A.truthy(world:state(obj).dispelBorder, "a border")
			A.eq(world:state(obj).dispelOptions.showWithoutDispelType, true)
		end
	end
end)

test("given_the_pet_settings_off_when_the_window_opens_then_their_options_are_disabled", function()
	-- Given
	local world = setup()
	-- When / Then
	for _, label in ipairs({ "Icons per row", "Icon size", "Pet frame padding" }) do
		A.falsy(world:findKind(world:settingRow("Combat", label), "EditBox"):IsEnabled(), label)
	end
	-- And the cast bar's position needs the icons too
	world:click(world:settingCheckbox("Combat", CAST_BAR))
	local above = world:findButton(world:settingRow("Combat", "Cast bar position"), "Above")
	A.falsy(above:IsEnabled(), "Cast bar position")
	world:click(world:settingCheckbox("Combat", BUFFS))
	A.truthy(above:IsEnabled(), "Cast bar position")
end)

test("given_a_client_without_the_aura_container_when_loaded_then_only_the_cast_bar_is_offered", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "CustomAuraContainerGroupDefaultOptions", nil)
	-- When
	world:loadAddon()
	-- Then
	A.truthy(world:settingCheckbox("Combat", CAST_BAR), "cast bar setting")
	A.isNil(world:settingCheckbox("Combat", BUFFS), "buffs setting")
end)

test("given_a_client_without_the_aura_container_when_the_pet_casts_then_the_cast_bar_shows_and_blizzards_debuffs_stay", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "CustomAuraContainerGroupDefaultOptions", nil)
	world:loadAddon()
	world:setPet({ name = "Imp" })
	-- When
	world:startPetCast(FIREBOLT)
	-- Then
	A.truthy(castBar(world), "cast bar")
	A.eq(debuffsAlpha(world), 1, "Blizzard's debuff icons")
end)

test("given_a_client_without_the_cast_bars_api_when_loaded_then_only_the_auras_are_offered_and_they_show", function()
	for _, missing in ipairs({ "C_DurationUtil", "C_Texture", "UnitCastingInfo" }) do
		-- Given
		local world = wow.new()
		rawset(world.G, missing, nil)
		-- When
		world:loadAddon()
		world:setPet({ name = "Imp" })
		-- Then
		A.truthy(world:settingCheckbox("Combat", BUFFS), "buffs setting without " .. missing)
		A.isNil(world:settingCheckbox("Combat", CAST_BAR), "cast bar setting without " .. missing)
		world:closeTinyTweaks()
		A.truthy(world.auraContainers[1]:IsVisible(), "auras without " .. missing)
	end
end)
