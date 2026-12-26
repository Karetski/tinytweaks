local wow = require("emulator.wow")

bench("pet cast start and stop, cast bar on", function()
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	world:click(world:settingCheckbox("Combat", "Show pet cast bar"))
	world:closeTinyTweaks()
	world:setPet({ name = "Imp" })
	local cast = { name = "Firebolt", icon = 135809, startTime = 100, endTime = 102 }
	return function()
		world:startPetCast(cast)
		world:stopPetCast()
	end
end)
