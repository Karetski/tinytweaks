--[[
	Waypoints: /way, which sets the player's own map pin and tracks it, so that Blizzard's marker leads there
	(see WaypointMarker.lua, which also removes the pin on arrival).

	  * /way 49 50 sets it on the player's map, /way The Barrens 49 50 in a zone given by its full name,
	    /way #1413 49 50 on a map given by its ID; text after the coordinates is ignored. /way clear removes
	    the pin.
	  * The client holds one pin, so a new waypoint replaces the last one, and nothing is stored here.
	  * Other addons (Questie, WhatsTraining, Books on map) hand their waypoints to TomTom, through a global of that
	    name. TinyTweaks provides one with AddWaypoint and RemoveWaypoint, which set and remove the same pin.
	    AddWaypoint returns what TomTom would, { map, x, y, title =, from = }, because Questie compares it.
	  * When something else provides TomTom, TinyTweaks adds neither the global nor /way. TomTom loads after
	    TinyTweaks, so this is decided at PLAYER_LOGIN.

	Taint notes: sets and removes the pin with the client calls Blizzard's map makes for it (C_Map,
	C_SuperTrack; WaypointLocationDataProvider.lua) and never touches the map's frames itself. The client fires
	USER_WAYPOINT_UPDATED inside those calls, though, and an open world map redraws its pin there, which may
	run tainted by us; playing showed no blocked action, but no taint.log confirms it. Registering the command
	writes a key of Blizzard's SlashCmdList and a SLASH_ global, as every addon command does: Blizzard keeps
	that table global for addons and copies addon entries out of it inside secureexecuterange (decision D22).

	Performance: runs only on a command or another addon's call (T1).
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local USAGE = "Type /way 49 50, /way The Barrens 49 50 or /way clear."
local NO_PINS = "You can't set a waypoint on that map."
local SAME_SPOT = 0.0001 -- of the map's size: the client may round a pin's position

-- The pin ---------------------------------------------------------------------------------------

-- x and y are shares of the map's size, 0 to 1. Returns whether the pin was set, and says so if it wasn't.
local function SetPin(map, x, y)
	if map and C_Map.CanSetUserWaypointOnMap(map)
		and C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, x, y)) then
		C_SuperTrack.SetSuperTrackedUserWaypoint(true)
		return true
	end
	ns:Print(NO_PINS)
	return false
end

local function ClearPin()
	C_Map.ClearUserWaypoint()
	C_SuperTrack.SetSuperTrackedUserWaypoint(false)
end

local function IsPinAt(map, x, y)
	local pin = C_Map.GetUserWaypoint()
	return pin ~= nil and pin.uiMapID == map and math.abs(pin.position.x - x) < SAME_SPOT
		and math.abs(pin.position.y - y) < SAME_SPOT
end

-- /way ------------------------------------------------------------------------------------------

-- Coordinates written as two words ("49.5 50.2", "49,5 50,2") or as one ("49.5,50.2"); nil if they aren't.
local function ReadCoordinates(word, nextWord)
	local x, y = ns.ParseNumber(word), nextWord and ns.ParseNumber(nextWord)
	if not (x and y) then
		x, y = word:match("^(%d+%.?%d*),(%d+%.?%d*)$")
		x, y = tonumber(x), tonumber(y)
	end
	if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
		return x, y
	end
end

-- Splits a command into the words before its coordinates, and the coordinates; nil if it has none.
local function ReadWaypoint(text)
	local words = {}
	for word in (text .. " "):gsub(",%s", " "):gmatch("%S+") do
		words[#words + 1] = word
	end
	for i, word in ipairs(words) do
		local x, y = ReadCoordinates(word, words[i + 1])
		if x then
			return table.concat(words, " ", 1, i - 1), x, y
		end
	end
end

local function FindZone(name)
	local zones = C_Map.GetMapChildrenInfo(C_Map.GetFallbackWorldMapID(), Enum.UIMapType.Zone, true)
	for _, zone in ipairs(zones or {}) do
		if zone.name:lower() == name:lower() then
			return zone.mapID
		end
	end
end

local function OnCommand(text)
	if text:lower() == "clear" then
		ClearPin()
		return
	end
	local place, x, y = ReadWaypoint(text)
	if not place then
		ns:Print(USAGE)
		return
	end
	local map
	if place == "" then
		map = C_Map.GetBestMapForUnit("player")
	else
		map = tonumber(place:match("^#(%d+)$")) or FindZone(place)
		if not map then
			ns:Print(('There\'s no zone called "%s".'):format(place))
			return
		end
	end
	SetPin(map, x / 100, y / 100)
end

-- Other addons ----------------------------------------------------------------------------------

local standIn = {}

function standIn:AddWaypoint(map, x, y, options)
	if SetPin(map, x, y) then
		return { map, x, y, title = options and options.title, from = options and options.from }
	end
end

-- Leaves the pin alone when it is somewhere else by now.
function standIn:RemoveWaypoint(waypoint)
	if waypoint and IsPinAt(waypoint[1], waypoint[2], waypoint[3]) then
		ClearPin()
	end
end

-- Init ------------------------------------------------------------------------------------------

local function HasPins()
	return C_Map ~= nil and type(C_Map.SetUserWaypoint) == "function" and type(C_Map.ClearUserWaypoint) == "function"
		and type(C_Map.GetUserWaypoint) == "function" and type(C_Map.CanSetUserWaypointOnMap) == "function"
		and type(C_Map.GetBestMapForUnit) == "function" and type(C_Map.GetMapChildrenInfo) == "function"
		and type(C_Map.GetFallbackWorldMapID) == "function" and Enum.UIMapType ~= nil
		and C_SuperTrack ~= nil and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function"
		and UiMapPoint ~= nil and type(UiMapPoint.CreateFromCoordinates) == "function"
end

function M:Init()
	ns:On("PLAYER_LOGIN", function()
		if TomTom or not HasPins() then
			return
		end
		SLASH_TINYTWEAKS_WAY1 = "/way"
		SlashCmdList.TINYTWEAKS_WAY = OnCommand -- taint-ok: the registry addons fill, read in secureexecuterange (D22)
		TomTom = standIn
	end)
end
