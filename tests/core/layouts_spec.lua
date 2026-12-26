-- What TinyTweaks stores per Edit Mode layout, when the player renames, copies, deletes or imports one.

local wow = require("emulator.wow")
local A = require("support.assert")

-- A world whose Target frame has a typed size and an offset in the active layout, "Main".
local function setup(opts)
	local world = wow.new(opts)
	world:loadAddon()
	local frame = world:addSystemFrame(wow.frames.target())
	world:selectSystem(frame)
	world:typeInto(world:fineTuneBox("FrameSize"), "87.5")
	local panel = world:findPanel("Position")
	local slider = world:findAnchoredTo(panel, world:findText(panel, "Y Offset"), "Frame")
	world:typeInto(world:findAnchoredTo(panel, slider, "EditBox"), "-70")
	world:closeDialog()
	return world, frame
end

local function state(frame)
	local _, _, _, _, y = frame:GetPoint(1)
	return { scale = frame:GetScale(), y = y }
end

local TWEAKED = { scale = 0.875, y = -80 } -- -70 at the frame's scale
local PLAIN = { scale = 1, y = 0 }

test("given_a_tweaked_layout_when_it_is_renamed_then_its_tweaks_stay_and_the_old_name_keeps_none", function()
	-- Given
	local world, frame = setup()
	A.eq(state(frame), TWEAKED)
	local before = wow.deepcopy(world:saved().layouts["1:Main"])
	-- When
	world:renameLayout("Main", "Raid")
	-- Then
	A.eq(state(frame), TWEAKED)
	A.eq(world:saved().layouts, { ["1:Raid"] = before })
end)

test("given_a_tweaked_character_layout_when_it_is_renamed_then_its_tweaks_stay", function()
	-- Given
	local world, frame = setup({ layoutType = 2, player = "Thrall", realm = "Durotan" })
	-- When
	world:renameLayout("Main", "Raid")
	-- Then
	A.eq(state(frame), TWEAKED)
	A.truthy(world:saved().layouts["2:Raid:Thrall-Durotan"])
end)

test("given_another_layout_active_when_a_tweaked_layout_is_renamed_then_its_tweaks_are_there_on_switching_back", function()
	-- Given
	local world, frame = setup()
	world:switchLayout("Other")
	-- When
	world:renameLayout("Main", "Raid")
	A.eq(state(frame), PLAIN)
	world:switchLayout("Raid")
	-- Then
	A.eq(state(frame), TWEAKED)
end)

test("given_a_tweaked_layout_when_it_is_copied_then_the_copy_has_its_own_tweaks", function()
	-- Given
	local world, frame = setup()
	-- When
	world:copyLayout("Main", "Copy")
	-- Then
	A.eq(state(frame), TWEAKED)
	-- And a change to the copy leaves the first layout alone
	world:selectSystem(frame)
	world:typeInto(world:fineTuneBox("FrameSize"), "120")
	world:switchLayout("Main")
	A.eq(state(frame), TWEAKED)
end)

test("given_a_tweaked_preset_when_saving_it_as_a_new_layout_then_the_tweaks_come_along", function()
	-- Given
	local world, frame = setup({ layoutType = 0, layoutName = "Modern" })
	-- When
	world:copyLayout(nil, "Mine")
	-- Then
	A.eq(state(frame), TWEAKED)
	A.truthy(world:saved().layouts["0:Modern"], "the preset keeps its own")
end)

test("given_a_tweaked_layout_when_it_is_deleted_then_its_tweaks_are_gone_and_a_new_one_with_its_name_starts_plain", function()
	-- Given
	local world, frame = setup()
	-- When
	world:deleteLayout("Main")
	-- Then
	A.eq(world:saved().layouts, {})
	A.eq(state(frame), PLAIN)
	world:switchLayout("Main")
	A.eq(state(frame), PLAIN)
end)

test("given_a_cancelled_copy_when_a_layout_is_imported_then_it_starts_plain", function()
	-- Given
	local world, frame = setup()
	world:blizzard(function()
		world.manager:ShowNewLayoutDialog()
	end)
	-- When
	world:importLayout("Imported")
	-- Then
	A.eq(state(frame), PLAIN)
	A.isNil(world:saved().layouts["1:Imported"])
end)

test("given_a_cancelled_delete_when_layouts_are_saved_then_nothing_is_lost", function()
	-- Given
	local world, frame = setup()
	world:blizzard(function()
		world.manager:ShowDeleteLayoutDialog(1, world.layouts[1])
		-- When
		world.manager:SaveLayouts()
	end)
	-- Then
	A.eq(state(frame), TWEAKED)
end)
