-- The flight timer in Edit Mode: dragging and snapping the bar, its options, and the switch below the window.

local _, ns = ...

local M = ns.FlightTimer
local Get, Set = M.Get, M.Set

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

local options, position -- its Edit Mode options and the Position panel below them; created on the first click
local section -- TinyTweaks' part of Edit Mode's window; created the first time that opens
local selected = false

local function Round(value)
	return math.floor(value + 0.5)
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

function M.IsEditing()
	return EditModeManagerFrame ~= nil and EditModeManagerFrame:IsShown()
end

-- The options -------------------------------------------------------------------------------------

local function IsPinned()
	return Get(M.X) ~= M.X.default or Get(M.Y) ~= M.Y.default
end

local function ShowPosition()
	ns:ShowPosition(position, {
		pin = IsPinned() and (Get(M.PIN) or "Nothing (placed freely)") or "Default position",
		tooltip = "Where you dropped the flight timer. X and Y Offset move it from here; 0 is exactly the pin."
			.. "\n\nDrag it to pin it somewhere else (the offset resets to 0).",
		x = Get(M.OFFSETS.x),
		y = Get(M.OFFSETS.y),
	})
	options.Reset:SetEnabled(IsPinned() or Get(M.OFFSETS.x) ~= 0 or Get(M.OFFSETS.y) ~= 0)
end

-- Pins the bar's center at x, y from the screen's, with no offset.
local function Pin(x, y, label)
	Set(M.X, x)
	Set(M.Y, y)
	Set(M.OFFSETS.x, 0)
	Set(M.OFFSETS.y, 0)
	Set(M.PIN, label)
	M.PlaceBar()
	if selected then
		ShowPosition()
	end
end

function M.ShowSelected()
	NineSliceUtil.ApplyLayout(M.bar.Highlight, BORDER, selected and SELECTED or HIGHLIGHT)
	if options then
		options:SetShown(selected)
		if selected then
			ShowPosition()
		else
			position:Hide()
		end
	end
end

function M.Deselect()
	if selected then
		selected = false
		M.ShowSelected()
	end
end

-- At the side of the screen the bar isn't on, clear of Edit Mode's window in the middle. Not anchored to
-- the bar: the offset sliders would move away from the cursor with it.
local function PlaceOptions()
	options:ClearAllPoints()
	if Get(M.X) > 0 then
		options:SetPoint("LEFT", UIParent, "LEFT", 20, 0)
	else
		options:SetPoint("RIGHT", UIParent, "RIGHT", -20, 0)
	end
end

local function SetOption(spec, value)
	Set(spec, value)
	M.PlaceBar()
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
	close:SetScript("OnClick", M.Deselect)

	local height = ns:CreateControls(options, {
		{
			kind = "toggle",
			label = "Show destination",
			tooltip = "Shows where you're flying to. Uncheck it to show only the time.",
			get = function()
				return not Get(M.HIDE_DESTINATION)
			end,
			set = function(on)
				Set(M.HIDE_DESTINATION, not on)
				M.PlaceBar()
			end,
		},
		ns.NumberControl(M.SCALE, "Scale", "Size of the whole bar, text included.", Get, SetOption),
		ns.NumberControl(M.WIDTH, "Width", "Length of the bar. Destinations that don't fit are cut off.", Get, SetOption),
	}, -42)
	-- As the button in Blizzard's dialog (EditModeSystemSettingsDialogExtraButtonTemplate).
	local reset = CreateFrame("Button", nil, options, "UIPanelButtonTemplate")
	reset:SetSize(330, 28)
	reset:SetPoint("BOTTOM", 0, 20)
	reset:SetText(HUD_EDIT_MODE_RESET_POSITION)
	reset:SetScript("OnClick", function()
		Pin(M.X.default, M.Y.default)
	end)
	options.Reset = reset
	options:SetSize(OPTIONS_WIDTH, height + 100)

	position = ns:CreatePositionPanel(options, function(axis, value)
		Set(M.OFFSETS[axis], value)
		M.PlaceBar()
		ShowPosition()
	end, ShowPosition)
end

-- Only one frame's options are open in Edit Mode.
function M.Select()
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
	M.ShowSelected()
	ns:RefreshControls()
end

function M.OnDragStop(self)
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

-- The switch --------------------------------------------------------------------------------------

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
		M.SetOn(self:GetChecked())
	end)
	box:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, "Flight Timer", "Shows where you're flying to and the time left, during a flight path. Here it shows a sample to drag, or click for its options.")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	section.Box = box
end

function M.UpdateSection()
	local shown = M.IsEditing()
	if shown and not section then
		CreateSection()
	end
	if section then
		section:SetFrameLevel(math.max(0, EditModeManagerFrame:GetFrameLevel() - 1)) -- behind the window
		section.Box:SetChecked(M.IsOn())
		section:SetShown(shown)
		EditModeManagerFrame.Border:SetAlpha(shown and 0 or 1)
	end
end
