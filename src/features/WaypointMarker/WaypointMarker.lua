--[[
	WaypointMarker: shows Blizzard's in-world marker for what the player super-tracks: a map pin
	(Ctrl-click on the world map, then click the pin) or a quest. On by default; "Show waypoint marker"
	on the Map & Quests tab of the TinyTweaks settings window turns it off.

	  * Blizzard's SuperTrackedFrame draws the marker (icon, distance, arrow at the screen edge) and
	    sets its alpha every frame from the navigation state the client reports. The Forever client
	    reports every target as Invalid, which Blizzard draws at alpha 0, and has no setting for it
	    (the showInGameNavigation CVar doesn't exist there).
	  * While on, after each of Blizzard's alpha updates the marker gets alpha 1 again when the state
	    is Invalid, the target has a valid screen position and Blizzard's brief hide after a tracking
	    change is over. Any other state keeps Blizzard's alpha, so a client that reports real states
	    is left alone.
	  * One hide range decides when any target is reached: Hide within in its settings, default 20 yards in steps
	    of 10, 0 for never. The client reports the same Invalid state right at the target, so the distance is all
	    there is to go by.
	  * Within the hide range of a quest's target the marker is left to Blizzard too, which fades it out; it shows
	    again beyond the range.
	  * Within the hide range of a map pin the pin is removed on the next frame, unless it was moved by then. Only
	    while the marker shows, and not on a flight path. A pin that is within the range when it is set, or when
	    the range is changed, stays, with its marker, until the player has been farther away and comes back.
	  * The marker is also left to Blizzard while the target is on another continent than the player:
	    the client then still gives it a screen position and a distance, both from raw coordinates that
	    ignore the continent, so they point at nothing. A target whose continent isn't known, or that
	    is on a dungeon's own map, counts as reachable.
	  * And while the player is inside the tracked quest's area, unless Hide within is 0.
	  * Turning it off leaves the marker to Blizzard, which fades it out.
	  * Blizzard's fade lowers the alpha by a share of what is left each frame, and the client keeps
	    alpha in steps of 1/255, so near 0 a frame's change rounds back to the same step and the
	    fade stalls with the marker faintly visible (more often at high frame rates). The marker also
	    loads at alpha 1, so the same happens after a login or /reload. After raising the marker, and
	    from when the hook is added, once Blizzard's update in a state it fades to 0 (Invalid, Disabled) no longer
	    lowers the alpha, the marker gets alpha 0, which is where Blizzard's fade was heading.

	Limitation: the client never reports a target as out of sight, so the marker doesn't dim behind
	walls, and it doesn't fade under the mouse cursor as Blizzard's does.

	Stored (account-wide, not per layout): TinyTweaksDB.waypointMarker = { show = false?,
	hideWithin = 0..MAX_HIDE_WITHIN? }, each key absent at its default (on, DEFAULT_HIDE_WITHIN) and
	the table absent while both are.

	Taint notes: the only interaction is a post-hook on SuperTrackedFrame's UpdateAlpha, which repeats
	the widget call SetAlpha on that frame, and reads of its alpha, its transparentUntil field and
	the C_Navigation state, and of what is tracked and where (C_SuperTrack, C_Map, GetQuestUiMapID,
	UnitPosition, C_Minimap). A reached pin is removed with the client calls Blizzard's map makes for it
	(C_Map.ClearUserWaypoint, C_SuperTrack.SetSuperTrackedUserWaypoint), from a timer rather than inside
	Blizzard's update. An open world map redraws its pin inside those calls, where our taint could reach it, so
	the removal waits until the map is closed. TinyTweaks never calls the frame's own methods (SetTargetAlphaForState would
	write Blizzard's alpha table) and never writes a field on it. SuperTrackedFrame is a plain frame,
	not protected, so this applies in combat too. The hook is added at load, or when the setting is first turned on.

	Performance: the hook runs every rendered frame while the client has a navigation frame (T3,
	decision D13): two table reads while off; three C_Navigation calls and a SetAlpha while on; a
	GetAlpha and a C_Navigation call per frame while a raised marker fades out; no allocation. Where
	the target is gets looked up only when tracking, the quest log, quest locations, or the player's zone or quest
	area change (T2), and does nothing while off.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local LABEL = "Show waypoint marker"
local DEFAULT_HIDE_WITHIN = 20 -- yards
local MAX_HIDE_WITHIN = 500
local HIDE_WITHIN_STEP = 10
-- What can change where the target is, or which continent the player is on. Progress on a quest moves
-- its target (to where it is turned in, say) without a tracking change.
local LOCATE_EVENTS = { "SUPER_TRACKING_CHANGED", "USER_WAYPOINT_UPDATED", "PLAYER_ENTERING_WORLD",
	"ZONE_CHANGED_NEW_AREA" }
local BURSTY_EVENTS = { "QUEST_POI_UPDATE", "QUEST_LOG_UPDATE" } -- several at a time: looked up once, next frame

local marker -- SuperTrackedFrame
local hooked = false
local INVALID -- Enum.NavigationState.Invalid
local FADES_TO_ZERO -- { [state] = true } for the states Blizzard fades to alpha 0 (QN:71-77)
local fading = false -- the marker is above alpha 0 (raised, or as it loaded) and Blizzard may still be fading it
local lastAlpha = 0 -- the marker's alpha after the previous frame's update, while fading
local mapCenter -- the point of a map that is looked up to find its continent
local onOtherContinent = false -- the tracked target is on another continent than the player
local inQuestArea = false -- the player is inside the tracked quest's area
local trackingPin = false -- the target is the player's map pin
local wasAway = false -- the player has been beyond the hide range since the pin or the range was set
local arrived = false -- the tracked pin was reached and is about to be removed

-- Storage ---------------------------------------------------------------------------------------

local Get, Set = ns.AccountSettings("waypointMarker", { show = true, hideWithin = DEFAULT_HIDE_WITHIN })

local function IsOn()
	return Get("show")
end

local function HideWithin()
	return Get("hideWithin")
end

-- Where the target is ---------------------------------------------------------------------------

local function TrackedQuest()
	if C_SuperTrack.GetHighestPrioritySuperTrackingType() == Enum.SuperTrackingType.Quest then
		return C_SuperTrack.GetSuperTrackedQuestID()
	end
end

-- The map the tracked quest or map pin is on, or nil when there is none or the client doesn't say.
local function TargetMap()
	local quest = TrackedQuest()
	if quest then
		local map = GetQuestUiMapID(quest)
		return map ~= 0 and map or nil
	end
	if C_SuperTrack.GetHighestPrioritySuperTrackingType() == Enum.SuperTrackingType.UserWaypoint then
		local point = C_Map.GetUserWaypoint()
		return point and point.uiMapID
	end
end

-- The continent a map is on, as UnitPosition names it, or nil when it isn't known. A dungeon's map
-- has the dungeon's own ID instead, which says nothing about where its entrance is.
local function ContinentOf(map)
	local info = C_Map.GetMapInfo(map)
	if not info or info.mapType == Enum.UIMapType.Dungeon then
		return nil
	end
	return (C_Map.GetWorldPosFromMapPos(map, mapCenter))
end

local function LocateTarget()
	if not IsOn() then
		return
	end
	trackingPin = C_SuperTrack.GetHighestPrioritySuperTrackingType() == Enum.SuperTrackingType.UserWaypoint
	local quest, map = TrackedQuest(), TargetMap()
	local target = map and ContinentOf(map)
	local _, _, _, player = UnitPosition("player")
	onOtherContinent = target ~= nil and player ~= nil and target ~= player
	inQuestArea = quest ~= nil and C_Minimap.IsInsideQuestBlob(quest)
end

local locateScheduled = false

local function RunScheduledLocate()
	locateScheduled = false
	LocateTarget()
end

local function ScheduleLocate()
	if IsOn() and not locateScheduled then
		locateScheduled = true
		C_Timer.After(0, RunScheduledLocate)
	end
end

-- The quest's area also changes when its target moves, so everything is looked up again.
local function OnQuestAreaChanged(_, quest, inside)
	if IsOn() and quest == TrackedQuest() then
		LocateTarget()
		inQuestArea = inside
	end
end

-- Arrival -------------------------------------------------------------------------------------

local function RemoveReachedPin()
	if arrived then
		arrived = false
		C_Map.ClearUserWaypoint()
		C_SuperTrack.SetSuperTrackedUserWaypoint(false)
	end
end

local function IsWorldMapOpen()
	return WorldMapFrame ~= nil and WorldMapFrame:IsShown()
end

local function CheckArrival()
	local distance = C_Navigation.GetDistance()
	if not distance then
		return
	end
	if distance >= HideWithin() then
		wasAway = true
	elseif wasAway and not arrived and not UnitOnTaxi("player") and not IsWorldMapOpen() then
		arrived = true
		C_Timer.After(0, RemoveReachedPin)
	end
end

local function RestartArrival()
	wasAway, arrived = false, false
end

-- Blizzard hook -------------------------------------------------------------------------------

-- Whether the marker should be at alpha 1 now that Blizzard has set its alpha.
local function ShouldShow(frame)
	local hideWithin = HideWithin()
	if onOtherContinent or inQuestArea and hideWithin > 0 then
		return false
	end
	if C_Navigation.GetTargetState() ~= INVALID or not C_Navigation.HasValidScreenPosition() then
		return false
	end
	local hiddenUntil = frame.transparentUntil
	if hiddenUntil and hiddenUntil > GetTime() then
		return false
	end
	if trackingPin then
		return true
	end
	local distance = C_Navigation.GetDistance()
	return not (distance and distance < hideWithin)
end

-- Ends Blizzard's fade toward 0 at 0 once a frame's update no longer lowers the alpha.
local function FinishFade(frame)
	local alpha = frame:GetAlpha()
	if alpha == 0 or not FADES_TO_ZERO[C_Navigation.GetTargetState()] then
		fading = false
	elseif alpha >= lastAlpha then
		frame:SetAlpha(0)
		fading = false
	else
		lastAlpha = alpha
	end
end

-- After Blizzard sets the marker's alpha (SuperTrackedFrame.lua, UpdateAlpha, every frame).
local function OnUpdateAlpha(frame)
	if IsOn() and ShouldShow(frame) then
		frame:SetAlpha(1)
		fading, lastAlpha = true, 1
		if trackingPin then
			CheckArrival()
		end
	elseif fading then
		FinishFade(frame)
	end
end

local function Follow()
	if hooked then
		return
	end
	hooked = true
	fading, lastAlpha = true, 1
	hooksecurefunc(marker, "UpdateAlpha", OnUpdateAlpha)
	for _, event in ipairs(LOCATE_EVENTS) do
		ns:On(event, LocateTarget)
	end
	for _, event in ipairs(BURSTY_EVENTS) do
		ns:On(event, ScheduleLocate)
	end
	ns:On("PLAYER_INSIDE_QUEST_BLOB_STATE_CHANGED", OnQuestAreaChanged)
	ns:On("USER_WAYPOINT_UPDATED", RestartArrival)
end

local function Toggle(on)
	if on then
		Set("show", true)
		Follow()
		LocateTarget()
	else
		Set("show", false)
	end
end

-- Settings ----------------------------------------------------------------------------------------

local show = {
	kind = "toggle",
	label = LABEL,
	tooltip = "Shows the game's marker in the world for what you track: a map pin (Ctrl-click the world map, then click the pin, or type /way 49 50) or a quest. A pin is removed when you reach it, as set by Hide within.",
	default = true,
	get = IsOn,
	set = Toggle,
}

local settings = {
	tab = "Map & Quests",
	title = "Waypoint Marker",
	controls = {
		show,
		{
			kind = "number",
			label = "Hide within",
			tooltip = "When you're closer than this, a map pin is removed and a quest's marker fades out until you move away. A quest's marker also hides in the quest's area. 0 never removes or hides them.",
			min = 0,
			max = MAX_HIDE_WITHIN,
			step = HIDE_WITHIN_STEP,
			unit = "yd",
			default = DEFAULT_HIDE_WITHIN,
			dependsOn = show,
			get = HideWithin,
			set = function(yards)
				Set("hideWithin", yards)
				RestartArrival() -- so that raising the range past a pin doesn't remove it
			end,
		},
	},
}

-- Init ------------------------------------------------------------------------------------------

local function HasMarker()
	return SuperTrackedFrame ~= nil and type(SuperTrackedFrame.UpdateAlpha) == "function"
		and C_Navigation ~= nil and type(C_Navigation.GetTargetState) == "function"
		and type(C_Navigation.HasValidScreenPosition) == "function" and type(C_Navigation.GetDistance) == "function"
		and Enum.NavigationState ~= nil and Enum.NavigationState.Invalid ~= nil
		and Enum.NavigationState.Disabled ~= nil
end

local function CanLocate()
	return C_SuperTrack ~= nil and type(C_SuperTrack.GetHighestPrioritySuperTrackingType) == "function"
		and type(C_SuperTrack.GetSuperTrackedQuestID) == "function"
		and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function"
		and Enum.SuperTrackingType ~= nil and Enum.UIMapType ~= nil
		and C_Map ~= nil and type(C_Map.GetMapInfo) == "function" and type(C_Map.GetUserWaypoint) == "function"
		and type(C_Map.GetWorldPosFromMapPos) == "function" and type(C_Map.ClearUserWaypoint) == "function"
		and C_Minimap ~= nil and type(C_Minimap.IsInsideQuestBlob) == "function"
		and type(GetQuestUiMapID) == "function" and type(UnitPosition) == "function"
		and type(UnitOnTaxi) == "function"
		and type(CreateVector2D) == "function"
end

-- Blizzard_QuestNavigation isn't load-on-demand, so it has loaded before TinyTweaks.
function M:Init()
	ns:WhenLoaded("Blizzard_QuestNavigation", function()
		if not (HasMarker() and CanLocate()) then
			return
		end
		marker = SuperTrackedFrame
		mapCenter = CreateVector2D(0.5, 0.5)
		INVALID = Enum.NavigationState.Invalid
		FADES_TO_ZERO = { [INVALID] = true, [Enum.NavigationState.Disabled] = true }
		if IsOn() then
			Follow()
		end
	end)
	if marker then
		ns:AddSettings(settings)
	end
end
