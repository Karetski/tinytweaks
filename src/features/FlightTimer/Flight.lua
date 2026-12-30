-- The flight the player is on: from a click on the flight map to the landing, and across a /reload.

local _, ns = ...

local M = ns.FlightTimer

local TICK = 0.2
local TAKEOFF_LIMIT = 10

local watcher -- its OnUpdate runs while there is a flight

-- M.flight, set only here, is the flight taken: { faction, source, destination, name, factor, duration?, estimated, stops?, requested,
-- start? (once in the air), startBefore? (its start, until a reloaded UI sees it in the air), interrupted? };
-- or nil.

function M.CancelFlight()
	M.flight = nil
	watcher:Hide()
end

local function EndFlight()
	M.CancelFlight()
	M.Update()
end

local function OnTakeTaxiNode(slot)
	local route = M.IsOn() and M.GetRoute(slot)
	if not route then
		return
	end
	local duration, estimated = M.FlightTime(route)
	M.flight = {
		faction = UnitFactionGroup("player"),
		source = route.source,
		destination = route.destination,
		name = route.name,
		factor = M.SpeedFactor(),
		duration = duration,
		estimated = estimated == true,
		stops = M.StopsOnTheWay(route),
		requested = GetTime(),
	}
	watcher:Show()
end

local function Land()
	local flight = M.flight
	if flight.source and not flight.interrupted then
		local seconds = math.floor((GetTime() - flight.start) / flight.factor + 0.5)
		M.Learn(flight.faction, flight.source, flight.destination, seconds)
	end
	EndFlight()
end

local sinceTick = 0

local function OnUpdate(_, elapsed)
	sinceTick = sinceTick + elapsed
	if sinceTick < TICK then
		return
	end
	sinceTick = 0
	local flight, onTaxi = M.flight, UnitOnTaxi("player")
	if flight.start then
		if onTaxi then
			M.ShowFlight()
		else
			Land()
		end
	elseif onTaxi then
		flight.start = flight.startBefore or GetTime()
		M.Update()
	elseif GetTime() - flight.requested > TAKEOFF_LIMIT then
		EndFlight()
	end
end

-- The flight's time no longer says how long the route takes.
local function Interrupt()
	if M.flight then
		M.flight.interrupted = true
	end
end

local function SaveFlight()
	ns.db.flightInProgress = M.flight
end

-- Waits for the client to report the flight, as after a click on the flight map. GetTime goes on across
-- a reload.
local function RestoreFlight(_, _, isReload)
	local flight = ns.db.flightInProgress
	ns.db.flightInProgress = nil
	if not flight or not isReload then
		return
	end
	flight.startBefore, flight.start = flight.start or flight.startBefore, nil
	flight.requested = GetTime()
	flight.interrupted = true
	M.flight = flight
	watcher:Show()
end

-- The first stop after the last one that must be behind the player by now; nil when only the destination is left.
local function NextStop(stops, flown)
	local nextIndex = 1
	for i, stop in ipairs(stops) do
		if stop.duration and stop.duration <= flown then
			nextIndex = i + 1
		end
	end
	return stops[nextIndex]
end

-- The bird lands at the next flight master on the way, or at the destination if there is none before it.
local function OnEarlyLanding()
	local flight = M.flight
	if not flight then
		return
	end
	Interrupt()
	if flight.stops then
		local stop = NextStop(flight.stops, GetTime() - (flight.start or flight.requested))
		if stop then
			flight.name, flight.duration, flight.estimated = stop.name, stop.duration, stop.estimated
		end
	else
		flight.duration, flight.estimated = nil, false
	end
	M.Update()
end

function M.FollowFlights()
	watcher = CreateFrame("Frame")
	watcher:Hide()
	watcher:SetScript("OnUpdate", OnUpdate)
	ns:On("PLAYER_LEAVING_WORLD", Interrupt)
	ns:On("PLAYER_LOGOUT", SaveFlight)
	ns:On("PLAYER_ENTERING_WORLD", RestoreFlight)
	hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode)
	if type(TaxiRequestEarlyLanding) == "function" then
		hooksecurefunc("TaxiRequestEarlyLanding", OnEarlyLanding)
	end
end
