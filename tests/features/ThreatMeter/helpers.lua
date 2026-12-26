local wow = require("emulator.wow")

local H = {}

-- Turns on the threat meter in combat, with a group of `size` (a raid of size + 1 when `raid`). Returns a function
-- that runs one threat update the way the client does: the event, then the next frame.
function H.threatUpdate(size, raid)
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	world:click(world:settingCheckbox("Combat", "Show threat meter"))
	world:closeTinyTweaks()
	local members = {}
	for i = 1, size do
		members[i] = { name = "Member" .. i, class = "WARRIOR", threat = { false, 0, i, i, i * 100 } }
	end
	world:setGroup(members, raid)
	world:setTarget({ hostile = true })
	world:setCombat(true)
	world:setThreat({ false, 1, 50, 40, 4000 })
	world:nextFrame()
	local meter = world:findAnchoredTo(world.UIParent, world.targetParts.name, "Frame")
	assert(meter:IsVisible(), "the threat meter is off or hidden: nothing to measure")
	return function()
		world:runScript(meter, "OnEvent", "UNIT_THREAT_LIST_UPDATE", "target")
		world:nextFrame()
	end
end

return H
