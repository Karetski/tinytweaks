--[[
	WaypointMarker: shows Blizzard's in-world marker for what the player super-tracks: a map pin
	(Ctrl-click on the world map, then click the pin) or a quest. Off by default; "Show waypoint marker"
	on the Map & Quests tab of the TinyTweaks settings window turns it on.

	  * Blizzard's SuperTrackedFrame draws the marker (icon, distance, arrow at the screen edge) and
	    sets its alpha every frame from the navigation state the client reports. The Forever client
	    reports every target as Invalid, which Blizzard draws at alpha 0, and has no setting for it
	    (the showInGameNavigation CVar doesn't exist there).
	  * While on, after each of Blizzard's alpha updates the marker gets alpha 1 again when the state
	    is Invalid, the target has a valid screen position and Blizzard's brief hide after a tracking
	    change is over. Any other state keeps Blizzard's alpha, so a client that reports real states
	    is left alone.
	  * Within the hide range (Hide within in its settings, default 150 yards in steps of 10, 0 for never) the marker is
	    left to Blizzard too, which fades it out; it shows again beyond the range. The client reports
	    the same Invalid state right at the target, so the distance is all there is to go by.
	  * Turning it off leaves the marker to Blizzard, which fades it out.
	  * Blizzard's fade lowers the alpha by a share of what is left each frame, and the client keeps
	    alpha in steps of 1/255, so near 0 a frame's change rounds back to the same step and the
	    fade stalls with the marker faintly visible (more often at high frame rates). After raising
	    the marker, once Blizzard's update in a state it fades to 0 (Invalid, Disabled) no longer
	    lowers the alpha, the marker gets alpha 0, which is where Blizzard's fade was heading.

	Limitation: the client never reports a target as out of sight, so the marker doesn't dim behind
	walls, and it doesn't fade under the mouse cursor as Blizzard's does.

	Stored (account-wide, not per layout): TinyTweaksDB.waypointMarker = { show = true?,
	hideWithin = 0..MAX_HIDE_WITHIN? }, each key absent at its default (off, DEFAULT_HIDE_WITHIN) and
	the table absent while both are.

	Taint notes: the only interaction is a post-hook on SuperTrackedFrame's UpdateAlpha, which repeats
	the widget call SetAlpha on that frame, and reads of its alpha, its transparentUntil field and
	the C_Navigation state. TinyTweaks never calls the frame's own methods (SetTargetAlphaForState would
	write Blizzard's alpha table) and never writes a field on it. SuperTrackedFrame is a plain frame,
	not protected, so this applies in combat too. The hook is added the first time the setting is on.

	Performance: the hook runs every rendered frame while the client has a navigation frame (T3,
	decision D13): two table reads while off; three C_Navigation calls and a SetAlpha while on; a
	GetAlpha and a C_Navigation call per frame while a raised marker fades out; no allocation.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local LABEL = "Show waypoint marker"
local DEFAULT_HIDE_WITHIN = 150 -- yards
local MAX_HIDE_WITHIN = 500
local HIDE_WITHIN_STEP = 10

local marker -- SuperTrackedFrame
local hooked = false
local INVALID -- Enum.NavigationState.Invalid
local FADES_TO_ZERO -- { [state] = true } for the states Blizzard fades to alpha 0 (QN:71-77)
local fading = false -- TinyTweaks raised the marker and Blizzard hasn't faded it back to 0 yet
local lastAlpha = 0 -- the marker's alpha after the previous frame's update, while fading

-- Storage ---------------------------------------------------------------------------------------

local function IsOn()
	local db = ns.db.waypointMarker
	return db ~= nil and db.show == true
end

local function HideWithin()
	local db = ns.db.waypointMarker
	return db and db.hideWithin or DEFAULT_HIDE_WITHIN
end

-- Stores one value (nil clears it) and drops the table once nothing differs from the defaults.
local function SetValue(key, value)
	local db = ns.db.waypointMarker or {}
	db[key] = value
	ns.db.waypointMarker = next(db) and db or nil
end

-- Blizzard hook -------------------------------------------------------------------------------

-- Whether the marker should be at alpha 1 now that Blizzard has set its alpha.
local function ShouldShow(frame, hideWithin)
	if C_Navigation.GetTargetState() ~= INVALID or not C_Navigation.HasValidScreenPosition() then
		return false
	end
	local hiddenUntil = frame.transparentUntil
	if hiddenUntil and hiddenUntil > GetTime() then
		return false
	end
	local distance = C_Navigation.GetDistance()
	return not (distance and distance < (hideWithin or DEFAULT_HIDE_WITHIN))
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
	local db = ns.db.waypointMarker
	if db and db.show and ShouldShow(frame, db.hideWithin) then
		frame:SetAlpha(1)
		fading, lastAlpha = true, 1
	elseif fading then
		FinishFade(frame)
	end
end

local function Follow()
	if hooked then
		return
	end
	hooked = true
	hooksecurefunc(marker, "UpdateAlpha", OnUpdateAlpha)
end

local function Toggle(on)
	SetValue("show", on or nil)
	if on then
		Follow()
	end
end

-- Settings ----------------------------------------------------------------------------------------

local show = {
	kind = "toggle",
	label = LABEL,
	tooltip = "Shows the game's marker in the world for what you track: a map pin (Ctrl-click the world map, then click the pin) or a quest.",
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
			tooltip = "The marker fades out when you're closer than this, and comes back when you move away. 0 never hides it.",
			min = 0,
			max = MAX_HIDE_WITHIN,
			step = HIDE_WITHIN_STEP,
			unit = "yd",
			dependsOn = show,
			get = HideWithin,
			set = function(yards)
				SetValue("hideWithin", yards ~= DEFAULT_HIDE_WITHIN and yards or nil)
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

-- Blizzard_QuestNavigation isn't load-on-demand, so it has loaded before TinyTweaks.
function M:Init()
	ns:WhenLoaded("Blizzard_QuestNavigation", function()
		if not HasMarker() then
			return
		end
		marker = SuperTrackedFrame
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
