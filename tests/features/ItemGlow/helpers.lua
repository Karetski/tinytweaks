-- The glow TinyTweaks adds to an item button.

local H = {}

-- The first texture the addon added to a button, or nil.
function H.addonTexture(world, button)
	for _, child in ipairs(world.ws[button].children) do
		if world.ws[child].kind == "Texture" and not world.ws[child].blizzard then
			return child
		end
	end
	return nil
end

return H
