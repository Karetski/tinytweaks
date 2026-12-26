local wow = require("emulator.wow")

bench("Edit Mode dialog update for a fine-tunable frame", function()
	local world = wow.new()
	world:loadAddon()
	local frame = world:addSystemFrame(wow.frames.target())
	world:selectSystem(frame)
	return function()
		world:blizzard(function()
			world.dialog:UpdateSettings(frame)
		end)
	end
end)
