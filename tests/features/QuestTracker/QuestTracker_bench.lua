local wow = require("emulator.wow")

-- One layout of the tracker with 20 quests in 5 zones. The emulator walks a frame's anchors on every SetPoint, which
-- weighs on the grouped rows.
local function trackerBench(zones, collapsed, scrollHeight)
	local quests = {}
	for i = 1, 20 do
		quests[i] = { "Quest " .. i, 32, zone = "Zone " .. i % 5 }
	end
	local world = wow.new({ saved = wow.featuresOff({ questTracker = { compact = false, completed = false, count = false, scroll = scrollHeight ~= nil,
		zones = zones, collapsed = collapsed } }) })
	world:loadAddon()
	world:enterWorld(quests)
	world.ws[world.tracker].height = scrollHeight or 1600
	return function()
		world:blizzard(function()
			world.G.QuestObjectiveTracker:MarkDirty()
			world.tracker:Update(true)
		end)
	end
end

bench("quest tracker layout, 20 quests, grouping off (Blizzard + hook baseline)", function()
	return trackerBench(false)
end)

bench("quest tracker layout, 20 quests in 5 zones", function()
	return trackerBench(true)
end)

bench("quest tracker layout, 20 quests in 5 collapsed zones", function()
	return trackerBench(true, { ["Zone 0"] = true, ["Zone 1"] = true, ["Zone 2"] = true, ["Zone 3"] = true, ["Zone 4"] = true })
end)

bench("quest tracker layout, 20 quests scrolling in room for about 11", function()
	return trackerBench(false, nil, 550)
end)
