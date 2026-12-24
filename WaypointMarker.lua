--[[
	WaypointMarker: shows Blizzard's in-world marker for what the player super-tracks: a map pin
	(Ctrl-click on the world map, then click the pin) or a quest. Off by default; a checkbox on the
	TinyTweaks settings page turns it on.

	  * Blizzard's SuperTrackedFrame draws the marker (icon, distance, arrow at the screen edge) and
	    sets its alpha every frame from the navigation state the client reports. The Forever client
	    reports every target as Invalid, which Blizzard draws at alpha 0, and has no setting for it
	    (the showInGameNavigation CVar doesn't exist there).
	  * While on, after each of Blizzard's alpha updates the marker gets alpha 1 again when the state
	    is Invalid, the target has a valid screen position and Blizzard's brief hide after a tracking
	    change is over. Any other state keeps Blizzard's alpha, so a client that reports real states
	    is left alone.
	  * Within the hide range (Hide within on the page, default 150 yards, 0 for never) the marker is
	    left to Blizzard too, which fades it out; it shows again beyond the range. The client reports
	    the same Invalid state right at the target, so the distance is all there is to go by.
	  * Turning it off leaves the marker to Blizzard, which fades it out.

	Limitation: the client never reports a target as out of sight, so the marker doesn't dim behind
	walls, and it doesn't fade under the mouse cursor as Blizzard's does.

	Stored (account-wide, not per layout): TinyTweaksDB.waypointMarker = { show = true?,
	hideWithin = 0..MAX_HIDE_WITHIN? }, each key absent at its default (off, DEFAULT_HIDE_WITHIN) and
	the table absent while both are.

	Taint notes: the only interaction is a post-hook on SuperTrackedFrame's UpdateAlpha, which repeats
	the widget call SetAlpha on that frame, and reads of its transparentUntil field and the
	C_Navigation state. TinyTweaks never calls the frame's own methods (SetTargetAlphaForState would
	write Blizzard's alpha table) and never writes a field on it. SuperTrackedFrame is a plain frame,
	not protected, so this applies in combat too. The hook is added the first time the setting is on.

	Performance: the hook runs every rendered frame while the client has a navigation frame (T3,
	decision D13): two table reads while off; three C_Navigation calls and a SetAlpha while on; no
	allocation.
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

-- Compute ---------------------------------------------------------------------------------------

local function RoundToStep(yards)
	return math.floor(yards / HIDE_WITHIN_STEP + 0.5) * HIDE_WITHIN_STEP
end

local function FormatHideWithin(yards)
	return yards == 0 and "Never" or (yards .. " yd")
end

-- Blizzard hook -------------------------------------------------------------------------------

-- After Blizzard sets the marker's alpha (SuperTrackedFrame.lua, UpdateAlpha, every frame).
local function OnUpdateAlpha(frame)
	local db = ns.db.waypointMarker
	if not (db and db.show) or C_Navigation.GetTargetState() ~= INVALID or not C_Navigation.HasValidScreenPosition() then
		return
	end
	local hiddenUntil = frame.transparentUntil
	if hiddenUntil and hiddenUntil > GetTime() then
		return
	end
	local distance = C_Navigation.GetDistance()
	if distance and distance < (db.hideWithin or DEFAULT_HIDE_WITHIN) then
		return
	end
	frame:SetAlpha(1)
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

-- Settings page section -------------------------------------------------------------------------

local function BuildSection(page)
	local section = CreateFrame("Frame", nil, page)
	section:SetSize(400, 64)

	local box = ns:CreateCheckbox(section, LABEL)
	box:SetPoint("TOPLEFT")
	box:SetScript("OnClick", function(self)
		Toggle(self:GetChecked())
	end)
	box:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, LABEL, "Shows the game's marker in the world for what you track: a map pin (Ctrl-click the world map, then click the pin) or a quest.")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)

	-- Hide within [<]----o----[>] 150 yd
	local label = section:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 30, -8)
	label:SetText("Hide within")
	local slider = CreateFrame("Frame", nil, section, "MinimalSliderWithSteppersTemplate")
	slider:SetWidth(200)
	slider:SetPoint("LEFT", label, "RIGHT", 4, 0)
	local value = section:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	value:SetPoint("LEFT", slider, "RIGHT", 4, 0)
	slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, yards)
		yards = RoundToStep(yards)
		SetValue("hideWithin", yards ~= DEFAULT_HIDE_WITHIN and yards or nil)
		value:SetText(FormatHideWithin(yards))
	end, section)

	section:SetScript("OnShow", function()
		box:SetChecked(IsOn())
		local yards = HideWithin()
		slider:Init(yards, 0, MAX_HIDE_WITHIN, MAX_HIDE_WITHIN / HIDE_WITHIN_STEP)
		value:SetText(FormatHideWithin(yards))
	end)
	return section
end

-- Init ------------------------------------------------------------------------------------------

local function HasMarker()
	return SuperTrackedFrame ~= nil and type(SuperTrackedFrame.UpdateAlpha) == "function"
		and C_Navigation ~= nil and type(C_Navigation.GetTargetState) == "function"
		and type(C_Navigation.HasValidScreenPosition) == "function" and type(C_Navigation.GetDistance) == "function"
		and Enum.NavigationState ~= nil and Enum.NavigationState.Invalid ~= nil
end

-- Blizzard_QuestNavigation isn't load-on-demand, so it has loaded before TinyTweaks.
function M:Init()
	ns:WhenLoaded("Blizzard_QuestNavigation", function()
		if not HasMarker() then
			return
		end
		marker = SuperTrackedFrame
		INVALID = Enum.NavigationState.Invalid
		if IsOn() then
			Follow()
		end
	end)
	if marker then
		ns:AddPageSection(BuildSection)
	end
end
