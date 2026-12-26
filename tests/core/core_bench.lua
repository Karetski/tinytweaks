local wow = require("emulator.wow")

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
