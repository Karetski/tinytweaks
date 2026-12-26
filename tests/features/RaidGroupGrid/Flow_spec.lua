-- The port of Blizzard's FlowContainer_DoLayout, for what Blizzard's raid container can hold besides groups and what
-- the emulator's own flow doesn't model: sections kept together, spacers, flagged members and target frames.

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.RaidGroupGrid.helpers")

-- Lays out `list` in the raid container, whose fields are `fields`, without the grid. An item is an object
-- { name, width, height, frameType =, isFlowGroup = } or a marker { "beginatomic" }, { "spacer", size }...
-- Returns where each object went, as "x,y" by name, and the container's size.
local function flow(fields, list, gamepad)
	local world = wow.new()
	local ns = world:loadAddon()
	local container, frames, types, objects = world.container, {}, {}, {}
	for i, item in ipairs(list) do
		if item[3] then
			local object = world:newWidget("Frame", nil, container, true)
			local s = world:state(object)
			s.width, s.height = item[2], item[3]
			world:bset(object, "frameType", item.frameType)
			world:bset(object, "isFlowGroup", item.isFlowGroup)
			frames[i], types[i], objects[item[1]] = object, "object", object
		else
			frames[i], types[i] = item[2] or false, item[1]
		end
	end
	for key, value in pairs({ flowOrientation = "horizontal", flowMaxPerLine = 3, flowFrames = frames, flowFrameTypes = types }) do
		world:bset(container, key, value)
	end
	for key, value in pairs(fields) do
		world:bset(container, key, value)
	end
	world.G.InputUtil.IsGamepadUIEnabled = function()
		return gamepad or false
	end
	ns.RaidGroupGrid.ReflowContainer(false)
	local places = {}
	for name, object in pairs(objects) do
		local _, _, _, x, y = object:GetPoint(1)
		places[name] = x .. "," .. -y
	end
	return places, container:GetWidth() .. "x" .. container:GetHeight()
end

test("given_a_section_kept_together_when_it_doesnt_fit_on_the_line_then_all_of_it_goes_to_the_next", function()
	local places, size = flow({}, { { "a", 10, 5 }, { "b", 10, 5 },
		{ "beginatomic" }, { "c", 10, 5 }, { "d", 10, 5 }, { "endatomic" }, { "e", 10, 5 } })
	A.eq(places, { a = "0,0", b = "10,0", c = "0,5", d = "10,5", e = "20,5" })
	A.eq(size, "30x10")
end)

test("given_a_section_kept_together_when_it_is_longer_than_a_line_then_it_runs_on_past_the_line", function()
	local places = flow({}, { { "beginatomic" }, { "a", 10, 5 }, { "b", 10, 5 }, { "c", 10, 5 }, { "d", 10, 5 }, { "endatomic" } })
	A.eq(places, { a = "0,0", b = "10,0", c = "20,0", d = "30,0" })
end)

test("given_spacers_and_line_breaks_when_laid_out_then_they_move_what_follows", function()
	local places = flow({ flowHorizontalSpacing = 2, flowVerticalSpacing = 3, startingSecondaryOffset = 1, startingPrimaryOffset = 4 }, {
		{ "a", 10, 5 }, { "spacer", 7 }, { "b", 10, 5 }, { "linebreak" }, { "primarySpacer", 20 }, { "c", 10, 5 } })
	A.eq(places, { a = "1,4", b = "20,4", c = "1,32" })
end)

test("given_flagged_members_when_laid_out_then_they_dont_count_toward_the_line_and_move_aside_with_a_gamepad", function()
	local list = { { "a", 10, 5 }, { "b", 10, 5, frameType = "flagged" }, { "c", 10, 5 }, { "d", 10, 5 }, { "e", 10, 5 } }
	A.eq(flow({}, list), { a = "0,0", b = "10,0", c = "20,0", d = "30,0", e = "0,5" })
	A.eq(flow({}, list, true), { a = "0,0", b = "24,0", c = "20,0", d = "30,0", e = "0,5" })
end)

test("given_target_frames_when_laid_out_in_rows_then_the_second_goes_below_the_first", function()
	local places = flow({}, { { "a", 10, 9 }, { "target", 10, 4, frameType = "target" },
		{ "assist", 10, 4, frameType = "target" }, { "b", 10, 9 } })
	A.eq(places, { a = "0,0", target = "10,0", assist = "10,4", b = "20,0" })
end)

test("given_a_group_among_other_frames_when_laid_out_in_columns_then_it_has_a_column_of_its_own", function()
	local places, size = flow({ flowOrientation = "vertical" }, { { "a", 10, 5 }, { "group", 12, 50, isFlowGroup = true }, { "b", 10, 5 } })
	A.eq(places, { a = "0,0", group = "10,0", b = "22,0" })
	A.eq(size, "32x50")
end)

test("given_frames_longer_than_blizzards_flow_when_laid_out_then_they_wrap_at_its_3000", function()
	local places = flow({ flowMaxPerLine = false }, { { "a", 2000, 5 }, { "b", 1000, 5 }, { "c", 10, 5 } })
	A.eq(places, { a = "0,0", b = "2000,0", c = "0,5" })
end)

test("given_the_grid_in_a_section_kept_together_when_the_section_moves_to_the_next_line_then_the_grid_goes_with_it", function()
	-- Given
	local world, ns = H.raidWorld(true)
	local frames, types = { false }, { "beginatomic" }
	local pet = world:newWidget("Frame", nil, world.container, true)
	world:state(pet).width, world:state(pet).height = 10, 2990
	table.insert(frames, 1, pet)
	table.insert(types, 1, "object")
	for i = 1, 8 do
		frames[#frames + 1], types[#types + 1] = world.groups[i], "object"
	end
	world:bset(world.container, "flowFrames", frames)
	world:bset(world.container, "flowFrameTypes", types)
	-- When
	ns.RaidGroupGrid.ReflowContainer(true)
	-- Then: right of the pet's column, with group 6 second in the grid's second row
	local width, height = world.groups[1]:GetSize()
	local _, _, _, x1, y1 = world.groups[1]:GetPoint(1)
	local _, _, _, x6, y6 = world.groups[6]:GetPoint(1)
	A.eq({ x1, y1 }, { 10, 0 })
	A.eq({ x6, y6 }, { 10 + width, -height })
end)
