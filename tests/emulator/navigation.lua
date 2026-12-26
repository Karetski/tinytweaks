--[[
	Maps, the tracked target, and the marker Blizzard shows for it in the world.

	  * In-world navigation marker (Blizzard_QuestNavigation/SuperTrackedFrame.lua, QN). SuperTrackedFrame
	    is a plain frame on UIParent, not protected. Its OnUpdate sets its alpha every frame while the
	    client has a navigation frame (QN:31-40): FrameDeltaLerp from the current alpha toward a
	    per-state target from a file-local table, Invalid and Disabled 0, Occluded 0.6, InRange 1 (1
	    when clamped to the screen edge); 0 without a valid screen position or within 0.2 s of
	    SUPER_TRACKING_CHANGED (QN:71-130). Measured on Forever 1.60.1 (71619): the
	    showInGameNavigation CVar doesn't exist, GetTargetState is always Invalid while a map pin or a
	    quest is super-tracked with a valid screen position, so the marker stays at alpha 0; with the
	    table's Invalid entry at 1 it showed at alpha 1. GetDistance returns yards (191 for a pin
	    a few map percent away, 0.24 standing on a quest's spot). A target on another continent still
	    has a valid screen position, with a distance from raw coordinates that ignore the continent
	    (seen in game: 9.6K yards from Undercity to a quest in Tanaris). world:superTrack, world.nav,
	    world:travel, world:setInQuestArea and world:renderFrames drive it. UnitPosition and
	    C_Map.GetWorldPosFromMapPos name continents by the same ID (measured in Tanaris: both 1), and
	    GetQuestUiMapID gives a tracked quest's map there. Assumed from the API documentation, not
	    measured: C_Minimap.IsInsideQuestBlob and its event work for every quest in the log. The player's
	    one map pin is client data: C_Map.SetUserWaypoint replaces it, and it is tracked only once
	    C_SuperTrack.SetSuperTrackedUserWaypoint(true) says so, as Blizzard's map code calls them
	    (WaypointLocationDataProvider.lua:84-108). Assumed: replacing a tracked pin keeps it tracked
	    without SUPER_TRACKING_CHANGED, SetSuperTrackedUserWaypoint(false) leaves a tracked quest alone,
	    dungeon maps take no pin, and map 947 (Azeroth) has every zone below it. USER_WAYPOINT_UPDATED fires
	    inside the C_Map call (MapDocumentation.lua:634), where an open world map redraws its pin; that redraw
	    isn't modelled, only whether the map is open (world.worldMap). UpdateAlpha, GetTargetAlpha, SetTargetAlphaForState, ForceTransparentUntil,
	    InitializeNavigationFrame, ShutdownNavigationFrame and OnUpdate are guarded.

	Modelled: the frame's shown state and alpha. Not modelled: its position, arrow, icon, distance text, the
	fade under the mouse cursor, and reaching the destination.
]]

local wow = require("emulator.base")
local World = wow.World

local TARGET_FRAME_PER_SEC = 60 -- Blizzard_SharedXMLBase/MathUtil.lua (DeltaLerp)
local TRACKED_QUEST = 101

-- The client's navigation, maps and super-tracking (C code).
function World:createMaps()
	local world = self
	local set = self:globalSetter()
	-- The client's navigation (C code): world.nav.frame is the frame it creates while something is
	-- super-tracked; state, valid, clamped and distance (yards) are what GetTargetState,
	-- HasValidScreenPosition, WasClampedToScreen and GetDistance return. On Forever the state is always
	-- Invalid, even a fraction of a yard from the target (measured in game).
	world.nav = { frame = nil, state = world.Enum.NavigationState.Invalid, valid = true, clamped = false,
		distance = 100 }
	set("C_Navigation", {
		GetFrame = function()
			return world.nav.frame
		end,
		GetTargetState = function()
			return world.nav.state
		end,
		HasValidScreenPosition = function()
			return world.nav.valid
		end,
		WasClampedToScreen = function()
			return world.nav.clamped
		end,
		GetDistance = function()
			return world.nav.distance
		end,
	})
	-- Where the player and the tracked target are. world.maps lists the maps by ID, each with the
	-- continent (world map ID) that UnitPosition and GetWorldPosFromMapPos report. world.tracked is
	-- what world:superTrack set: { kind, map, questID }. world.pin is the player's map pin, tracked or
	-- not, as GetUserWaypoint returns it. world.questAreas[questID] is whether the
	-- player is inside that quest's area.
	world.maps = {
		[1458] = { name = "Undercity", continent = 0, mapType = world.Enum.UIMapType.Zone },
		[1420] = { name = "Tirisfal Glades", continent = 0, mapType = world.Enum.UIMapType.Zone },
		[1446] = { name = "Tanaris", continent = 1, mapType = world.Enum.UIMapType.Zone },
		[1413] = { name = "The Barrens", continent = 1, mapType = world.Enum.UIMapType.Zone },
		[219] = { name = "Zul'Farrak", continent = 209, mapType = world.Enum.UIMapType.Dungeon },
	}
	world.playerMap = 1458
	world.questAreas = {}
	set("CreateVector2D", function(x, y)
		return { x = x, y = y }
	end)
	set("UnitPosition", function()
		return 0, 0, 0, world.maps[world.playerMap].continent
	end)
	set("GetQuestUiMapID", function(questID)
		local tracked = world.tracked
		return tracked and tracked.questID == questID and tracked.map or 0
	end)
	set("C_Map", {
		GetMapInfo = function(mapID)
			local map = world.maps[mapID]
			return map and { mapID = mapID, name = map.name, mapType = map.mapType }
		end,
		GetWorldPosFromMapPos = function(mapID, position)
			local map = world.maps[mapID]
			if map then
				return map.continent, position
			end
		end,
		GetUserWaypoint = function()
			return world.pin
		end,
		GetBestMapForUnit = function(unit)
			return unit == "player" and world.playerMap or nil
		end,
		GetFallbackWorldMapID = function()
			return 947
		end,
		GetMapChildrenInfo = function(mapID, mapType, allDescendants)
			local children = {}
			if mapID == 947 and allDescendants then
				for id, map in pairs(world.maps) do
					if map.mapType == mapType then
						children[#children + 1] = { mapID = id, name = map.name, mapType = map.mapType }
					end
				end
			end
			return children
		end,
		CanSetUserWaypointOnMap = function(mapID)
			local map = world.maps[mapID]
			return map ~= nil and map.mapType ~= world.Enum.UIMapType.Dungeon
		end,
		SetUserWaypoint = function(point)
			world.pin = point
			if world.tracked and world.tracked.kind == "UserWaypoint" then
				world.tracked.map = point.uiMapID
			end
			world:fire("USER_WAYPOINT_UPDATED")
			return true
		end,
		ClearUserWaypoint = function()
			world.pin = nil
			world:fire("USER_WAYPOINT_UPDATED")
		end,
	})
	set("UiMapPoint", {
		CreateFromCoordinates = function(mapID, x, y)
			return { uiMapID = mapID, position = { x = x, y = y } }
		end,
	})
	set("C_SuperTrack", {
		GetHighestPrioritySuperTrackingType = function()
			return world.tracked and world.Enum.SuperTrackingType[world.tracked.kind]
		end,
		GetSuperTrackedQuestID = function()
			return world.tracked and world.tracked.questID
		end,
		SetSuperTrackedUserWaypoint = function(on)
			local tracking = world.tracked ~= nil and world.tracked.kind == "UserWaypoint"
			if on and not tracking and world.pin then
				world:superTrack("UserWaypoint", world.pin.uiMapID)
			elseif tracking and not on then
				world:superTrack(nil)
			end
		end,
	})
	set("C_Minimap", {
		IsInsideQuestBlob = function(questID)
			return world.questAreas[questID] == true
		end,
	})
end

-- SuperTrackedFrame (QN xml): shown from load; its OnUpdate hides it while the client has no
-- navigation frame (CheckInitializeNavigationFrame, QN:293-317).
function World:createQuestNavigation()
	local world = self
	local states = self.Enum.NavigationState
	local frame = self:newWidget("Frame", "SuperTrackedFrame", self.UIParent, true)
	self.superTrackedFrame = frame
	-- Alpha is kept in steps of 1/255, rounded to the nearest (modelled on this frame only). Measured
	-- on Forever 1.60.1 (71619): SetAlpha(0.002) reads back 1/255, 0.01 reads 3/255, 0.001 reads 0;
	-- FrameDeltaLerp's fade toward 0 from 1 stalls at 5/255 at 60 fps, 12/255 at 144 and 20/255 at
	-- 240, once a frame's change rounds back to the same step.
	local setAlpha = frame.SetAlpha
	rawset(self.backing[frame], "SetAlpha", function(this, alpha)
		setAlpha(this, math.floor(alpha * 255 + 0.5) / 255)
	end)
	-- QN:71-77, a file-local table.
	local targetAlpha = { [states.Invalid] = 0, [states.Occluded] = 0.6, [states.InRange] = 1, [states.Disabled] = 0 }

	self:defineMethod(frame, "InitializeNavigationFrame", function(this) -- QN:293
		this.navFrame = world.nav.frame
		this:SetShown(this.navFrame ~= nil)
		if this.navFrame then
			this:SetPoint("CENTER", this.navFrame)
		end
	end, true)
	self:defineMethod(frame, "ShutdownNavigationFrame", function(this) -- QN:319
		this:ClearAllPoints()
		this.navFrame = nil
	end, true)
	self:defineMethod(frame, "GetTargetAlpha", function(this) -- QN:80-117
		if not world.nav.valid then
			return 0
		end
		if this.transparentUntil and this.transparentUntil > world.time then
			return 0
		end
		this.transparentUntil = nil
		local alpha = targetAlpha[world.nav.state]
		if alpha and alpha > 0 and this.isClamped then
			alpha = 1
		end
		local t = math.min(1, math.max(0, 0.1 * world.tick * TARGET_FRAME_PER_SEC))
		local from = this:GetAlpha()
		return from + (alpha - from) * t
	end, true)
	self:defineMethod(frame, "SetTargetAlphaForState", function(_, state, alpha) -- QN:119
		targetAlpha[state] = alpha
	end, true)
	self:defineMethod(frame, "UpdateAlpha", function(this) -- QN:123
		this:SetAlpha(this:GetTargetAlpha())
	end, true)
	self:defineMethod(frame, "ForceTransparentUntil", function(this, time) -- QN:127
		this:SetAlpha(0)
		this.transparentUntil = time
	end, true)
	self:defineMethod(frame, "OnUpdate", function(this, elapsed) -- QN:31-53
		world.tick = elapsed
		if not this.navFrame then
			this:InitializeNavigationFrame()
		end
		if this.navFrame then
			this.isClamped = world.nav.clamped
			this:UpdateAlpha()
		end
	end, true)
end

-- The client starts or stops super-tracking: kind is a SuperTrackingType name ("UserWaypoint",
-- "Quest", …) or nil. Starting creates the navigation frame if there is none and fires
-- NAVIGATION_FRAME_CREATED; every change fires SUPER_TRACKING_CHANGED (QN:17-27). Stopping leaves the
-- navigation frame in place with no valid screen position (in game it is destroyed some seconds later).
-- map is the target's map ID (default: the player's map). A tracked quest has the ID TRACKED_QUEST. A
-- tracked map pin is in the middle of its map unless the player has one on that map already.
function World:superTrack(kind, map)
	local frame = self.superTrackedFrame
	self.tracked = kind and { kind = kind, map = map or self.playerMap, questID = kind == "Quest" and TRACKED_QUEST or nil }
	if kind == "UserWaypoint" and not (self.pin and self.pin.uiMapID == self.tracked.map) then
		self.pin = { uiMapID = self.tracked.map, position = { x = 0.5, y = 0.5 } }
	end
	self:blizzard(function()
		if kind then
			self.nav.valid = true
			if not self.nav.frame then
				self.nav.frame = self:newWidget("Frame", nil, self.UIParent, true)
				frame:InitializeNavigationFrame()
			end
		else
			self.nav.valid = false
		end
		frame:ForceTransparentUntil(self.time + 0.2)
	end)
	self:fire("SUPER_TRACKING_CHANGED")
end

-- Progress on the tracked quest moves its destination to another map, such as from its area to where
-- it is turned in. Measured on Forever 1.60.1: the client fires no SUPER_TRACKING_CHANGED for it, and
-- when the player was in the quest's area, GetQuestUiMapID already gives the new map as
-- PLAYER_INSIDE_QUEST_BLOB_STATE_CHANGED fires. That QUEST_LOG_UPDATE follows is assumed.
function World:moveQuestTarget(map)
	self.tracked.map = map
	if self.questAreas[TRACKED_QUEST] then
		self:setInQuestArea(false)
	else
		self:fire("QUEST_LOG_UPDATE")
	end
end

-- The UI loads (login or /reload) with a quest already tracked: the client restores the tracking
-- without SUPER_TRACKING_CHANGED, so nothing resets the marker, which loads at alpha 1 (measured on
-- Forever 1.60.1). map is as for superTrack.
function World:enterWorldTracking(map)
	self.tracked = { kind = "Quest", map = map or self.playerMap, questID = TRACKED_QUEST }
	self.nav.valid = true
	self.nav.frame = self:newWidget("Frame", nil, self.UIParent, true)
	self:fire("PLAYER_ENTERING_WORLD", false, true)
end

-- The player arrives on another map after a loading screen, as on a zeppelin or a boat.
function World:travel(map)
	self.playerMap = map
	self:fire("PLAYER_ENTERING_WORLD", false, false)
end

-- The player walks into or out of the area of a quest (default: the tracked one).
function World:setInQuestArea(inside, questID)
	questID = questID or TRACKED_QUEST
	self.questAreas[questID] = inside
	self:fire("PLAYER_INSIDE_QUEST_BLOB_STATE_CHANGED", questID, inside)
end

-- Renders n frames (default 1) of dt seconds each (default 1/60): advances GetTime and runs
-- SuperTrackedFrame's OnUpdate while it is shown, and that of every visible addon frame.
function World:renderFrames(n, dt)
	dt = dt or 1 / 60
	for _ = 1, n or 1 do
		self.time = self.time + dt
		if self.timers[1] then
			self:nextFrame(true)
		end
		if self.superTrackedFrame and self.superTrackedFrame:IsShown() then
			self:blizzard(self.superTrackedFrame.OnUpdate, self.superTrackedFrame, dt)
		end
		for _, frame in ipairs(self.created) do
			local fs = self.ws[frame]
			if not fs.blizzard and fs.scripts.OnUpdate and frame:IsVisible() then
				self:runScript(frame, "OnUpdate", dt)
			end
		end
	end
end
