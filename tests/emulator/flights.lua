--[[
	Flight masters and flights.

	  * Flight masters (T = Blizzard_UIPanels_Game/Shared/TaxiFrame.lua, F = Blizzard_FlightMap/
	    FM_FlightPathDataProvider.lua). TAXIMAP_OPENED opens the taxi frame or the flight map; both list
	    C_TaxiMap.GetAllTaxiNodes, each node with a slotIndex, and both call the global TakeTaxiNode(slot)
	    on a click, the taxi frame also for places out of reach (TaxiFrame.xml:16, F:236). Both show a
	    place's name and price in GameTooltip: the taxi frame's buttons call the global
	    TaxiNodeOnButtonEnter, their ID being the slot (T:135, TaxiFrame.xml:10); the flight map's pins,
	    created when the map first shows, after its load-on-demand addon loaded, copy OnMouseEnter from
	    FlightMap_FlightPointPinMixin and have the node in taxiNodeData (F:240). Only the flight map's tooltip
	    says that a place is out of reach. Which of the two this client opens isn't known, so tests cover both. A route's
	    hops are GetNumRoutes(slot) legs, TaxiGetNodeSlot(slot, leg, isSource) each end (F:74-76). The
	    client has no flight time API (TaxiMapDocumentation.lua). TaxiRequestEarlyLanding lands at
	    the next flight master on the way (VehicleLeaveButton.lua:56, TAXI_CANCEL_DESCRIPTION). Assumed, not measured: takeoff comes a moment after
	    the click, UnitOnTaxi is true from takeoff to landing (after a /reload perhaps only a moment
	    after PLAYER_ENTERING_WORLD), GetTime goes on across a /reload, and the map's data can't be read once a
	    flight is taken. The Frequent Flier perk (node 110300 of the Adventure Legacy tree, flights 20%
	    faster) is from InFlight's source, not Blizzard's.
]]

local wow = require("emulator.base")
local World = wow.World

function World:createFlights()
	local world = self
	local G = self.G
	local function set(name, value)
		rawset(G, name, value)
	end
	world.faction = "Horde"
	world.enumFlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 }
	rawset(world.Enum, "FlightPathState", world.enumFlightPathState)
	set("UnitFactionGroup", function()
		return world.faction, world.faction
	end)
	set("UnitOnTaxi", function(unit)
		return unit == "player" and world.onTaxi == true
	end)
	set("GetTaxiMapID", function()
		return world.taxiMap and 1414 or nil
	end)
	set("C_TaxiMap", {
		GetAllTaxiNodes = function()
			local out = {}
			for slot, node in ipairs(world.taxiMap or {}) do
				out[slot] = { nodeID = node.id, name = node.name, slotIndex = slot,
					state = world.enumFlightPathState[node.state or "Reachable"] }
			end
			return out
		end,
	})
	local function stops(slot)
		local node = world.taxiMap[slot]
		local list = { world.taxiMap.routeStart or world.taxiMap.source }
		for _, via in ipairs(node.via or {}) do
			list[#list + 1] = via
		end
		list[#list + 1] = slot
		return list
	end
	set("GetNumRoutes", function(slot)
		return world.taxiMap and #stops(slot) - 1 or 0
	end)
	set("TaxiGetNodeSlot", function(slot, leg, isSource)
		return stops(slot)[isSource and leg or leg + 1]
	end)
	self:guardedGlobal("TakeTaxiNode", function(slot)
		if (world.taxiMap[slot].state or "Reachable") == "Reachable" then
			world.taxiMap = nil
			world:fire("TAXIMAP_CLOSED")
		end
	end)
	self:guardedGlobal("TaxiRequestEarlyLanding", function() end)
	-- The Legacy perk trees: world.frequentFlier is whether the player bought Frequent Flier.
	G.Constants.LegacyConsts = { LEGACY_TREE_ADVENTURE_ID = 1 }
	set("C_Traits", {
		GetConfigIDByTreeID = function()
			return 7
		end,
		GetNodeInfo = function(_, nodeID)
			return { activeRank = nodeID == 110300 and world.frequentFlier and 1 or 0 }
		end,
	})
	set("NineSliceUtil", {
		ApplyLayout = function(container, _, textureKit)
			world.ws[container].nineSlice = textureKit
		end,
	})
	self:guardedGlobal("TaxiNodeOnButtonEnter", function(button)
		world:showFlightTooltip(button, button:GetID())
	end)
end

-- What the taxi frame or, with flightMap, the flight map puts in the tooltip of a place (T:135-223, F:240-271).
function World:showFlightTooltip(owner, slot, flightMap)
	local tooltip, node = self.GameTooltip, self.taxiMap[slot]
	tooltip:SetOwner(owner, "ANCHOR_RIGHT")
	tooltip:AddLine(node.name)
	if node.state == "Current" then
		tooltip:AddLine("You are here")
	elseif node.state ~= "Unreachable" then
		tooltip:AddLine("1s 10c")
	elseif flightMap then
		tooltip:AddLine("No path") -- TAXI_PATH_UNREACHABLE
	end
	tooltip:Show()
end

-- Blizzard_FlightMap, which loads on demand.
function World:createFlightMap()
	self:blizzardTable("FlightMap_FlightPointPinMixin", {
		OnMouseEnter = function(pin)
			self:blizzard(self.showFlightTooltip, self, pin, pin.taxiNodeData.slotIndex, true)
		end,
	})
end

-- Points at a place on the open map, in the taxi frame or, with flightMap, in the flight map, and returns the
-- tooltip's lines.
function World:hoverFlight(slot, flightMap)
	if flightMap then
		self:loadBlizzardAddon("Blizzard_FlightMap")
	end
	local place = self:newWidget("Button", nil, self.UIParent, true)
	if flightMap then
		self:bset(place, "taxiNodeData", { slotIndex = slot })
		self:bset(place, "OnMouseEnter", self.G.FlightMap_FlightPointPinMixin.OnMouseEnter)
	else
		self:bset(place, "GetID", function()
			return slot
		end)
	end
	self:blizzard(function()
		if flightMap then
			place:OnMouseEnter()
		else
			self.G.TaxiNodeOnButtonEnter(place)
		end
	end)
	return self.ws[self.GameTooltip].lines
end

-- Talks to a flight master: nodes = { { id, name, state = "Current"|"Reachable"|"Unreachable"?
-- (Reachable), via = { slot, ... }? }, ..., routeStart = slot? }; a node's place in the list is its slot.
-- routeStart is where the client says every route starts, if not at the current node.
function World:openTaxiMap(nodes)
	self.taxiMap = { routeStart = nodes.routeStart }
	for slot, node in ipairs(nodes) do
		self.taxiMap[slot] = { id = node[1], name = node[2], state = node.state, via = node.via }
		if node.state == "Current" then
			self.taxiMap.source = slot
		end
	end
	self:fire("TAXIMAP_OPENED", 0)
end

-- Clicks a destination on the open map.
function World:clickFlight(slot)
	self:blizzard(function()
		self.G.TakeTaxiNode(slot)
	end)
end

function World:requestEarlyLanding()
	self:blizzard(function()
		self.G.TaxiRequestEarlyLanding()
	end)
end

function World:setOnTaxi(onTaxi)
	self.onTaxi = onTaxi
end
