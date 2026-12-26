local wow = require("emulator.wow")

local H = {}

-- The waypoint marker's hook runs on Blizzard's every-frame alpha update (T3, decision D13).
-- kind is what is tracked: a map pin by default, or "Quest", whose marker also compares the hide range.
function H.markerWorld(withAddon, on, kind)
	local world = wow.new({ saved = wow.featuresOff() })
	if withAddon then
		world:loadAddon()
	else
		world:loadBlizzardAddon("Blizzard_QuestNavigation")
	end
	if on ~= nil then
		local box = world:settingCheckbox("Map & Quests", "Show waypoint marker")
		world:click(box) -- on, which adds the hook
		if not on then
			world:click(box)
		end
		world:closeTinyTweaks()
	end
	world.nav.distance = 400 -- beyond the hide range and not at the pin: the hook does all its work
	world:superTrack(kind or "UserWaypoint")
	world:renderFrames(20)
	return world
end

return H
