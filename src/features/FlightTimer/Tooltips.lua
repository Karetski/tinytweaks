-- The flight time in the tooltip of a destination at a flight master.

local _, ns = ...

local M = ns.FlightTimer

-- Adds the line below what Blizzard's tooltip says about the place in this slot.
local function AddFlightTime(slot)
	local route = M.IsOn() and M.GetRoute(slot)
	if not route then
		return
	end
	local seconds, estimated = M.FlightTime(route)
	if seconds then
		GameTooltip:AddLine("Flight time: " .. M.FormatTime(math.ceil(seconds), estimated), 1, 1, 1)
		GameTooltip:Show() -- makes room for the line
	end
end

-- The client has two windows for flight masters: the taxi frame, and the flight map, which loads on demand.
-- The map's pins copy OnMouseEnter from the mixin when they're created, so the hook has to be there before.
function M.FollowTooltips()
	if type(TaxiNodeOnButtonEnter) == "function" then
		hooksecurefunc("TaxiNodeOnButtonEnter", function(button)
			ns.Try(AddFlightTime, button:GetID())
		end)
	end
	ns:WhenLoaded("Blizzard_FlightMap", function()
		if FlightMap_FlightPointPinMixin and type(FlightMap_FlightPointPinMixin.OnMouseEnter) == "function" then
			hooksecurefunc(FlightMap_FlightPointPinMixin, "OnMouseEnter", function(pin)
				ns.Try(AddFlightTime, pin.taxiNodeData.slotIndex)
			end)
		end
	end)
end
