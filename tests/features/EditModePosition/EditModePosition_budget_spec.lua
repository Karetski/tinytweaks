-- What a position offset may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")

test("given_a_frame_without_an_offset_when_blizzard_re_anchors_it_then_tinytweaks_doesnt_move_it", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local frame = world:addSystemFrame(wow.frames.target())
	local before = world:calls(frame, "SetPoint")
	-- When
	world:blizzard(function()
		frame:ApplySystemAnchor()
	end)
	-- Then: Blizzard's one call
	A.eq(world:calls(frame, "SetPoint") - before, 1)
end)

test("given_action_bars_without_offsets_when_blizzard_stacks_them_then_tinytweaks_doesnt_move_them", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local bar = world:addSystemFrame(wow.frames.defaultBar("MultiBarRight"))
	local before = world:calls(bar, "SetPoint")
	-- When
	world:blizzard(function()
		world.manager:UpdateRightActionBarPositions()
	end)
	-- Then: Blizzard's one call
	A.eq(world:calls(bar, "SetPoint") - before, 1)
end)

test("given_no_offset_on_a_stacked_action_bar_when_in_combat_then_blizzard_has_no_state_driver_to_look_at", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local bar = world:addSystemFrame(wow.frames.defaultBar("MultiBarRight"))
	A.eq(#world.stateDrivers, 0)
	-- When: an offset, and none again
	world:selectSystem(bar)
	local p = world:findPanel("Position")
	local yBox = world:findAnchoredTo(p, world:findAnchoredTo(p, world:findText(p, "Y Offset"), "Frame"), "EditBox")
	world:typeInto(yBox, "36")
	A.eq(#world.stateDrivers, 1)
	world:typeInto(yBox, "0")
	-- Then
	A.eq(#world.stateDrivers, 0)
end)

test("given_an_offset_action_bar_when_nothing_moved_it_in_combat_then_a_look_doesnt_move_it", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local bar = world:addSystemFrame(wow.frames.defaultBar("MultiBarRight"))
	world:selectSystem(bar)
	local p = world:findPanel("Position")
	world:typeInto(world:findAnchoredTo(p, world:findAnchoredTo(p, world:findText(p, "Y Offset"), "Frame"), "EditBox"), "36")
	world:setCombat(true)
	local before = world:calls(bar, "SetPoint")
	-- When
	world:updateStateDrivers()
	world:updateStateDrivers()
	-- Then
	A.eq(world:calls(bar, "SetPoint"), before)
end)
