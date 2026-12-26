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
