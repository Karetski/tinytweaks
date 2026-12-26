--[[
	FlightTimer: a bar during a flight path with the destination and the time left. On by default;
	the "Flight Timer" check box in Edit Mode's window is its only switch.

	  * Times: the client has no flight time API. FlightTimes.lua has the times other players measured;
	    each flight is timed from takeoff to landing, and a time that differs from it by more than
	    TOLERANCE seconds is stored and used instead. A route with neither is estimated from the known
	    times of its legs, marked "~"; without those, the bar is full and counts the time flown.
	  * Not learned: flights with a loading screen or an early landing, and flights the UI was reloaded
	    during.
	  * A reload: the flight is stored while the UI is away, and its bar comes back once the client says the
	    player is on a flight. Not after logging out and in, when the time flown is unknown.
	  * Frequent Flier, a Legacy perk, makes flights PERK_SPEED times faster. Times are stored without it.
	  * The flight map's nodes and routes are read when it opens, since they may be gone once a flight is
	    taken. A click counts as a flight only if the player takes off within TAKEOFF_LIMIT seconds.
	  * Edit Mode: while it is open the bar shows, with a sample when not in flight, highlighted like
	    Blizzard's frames. Drag it to move it; click it for its options. It isn't one of Blizzard's
	    Edit Mode systems: changes are saved at once, and Save and Revert don't cover them. Dropped, it
	    snaps to the grid and the screen as they do, if Edit Mode's Snap is on, but not to other frames.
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
	TakeTaxiNode and TaxiRequestEarlyLanding, on the Edit Mode manager's UpdateSystems and the dialog's
	AttachToSystemFrame, and HookScript on the manager's OnShow and OnHide; otherwise only getters
	and one Edit Mode function: the manager's ClearSelectedSystem, outside combat, where Blizzard runs it
	through a secure delegate (EditModeManager.lua), so its work isn't tainted (decision D3).
	The bar is never registered as an Edit Mode system, which would write Blizzard's list.
	NineSliceUtil.ApplyLayout writes only on the frame it is given, which is TinyTweaks' own.

	Performance: an OnUpdate, throttled to TICK seconds, runs only between a click on the flight map and
	the landing, and after a reload during a flight (decision D20). It sets the text only when the shown second changes.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local SCALE = { key = "scale", default = 100, min = 50, max = 200 } -- percent
local WIDTH = { key = "width", default = 220, min = 100, max = 500 }
local X = { key = "x", default = 0 }
local Y = { key = "y" } -- its default depends on the screen's height: see Place

local TICK = 0.2
local TAKEOFF_LIMIT = 10
local TOLERANCE = 2
local PERK_NODE, PERK_SPEED = 110300, 1.2 -- Frequent Flier in the Adventure Legacy tree, from InFlight
local SAMPLE = { name = "Destination", duration = 100, left = 60 }

local HEIGHT = 11 -- Blizzard's cast bar's; its art gets blurry when drawn larger
local TEXT_SCALE = 0.9 -- the small font at 9 points instead of 10
local TOP_GAP = 70 -- from the top of the screen to the bar's center: above Edit Mode's window, which starts at 100
local FILL = "ui-castingbar-filling-standard" -- gold; shown gray and tinted with COLOR
local COLOR = { 1, 0.5, 0.1 } -- orange
local SECTION_HEIGHT = 90 -- of TinyTweaks' part of Edit Mode's window
local SNAP_RANGE = 8 -- on screen, as EditModeMagnetismManager.magnetismRange
local OPTIONS_WIDTH = 480 -- as wide as the settings window, whose controls it uses

-- Blizzard's border for Edit Mode frames (EditModeSystemSelectionLayout, EditModeSystemTemplates.lua).
local HIGHLIGHT, SELECTED = "editmode-actionbar-highlight", "editmode-actionbar-selected"
local BORDER = {
	TopRightCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = 8 },
	TopLeftCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = 8 },
	BottomLeftCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = -8 },
	BottomRightCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = -8 },
	TopEdge = { atlas = "_%s-NineSlice-EdgeTop" },
	BottomEdge = { atlas = "_%s-NineSlice-EdgeBottom" },
	LeftEdge = { atlas = "!%s-NineSlice-EdgeLeft" },
	RightEdge = { atlas = "!%s-NineSlice-EdgeRight" },
	Center = { atlas = "%s-NineSlice-Center", x = -8, y = 8, x1 = 8, y1 = -8 },
}

local bar -- created the first time it shows
local options, position -- its Edit Mode options and the Position panel below them; created on the first click
local section -- TinyTweaks' part of Edit Mode's window; created the first time that opens
local selected = false
local watcher -- its OnUpdate runs while there is a flight
local taxiMap -- the last opened flight map: { source?, ids, names, stops }, the last three by slot
-- The flight taken: { faction, source, destination, name, factor, duration?, estimated, requested,
-- start? (once in the air), startBefore? (its start, until a reloaded UI sees it in the air), interrupted? };
-- or nil.
local flight

-- Storage ---------------------------------------------------------------------------------------

local GetAccount, SetAccount = ns.AccountSettings("flightTimer", { show = true })

local function IsOn()
	return GetAccount("show")
end

local function Get(spec)
	local layout = ns:GetLayoutDB(false)
	local look = layout and layout.flightTimer
	return look and look[spec.key] or spec.default
end

-- Stores one value for the active layout, nothing at the default.
local function Set(spec, value)
	local layout = ns:GetLayoutDB(true)
	if not layout then
		return
	end
	local look = layout.flightTimer or {}
	look[spec.key] = value ~= spec.default and value or nil
	layout.flightTimer = next(look) and look or nil
end

local OFFSETS = { x = { key = "offsetX", default = 0 }, y = { key = "offsetY", default = 0 } }
local PIN = { key = "pin" } -- what the bar snapped to, in words
local HIDE_DESTINATION = { key = "hideDestination", default = false }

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

local function Learn(faction, source, destination, seconds)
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

-- Compute ---------------------------------------------------------------------------------------

local function Round(value)
	return math.floor(value + 0.5)
end

local function FormatTime(seconds)
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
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
local function SpeedFactor()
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

-- Where one axis of a dropped bar snaps, by the rules of Blizzard's EditModeMagnetismManager:
-- FindClosestGridLine. `center` is the bar's from the screen's, `half` and `screenHalf` are half their
-- sizes, `spacing` is the grid's or nil without one, `low` and `high` name the sides. Returns the new
-- center and what it snapped to, or nil when nothing is within `range`.
local function SnapAxis(center, half, screenHalf, spacing, range, low, high)
	local sides = { [low] = center - half, [high] = center + half, CENTER = center }
	local distance, move, snap
	local function Try(point, target, relativePoint, offset)
		local away = math.abs(target - sides[point])
		if away <= range and (not distance or away < distance) then
			distance, move = away, target - sides[point]
			snap = { point = point, relativePoint = relativePoint, offset = offset }
		end
	end
	Try(low, -screenHalf, low)
	Try(high, screenHalf, high)
	for _, point in ipairs({ "CENTER", low, high }) do
		Try(point, 0, "CENTER")
	end
	for line = 1, spacing and math.floor(screenHalf / spacing) or 0 do
		for _, point in ipairs({ low, high, "CENTER" }) do
			Try(point, line * spacing, point, line * spacing)
			Try(point, -line * spacing, point, -line * spacing)
		end
	end
	return move and center + move, snap
end

-- The bar -----------------------------------------------------------------------------------------

-- Adds a piece of Blizzard's cast bar art that reaches `edge` out of the bar, scaled to its height
-- with only the middle stretched.
local function AddArt(atlas, layer, sublevel, edge)
	local texture = bar:CreateTexture(nil, layer, nil, sublevel)
	texture:SetAtlas(atlas)
	local info = C_Texture.GetAtlasInfo(atlas)
	local scale = info and (HEIGHT + 2 * edge) / info.height or 1
	if info then
		texture:SetTextureSliceMargins(info.height / 2, 0, info.height / 2, 0)
		texture:SetScale(scale)
	end
	edge = edge / scale -- offsets are in the texture's scale
	texture:SetPoint("TOPLEFT", bar, "TOPLEFT", -edge, edge)
	texture:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", edge, -edge)
end

-- Puts the bar where the active layout has it. Its offsets are in its own scale.
local function Place()
	if not bar or not IsOn() then
		return
	end
	Y.default = math.floor(UIParent:GetHeight() / 2) - TOP_GAP
	local scale = Get(SCALE) / 100
	bar:SetScale(scale)
	bar:SetWidth(Get(WIDTH))
	bar:ClearAllPoints()
	bar:SetPoint("CENTER", UIParent, "CENTER",
		(Get(X) + Get(OFFSETS.x)) / scale, (Get(Y) + Get(OFFSETS.y)) / scale)

	local hidden = Get(HIDE_DESTINATION)
	bar.Name:SetShown(not hidden)
	bar.Time:ClearAllPoints()
	if hidden then
		bar.Time:SetPoint("CENTER")
	else
		bar.Time:SetPoint("RIGHT", -6, 0)
	end
end

-- Shows a duration and what is left of it, or without a duration the time flown.
local function ShowTime(duration, estimated, flown)
	local seconds
	if duration then
		local left = math.max(0, duration - flown)
		bar:SetMinMaxValues(0, duration)
		bar:SetValue(left)
		seconds = math.ceil(left)
	else
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(1)
		seconds = math.floor(flown)
	end
	if seconds ~= bar.seconds or estimated ~= bar.estimated then
		bar.seconds, bar.estimated = seconds, estimated
		bar.Time:SetText((estimated and "~" or "") .. FormatTime(seconds))
	end
end

local function ShowFlight()
	ShowTime(flight.duration, flight.estimated, GetTime() - flight.start)
end

-- Edit Mode ---------------------------------------------------------------------------------------

local function IsEditing()
	return EditModeManagerFrame ~= nil and EditModeManagerFrame:IsShown()
end

local function IsPinned()
	return Get(X) ~= X.default or Get(Y) ~= Y.default
end

local function ShowPosition()
	ns:ShowPosition(position, {
		pin = IsPinned() and (Get(PIN) or "Nothing (placed freely)") or "Default position",
		tooltip = "Where you dropped the flight timer. X and Y Offset move it from here; 0 is exactly the pin."
			.. "\n\nDrag it to pin it somewhere else (the offset resets to 0).",
		x = Get(OFFSETS.x),
		y = Get(OFFSETS.y),
	})
	options.Reset:SetEnabled(IsPinned() or Get(OFFSETS.x) ~= 0 or Get(OFFSETS.y) ~= 0)
end

-- Pins the bar's center at x, y from the screen's, with no offset.
local function Pin(x, y, label)
	Set(X, x)
	Set(Y, y)
	Set(OFFSETS.x, 0)
	Set(OFFSETS.y, 0)
	Set(PIN, label)
	Place()
	if selected then
		ShowPosition()
	end
end

local function ShowSelected()
	NineSliceUtil.ApplyLayout(bar.Highlight, BORDER, selected and SELECTED or HIGHLIGHT)
	if options then
		options:SetShown(selected)
		if selected then
			ShowPosition()
		else
			position:Hide()
		end
	end
end

local function Deselect()
	if selected then
		selected = false
		ShowSelected()
	end
end

-- At the side of the screen the bar isn't on, clear of Edit Mode's window in the middle. Not anchored to
-- the bar: the offset sliders would move away from the cursor with it.
local function PlaceOptions()
	options:ClearAllPoints()
	if Get(X) > 0 then
		options:SetPoint("LEFT", UIParent, "LEFT", 20, 0)
	else
		options:SetPoint("RIGHT", UIParent, "RIGHT", -20, 0)
	end
end

local function Option(spec, label, tooltip, unit)
	return {
		kind = "number",
		label = label,
		tooltip = tooltip,
		unit = unit,
		min = spec.min,
		max = spec.max,
		get = function()
			return Get(spec)
		end,
		set = function(value)
			Set(spec, value)
			Place()
		end,
	}
end

local function CreateOptions()
	options = CreateFrame("Frame", nil, UIParent)
	options:SetFrameStrata("DIALOG")
	options:SetFrameLevel(200)
	options:SetClampedToScreen(true)
	options:EnableMouse(true)
	local border = CreateFrame("Frame", nil, options, "DialogBorderTranslucentTemplate")
	border:SetAllPoints()
	local title = options:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	title:SetPoint("TOP", 0, -15)
	title:SetText("Flight Timer")
	local close = CreateFrame("Button", nil, options, "UIPanelCloseButtonNoScripts")
	close:SetPoint("TOPRIGHT")
	close:SetScript("OnClick", Deselect)

	local height = ns:CreateControls(options, {
		{
			kind = "toggle",
			label = "Show destination",
			tooltip = "Shows where you're flying to. Uncheck it to show only the time.",
			get = function()
				return not Get(HIDE_DESTINATION)
			end,
			set = function(on)
				Set(HIDE_DESTINATION, not on)
				Place()
			end,
		},
		Option(SCALE, "Scale", "Size of the whole bar, text included.", "%"),
		Option(WIDTH, "Width", "Length of the bar. Destinations that don't fit are cut off."),
	}, -42)
	-- As the button in Blizzard's dialog (EditModeSystemSettingsDialogExtraButtonTemplate).
	local reset = CreateFrame("Button", nil, options, "UIPanelButtonTemplate")
	reset:SetSize(330, 28)
	reset:SetPoint("BOTTOM", 0, 20)
	reset:SetText(HUD_EDIT_MODE_RESET_POSITION)
	reset:SetScript("OnClick", function()
		Pin(X.default, Y.default)
	end)
	options.Reset = reset
	options:SetSize(OPTIONS_WIDTH, height + 100)

	position = ns:CreatePositionPanel(options, function(axis, value)
		Set(OFFSETS[axis], value)
		Place()
		ShowPosition()
	end, ShowPosition)
end

-- Only one frame's options are open in Edit Mode.
local function Select()
	if EditModeSystemSettingsDialog:IsShown() then
		if InCombatLockdown() then
			UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1, 0.1, 0.1)
			return
		end
		EditModeManagerFrame:ClearSelectedSystem() -- taint-ok: out of combat Blizzard runs it through a secure delegate (D3)
	end
	selected = true
	if not options then
		CreateOptions()
	end
	PlaceOptions()
	ShowSelected()
	ns:RefreshControls()
end

local function OnDragStop(self)
	self:StopMovingOrSizing()
	local x, y = self:GetCenter()
	local scale = self:GetScale()
	local halfWidth, halfHeight = UIParent:GetWidth() / 2, UIParent:GetHeight() / 2
	x, y = x * scale - halfWidth, y * scale - halfHeight

	local labels = {}
	local function Snapped(center, size, halfScreen, low, high)
		local grid = EditModeManagerFrame.Grid
		local to, snap = SnapAxis(center, size * scale / 2, halfScreen, grid:IsShown() and grid.gridSpacing or nil,
			SNAP_RANGE / UIParent:GetEffectiveScale(), low, high)
		if snap then
			table.insert(labels, ns:DescribeScreenSnap(snap))
		end
		return to
	end
	local snapX, snapY
	if EditModeManagerFrame:IsSnapEnabled() then
		snapX = Snapped(x, self:GetWidth(), halfWidth, "LEFT", "RIGHT")
		snapY = Snapped(y, self:GetHeight(), halfHeight, "BOTTOM", "TOP")
	end
	Pin(snapX or Round(x), snapY or Round(y), #labels > 0 and ns:JoinSnapLabels(labels) or nil)
	if selected then
		PlaceOptions()
	end
end

local function CreateBar()
	bar = CreateFrame("StatusBar", nil, UIParent)
	bar:SetHeight(HEIGHT)
	bar:SetStatusBarTexture(FILL)
	bar:SetStatusBarDesaturated(true)
	bar:SetStatusBarColor(COLOR[1], COLOR[2], COLOR[3])
	bar:SetClampedToScreen(true)
	bar:SetMovable(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnMouseDown", Select)
	bar:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	bar:SetScript("OnDragStop", OnDragStop)
	bar:Hide()
	AddArt("ui-castingbar-background", "BACKGROUND", 2, 1)
	AddArt("ui-castingbar-frame", "ARTWORK", 4, 2)

	bar.Name = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.Time = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.Name:SetTextScale(TEXT_SCALE)
	bar.Time:SetTextScale(TEXT_SCALE)
	bar.Name:SetPoint("LEFT", 6, 0)
	bar.Name:SetPoint("RIGHT", bar.Time, "LEFT", -6, 0)
	bar.Name:SetJustifyH("LEFT")
	bar.Name:SetWordWrap(false)

	bar.Highlight = CreateFrame("Frame", nil, bar)
	bar.Highlight:SetAllPoints()
end

local Update

local function SetOn(on)
	SetAccount("show", on)
	if not on then
		flight = nil
		watcher:Hide()
	end
	Update()
end

-- One border around Edit Mode's window and, below it, a section that looks like the window's own: its
-- divider, a heading like those of its list, and a check box in the art and place of the list's.
local function CreateSection()
	local manager = EditModeManagerFrame
	section = CreateFrame("Frame", nil, UIParent)
	section:SetFrameStrata("DIALOG")
	section:SetPoint("TOPLEFT", manager, "TOPLEFT", 0, 0)
	section:SetPoint("BOTTOMRIGHT", manager, "BOTTOMRIGHT", 0, -SECTION_HEIGHT)
	section:EnableMouse(true) -- clicks on it don't reach the frames behind it
	local border = CreateFrame("Frame", nil, section, "DialogBorderTranslucentTemplate")
	border:SetAllPoints()

	local divider = section:CreateTexture(nil, "ARTWORK")
	divider:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-OnlineDivider")
	divider:SetSize(330, 16)
	divider:SetPoint("TOP", manager, "BOTTOM", 0, 4)
	local title = section:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("LEFT", manager, "BOTTOMLEFT", 25, -26)
	title:SetText("TinyTweaks")

	local box = ns:CreateCheckbox(section, "Flight Timer")
	box:SetPoint("TOPLEFT", manager, "BOTTOMLEFT", 20, -42)
	box.Text:SetFontObject("GameFontHighlightMedium")
	box.Text:ClearAllPoints()
	box.Text:SetPoint("LEFT", box, "RIGHT", 5, 0)
	box:SetScript("OnClick", function(self)
		SetOn(self:GetChecked())
	end)
	box:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, "Flight Timer", "Shows where you're flying to and the time left, during a flight path. Here it shows a sample to drag, or click for its options.")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	section.Box = box
end

local function UpdateSection()
	local shown = IsEditing()
	if shown and not section then
		CreateSection()
	end
	if section then
		section:SetFrameLevel(math.max(0, EditModeManagerFrame:GetFrameLevel() - 1)) -- behind the window
		section.Box:SetChecked(IsOn())
		section:SetShown(shown)
		EditModeManagerFrame.Border:SetAlpha(shown and 0 or 1)
	end
end

-- Shows the bar if there is a flight or it is being edited, and what belongs to each.
function Update()
	UpdateSection()
	local editing = IsEditing() and IsOn()
	local flying = flight ~= nil and flight.start ~= nil
	if not (editing or flying) then
		if bar then
			Deselect()
			bar:Hide()
		end
		return
	end
	if not bar then
		CreateBar()
	end
	if not editing then
		Deselect()
	end
	Place()
	bar:EnableMouse(editing)
	bar:SetFrameStrata(editing and "HIGH" or "MEDIUM") -- Blizzard's selections are at MEDIUM and take the mouse
	bar.Highlight:SetShown(editing)
	if editing then
		ShowSelected()
	end
	bar.Name:SetText(flying and flight.name or SAMPLE.name)
	if flying then
		ShowFlight()
	else
		ShowTime(SAMPLE.duration, false, SAMPLE.duration - SAMPLE.left)
	end
	bar:Show()
end

-- Flights -----------------------------------------------------------------------------------------

-- The node IDs of a route, both ends included; nil when one is unknown.
local function ReadStops(slot, ids)
	local stops = {}
	local legs = GetNumRoutes(slot)
	for leg = 1, legs do
		stops[leg] = ids[TaxiGetNodeSlot(slot, leg, true)]
		if not stops[leg] then
			return nil
		end
	end
	stops[legs + 1] = ids[slot]
	return stops
end

local function ReadTaxiMap()
	taxiMap = nil
	local mapID = IsOn() and GetTaxiMapID()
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
			taxiMap.names[node.slotIndex] = node.name:gsub(", .*$", "") -- "Crossroads, The Barrens"
			taxiMap.stops[node.slotIndex] = ReadStops(node.slotIndex, ids)
		end
	end
end

local function EndFlight()
	flight = nil
	watcher:Hide()
	Update()
end

local function OnTakeTaxiNode(slot)
	local name = taxiMap and taxiMap.names[slot]
	if not name or not IsOn() then
		return
	end
	local faction, factor = UnitFactionGroup("player"), SpeedFactor()
	local source, destination = taxiMap.source, taxiMap.ids[slot]
	local duration, estimated
	if source then
		duration, estimated = RouteTime(faction, taxiMap.stops[slot] or { source, destination })
	end
	flight = {
		faction = faction,
		source = source,
		destination = destination,
		name = name,
		factor = factor,
		duration = duration and duration * factor,
		estimated = estimated == true,
		requested = GetTime(),
	}
	watcher:Show()
end

local function Land()
	if flight.source and not flight.interrupted then
		Learn(flight.faction, flight.source, flight.destination, Round((GetTime() - flight.start) / flight.factor))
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
	local onTaxi = UnitOnTaxi("player")
	if flight.start then
		if onTaxi then
			ShowFlight()
		else
			Land()
		end
	elseif onTaxi then
		flight.start = flight.startBefore or GetTime()
		Update()
	elseif GetTime() - flight.requested > TAKEOFF_LIMIT then
		EndFlight()
	end
end

-- The flight's time no longer says how long the route takes.
local function Interrupt()
	if flight then
		flight.interrupted = true
	end
end

local function SaveFlight()
	ns.db.flightInProgress = flight
end

-- Waits for the client to report the flight, as after a click on the flight map. GetTime goes on across
-- a reload.
local function RestoreFlight(_, _, isReload)
	local saved = ns.db.flightInProgress
	ns.db.flightInProgress = nil
	if not saved or not isReload then
		return
	end
	flight = saved
	flight.startBefore, flight.start = flight.start or flight.startBefore, nil
	flight.requested = GetTime()
	flight.interrupted = true
	watcher:Show()
end

-- The bird lands at a stop on the way, at a time nobody knows.
local function OnEarlyLanding()
	if flight then
		Interrupt()
		flight.duration, flight.estimated = nil, false
	end
end

-- Hooks -------------------------------------------------------------------------------------------

-- Another layout may be active; the options show the old one's values.
local function OnUpdateSystems()
	Deselect()
	Place()
end

local function Follow()
	watcher = CreateFrame("Frame")
	watcher:Hide()
	watcher:SetScript("OnUpdate", OnUpdate)
	ns:On("TAXIMAP_OPENED", ReadTaxiMap)
	ns:On("PLAYER_LEAVING_WORLD", Interrupt)
	ns:On("PLAYER_LOGOUT", SaveFlight)
	ns:On("PLAYER_ENTERING_WORLD", RestoreFlight)
	hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode)
	if type(TaxiRequestEarlyLanding) == "function" then
		hooksecurefunc("TaxiRequestEarlyLanding", OnEarlyLanding)
	end
	ns:WhenLoaded("Blizzard_EditMode", function()
		EditModeManagerFrame:HookScript("OnShow", Update)
		EditModeManagerFrame:HookScript("OnHide", Update)
		hooksecurefunc(EditModeManagerFrame, "UpdateSystems", OnUpdateSystems)
		hooksecurefunc(EditModeSystemSettingsDialog, "AttachToSystemFrame", Deselect)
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
