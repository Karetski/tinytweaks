-- What the quality glow may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.ItemGlow.helpers")

-- The glow's hooks run for every item button a window refreshes (T2).
local function glowWorld(on)
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	local box = world:settingCheckbox("Items", "Show quality glow")
	world:click(box) -- on, which adds the hooks
	local button = world:addItemButton()
	world:setItemQuality(button, "Rare")
	if not on then
		world:click(box)
	end
	world:closeTinyTweaks()
	return world, button
end

test("given_a_glowing_item_when_blizzard_refreshes_it_then_its_glow_is_colored_once_and_no_texture_is_added", function()
	-- Given
	local world, button = glowWorld(true)
	local glow, regions = H.addonTexture(world, button), #world:descendants(button)
	local before = world:calls(glow, "SetShown")
	-- When
	for _ = 1, 10 do
		world:setItemQuality(button, "Rare")
	end
	-- Then
	A.eq(world:calls(glow, "SetShown") - before, 10)
	A.eq(#world:descendants(button), regions)
end)

test("given_the_glow_turned_off_when_items_refresh_then_no_glow_is_touched", function()
	-- Given
	local world, button = glowWorld(false)
	local glow = H.addonTexture(world, button)
	local before = world:calls(glow, "SetShown")
	-- When
	world:setItemQuality(button, "Epic")
	world:setItemQuality(button, nil)
	-- Then
	A.eq(world:calls(glow, "SetShown"), before)
end)
