-- Details in the loot window: a line under each item's name, with what it is and its price.

local _, ns = ...

local M = ns.LootInfo
local Get = M.Get

local FONT = "GameFontHighlightSmall" -- 10 px, white
local COIN_SIZE = 10
-- Blizzard's row, in pixels: its height, and the box of its name, whose text starts at the top.
M.ROW_HEIGHT, M.NAME_HEIGHT = 46, 30
local NAME_X = 50
local LINE_HEIGHT, LINE_GAP = 10, 3 -- the line under the name and the gap above it
local EDGE = 4 -- between the price and the row's right edge, and between the type and the price

local rows = {} -- each loot row Blizzard has filled → true
local lines = {} -- row → TinyTweaks' font strings on it: what, price; and where Blizzard has its name
local waiting = {} -- rows whose item data the client is still loading → true

-- The line under an item's name: what it is and its price, as far as chosen. One that doesn't apply is
-- ""; nil when neither does.
local function DescribeLine(item)
	local what, price = "", ""
	if Get("type") then
		what = M.DescribeType(item.type, item.subType, item.equipLoc, _G[item.equipLoc], item.classID, item.subclassID)
	end
	if Get("price") and item.price > 0 then
		price = C_CurrencyInfo.GetCoinTextureString(item.price * item.quantity, COIN_SIZE)
	end
	if what .. price ~= "" then
		return what, price
	end
end

-- An item as DescribeLine takes it, and how the preview draws it; nil while the client has no data for it.
function M.ReadItem(link, quantity)
	local name, _, quality, _, _, itemType, subType, _, equipLoc, icon, price, classID, subclassID = C_Item.GetItemInfo(link)
	if not name then
		return nil
	end
	return {
		name = name, quality = quality, icon = icon,
		type = itemType, subType = subType, equipLoc = equipLoc, classID = classID, subclassID = subclassID,
		price = price, quantity = quantity,
	}
end

local function CreateTexts(row)
	local what, price = row:CreateFontString(nil, "ARTWORK", FONT), row:CreateFontString(nil, "ARTWORK", FONT)
	what:SetJustifyH("LEFT")
	what:SetWordWrap(false)
	return {
		what = what, price = price, namePoint = { row.Text:GetPoint() },
	}
end

-- Centers the name and the line under it in the row.
local function PlaceTexts(row, own, hasPrice)
	local nameHeight = math.min(row.Text:GetStringHeight(), M.NAME_HEIGHT)
	local top = math.floor((M.ROW_HEIGHT - nameHeight - LINE_GAP - LINE_HEIGHT) / 2)
	local lineTop = top + nameHeight + LINE_GAP
	row.Text:SetPoint("TOPLEFT", row, "TOPLEFT", NAME_X, -top)
	own.what:SetPoint("TOPLEFT", row, "TOPLEFT", NAME_X, -lineTop)
	own.price:SetPoint("TOPRIGHT", row, "TOPRIGHT", -EDGE, -lineTop)
	if hasPrice then
		own.what:SetPoint("TOPRIGHT", own.price, "TOPLEFT", -EDGE, 0)
	else -- text that is empty has no size to anchor to
		own.what:SetPoint("TOPRIGHT", row, "TOPRIGHT", -EDGE, -lineTop)
	end
end

-- Shows the line under an item's name; none when item is nil, which leaves the row as Blizzard draws it.
function M.ShowLine(row, item)
	local what, price
	if item then
		what, price = DescribeLine(item)
	end
	local hasLine = what ~= nil
	local own = lines[row]
	if not own then
		if not hasLine then
			return
		end
		own = CreateTexts(row)
		lines[row] = own
	end
	own.what:SetText(what or "")
	own.price:SetText(price or "")
	if hasLine then
		PlaceTexts(row, own, price ~= "")
	else
		row.Text:SetPoint(unpack(own.namePoint))
	end
	row.QualityText:SetAlpha(hasLine and 0 or 1)
	row.QualityStripe:SetAlpha(hasLine and 0 or 1)
end

local function UpdateRow(row)
	local item
	local isWaiting = false
	if Get("show") then
		local slot = row:GetSlotIndex()
		local link = GetLootSlotType(slot) == Enum.LootSlotType.Item and GetLootSlotLink(slot)
		if link then
			local _, _, quantity = GetLootSlotInfo(slot)
			item = M.ReadItem(link, quantity or 1)
			isWaiting = item == nil
		end
	end
	waiting[row] = isWaiting or nil
	M.ShowLine(row, item)
end

-- Updates the rows in a set that are on screen; the others have no loot slot to read.
local function UpdateVisible(set)
	for row in pairs(set) do
		if row:IsVisible() then
			UpdateRow(row)
		end
	end
end

function M.UpdateRows()
	UpdateVisible(rows)
end

-- Fills the rows that were waiting for an item's data.
function M.FillWaitingRows()
	if next(waiting) then
		UpdateVisible(waiting)
	end
end

local function OnRowInit(row)
	if not rows[row] then
		rows[row] = true
		ns.Try(M.AddLootButton, row.Item) -- its item is known by now: Blizzard set the quality while filling the row
	end
	if Get("show") or lines[row] then
		ns.Try(UpdateRow, row)
	end
end

function M.HasLootRows()
	return LootFrameItemElementMixin ~= nil and type(LootFrameItemElementMixin.Init) == "function"
		and type(GetLootSlotType) == "function" and type(GetLootSlotLink) == "function"
		and type(GetLootSlotInfo) == "function"
		and Enum.LootSlotType ~= nil
		and ColorManager ~= nil and type(ColorManager.GetColorDataForBagItemQuality) == "function"
		and type(SetItemButtonBorder) == "function" and type(SetItemButtonBorderVertexColor) == "function"
end

-- Blizzard_UIPanels_Game isn't load-on-demand, so it has loaded before TinyTweaks. The hook has to be
-- on the mixin before the client creates the first row, so it is added even while the setting is off.
function M.HookRows()
	hooksecurefunc(LootFrameItemElementMixin, "Init", OnRowInit)
end
