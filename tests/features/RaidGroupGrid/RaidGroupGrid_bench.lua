local H = require("features.RaidGroupGrid.helpers")

bench("raid re-flow, 40 players, grid off (Blizzard + hook baseline)", function()
	local world = H.raidWorld(false)
	return function()
		world:raidLayout()
	end
end)

bench("raid re-flow, 40 players, grid on", function()
	local world = H.raidWorld(true)
	return function()
		world:raidLayout()
	end
end)
