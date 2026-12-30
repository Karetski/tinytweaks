-- How long a route takes: the player's own times, or the bundled ones (FlightTimes.lua), and the open flight map.

local _, ns = ...

local M = ns.FlightTimer

local TOLERANCE = 2
local PERK_NODE, PERK_SPEED = 110300, 1.2 -- Frequent Flier in the Adventure Legacy tree, from InFlight

local taxiMap -- the last opened flight map: { source?, ids, names, stops }: ids and stops by slot, names of places in reach by node ID

local function Lookup(times, faction, source, destination)
	local sources = times and times[faction]
	local destinations = sources and sources[source]
	return destinations and destinations[destination]
end

-- The time between two nodes: the player's own, or the bundled one.
local function KnownTime(faction, source, destination)
	return Lookup(ns.db.flightTimes, faction, source, destination)
		or Lookup(ns.flightTimes, faction, source, destination)
end

function M.Learn(faction, source, destination, seconds)
	local known = KnownTime(faction, source, destination)
	if known and math.abs(known - seconds) <= TOLERANCE then
		return
	end
	local times = ns.db.flightTimes or {}
	ns.db.flightTimes = times
	times[faction] = times[faction] or {}
	times[faction][source] = times[faction][source] or {}
	times[faction][source][destination] = seconds
end

-- The time of a route through these nodes, as the fewest known times that cover it, and whether it
-- took more than one; or nil.
local function RouteTime(faction, stops)
	local times, pieces = { 0 }, { 0 }
	for to = 2, #stops do
		for from = 1, to - 1 do
			local leg = times[from] and KnownTime(faction, stops[from], stops[to])
			if leg and (not times[to] or pieces[from] + 1 < pieces[to]) then
				times[to], pieces[to] = times[from] + leg, pieces[from] + 1
			end
		end
	end
	local last = #stops
	return times[last], times[last] ~= nil and pieces[last] > 1
end

-- What flight times are multiplied by for this character.
function M.SpeedFactor()
	local legacy = Constants and Constants.LegacyConsts
	local tree = legacy and legacy.LEGACY_TREE_ADVENTURE_ID
	if not tree or not C_Traits or type(C_Traits.GetConfigIDByTreeID) ~= "function"
		or type(C_Traits.GetNodeInfo) ~= "function" then
		return 1
	end
	local config = C_Traits.GetConfigIDByTreeID(tree)
	local node = config and C_Traits.GetNodeInfo(config, PERK_NODE)
	return node and node.activeRank > 0 and 1 / PERK_SPEED or 1
end

-- The node IDs of a route, both ends included; nil when one is unknown. It starts at the current node,
-- not at what the client gives as the first leg's start: were that another node, no known time would match.
local function ReadStops(slot, ids, source)
	local stops = { source }
	local legs = GetNumRoutes(slot)
	for leg = 2, legs do
		stops[leg] = ids[TaxiGetNodeSlot(slot, leg, true)]
		if not stops[leg] then
			return nil
		end
	end
	stops[legs + 1] = ids[slot]
	return stops
end

function M.ReadTaxiMap()
	taxiMap = nil
	local mapID = M.IsOn() and GetTaxiMapID()
	if not mapID then
		return
	end
	local nodes = C_TaxiMap.GetAllTaxiNodes(mapID)
	local ids = {}
	taxiMap = { stops = {}, names = {}, ids = ids }
	for _, node in ipairs(nodes) do
		ids[node.slotIndex] = node.nodeID
		if node.state == Enum.FlightPathState.Current then
			taxiMap.source = node.nodeID
		end
	end
	for _, node in ipairs(nodes) do
		if node.state == Enum.FlightPathState.Reachable then
			taxiMap.names[node.nodeID] = node.name:gsub(", .*$", "") -- "Crossroads, The Barrens"
			taxiMap.stops[node.slotIndex] = ReadStops(node.slotIndex, ids, taxiMap.source)
		end
	end
end

-- The route to a place on the last opened map: where it starts (nil when unknown) and ends, the destination's name,
-- and its stops when each is known; or nil for a place out of reach.
function M.GetRoute(slot)
	local name = taxiMap and taxiMap.names[taxiMap.ids[slot]]
	if name then
		return { source = taxiMap.source, destination = taxiMap.ids[slot], name = name, stops = taxiMap.stops[slot] }
	end
end

-- How many seconds a route from GetRoute takes this character, and whether that is an estimate; or nil.
function M.FlightTime(route)
	if not route.source then
		return nil
	end
	local seconds, estimated = RouteTime(UnitFactionGroup("player"), route.stops or { route.source, route.destination })
	if seconds then
		return seconds * M.SpeedFactor(), estimated
	end
end

-- The places a route from GetRoute passes before its end, in order: { name, duration?, estimated }, the duration from
-- the route's start; or nil when they aren't known.
function M.StopsOnTheWay(route)
	if not route.stops then
		return nil
	end
	local out, passed = {}, { route.source }
	for i = 2, #route.stops - 1 do
		passed[i] = route.stops[i]
		local duration, estimated = M.FlightTime({ source = route.source, stops = passed })
		out[i - 1] = { name = taxiMap.names[passed[i]], duration = duration, estimated = estimated == true }
	end
	return out
end
