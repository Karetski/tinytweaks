-- A sample loot window beside the settings, with the same details as the real one.

local _, ns = ...

local M = ns.LootInfo
local Get = M.Get

local ROW_WIDTH, ROW_GAP = 202, 2
local PREVIEW_X, PREVIEW_TOP, PREVIEW_BOTTOM = 10, 28, 18 -- the rows inside the loot window
local PREVIEW_WIDTH = 220

-- Items of the game for every kind of row, as { item ID, how many }.
local SAMPLES = {
	{ 2317, 1 }, -- Dark Leather Tunic: armor
	{ 9624, 1 }, -- Triprunner Dungarees: a better one
	{ 13505, 1 }, -- Runeblade of Baron Rivendare: a long name, a long type and a high price
	{ 11101, 1 }, -- Formula: Enchant Bracer - Lesser Strength: a long name on something that isn't gear
	{ 2592, 3 }, -- Wool Cloth: a stack
	{ 4865, 1 }, -- Ruined Pelt: junk
}

local section -- the settings' frame, once it has been on screen
local preview -- a sample loot window beside it, with a row per sample
local isPreviewWaiting = false -- the client is still loading a sample's data

local function OnSampleEnter(button)
	local row = button:GetParent()
	row.Highlight:Show()
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetHyperlink(row.link)
	GameTooltip:Show()
end

local function OnSampleLeave(button)
	button:GetParent().Highlight:Hide()
	GameTooltip:Hide()
end

-- Colors a sample's border as Blizzard's item buttons do, common items gray and poor ones without a border,
-- through the functions whichever feature decorates borders follows. They only make widget calls on the
-- button they are given, here our own.
local function SetSampleQuality(button, quality)
	local color = ColorManager.GetColorDataForBagItemQuality(quality)
	SetItemButtonBorder(button, color and "Interface\\Common\\WhiteIconFrame")
	if color then
		SetItemButtonBorderVertexColor(button, color.r, color.g, color.b)
	end
end

-- An item button that looks like Blizzard's (ItemButtonTemplate.xml). The mask rounds its corners.
local function CreateSampleButton(row)
	local button = CreateFrame("Button", nil, row)
	button:SetSize(37, 37)
	button:SetPoint("TOPLEFT", 5, -4)
	button:SetHitRectInsets(0, -157, 0, 0) -- the whole row is under the mouse
	button.SetItemButtonQuality = SetSampleQuality -- as on Blizzard's item buttons, which are told by it
	button.icon = button:CreateTexture(nil, "BORDER")
	button.icon:SetAllPoints()
	button.IconBorder = button:CreateTexture(nil, "OVERLAY")
	button.IconBorder:SetAllPoints()
	button:SetNormalTexture("Interface\\Buttons\\UI-Quickslot2")
	button:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	local slot = button:GetNormalTexture()
	slot:ClearAllPoints()
	slot:SetSize(64, 64)
	slot:SetPoint("CENTER", 0, -1)
	local mask = button:CreateMaskTexture()
	mask:SetAllPoints()
	mask:SetTexture("Interface\\Common\\common-iconmask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	for _, texture in ipairs({ button.icon, slot, button:GetPushedTexture() }) do
		texture:AddMaskTexture(mask)
	end
	return button
end

-- The bright edge of a row under the mouse or pressed.
local function CreateSampleEdge(row)
	local edge = row:CreateTexture(nil, "OVERLAY")
	edge:SetAllPoints()
	edge:SetAtlas("looting_itemcard_stroke_clickstate")
	edge:SetBlendMode("ADD")
	edge:Hide()
	return edge
end

-- A row that looks like Blizzard's. LootFrameItemElementTemplate itself can't be used: it reads the loot
-- slots, and creating one registers it with Blizzard's gamepad navigation.
local function CreateSampleRow(id, quantity)
	local row = CreateFrame("Frame", nil, preview)
	row.link, row.quantity = "item:" .. id, quantity
	row:SetSize(ROW_WIDTH, M.ROW_HEIGHT)
	row.Card = row:CreateTexture(nil, "BACKGROUND")
	row.Card:SetAllPoints()
	row.Card:SetAtlas("looting_itemcard_bg")
	row.QualityStripe = row:CreateTexture(nil, "BACKGROUND", nil, 1)
	row.QualityStripe:SetSize(100, 13)
	row.QualityStripe:SetPoint("TOPRIGHT")
	row.QualityStripe:SetAtlas("looting_raritytag_frame")
	local stroke = row:CreateTexture(nil, "BORDER")
	stroke:SetAllPoints()
	stroke:SetAtlas("looting_itemcard_stroke_normal")
	row.Highlight, row.Pushed = CreateSampleEdge(row), CreateSampleEdge(row)
	row.Highlight:SetAlpha(0.7)
	row.Item = CreateSampleButton(row)
	row.Item:SetScript("OnEnter", OnSampleEnter)
	row.Item:SetScript("OnLeave", OnSampleLeave)
	row.Item:SetScript("OnMouseDown", function()
		row.Pushed:Show()
	end)
	row.Item:SetScript("OnMouseUp", function()
		row.Pushed:Hide()
	end)
	M.AddLootButton(row.Item)
	row.Item.Count = row.Item:CreateFontString(nil, "ARTWORK", "NumberFontNormal")
	row.Item.Count:SetPoint("BOTTOMRIGHT", -5, 2)
	row.Item.Count:SetText(quantity > 1 and quantity or "")
	row.QualityText = row:CreateFontString(nil, "ARTWORK", "GameFontWhiteTiny2")
	row.QualityText:SetPoint("TOPRIGHT", -4, -2)
	row.Text = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.Text:SetSize(150, M.NAME_HEIGHT)
	row.Text:SetPoint("TOPLEFT", row.Item, "TOPRIGHT", 8, -8)
	row.Text:SetJustifyH("LEFT")
	row.Text:SetJustifyV("TOP")
	return row
end

local function CreatePreview()
	preview = CreateFrame("Frame", nil, section, "DefaultPanelFlatTemplate")
	preview:SetClampedToScreen(true)
	preview:SetPoint("TOPLEFT", section, "TOPRIGHT", 4, 0)
	preview:SetSize(PREVIEW_WIDTH, PREVIEW_TOP + #SAMPLES * (M.ROW_HEIGHT + ROW_GAP) - ROW_GAP + PREVIEW_BOTTOM)
	preview.TitleContainer.TitleText:SetText(ITEMS)
	local close = CreateFrame("Button", nil, preview, "UIPanelCloseButtonNoScripts")
	close:SetSize(28, 28)
	close:SetPoint("TOPRIGHT", 0, 3)
	close:SetScript("OnClick", function()
		preview:Hide() -- until the settings show again or one of these changes
	end)
	preview.rows = {}
	for i, sample in ipairs(SAMPLES) do
		local row = CreateSampleRow(sample[1], sample[2])
		row:SetPoint("TOPLEFT", PREVIEW_X, -PREVIEW_TOP - (i - 1) * (M.ROW_HEIGHT + ROW_GAP))
		preview.rows[i] = row
	end
end

-- Draws a sample as Blizzard would, then its details. It is hidden until the client has its data.
local function UpdateSampleRow(row)
	local item = M.ReadItem(row.link, row.quantity)
	row:SetShown(item ~= nil)
	if not item then
		isPreviewWaiting = true
		return
	end
	local color = ITEM_QUALITY_COLORS[item.quality]
	for _, region in ipairs({ row.Card, row.Text }) do
		region:SetVertexColor(color.r, color.g, color.b)
	end
	row.Item:SetItemButtonQuality(item.quality)
	row.Item.icon:SetTexture(item.icon)
	row.QualityText:SetText(_G["ITEM_QUALITY" .. item.quality .. "_DESC"])
	row.Text:SetText(item.name)
	M.SetIcon(row.Item, row.link)
	M.ShowLine(row, item)
end

-- The preview is a child of the settings' frame, so it comes and goes with them.
function M.UpdatePreview()
	if not section or not (preview or Get("show")) then
		return
	end
	if not preview then
		CreatePreview()
	end
	preview:SetShown(Get("show"))
	isPreviewWaiting = false
	if Get("show") then
		for _, row in ipairs(preview.rows) do
			UpdateSampleRow(row)
		end
	end
end

function M.OnSettingsShow(frame)
	section = frame
	M.UpdatePreview()
end

-- Fills the samples that were waiting for an item's data.
function M.FillWaitingPreview()
	if isPreviewWaiting and preview:IsVisible() then
		M.UpdatePreview()
	end
end
