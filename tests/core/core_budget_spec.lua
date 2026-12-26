-- What looking up what is stored, and a layout nothing is stored for, may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")
local measure = require("support.measure")

test("given_frames_and_layouts_when_only_viewed_then_nothing_is_written_to_saved_variables", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local frames = {
		world:addSystemFrame(wow.frames.target()),
		world:addSystemFrame(wow.frames.bags()),
		world:addSystemFrame(wow.frames.auras()),
	}
	world:setRaidRoster({ 5, 5, 5, 5, 5, 5, 5, 5 })
	-- When
	for _, frame in ipairs(frames) do
		world:selectSystem(frame)
	end
	world:selectSystem(world.container)
	world:switchLayout("Other")
	world:nextFrame()
	world:closeDialog()
	-- Then
	A.eq(world:saved(), { layouts = {} })
end)

test("given_nothing_stored_when_blizzard_anchors_a_frame_then_tinytweaks_allocates_nothing", function()
	-- Given: typed values and offsets each hook it
	local bare, loaded = measure.idleWorlds()
	local cost = {}
	for i, world in ipairs({ bare, loaded }) do
		local frame = world:addSystemFrame(wow.frames.target())
		if world == bare then
			world.G.hooksecurefunc(frame, "ApplySystemAnchor", function() end)
			world.G.hooksecurefunc(frame, "ApplySystemAnchor", function() end)
		end
		-- When
		cost[i] = measure.allocatedKB(function()
			world:blizzard(function()
				frame:ApplySystemAnchor()
			end)
		end, 200)
	end
	-- Then
	A.near(cost[2], cost[1], 0.01, "KB per anchoring")
end)

test("given_tweaks_in_a_layout_when_they_are_looked_up_then_no_key_is_built_again", function()
	-- Given
	local world = wow.new()
	local ns = world:loadAddon()
	local frame = world:addSystemFrame(wow.frames.target())
	ns:ChangeLayout(function(data)
		data.x = 1
	end)
	-- When
	local cost = measure.allocatedKB(function()
		ns:GetLayoutDB()
		ns.SystemKey(frame)
	end, 200)
	-- Then
	A.near(cost, 0, 0.001, "KB per lookup")
end)
