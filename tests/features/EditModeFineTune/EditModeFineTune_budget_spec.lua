-- What a typed value may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")

test("given_a_typed_size_when_blizzard_re_anchors_the_frame_then_it_is_scaled_only_if_blizzard_changed_it_and_never_once_it_is_gone", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local frame = world:addSystemFrame(wow.frames.target())
	world:selectSystem(frame)
	world:typeInto(world:fineTuneBox("FrameSize"), "87.5")
	local function scalesPerAnchor()
		local before = world:calls(frame, "SetScale")
		world:blizzard(function()
			frame:ApplySystemAnchor()
		end)
		return world:calls(frame, "SetScale") - before
	end
	-- When / Then
	A.eq(scalesPerAnchor(), 0, "typed size already on the frame")
	world:moveSlider("FrameSize", 150)
	A.eq(scalesPerAnchor(), 0, "no typed size left")
	A.near(frame:GetScale(), 1.5)
end)
