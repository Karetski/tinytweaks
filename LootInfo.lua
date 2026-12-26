--[[
	LootInfo: details about items: how one binds, what it is and where it is worn, its item level and
	what a vendor pays for it. They show in two places, each with its own checkbox under Item Details
	on the Items tab of the TinyTweaks settings window, both on by default: on each item in
	the loot window, and in item tooltips. A checkbox per detail picks what both show
	(all of them to begin with).

	  * Loot window: under the name, what the item is and, on the right, its price; on the icon, how it
	    binds (top left) and its item level (bottom right). Name and line are centered in the row
	    together, whether the name takes one line or two. They are font strings TinyTweaks adds to
	    Blizzard's row and its icon, filled after Blizzard fills the row. Blizzard's name of the rarity
	    is hidden while details show: there is no room for it above a name on two lines, and the name
	    and the icon's border have its color. Rows without details (money, currency) stay as Blizzard
	    draws them.
	  * Preview: while the settings are on screen and the loot window's details are on, a sample
	    loot window with a few of the game's items shows next to them, laid out by the same code.
	    Hovering one shows its tooltip, details included.
	  * Bind type: BoP, BoE or BoU. Item type: the armor kind and slot ("Leather, Chest"), the weapon
	    kind (its slot only when it fits one hand but not the other), otherwise type and subtype
	    ("Trade Goods, Cloth"). Item level: weapons and armor only; after a helmet icon in
	    tooltips, and not on the icon of a stack, whose count is there. Vendor price: for the whole
	    stack; none when a vendor doesn't buy it.
	  * The client may not have an item's data yet. Its row fills in when the data arrives.
	  * Tooltips: every item tooltip gets the picked details among how it binds, the type of
	    anything but gear, the item level of gear and the vendor price, each only when no line Blizzard
	    added says it already (its lines carry a type). A piece of gear's kind and slot are left to
	    Blizzard, whose tooltip shows them. The price is for the
	    stack when the item is the player's own; otherwise the count isn't known and it is "each".

	Limitations: the line doesn't wrap; an item type too long for the room beside the price is cut off.
	A price or item level that another addon adds to a tooltip isn't recognized, so both show.

	Stored (account-wide, not per layout): TinyTweaksDB.lootInfo = { show = false?, bind = false?,
	type = false?, level = false?, price = false?, tooltip = false? }, each key absent while on and the
	table absent while all are.

	Taint notes: a post-hook on LootFrameItemElementMixin's Init, which the client copies to each row
	it creates, hook included; the first row is created when loot first opens, after TinyTweaks has
	loaded. TinyTweaks reads the row's slot with Blizzard's getter, adds font strings to the row and
	its item button, keeps them in a local table, never in a field, and moves the row's own name and
	hides its rarity with widget calls (SetPoint, SetAlpha). Blizzard sets those only in the template,
	so they are put back when the details go. It never calls Init or the loot window's functions. The
	preview is an addon frame.
	Nothing in the loot window is protected, so this applies in combat too. Tooltips go through
	TooltipDataProcessor.AddTooltipPostCall, Blizzard's entry point for addons, which keeps addon
	callbacks apart from its own (decision D17); the callback reads the tooltip's data, skips secret
	values and calls the widget's AddLine. It is registered the first time the setting is on.

	Performance: the hook runs once per row as loot opens (T1): a table write and a branch while off; one
	GetItemInfo, a table and a few short strings while on. GET_ITEM_INFO_RECEIVED costs two branches unless
	a row is waiting for data. The tooltip callback runs once each time an item tooltip is built (T1).
	The preview is built the first time it shows.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local FONT = "GameFontHighlightSmall" -- 10 px, white
local ICON_FONT = "GameFontNormalSmallOutline" -- 10 px, gold, outlined so that it reads on any icon
local COIN_SIZE = 10
-- A helmet stands for "item level": an inline texture, %d its size, cropped to leave out the icon's border.
local LEVEL_ICON = "|TInterface\\Icons\\INV_Helmet_08:%d:%d:0:0:64:64:5:59:5:59|t "
local LEVEL_ICON_SIZE = 14
-- Blizzard's row, in pixels: its height, and the box of its name, whose text starts at the top.
local ROW_HEIGHT = 46
local NAME_X, NAME_HEIGHT = 50, 30
local LINE_HEIGHT, LINE_GAP = 10, 3 -- the line under the name and the gap above it
local EDGE = 4 -- between the price and the row's right edge, and between the type and the price
local ICON_EDGE = 3 -- the texts on the icon from its corners, inside its border
local DEFAULTS = { show = true, bind = true, type = true, level = true, price = true, tooltip = true }

local rows = {} -- each loot row Blizzard has filled → true
local lines = {} -- row → TinyTweaks' font strings on it: bind, level, what, price; and where Blizzard has its name
local waiting = {} -- rows whose item data the client is still loading → true
local bindLabels -- Enum.ItemBind value → short text, for the loot window
local bindTexts -- Enum.ItemBind value → the game's own text, for tooltips

-- Storage ---------------------------------------------------------------------------------------

local function Get(key)
	local db = ns.db.lootInfo
	if db and db[key] ~= nil then
		return db[key]
	end
	return DEFAULTS[key]
end

-- Stores one value (nothing at its default) and drops the table once all are at their defaults.
local function Set(key, value)
	local db = ns.db.lootInfo or {}
	if value == DEFAULTS[key] then
		db[key] = nil
	else
		db[key] = value
	end
	ns.db.lootInfo = next(db) and db or nil
end

-- Compute ---------------------------------------------------------------------------------------

local function IsGear(classID)
	return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

local function DescribeLevel(level)
	return LEVEL_ICON:format(LEVEL_ICON_SIZE, LEVEL_ICON_SIZE) .. level
end

-- What an item is, in the client's language; slot is the name of its equipment slot, if any.
local function DescribeType(itemType, subType, equipLoc, slot, classID, subclassID)
	if not IsGear(classID) then
		return subType ~= "" and subType ~= itemType and itemType .. ", " .. subType or itemType
	end
	local isShield = classID == Enum.ItemClass.Armor and subclassID == Enum.ItemArmorSubclass.Shield
	if classID == Enum.ItemClass.Weapon or isShield then
		if equipLoc ~= "INVTYPE_WEAPONMAINHAND" and equipLoc ~= "INVTYPE_WEAPONOFFHAND" then
			return subType -- the kind already says how it's held
		end
	elseif slot and subclassID == Enum.ItemArmorSubclass.Generic then
		return slot -- a ring's or trinket's kind is only "Miscellaneous"
	end
	return slot and subType .. ", " .. slot or subType
end

-- The chosen details of an item: how it binds, its level, what it is and its price. One that doesn't
-- apply is ""; nil when none do.
local function Describe(item)
	local bind, level, what, price = "", "", "", ""
	if Get("bind") then
		bind = bindLabels[item.bind] or ""
	end
	if Get("level") and IsGear(item.classID) and item.quantity == 1 then
		level = tostring(item.level)
	end
	if Get("type") then
		what = DescribeType(item.type, item.subType, item.equipLoc, _G[item.equipLoc], item.classID, item.subclassID)
	end
	if Get("price") and item.price > 0 then
		price = C_CurrencyInfo.GetCoinTextureString(item.price * item.quantity, COIN_SIZE)
	end
	if bind .. level .. what .. price ~= "" then
		return bind, level, what, price
	end
end

-- Rows ------------------------------------------------------------------------------------------

-- An item as Describe takes it, and how the preview draws it; nil while the client has no data for it.
local function ReadItem(link, quantity)
	local name, _, quality, level, _, itemType, subType, _, equipLoc, icon, price, classID, subclassID, bind = C_Item.GetItemInfo(link)
	if not name then
		return nil
	end
	return {
		name = name, quality = quality, icon = icon,
		type = itemType, subType = subType, equipLoc = equipLoc, classID = classID, subclassID = subclassID, bind = bind,
		level = C_Item.GetDetailedItemLevelInfo(link) or level, price = price, quantity = quantity,
	}
end

local function CreateIconText(row, corner, x, y)
	local text = row.Item:CreateFontString(nil, "OVERLAY", ICON_FONT)
	text:SetDrawLayer("OVERLAY", 7) -- above the icon's border and glow
	text:SetPoint(corner, x, y)
	return text
end

local function CreateTexts(row)
	local what, price = row:CreateFontString(nil, "ARTWORK", FONT), row:CreateFontString(nil, "ARTWORK", FONT)
	what:SetJustifyH("LEFT")
	what:SetWordWrap(false)
	return {
		bind = CreateIconText(row, "TOPLEFT", ICON_EDGE, -ICON_EDGE),
		level = CreateIconText(row, "BOTTOMRIGHT", -ICON_EDGE, ICON_EDGE),
		what = what, price = price, namePoint = { row.Text:GetPoint() },
	}
end

-- Centers the name and the line under it, if there is one, in the row.
local function PlaceTexts(row, own, hasLine, hasPrice)
	local nameHeight = math.min(row.Text:GetStringHeight(), NAME_HEIGHT)
	local height = nameHeight + (hasLine and LINE_GAP + LINE_HEIGHT or 0)
	local top = math.floor((ROW_HEIGHT - height) / 2)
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

-- Shows an item's details on a row; none when item is nil, which leaves the row as Blizzard draws it.
local function ShowDetails(row, item)
	local bind, level, what, price
	if item then
		bind, level, what, price = Describe(item)
	end
	local hasDetails = bind ~= nil
	local own = lines[row]
	if not own then
		if not hasDetails then
			return
		end
		own = CreateTexts(row)
		lines[row] = own
	end
	own.bind:SetText(bind or "")
	own.level:SetText(level or "")
	own.what:SetText(what or "")
	own.price:SetText(price or "")
	if hasDetails then
		PlaceTexts(row, own, what .. price ~= "", price ~= "")
	else
		row.Text:SetPoint(unpack(own.namePoint))
	end
	row.QualityText:SetAlpha(hasDetails and 0 or 1)
	row.QualityStripe:SetAlpha(hasDetails and 0 or 1)
end

local function UpdateRow(row)
	local item
	local isWaiting = false
	if Get("show") then
		local slot = row:GetSlotIndex()
		local link = GetLootSlotType(slot) == Enum.LootSlotType.Item and GetLootSlotLink(slot)
		if link then
			local _, _, quantity = GetLootSlotInfo(slot)
			item = ReadItem(link, quantity or 1)
			isWaiting = item == nil
		end
	end
	waiting[row] = isWaiting or nil
	ShowDetails(row, item)
end

-- Updates the rows in a set that are on screen; the others have no loot slot to read.
local function UpdateVisible(set)
	for row in pairs(set) do
		if row:IsVisible() then
			UpdateRow(row)
		end
	end
end

local function OnRowInit(row)
	rows[row] = true
	if Get("show") or lines[row] then
		local ok, err = pcall(UpdateRow, row) -- an error must not stop Blizzard from filling the loot window
		if not ok then
			geterrorhandler()(err)
		end
	end
end

-- Preview -----------------------------------------------------------------------------------------

local ROW_WIDTH, ROW_GAP = 202, 2
local PREVIEW_X, PREVIEW_TOP, PREVIEW_BOTTOM = 10, 28, 10 -- the rows inside the loot window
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

local function ShowSampleTooltip(row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetHyperlink(row.link)
	GameTooltip:Show()
end

-- A row that looks like Blizzard's (LootFrameItemElementTemplate), without its scripts.
local function CreateSampleRow(id, quantity)
	local row = CreateFrame("Frame", nil, preview)
	row.link, row.quantity = "item:" .. id, quantity
	row:SetSize(ROW_WIDTH, ROW_HEIGHT)
	row:EnableMouse(true)
	row:SetScript("OnEnter", ShowSampleTooltip)
	row:SetScript("OnLeave", GameTooltip_Hide)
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
	row.Item = CreateFrame("Frame", nil, row)
	row.Item:SetSize(37, 37)
	row.Item:SetPoint("TOPLEFT", 5, -4)
	row.Icon = row.Item:CreateTexture(nil, "BORDER")
	row.Icon:SetAllPoints()
	row.Border = row.Item:CreateTexture(nil, "OVERLAY")
	row.Border:SetAllPoints()
	row.Border:SetTexture("Interface\\Common\\WhiteIconFrame")
	row.Item.Count = row.Item:CreateFontString(nil, "ARTWORK", "NumberFontNormal")
	row.Item.Count:SetPoint("BOTTOMRIGHT", -5, 2)
	row.Item.Count:SetText(quantity > 1 and quantity or "")
	row.QualityText = row:CreateFontString(nil, "ARTWORK", "GameFontWhiteTiny2")
	row.QualityText:SetPoint("TOPRIGHT", -4, -2)
	row.Text = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.Text:SetSize(150, NAME_HEIGHT)
	row.Text:SetPoint("TOPLEFT", row.Item, "TOPRIGHT", 8, -8)
	row.Text:SetJustifyH("LEFT")
	row.Text:SetJustifyV("TOP")
	return row
end

local function CreatePreview()
	preview = CreateFrame("Frame", nil, section, "DefaultPanelFlatTemplate")
	preview:SetClampedToScreen(true)
	preview:SetPoint("TOPLEFT", section, "TOPRIGHT", 4, 0)
	preview:SetSize(PREVIEW_WIDTH, PREVIEW_TOP + #SAMPLES * (ROW_HEIGHT + ROW_GAP) - ROW_GAP + PREVIEW_BOTTOM)
	preview.TitleContainer.TitleText:SetText(ITEMS)
	preview.rows = {}
	for i, sample in ipairs(SAMPLES) do
		local row = CreateSampleRow(sample[1], sample[2])
		row:SetPoint("TOPLEFT", PREVIEW_X, -PREVIEW_TOP - (i - 1) * (ROW_HEIGHT + ROW_GAP))
		preview.rows[i] = row
	end
end

-- Draws a sample as Blizzard would, then its details. It is hidden until the client has its data.
local function UpdateSampleRow(row)
	local item = ReadItem(row.link, row.quantity)
	row:SetShown(item ~= nil)
	if not item then
		isPreviewWaiting = true
		return
	end
	local color = ITEM_QUALITY_COLORS[item.quality]
	for _, region in ipairs({ row.Card, row.Border, row.Text }) do
		region:SetVertexColor(color.r, color.g, color.b)
	end
	row.Icon:SetTexture(item.icon)
	row.QualityText:SetText(_G["ITEM_QUALITY" .. item.quality .. "_DESC"])
	row.Text:SetText(item.name)
	ShowDetails(row, item)
end

-- The preview is a child of the settings' frame, so it comes and goes with them.
local function UpdatePreview()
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

local function OnSettingsShow(frame)
	section = frame
	UpdatePreview()
end

local function OnItemData()
	if next(waiting) then
		UpdateVisible(waiting)
	end
	if isPreviewWaiting and preview:IsVisible() then
		UpdatePreview()
	end
end

-- Tooltips ----------------------------------------------------------------------------------------

local IsSecret = ns.IsSecret

local function HasLine(data, lineType)
	for _, line in ipairs(data.lines) do
		if not IsSecret(line.type) and line.type == lineType then
			return true
		end
	end
	return false
end

-- How many the player has in the stack; nil for an item that isn't theirs, such as a link.
local function GetStackCount(guid)
	local location = guid and C_Item.GetItemLocation(guid)
	return location and C_Item.GetStackCount(location)
end

local function DescribePrice(price, maxStack, count)
	local each = C_CurrencyInfo.GetCoinTextureString(price)
	if maxStack == 1 or count == 1 then
		return each
	elseif not count then
		return each .. " each"
	end
	return C_CurrencyInfo.GetCoinTextureString(price * count) .. " (" .. each .. " each)"
end

local function AddDetails(tooltip, data)
	if not Get("tooltip") or IsSecret(data.guid) or IsSecret(data.hyperlink) then
		return
	end
	local link = data.guid and C_Item.GetItemLinkByGUID(data.guid) or data.hyperlink
	if not link then
		return
	end
	local name, _, _, level, _, itemType, subType, maxStack, equipLoc, _, price, classID, subclassID, bind = C_Item.GetItemInfo(link)
	if not name then
		return -- Blizzard builds the tooltip again once the client has the data
	end
	local lineTypes = Enum.TooltipDataLineType
	if Get("bind") and bindTexts[bind] and not HasLine(data, lineTypes.ItemBinding) then
		tooltip:AddLine(bindTexts[bind], 1, 1, 1)
	end
	if IsGear(classID) then
		if Get("level") and not HasLine(data, lineTypes.ItemLevel) then
			tooltip:AddLine(DescribeLevel(C_Item.GetDetailedItemLevelInfo(link) or level), 1, 1, 1)
		end
	elseif Get("type") and not (classID == Enum.ItemClass.Questitem and HasLine(data, lineTypes.ItemBinding)) then -- "Quest Item"
		tooltip:AddLine(DescribeType(itemType, subType, equipLoc, nil, classID, subclassID), 1, 1, 1)
	end
	if Get("price") and price > 0 and not HasLine(data, lineTypes.SellPrice) then
		tooltip:AddLine(SELL_PRICE .. ": " .. DescribePrice(price, maxStack, GetStackCount(data.guid)), 1, 1, 1)
	end
end

local inTooltips = false

local function StartTooltips()
	if not inTooltips then
		inTooltips = true
		bindTexts = {
			[Enum.ItemBind.OnAcquire] = ITEM_BIND_ON_PICKUP,
			[Enum.ItemBind.OnEquip] = ITEM_BIND_ON_EQUIP,
			[Enum.ItemBind.OnUse] = ITEM_BIND_ON_USE,
		}
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddDetails)
	end
end

-- Settings ----------------------------------------------------------------------------------------

local LOOT_LABEL, TOOLTIP_LABEL = "Show in loot window", "Show in tooltips"

local function Toggle(key, label, tooltip, disabled)
	return {
		kind = "toggle",
		label = label,
		tooltip = tooltip,
		default = DEFAULTS[key],
		disabled = disabled,
		get = function()
			return Get(key)
		end,
		set = function(on)
			Set(key, on)
			if key == "tooltip" and on then
				StartTooltips()
			end
			UpdateVisible(rows)
			UpdatePreview()
		end,
	}
end

-- One section: where the details show, then which ones. places holds the toggles this client supports.
local function AddSettings(places, onShow)
	local labels = {}
	for i, place in ipairs(places) do
		labels[i] = '"' .. place.label .. '"'
	end
	local reason = "Turn on " .. table.concat(labels, " or ") .. " first."
	local function nowhere()
		return not Get("show") and not Get("tooltip") and reason or nil
	end
	local controls = {}
	for _, place in ipairs(places) do
		controls[#controls + 1] = place
	end
	controls[#controls + 1] = Toggle("bind", "Bind type", "BoP binds when you pick it up, BoE when you equip it, BoU when you use it. Tooltips get it only when the game doesn't say it.", nowhere)
	controls[#controls + 1] = Toggle("type", "Item type and slot", "What the item is and where you wear it, such as Leather, Chest. Tooltips already say this for gear.", nowhere)
	controls[#controls + 1] = Toggle("level", "Item level", "The item level of weapons and armor. In tooltips it's next to a helmet icon.", nowhere)
	controls[#controls + 1] = Toggle("price", "Vendor price", "What a vendor pays for the whole stack.", nowhere)
	ns:AddSettings({ tab = "Items", title = "Item Details", controls = controls, onShow = onShow })
end

-- Init ------------------------------------------------------------------------------------------

local function HasItemData()
	return C_Item ~= nil and type(C_Item.GetItemInfo) == "function"
		and type(C_Item.GetDetailedItemLevelInfo) == "function"
		and C_CurrencyInfo ~= nil and type(C_CurrencyInfo.GetCoinTextureString) == "function"
		and Enum.ItemBind ~= nil and Enum.ItemClass ~= nil and Enum.ItemArmorSubclass ~= nil
end

local function HasLootRows()
	return LootFrameItemElementMixin ~= nil and type(LootFrameItemElementMixin.Init) == "function"
		and type(GetLootSlotType) == "function" and type(GetLootSlotLink) == "function"
		and type(GetLootSlotInfo) == "function"
		and Enum.LootSlotType ~= nil and ITEM_QUALITY_COLORS ~= nil
end

local function HasTooltipData()
	return TooltipDataProcessor ~= nil and type(TooltipDataProcessor.AddTooltipPostCall) == "function"
		and type(C_Item.GetItemLinkByGUID) == "function" and type(C_Item.GetItemLocation) == "function"
		and type(C_Item.GetStackCount) == "function"
		and Enum.TooltipDataType ~= nil and Enum.TooltipDataLineType ~= nil
		and SELL_PRICE ~= nil
end

-- Blizzard_UIPanels_Game isn't load-on-demand, so it has loaded before TinyTweaks. The hook has to be
-- on the mixin before the client creates the first row, so it is added even while the setting is off.
local function InitLootRows()
	bindLabels = {
		[Enum.ItemBind.OnAcquire] = "|cffff7f7fBoP|r",
		[Enum.ItemBind.OnEquip] = "|cff7fff7fBoE|r",
		[Enum.ItemBind.OnUse] = "|cff7fff7fBoU|r",
	}
	hooksecurefunc(LootFrameItemElementMixin, "Init", OnRowInit)
	ns:On("GET_ITEM_INFO_RECEIVED", OnItemData)
end

function M:Init()
	if not HasItemData() then
		return
	end
	local places = {}
	if HasLootRows() then
		InitLootRows()
		table.insert(places, Toggle("show", LOOT_LABEL, "Adds the details picked below to each item in the loot window. A sample shows next to this window; hover its items to see their tooltips."))
	end
	if HasTooltipData() then
		if Get("tooltip") then
			StartTooltips()
		end
		table.insert(places, Toggle("tooltip", TOOLTIP_LABEL, "Adds the details picked below to item tooltips, except the ones the game already shows there."))
	end
	if #places > 0 then
		AddSettings(places, HasLootRows() and OnSettingsShow or nil)
	end
end
