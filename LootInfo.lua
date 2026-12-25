--[[
	LootInfo: details about items: how one binds, what it is and where it is worn, its item level and
	what a vendor pays for it. They show in two places, each with its own checkbox under Item Details
	on the Items tab of the TinyTweaks settings window, both off by default: as a line under each
	item's name in the loot window, and in item tooltips. A checkbox per detail picks what both show
	(bind type and item type to begin with).

	  * Loot window: the line is a font string TinyTweaks adds to Blizzard's row, right under the item's name. It
	    is filled after Blizzard fills the row. Money and currency rows get none.
	    A name on two lines is drawn smaller while the line shows, or the three wouldn't fit the row.
	  * Bind type: BoP, BoE or BoU. Item type: the armor kind and slot ("Leather, Chest"), the weapon
	    kind (its slot only when it fits one hand but not the other), otherwise type and subtype
	    ("Trade Goods, Cloth"). Item level: a helmet icon and
	    the number, weapons and armor only. Vendor price: for the whole stack;
	    none when a vendor doesn't buy it.
	  * The client may not have an item's data yet. Its row fills in when the data arrives.
	  * Tooltips: every item tooltip gets the picked details among how it binds, the type of
	    anything but gear, the item level of gear and the vendor price, each only when no line Blizzard
	    added says it already (its lines carry a type). A piece of gear's kind and slot are left to
	    Blizzard, whose tooltip shows them. The price is for the
	    stack when the item is the player's own; otherwise the count isn't known and it is "each".

	Limitations: the loot window's line doesn't wrap; with every detail on, a long one is cut off at
	the row's edge. A price or item level that another addon adds to a tooltip isn't recognized, so both
	show.

	Stored (account-wide, not per layout): TinyTweaksDB.lootInfo = { show = true?, bind = false?,
	type = false?, level = true?, price = true?, tooltip = true? }, each key absent at its default (off,
	on, on, off, off, off) and the table absent while all are.

	Taint notes: a post-hook on LootFrameItemElementMixin's Init, which the client copies to each row
	it creates, hook included; the first row is created when loot first opens, after TinyTweaks has
	loaded. TinyTweaks reads the row's slot with Blizzard's getter, adds a font string to the row,
	keeps it in a local table, never in a field, and scales the name's text with the widget's
	SetTextScale, which Blizzard doesn't use there. It never calls Init or the loot window's functions.
	Nothing in the loot window is protected, so this applies in combat too. Tooltips go through
	TooltipDataProcessor.AddTooltipPostCall, Blizzard's entry point for addons, which keeps addon
	callbacks apart from its own (decision D17); the callback reads the tooltip's data, skips secret
	values and calls the widget's AddLine. It is registered the first time the setting is on.

	Performance: the hook runs once per row as loot opens (T1): a table write and a branch while off; one
	GetItemInfo and a few short strings while on. GET_ITEM_INFO_RECEIVED costs a branch unless a row
	is waiting for data. The tooltip callback runs once each time an item tooltip is built (T1).
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local FONT = "GameFontWhiteTiny2" -- the font of the row's quality text
local SEPARATOR = " · "
local COIN_SIZE = 8
-- A helmet stands for "item level": an inline texture, %d its size, cropped to leave out the icon's border.
local LEVEL_ICON = "|TInterface\\Icons\\INV_Helmet_08:%d:%d:0:0:64:64:5:59:5:59|t "
local LOOT_ICON_SIZE, TOOLTIP_ICON_SIZE = 10, 14
local NAME_WIDTH = 150 -- of the row's name, which wraps to a second line
local NAME_GAP = 2 -- between the name and the line
local WRAPPED_SCALE = 0.8 -- of a name on two lines, so that it, the gap and the line fit the row
local MAX_OFFSET = 24 -- from the name's top; any lower and the line leaves the row
local DEFAULTS = { show = false, bind = true, type = true, level = false, price = false, tooltip = false }

local rows = {} -- each loot row Blizzard has filled → true
local lines = {} -- row → TinyTweaks' font string on it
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

local function DescribeLevel(link, level, iconSize)
	return LEVEL_ICON:format(iconSize, iconSize) .. (C_Item.GetDetailedItemLevelInfo(link) or level)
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

-- The line for an item, "" when none of the chosen details apply; nil while the client has no data.
local function Describe(link, quantity)
	local name, _, _, level, _, itemType, subType, _, equipLoc, _, price, classID, subclassID, bind = C_Item.GetItemInfo(link)
	if not name then
		return nil
	end
	local parts = {}
	if Get("bind") then
		parts[#parts + 1] = bindLabels[bind]
	end
	if Get("type") then
		parts[#parts + 1] = DescribeType(itemType, subType, equipLoc, _G[equipLoc], classID, subclassID)
	end
	if Get("level") and IsGear(classID) then
		parts[#parts + 1] = DescribeLevel(link, level, LOOT_ICON_SIZE)
	end
	if Get("price") and price > 0 then
		parts[#parts + 1] = C_CurrencyInfo.GetCoinTextureString(price * quantity, COIN_SIZE)
	end
	return table.concat(parts, SEPARATOR)
end

-- Rows ------------------------------------------------------------------------------------------

local function CreateLine(row)
	local line = row:CreateFontString(nil, "ARTWORK", FONT)
	line:SetWidth(NAME_WIDTH)
	line:SetJustifyH("LEFT")
	line:SetWordWrap(false)
	line:SetTextColor(0.8, 0.8, 0.8)
	return line
end

-- Makes room for the line under the name, or gives the name its own size back.
local function FitName(row, hasLine)
	row.Text:SetTextScale(1)
	if hasLine and row.Text:GetNumLines() > 1 then
		row.Text:SetTextScale(WRAPPED_SCALE)
	end
end

local function UpdateRow(row)
	local text
	local isWaiting = false
	if Get("show") then
		local slot = row:GetSlotIndex()
		local link = GetLootSlotType(slot) == Enum.LootSlotType.Item and GetLootSlotLink(slot)
		if link then
			local _, _, quantity = GetLootSlotInfo(slot)
			text = Describe(link, quantity or 1)
			isWaiting = text == nil
		end
	end
	waiting[row] = isWaiting or nil
	if text and text ~= "" then
		lines[row] = lines[row] or CreateLine(row)
		FitName(row, true)
		local offset = math.min(row.Text:GetStringHeight() + NAME_GAP, MAX_OFFSET)
		lines[row]:SetPoint("TOPLEFT", row.Text, "TOPLEFT", 0, -offset)
		lines[row]:SetText(text)
		lines[row]:Show()
	elseif lines[row] then
		FitName(row, false)
		lines[row]:Hide()
	end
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

local function OnItemData()
	if next(waiting) then
		UpdateVisible(waiting)
	end
end

-- Tooltips ----------------------------------------------------------------------------------------

local function IsSecret(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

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
			tooltip:AddLine(DescribeLevel(link, level, TOOLTIP_ICON_SIZE), 1, 1, 1)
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
		end,
	}
end

-- One section: where the details show, then which ones. places holds the toggles this client supports.
local function AddSettings(places)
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
	controls[#controls + 1] = Toggle("level", "Item level", "The item level of weapons and armor, next to a helmet icon.", nowhere)
	controls[#controls + 1] = Toggle("price", "Vendor price", "What a vendor pays for the whole stack.", nowhere)
	ns:AddSettings({ tab = "Items", title = "Item Details", controls = controls })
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
		and Enum.LootSlotType ~= nil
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
		table.insert(places, Toggle("show", LOOT_LABEL, "Adds a line with the details picked below under each item's name in the loot window."))
	end
	if HasTooltipData() then
		if Get("tooltip") then
			StartTooltips()
		end
		table.insert(places, Toggle("tooltip", TOOLTIP_LABEL, "Adds the details picked below to item tooltips, except the ones the game already shows there."))
	end
	if #places > 0 then
		AddSettings(places)
	end
end
