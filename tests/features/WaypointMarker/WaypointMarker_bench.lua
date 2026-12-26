local H = require("features.WaypointMarker.helpers")

-- One rendered frame of Blizzard's marker update while a pin, or what kind names, is tracked.
local function markerFrame(...)
	local world = H.markerWorld(...)
	return function()
		world:renderFrames(1)
	end
end

bench("waypoint marker frame, Blizzard only (baseline)", function()
	return markerFrame(false)
end)

bench("waypoint marker frame, marker on", function()
	return markerFrame(true, true)
end)

bench("waypoint marker frame, marker on, quest tracked", function()
	return markerFrame(true, true, "Quest")
end)
