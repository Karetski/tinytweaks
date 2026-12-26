-- The Group Layout panel, next to the settings of the raid frames in Edit Mode.

local _, ns = ...

local M = ns.RaidGroupGrid

local panel

local PANEL_WIDTH = 280
-- Everything but the preview and the note: title, checkbox, rows, gaps and a 16 px bottom inset.
local PANEL_BASE_HEIGHT = 248
local PREVIEW_CELL_W, PREVIEW_CELL_H, PREVIEW_GAP = 22, 16, 3
local SELECTED_COLOR = { 1, 0.82, 0 }

local CORNER_NAMES = {
	TOPLEFT = "Top left",
	TOPRIGHT = "Top right",
	BOTTOMLEFT = "Bottom left",
	BOTTOMRIGHT = "Bottom right",
}

local function OnConfigChanged()
	M:Refresh()
	M:UpdatePanel()
end

local function SetConfig(key, value)
	M.GetConfig(true)[key] = value
	OnConfigChanged()
end

local function CreateRow(parent, labelText, height)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(PANEL_WIDTH - 40, height or 26)
	row.Label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.Label:SetPoint("TOPLEFT", 0, -5)
	row.Label:SetText(labelText)
	return row
end

-- Columns [-] 2 [+]  4 rows
local function CreateColumnsRow(parent)
	local row = CreateRow(parent, "Columns")
	local minus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	minus:SetSize(24, 22)
	minus:SetPoint("LEFT", 70, 0)
	minus:SetText("-")
	local value = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	value:SetSize(26, 22)
	value:SetPoint("LEFT", minus, "RIGHT", 2, 0)
	local plus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	plus:SetSize(24, 22)
	plus:SetPoint("LEFT", value, "RIGHT", 2, 0)
	plus:SetText("+")
	local rowsText = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	rowsText:SetPoint("LEFT", plus, "RIGHT", 8, 0)

	local function Step(delta)
		local columns = M.GetGridSize(M.GetConfig(true).columns) + delta
		if columns >= 1 and columns <= NUM_RAID_GROUPS then
			SetConfig("columns", columns)
		end
	end
	minus:SetScript("OnClick", function()
		Step(-1)
	end)
	plus:SetScript("OnClick", function()
		Step(1)
	end)

	row.Update = function(_, cfg, enabled)
		local cols, rows = M.GetGridSize(cfg.columns)
		value:SetText(tostring(cols))
		value:SetAlpha(enabled and 1 or 0.5)
		rowsText:SetText(rows == 1 and "1 row" or (rows .. " rows"))
		minus:SetEnabled(enabled and cols > 1)
		plus:SetEnabled(enabled and cols < NUM_RAID_GROUPS)
	end
	return row
end

-- Order [Across] [Down]
local function CreateOrderRow(parent)
	local row = CreateRow(parent, "Order")
	local buttons = {}
	local options = {
		{ "across", "Across", "Fill each row, then the next row." },
		{ "down", "Down", "Fill each column, then the next column." },
	}
	for i, option in ipairs(options) do
		local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
		button:SetSize(80, 22)
		button:SetPoint("LEFT", 70 + (i - 1) * 84, 0)
		button:SetText(option[2])
		button.value = option[1]
		button:SetScript("OnClick", function()
			SetConfig("order", option[1])
		end)
		button:SetScript("OnEnter", function(self)
			ns:ShowTooltip(self, option[2], option[3])
		end)
		button:SetScript("OnLeave", GameTooltip_Hide)
		buttons[i] = button
	end
	row.Update = function(_, cfg, enabled)
		for _, button in ipairs(buttons) do
			local selected = button.value == cfg.order
			button:SetEnabled(enabled)
			if selected then
				button:LockHighlight()
				button:GetFontString():SetTextColor(unpack(SELECTED_COLOR))
			else
				button:UnlockHighlight()
				button:GetFontString():SetTextColor(1, 1, 1)
			end
			if not enabled then
				button:GetFontString():SetTextColor(0.5, 0.5, 0.5)
			end
		end
	end
	return row
end

-- Start: 2x2 corner picker. Each button is a small box with a dot in its corner.
local function CreateCornerRow(parent)
	local row = CreateRow(parent, "Start", 40)
	local name = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	local buttons = {}
	local size, gap = 26, 4
	local corners = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
	for i, corner in ipairs(corners) do
		local button = CreateFrame("Button", nil, row)
		button:SetSize(size, 18)
		local col, r = (i - 1) % 2, math.floor((i - 1) / 2)
		button:SetPoint("TOPLEFT", 70 + col * (size + gap), -r * (18 + gap))
		button.Background = button:CreateTexture(nil, "BACKGROUND")
		button.Background:SetAllPoints()
		button.Dot = button:CreateTexture(nil, "ARTWORK")
		button.Dot:SetSize(7, 7)
		button.Dot:SetPoint(corner, corner:find("LEFT$") and 3 or -3, corner:find("^TOP") and -3 or 3)
		button.Dot:SetColorTexture(1, 1, 1)
		button:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
		button.corner = corner
		button:SetScript("OnClick", function()
			SetConfig("corner", corner)
		end)
		button:SetScript("OnEnter", function(self)
			ns:ShowTooltip(self, CORNER_NAMES[corner], "Group 1 goes in this corner.")
		end)
		button:SetScript("OnLeave", GameTooltip_Hide)
		buttons[i] = button
	end
	name:SetPoint("LEFT", buttons[2], "RIGHT", 8, -11)
	row.Update = function(_, cfg, enabled)
		for _, button in ipairs(buttons) do
			local selected = button.corner == cfg.corner
			button:SetEnabled(enabled)
			if selected then
				button.Background:SetColorTexture(SELECTED_COLOR[1] * 0.6, SELECTED_COLOR[2] * 0.6, 0, enabled and 0.9 or 0.3)
			else
				button.Background:SetColorTexture(0.2, 0.2, 0.2, enabled and 0.9 or 0.3)
			end
			button.Dot:SetAlpha(enabled and (selected and 1 or 0.6) or 0.3)
		end
		name:SetText(CORNER_NAMES[cfg.corner] or "")
	end
	return row
end

local function CreateSpacingBox(row, key, labelText, anchor, x)
	local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	label:SetPoint("LEFT", anchor, anchor == row and "LEFT" or "RIGHT", x, 0)
	label:SetText(labelText)
	local box = ns.CreateValueBox(row, 36, 3, function(value)
		SetConfig(key, math.max(0, math.min(100, math.floor(value))))
	end, function(self)
		self:SetText(tostring(M.GetConfig()[key]))
	end)
	box:SetPoint("LEFT", label, "RIGHT", 8, 0)
	return box, label
end

-- Spacing  Horizontal [0]  Vertical [0]
local function CreateSpacingRow(parent)
	local row = CreateRow(parent, "Spacing")
	local hBox, hLabel = CreateSpacingBox(row, "hSpacing", "Horiz.", row, 70)
	local vBox, vLabel = CreateSpacingBox(row, "vSpacing", "Vert.", hBox, 14)
	row.Update = function(_, cfg, enabled)
		for box, key in pairs({ [hBox] = "hSpacing", [vBox] = "vSpacing" }) do
			if not box:HasFocus() then
				box:SetText(tostring(cfg[key]))
			end
			box:SetEnabled(enabled)
			box:SetAlpha(enabled and 1 or 0.5)
		end
		hLabel:SetAlpha(enabled and 1 or 0.5)
		vLabel:SetAlpha(enabled and 1 or 0.5)
	end
	return row
end

local function CreatePreview(parent)
	local preview = CreateFrame("Frame", nil, parent)
	preview:SetSize(PANEL_WIDTH - 40, PREVIEW_CELL_H)
	preview.cells = {}
	for group = 1, NUM_RAID_GROUPS do
		local cell = CreateFrame("Frame", nil, preview)
		cell:SetSize(PREVIEW_CELL_W, PREVIEW_CELL_H)
		cell.Background = cell:CreateTexture(nil, "BACKGROUND")
		cell.Background:SetAllPoints()
		cell.Text = cell:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		cell.Text:SetPoint("CENTER")
		cell.Text:SetText(tostring(group))
		preview.cells[group] = cell
	end
	preview.Update = function(self, cfg, enabled)
		local cols, rows = M.GetGridSize(cfg.columns)
		local gridW = cols * PREVIEW_CELL_W + (cols - 1) * PREVIEW_GAP
		local left = math.floor((self:GetWidth() - gridW) / 2) -- centered
		for group, cell in pairs(M.GetCells(cfg)) do
			local frame = self.cells[group]
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", left + cell[2] * (PREVIEW_CELL_W + PREVIEW_GAP), -cell[1] * (PREVIEW_CELL_H + PREVIEW_GAP))
			if group == 1 then
				frame.Background:SetColorTexture(SELECTED_COLOR[1] * 0.6, SELECTED_COLOR[2] * 0.6, 0, enabled and 0.9 or 0.3)
			else
				frame.Background:SetColorTexture(0.15, 0.35, 0.6, enabled and 0.8 or 0.3)
			end
			frame.Text:SetAlpha(enabled and 1 or 0.5)
		end
		local height = rows * PREVIEW_CELL_H + (rows - 1) * PREVIEW_GAP
		self:SetHeight(height)
		return height
	end
	return preview
end

function M.CreatePanel(dialog)
	-- Not a child of the dialog: the dialog is a ResizeLayoutFrame, and anything Blizzard's layout
	-- code reads from our frames (or setting fields on them) taints the whole settings dialog.
	-- Parented to UIParent and shown/hidden alongside the dialog instead.
	panel = CreateFrame("Frame", nil, UIParent)
	panel:SetFrameStrata(dialog:GetFrameStrata())
	panel:SetFrameLevel(dialog:GetFrameLevel() + 10)
	panel:SetSize(PANEL_WIDTH, PANEL_BASE_HEIGHT)
	panel:SetPoint("TOPRIGHT", dialog, "TOPLEFT", -4, 0)
	panel:EnableMouse(true)
	panel:Hide()
	dialog:HookScript("OnHide", function()
		panel:Hide()
	end)
	-- AttachToSystemFrame fills in the settings (UpdateSettings) before it shows the dialog,
	-- so check again once it's shown.
	dialog:HookScript("OnShow", function()
		M:UpdatePanel()
	end)
	hooksecurefunc(dialog, "AttachToSystemFrame", function()
		M:UpdatePanel()
	end)

	local border = CreateFrame("Frame", nil, panel, "DialogBorderTranslucentTemplate")
	border:SetAllPoints()

	panel.Title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
	panel.Title:SetPoint("TOP", 0, -15)
	panel.Title:SetText("Group Layout")

	local enable = ns:CreateCheckbox(panel, "Arrange groups in a grid")
	enable:SetPoint("TOPLEFT", 16, -40)
	enable:SetScript("OnClick", function(self)
		SetConfig("enabled", self:GetChecked())
	end)
	panel.Enable = enable

	local rows = {}
	local function AddRow(row, anchor, gap)
		row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", anchor == enable and 4 or 0, -(gap or 4))
		rows[#rows + 1] = row
		return row
	end
	local columns = AddRow(CreateColumnsRow(panel), enable, 6)
	local order = AddRow(CreateOrderRow(panel), columns)
	local corner = AddRow(CreateCornerRow(panel), order)

	local preview = CreatePreview(panel)
	preview:SetPoint("TOPLEFT", corner, "BOTTOMLEFT", 0, -10)
	panel.Preview = preview

	AddRow(CreateSpacingRow(panel), preview, 10)
	panel.rows = rows

	panel.Note = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	panel.Note:SetPoint("TOPLEFT", rows[#rows], "BOTTOMLEFT", 0, -8)
	panel.Note:SetWidth(PANEL_WIDTH - 40)
	panel.Note:SetJustifyH("LEFT")
end

function M:UpdatePanel()
	if not panel then
		return
	end
	local dialog = EditModeSystemSettingsDialog
	local isRaid = dialog:IsShown() and dialog.attachedToSystem ~= nil
		and dialog.attachedToSystem == CompactRaidFrameContainer
	panel:SetShown(isRaid)
	if not isRaid then
		return
	end

	local cfg = M.GetConfig()
	local separate = CompactRaidFrameContainer:GetGroupMode() == "discrete"
	local enabled = separate and cfg.enabled
	panel.Enable:SetChecked(cfg.enabled)
	panel.Enable:SetEnabled(separate)
	for _, row in ipairs(panel.rows) do
		row:Update(cfg, enabled)
	end
	local previewHeight = panel.Preview:Update(cfg, enabled)

	if not separate then
		panel.Note:SetText("Only applies when Groups is set to Separate.")
	elseif InCombatLockdown() then
		panel.Note:SetText("Changes apply after combat.")
	else
		panel.Note:SetText("Saved per Edit Mode layout.")
	end
	panel:SetHeight(PANEL_BASE_HEIGHT + previewHeight + panel.Note:GetStringHeight())
end
