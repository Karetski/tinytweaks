--[[
	Keeps the offsets of the action bars in Blizzard's stack during combat (decision D29).

	Blizzard stacks the bars again in combat too, without their offsets, and an addon can't move them then. Blizzard's
	secure handlers can: a frame of TinyTweaks holds a snippet, and handles of the bars. Blizzard's state driver runs it in
	combat, at once when the stance or the action bar page changes and every 0.2 seconds otherwise. A bar that is back
	at its place in the stack gets its offset again.

	Taint notes: the snippet runs as Blizzard's code in its restricted environment, which has only the widget's own
	methods, so none of Edit Mode's run. Everything it needs is set outside combat, as attributes of TinyTweaks' frame.
]]

local _, ns = ...

local M = ns.EditModePosition

-- Runs with (self, stateid, newstate). The bars' attributes end in their index in Edit Mode; Action Bar 1 is the first, and
-- the bars anchored to it have moved along when their turn comes.
--   dx, dy: the offset.  point, relativePoint, x, y: the bar's place in the stack; one of x and y stays the same when the
--   stack changes, and neither fits a bar that is somewhere else.  heldX, heldY: where it was put with its offset.
-- The driver sets the state to 1 in combat. It is set back so that the driver sets it again at its next look.
-- A bar is moved from where it is on screen, because a snippet can't anchor it to another bar.
local SNIPPET = [[
	if newstate ~= 1 then
		return
	end
	self:SetAttribute("state-hold", 0)
	for i = 1, self:GetAttribute("last") do
		local dx, dy = self:GetAttribute("dx" .. i), self:GetAttribute("dy" .. i)
		local bar = dx and self:GetFrameRef("bar" .. i)
		if bar then
			local point, _, relativePoint, x, y = bar:GetPoint(1)
			if point and point == self:GetAttribute("point" .. i) and relativePoint == self:GetAttribute("relativePoint" .. i)
				and not (x == self:GetAttribute("heldX" .. i) and y == self:GetAttribute("heldY" .. i))
				and (abs(x - self:GetAttribute("x" .. i)) < 0.01 or abs(y - self:GetAttribute("y" .. i)) < 0.01) then
				local left, bottom = bar:GetRect()
				if left then
					local scale = bar:GetScale()
					bar:ClearAllPoints()
					bar:SetPoint("BOTTOMLEFT", "$screen", "BOTTOMLEFT", left + dx / scale, bottom + dy / scale)
				end
			end
		end
	end
]]

local holder
local held = {} -- index of a bar → true, while it has an offset to keep

local function CreateHolder()
	if holder or type(RegisterStateDriver) ~= "function" or type(SecureHandlerSetFrameRef) ~= "function" then
		return
	end
	holder = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
	holder:SetAttribute("last", 0)
	holder:SetAttribute("_onstate-hold", SNIPPET)
end

-- Keeps the bar at the offset { x, y } that it has just been put at, in the next combat; without an offset, leaves it where
-- Blizzard puts it. Not in combat.
function M.HoldInCombat(bar, offset)
	local index = bar.systemIndex
	if not offset then
		if held[index] then
			held[index] = nil
			holder:SetAttribute("dx" .. index, nil)
			if not next(held) then
				UnregisterStateDriver(holder, "hold")
			end
		end
		return
	end
	CreateHolder()
	if not holder then
		return
	end
	local point, _, relativePoint, x, y = bar:GetPoint(1)
	local scale = bar:GetScale()
	holder:SetAttribute("dx" .. index, offset.x)
	holder:SetAttribute("dy" .. index, offset.y)
	holder:SetAttribute("point" .. index, point)
	holder:SetAttribute("relativePoint" .. index, relativePoint)
	holder:SetAttribute("x" .. index, x - offset.x / scale)
	holder:SetAttribute("y" .. index, y - offset.y / scale)
	holder:SetAttribute("heldX" .. index, x)
	holder:SetAttribute("heldY" .. index, y)
	if held[index] then
		return
	end
	SecureHandlerSetFrameRef(holder, "bar" .. index, bar)
	holder:SetAttribute("last", math.max(holder:GetAttribute("last"), index))
	if not next(held) then
		RegisterStateDriver(holder, "hold", "[combat] 1; 0")
	end
	held[index] = true
end
