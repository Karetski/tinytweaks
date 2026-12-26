-- What the pet's icons and cast bar may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")

test("given_everything_on_for_the_pet_when_loaded_then_aura_events_are_left_to_blizzards_container", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	-- When
	world:click(world:settingCheckbox("Combat", "Show pet buffs/debuffs"))
	world:click(world:settingCheckbox("Combat", "Show pet cast bar"))
	-- Then
	A.eq(#(world.events.UNIT_AURA or {}), 0)
end)

test("given_the_pet_settings_off_when_loaded_then_no_pet_event_is_registered", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff() })
	-- When
	world:loadAddon()
	-- Then
	A.eq(#(world.events.UNIT_SPELLCAST_START or {}), 0)
end)
