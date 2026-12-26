-- Micro benchmarks for the paths that run on Blizzard events (re-flows, layout updates, re-anchors).
-- Numbers include the emulator's own overhead (hook wrappers, guarded proxies), so compare runs with
-- each other, not with in-game profiler numbers. Run: luajit tests/run.lua bench

local wow = require("support.wow")

local FULL = { 5, 5, 5, 5, 5, 5, 5, 5 }

local function raidWorld(gridEnabled)
	local world = wow.new()
	world:loadAddon()
	world:setRaidRoster(FULL)
	world:selectSystem(world.container)
	if gridEnabled then
		world:click(world:findKind(world:findPanel("Group Layout"), "CheckButton"))
	end
	world:closeDialog()
	world:nextFrame()
	return world
end

bench("raid re-flow, 40 players, grid off (Blizzard + hook baseline)", function()
	local world = raidWorld(false)
	return function()
		world:raidLayout()
	end
end)

bench("raid re-flow, 40 players, grid on", function()
	local world = raidWorld(true)
	return function()
		world:raidLayout()
	end
end)

bench("UpdateSystems, 6 frames with typed values and offsets", function()
	local world = wow.new()
	world:loadAddon()
	local specs = {
		{ wow.frames.target(), "FrameSize" },
		{ wow.frames.focus(), "FrameSize" },
		{ wow.frames.boss(true), "FrameSize" },
		{ wow.frames.bags(), "Size" },
		{ wow.frames.castBar(false), "BarSize" },
		{ wow.frames.auras(), "Opacity" },
	}
	for _, s in ipairs(specs) do
		local frame = world:addSystemFrame(s[1])
		world:selectSystem(frame)
		world:typeInto(world:fineTuneBox(s[2]), "87.5")
		local p = world:findPanel("Position")
		local slider = world:findAnchoredTo(p, world:findText(p, "Y Offset"), "Frame")
		world:typeInto(world:findAnchoredTo(p, slider, "EditBox"), "-20")
	end
	world:closeDialog()
	return function()
		world:applyLayoutData({})
	end
end)

bench("ApplySystemAnchor on one frame with an offset", function()
	local world = wow.new()
	world:loadAddon()
	local frame = world:addSystemFrame(wow.frames.target())
	world:selectSystem(frame)
	local p = world:findPanel("Position")
	local slider = world:findAnchoredTo(p, world:findText(p, "Y Offset"), "Frame")
	world:typeInto(world:findAnchoredTo(p, slider, "EditBox"), "-220")
	world:closeDialog()
	return function()
		world:blizzard(function()
			frame:ApplySystemAnchor()
		end)
	end
end)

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

local function threatBench(size, raid)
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
	return function()
		world:runScript(meter, "OnEvent", "UNIT_THREAT_LIST_UPDATE", "target")
		world:nextFrame()
	end
end

bench("threat update, meter showing, solo", function()
	return threatBench(0)
end)

bench("threat update, meter showing, 40-player raid", function()
	return threatBench(39, true)
end)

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

-- One rendered frame of Blizzard's marker update while a pin, or what kind names, is tracked.
local function markerBench(withAddon, on, kind)
	local world = wow.new({ saved = wow.featuresOff() })
	if withAddon then
		world:loadAddon()
	else
		world:loadBlizzardAddon("Blizzard_QuestNavigation")
	end
	if on then
		world:click(world:settingCheckbox("Map & Quests", "Show waypoint marker"))
		world:closeTinyTweaks()
	end
	world.nav.distance = 400 -- beyond the hide range and not at the pin: the hook does all its work
	world:superTrack(kind or "UserWaypoint")
	world:renderFrames(20)
	return function()
		world:renderFrames(1)
	end
end

bench("waypoint marker frame, Blizzard only (baseline)", function()
	return markerBench(false)
end)

bench("waypoint marker frame, marker on", function()
	return markerBench(true, true)
end)

bench("waypoint marker frame, marker on, quest tracked", function()
	return markerBench(true, true, "Quest")
end)

-- One layout of the tracker with 20 quests in 5 zones. The emulator walks a frame's anchors on every SetPoint, which
-- weighs on the grouped rows.
local function trackerBench(zones, collapsed)
	local quests = {}
	for i = 1, 20 do
		quests[i] = { "Quest " .. i, 32, zone = "Zone " .. i % 5 }
	end
	local world = wow.new({ saved = wow.featuresOff({ questTracker = { compact = false, completed = false, count = false,
		zones = zones, collapsed = collapsed } }) })
	world:loadAddon()
	world:enterWorld(quests)
	world.ws[world.tracker].height = 1600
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
