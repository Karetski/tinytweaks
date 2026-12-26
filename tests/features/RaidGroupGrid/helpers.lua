local wow = require("emulator.wow")

local H = { FULL = { 5, 5, 5, 5, 5, 5, 5, 5 } } -- FULL: members of each group in a full raid

-- A client with a full raid, with the grid on or off, and the addon's namespace.
function H.raidWorld(gridEnabled)
	local world = wow.new()
	local ns = world:loadAddon()
	world:setRaidRoster(H.FULL)
	world:selectSystem(world.container)
	if gridEnabled then
		world:click(world:findKind(world:findPanel("Group Layout"), "CheckButton"))
	end
	world:closeDialog()
	world:nextFrame()
	return world, ns
end

return H
