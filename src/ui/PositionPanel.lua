--[[
	The Position panel below the settings of a frame selected in Edit Mode: what the frame is pinned to
	and its X and Y offset from there.
]]

local _, ns = ...

-- A row: label, slider, value box, whose border art reaches ~6px outside it.
local LABEL_WIDTH = 90
local SLIDER_WIDTH = 180
local BOX_WIDTH = 48
local ROW_WIDTH = LABEL_WIDTH + 5 + SLIDER_WIDTH + 10 + BOX_WIDTH + 6
local PANEL_MIN_WIDTH = ROW_WIDTH + 2 * 24
-- The sliders' range is centered on the pin, so 0 is always the middle. A typed value outside it widens
-- the range symmetrically.
local SLIDER_RANGE = 200
local HEIGHT = 140 -- without a note
local NOTE_GAP = 4 -- above the note

local function Round1(value)
	return math.floor(value * 10 + 0.5) / 10
end

local function CreatePositionRow(panel, previous, labelText, height)
	local row = CreateFrame("Frame", nil, panel)
	row:SetSize(ROW_WIDTH, height)
	row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
	row.Label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightMedium")
	row.Label:SetSize(LABEL_WIDTH, height)
	row.Label:SetPoint("LEFT")
	row.Label:SetJustifyH("LEFT")
	row.Label:SetText(labelText)
	return row
end

local function CreatePinRow(panel, previous)
	local row = CreatePositionRow(panel, previous, "Pinned to", 24)
	row.Value = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.Value:SetPoint("LEFT", row.Label, "RIGHT", 5, 0)
	row.Value:SetPoint("RIGHT")
	row.Value:SetJustifyH("LEFT")
	row.Value:SetWordWrap(false)
	if row.SetMouseMotionEnabled then
		row:SetMouseMotionEnabled(true)
	else
		row:EnableMouse(true)
	end
	row:SetScript("OnEnter", function(self)
		if self.tooltip then
			ns:ShowTooltip(self, "Pinned to", self.tooltip)
		end
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	return row
end

local function CreateOffsetRow(panel, previous, labelText, hint, commit, refresh)
	local row = CreatePositionRow(panel, previous, labelText, 32)

	-- Same layout as Blizzard's EditModeSettingSliderTemplate, with a value box like EditModeFineTune's.
	local slider = CreateFrame("Frame", nil, row, "MinimalSliderWithSteppersTemplate")
	slider:SetSize(SLIDER_WIDTH, 32)
	slider:SetPoint("LEFT", row.Label, "RIGHT", 5, 0)
	slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
		if not row.initInProgress then
			commit(Round1(value))
		end
	end, row)
	row.Slider = slider

	local box = ns.CreateValueBox(row, BOX_WIDTH, 7, function(value)
		commit(Round1(value))
	end, refresh)
	box:SetPoint("LEFT", slider, "RIGHT", 10, 0)
	box:SetScript("OnEnter", function(self)
		ns:ShowTooltip(self, labelText, hint .. "\nDrag the slider, or type any value and press Enter.")
	end)
	box:SetScript("OnLeave", GameTooltip_Hide)
	row.Box = box

	return row
end

-- Creates the panel, hidden, below `dialog`. `commit(axis, value)` stores and applies a new offset and
-- calls ShowPosition; `refresh()` calls it for the current one. Parented to UIParent and only anchored
-- to the dialog: Blizzard's ResizeLayoutFrame code would iterate a child, which taints its dialog.
function ns:CreatePositionPanel(dialog, commit, refresh)
	local panel = CreateFrame("Frame", nil, UIParent)
	panel.dialog = dialog
	panel:SetFrameStrata(dialog:GetFrameStrata())
	panel:SetFrameLevel(dialog:GetFrameLevel())
	panel:SetPoint("TOP", dialog, "BOTTOM", 0, 2)
	panel:SetWidth(PANEL_MIN_WIDTH)
	panel:SetHeight(HEIGHT)
	panel:EnableMouse(true)
	panel:Hide()

	local border = CreateFrame("Frame", nil, panel, "DialogBorderTranslucentTemplate")
	border:SetAllPoints()

	panel.Title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	panel.Title:SetPoint("TOP", 0, -15)
	panel.Title:SetText("Position")

	-- Rows are centered; the panel is as wide as the dialog, or wider when the dialog is narrow.
	local top = CreateFrame("Frame", nil, panel)
	top:SetSize(ROW_WIDTH, 1)
	top:SetPoint("TOP", panel.Title, "BOTTOM", 0, -8)

	panel.Pin = CreatePinRow(panel, top)
	panel.X = CreateOffsetRow(panel, panel.Pin, "X Offset", "Distance from the pin. Positive moves right, negative moves left.", function(value)
		commit("x", value)
	end, refresh)
	panel.Y = CreateOffsetRow(panel, panel.X, "Y Offset", "Distance from the pin. Positive moves up, negative moves down.", function(value)
		commit("y", value)
	end, refresh)

	panel.Note = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	panel.Note:SetPoint("TOPLEFT", panel.Y, "BOTTOMLEFT", 0, -NOTE_GAP)
	panel.Note:SetWidth(ROW_WIDTH)
	panel.Note:SetJustifyH("LEFT")
	return panel
end

local function ShowOffset(row, value, editable)
	row.Label:SetFontObject(editable and "GameFontHighlightMedium" or "GameFontDisableMed2")
	row.Slider:SetEnabled(editable)
	row.Box:SetEnabled(editable)
	row.Box:SetAlpha(editable and 1 or 0.5)

	if not row.Slider.Slider:IsDraggingThumb() then
		local range = math.max(SLIDER_RANGE, math.ceil(math.abs(value)))
		row.initInProgress = true
		row.Slider:Init(value, -range, range, 2 * range, {})
		row.initInProgress = false
	end
	if not row.Box:HasFocus() then
		row.Box:SetText(editable and string.format(value % 1 == 0 and "%d" or "%.1f", value) or "")
		row.Box:SetCursorPosition(0)
	end
end

-- Shows a position panel with `position`: { pin = label, tooltip, disabled, x, y, note? }. note is a line below the
-- rows, such as why they are disabled.
function ns:ShowPosition(panel, position)
	panel:Show()
	panel:SetWidth(math.max(panel.dialog:GetWidth(), PANEL_MIN_WIDTH))
	panel.Pin.Value:SetText(position.pin)
	panel.Pin.Value:SetFontObject(position.disabled and "GameFontDisable" or "GameFontHighlight")
	panel.Pin.tooltip = position.tooltip
	ShowOffset(panel.X, position.x, not position.disabled)
	ShowOffset(panel.Y, position.y, not position.disabled)
	panel.Note:SetText(position.note or "")
	panel.Note:SetShown(position.note ~= nil)
	panel:SetHeight(HEIGHT + (position.note and NOTE_GAP + panel.Note:GetStringHeight() or 0))
end
