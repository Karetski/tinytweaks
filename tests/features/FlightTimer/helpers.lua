local H = {}

-- The lines on screen that show what the bar would snap to: { x = , y = }, each from the screen's center.
function H.guides(world)
	local out = {}
	for _, frame in ipairs(world.created) do
		for _, child in ipairs(world:state(frame).children) do
			local s = world:state(child)
			if s.kind == "Texture" and s.color and s.color[1] == 1 and s.color[2] == 0 and child:IsVisible() then
				local point, _, _, x, y = child:GetPoint(1)
				out[point == "TOP" and "x" or "y"] = point == "TOP" and x or y
			end
		end
	end
	return out
end

function H.bar(world)
	for _, frame in ipairs(world.created) do
		if world:state(frame).kind == "StatusBar" and world:state(frame).parent == world.UIParent then
			return frame
		end
	end
end

return H
