--[[
	FlightTimer: a bar during a flight path with the destination and the time left, and the flight time in the
	tooltips of the destinations at a flight master. On by default; the "Flight Timer" check box in Edit
	Mode's window is the only switch, for both.

	  * Times: the client has no flight time API. FlightTimes.lua has the times other players measured;
	    each flight is timed from takeoff to landing, and a time that differs from it by more than
	    TOLERANCE seconds is stored and used instead. A route with neither is estimated from the known
	    times of its legs, marked "~"; without those, the bar is full and counts the time flown.
	  * At a flight master: the tooltip of a place in reach ends with the flight time, "~" before an estimate,
	    and stays as it is when the time isn't known.
	  * Request Stop, the button that lands early: the bar changes to the next flight master on the way, and to the time
	    left to it. Where only the destination is left, nothing changes. If the time to the next stop isn't known, the
	    bar counts the time flown.
	  * Not learned: flights with a loading screen or an early landing, and flights the UI was reloaded
	    during.
	  * A reload: the flight is stored while the UI is away, and its bar comes back once the client says the
	    player is on a flight. Not after logging out and in, when the time flown is unknown.
	  * Frequent Flier, a Legacy perk, makes flights PERK_SPEED times faster. Times are stored without it.
	  * The flight map's nodes and routes are read when it opens, since they may be gone once a flight is
	    taken. A click counts as a flight only if the player takes off within TAKEOFF_LIMIT seconds.
	  * Edit Mode: while it is open the bar shows, with a sample when not in flight, highlighted like
	    Blizzard's frames. Drag it to move it; click it for its options. It isn't one of Blizzard's
	    Edit Mode systems, but its look is saved and reverted like the rest of a layout's data (decision D27). Dropped, it
	    snaps to the grid and the screen as they do, if Edit Mode's Snap is on, but not to other frames; lines
	    show what to during the drag, as for them.
	  * The check box is in a TinyTweaks section below Edit Mode's window, there also while the timer is off.

	Stored, account-wide: TinyTweaksDB.flightTimer = { show = false }, absent while on;
	TinyTweaksDB.flightTimes[faction][source node ID][destination node ID] = seconds;
	TinyTweaksDB.flightInProgress = the flight, only from PLAYER_LOGOUT to the next PLAYER_ENTERING_WORLD.
	Stored per Edit Mode layout: layout.flightTimer = { x, y, pin, offsetX, offsetY, scale, width,
	hideDestination = true }, each key absent at its default and the table absent while all are. x and y
	are the pin: where the bar's center was dropped, from the screen's center at UIParent's scale; by
	default near the top, above Edit Mode's window; pin is what it snapped to, in words. The offset is from the pin; a drag resets it to 0.

	Taint notes: the bar, its options and the section are addon frames on UIParent, none protected. The
	section is only anchored to the manager, whose layout code iterates its children. SetAlpha, a plain
	widget call, hides the manager's border art behind the section's, which goes around both. Post-hooks on
	TakeTaxiNode and TaxiRequestEarlyLanding, on TaxiNodeOnButtonEnter and FlightMap_FlightPointPinMixin's
	OnMouseEnter, which add a line to GameTooltip with plain widget calls, on the Edit Mode manager's UpdateSystems and the dialog's
	AttachToSystemFrame, and HookScript on the manager's OnShow and OnHide; otherwise only getters
	and one Edit Mode function: the manager's ClearSelectedSystem, outside combat, where Blizzard runs it
	through a secure delegate (EditModeManager.lua), so its work isn't tainted (decision D3).
	The bar is never registered as an Edit Mode system, which would write Blizzard's list.
	NineSliceUtil.ApplyLayout writes only on the frame it is given, which is TinyTweaks' own.

	Performance: an OnUpdate, throttled to TICK seconds, runs only between a click on the flight map and
	the landing, and after a reload during a flight (decision D20). Another runs during a drag of the bar in Edit
	Mode (decision D25); it allocates nothing, and does nothing while the bar is held still. The first sets the text only when the shown second changes.

	Files: this one has what is stored and decides what shows; Routes.lua knows how long a route takes, Flight.lua
	follows the flight, Tooltips.lua adds the time at flight masters, Bar.lua draws the bar, Snapping.lua finds and shows what a dragged bar snaps to, and
	EditMode.lua is everything else in Edit Mode.
]]

local _, ns = ...

local M = {}
ns.FlightTimer = M -- shared by this folder's files only
table.insert(ns.modules, M)

-- Two of its fields are state: M.bar, the bar, created the first time it shows, and M.flight, the flight taken or nil.
-- Bar.lua and Flight.lua set them.

-- Storage ---------------------------------------------------------------------------------------

M.X = { key = "x", default = 0 }
M.Y = { key = "y" } -- its default depends on the screen's height: see Place
M.SCALE = { key = "scale", default = 100, min = 50, max = 200, unit = "%" }
M.WIDTH = { key = "width", default = 220, min = 100, max = 500 }
M.OFFSETS = { x = { key = "offsetX", default = 0 }, y = { key = "offsetY", default = 0 } }
M.PIN = { key = "pin" } -- what the bar snapped to, in words
M.HIDE_DESTINATION = { key = "hideDestination", default = false }

local GetAccount, SetAccount = ns.AccountSettings("flightTimer", { show = true })

function M.IsOn()
	return GetAccount("show")
end

local function GetLook(layout)
	return layout and layout.flightTimer
end

-- One value of the bar's look in the active layout.
function M.Get(spec)
	local look = GetLook(ns:GetLayoutDB())
	return look and look[spec.key] or spec.default
end

local function StoreValue(layout, key, value)
	local look = layout.flightTimer or {}
	look[key] = value
	layout.flightTimer = next(look) and look or nil
end

-- Changes one value; nothing is stored for a default.
function M.Set(spec, value)
	ns:ChangeLayout(StoreValue, spec.key, value ~= spec.default and value or nil)
	M.UpdateRevert()
end

function M.HasUnsavedLook()
	return not ns.IsSameData(GetLook(ns:GetLayoutDB()), GetLook(ns:GetSavedLayoutDB()))
end

function M.RevertLook()
	ns:RevertLayoutPart("flightTimer")
	M.PlaceBar()
	M.UpdateRevert()
end

function M.SetOn(on)
	SetAccount("show", on)
	if not on then
		M.CancelFlight()
	end
	M.Update()
end

-- What shows ------------------------------------------------------------------------------------

local SAMPLE = { name = "Destination", duration = 100, left = 60 }

-- Shows the bar if there is a flight or it is being edited, and what belongs to each.
function M.Update()
	M.UpdateSection()
	local editing = M.IsEditing() and M.IsOn()
	local bar, flight = M.bar, M.flight
	local flying = flight ~= nil and flight.start ~= nil
	if not (editing or flying) then
		if bar then
			M.Deselect()
			bar:Hide()
		end
		return
	end
	if not bar then
		M.CreateBar()
		bar = M.bar
	end
	if not editing then
		M.Deselect()
	end
	M.PlaceBar()
	bar:EnableMouse(editing)
	bar:SetFrameStrata(editing and "HIGH" or "MEDIUM") -- Blizzard's selections are at MEDIUM and take the mouse
	bar.Highlight:SetShown(editing)
	if editing then
		M.ShowSelected()
	end
	bar.Name:SetText(flying and flight.name or SAMPLE.name)
	if flying then
		M.ShowFlight()
	else
		M.ShowTime(SAMPLE.duration, false, SAMPLE.duration - SAMPLE.left)
	end
	bar:Show()
end

-- Hooks -------------------------------------------------------------------------------------------

-- Another layout may be active; the options show the old one's values.
local function OnUpdateSystems()
	M.Deselect()
	M.PlaceBar()
	M.UpdateRevert()
end

local function Follow()
	ns:On("TAXIMAP_OPENED", M.ReadTaxiMap)
	M.FollowFlights()
	M.FollowTooltips()
	ns:WhenLoaded("Blizzard_EditMode", function()
		ns:OnCloseEditModeOptions(M.Deselect)
		EditModeManagerFrame:HookScript("OnShow", M.Update)
		EditModeManagerFrame:HookScript("OnHide", M.Update)
		hooksecurefunc(EditModeManagerFrame, "UpdateSystems", OnUpdateSystems)
		hooksecurefunc(EditModeSystemSettingsDialog, "AttachToSystemFrame", M.Deselect)
	end)
end

-- Init --------------------------------------------------------------------------------------------

local function HasTaxiAPI()
	return type(TakeTaxiNode) == "function" and type(UnitOnTaxi) == "function"
		and type(GetTaxiMapID) == "function" and type(GetNumRoutes) == "function"
		and type(TaxiGetNodeSlot) == "function"
		and C_TaxiMap ~= nil and type(C_TaxiMap.GetAllTaxiNodes) == "function"
		and Enum.FlightPathState ~= nil
		and C_Texture ~= nil and type(C_Texture.GetAtlasInfo) == "function"
		and NineSliceUtil ~= nil and type(NineSliceUtil.ApplyLayout) == "function"
end

function M:Init()
	if not HasTaxiAPI() then
		return
	end
	Follow()
end
