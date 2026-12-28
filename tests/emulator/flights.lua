--[[
	Flight masters and flights.

	  * Flight masters (T = Blizzard_UIPanels_Game/Shared/TaxiFrame.lua, F = Blizzard_FlightMap/
	    FM_FlightPathDataProvider.lua). TAXIMAP_OPENED opens the taxi frame or the flight map; both list
	    C_TaxiMap.GetAllTaxiNodes, each node with a slotIndex, and both call the global TakeTaxiNode(slot)
	    on a click, the taxi frame also for places out of reach (TaxiFrame.xml:16, F:236). A route's
	    hops are GetNumRoutes(slot) legs, TaxiGetNodeSlot(slot, leg, isSource) each end (F:74-76). The
	    client has no flight time API (TaxiMapDocumentation.lua). TaxiRequestEarlyLanding lands at a
	    stop on the way (VehicleLeaveButton.lua:56). Assumed, not measured: takeoff comes a moment after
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
