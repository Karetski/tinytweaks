--[[
	The loot window and item tooltips.

	  * Loot window (Blizzard_UIPanels_Game/Mainline/LootFrame.lua, LF, and .xml). Its rows are pooled;
	    one is created the first time it is needed and takes its Init from the mixin table then, so a
	    post-hook on LootFrameItemElementMixin.Init made at load reaches every row. Item and currency
	    rows are LootFrameItemElementTemplate, money rows another template. Init runs each time a row
	    is filled and on LOOT_SLOT_CHANGED. C_Item.GetItemInfo returns nothing until the client has the
	    item's data; GET_ITEM_INFO_RECEIVED (itemID, success) follows (ItemDocumentation.lua:626, 1815).
	    A row is 202x46: its 37 px icon at 5, -4; its name (Text, 150x30, 12 px font, drawn from the top)
	    at 8, -8 from the icon's top right; the rarity's name (QualityText, 8 px font) at the row's
	    top right, -4, -2, on a strip (QualityStripe) (LootFrame.xml:73-97). Not modelled: scrolling, animations, Edit Mode placement.
	  * Item tooltips (Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua). A tooltip is built from
	    data: { type, hyperlink?, guid? (items the player has), lines = { { type, leftText }, ... } }.
	    TooltipDataProcessor.AddTooltipPostCall(type, fn) hands fn to a forbidden frame's attribute
	    handler, which keeps addon callbacks in a table of their own and runs each through
	    securecallfunction and forceinsecure after the tooltip's lines are added, so registering from
	    addon code doesn't taint Blizzard's. Line types name what a line says (ItemLevel, SellPrice,
	    ItemBinding: TooltipInfoSharedDocumentation.lua). Which lines this client includes for an
	    item is C code; tests choose them.
]]

local wow = require("emulator.base")
local World = wow.World

-- Text as the player reads it: color codes dropped, an inline texture as its file name in brackets.
local function plainText(text)
	return (text:gsub("|T[^|]-([^\\|:]+):[^|]*|t", "[%1]"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
wow.plainText = plainText

-- Loot is world.loot, a list of slots: { money = true }, { currency = true, name } or an item
-- { id, name, quality, quantity?, level, type, subType, equipLoc, price, class, subclass, bind,
-- cached? }, with quality, class and bind as Enum names; cached = false until world:receiveItem.
function World:createLootFrame()
	local G, Enum = self.G, self.Enum
	self.loot, self.lootRows = {}, {}
	-- Items by link, besides the loot: those a test shows a tooltip for, and the ones in the preview.
	self.tooltipItems = {}
	for _, item in ipairs({
		{ id = 2317, name = "Dark Leather Tunic", quality = "Uncommon", level = 20, type = "Armor", subType = "Leather",
			equipLoc = "INVTYPE_CHEST", price = 1234, class = "Armor", subclass = "Leather", bind = "OnEquip" },
		{ id = 9624, name = "Triprunner Dungarees", quality = "Rare", level = 37, type = "Armor", subType = "Leather",
			equipLoc = "INVTYPE_CHEST", price = 5610, class = "Armor", subclass = "Leather", bind = "OnEquip" },
		{ id = 13505, name = "Runeblade of Baron Rivendare", quality = "Epic", level = 63, type = "Weapon",
			subType = "Two-Handed Swords", price = 88322, class = "Weapon", bind = "OnAcquire" },
		{ id = 11101, name = "Formula: Enchant Bracer - Lesser Strength", quality = "Uncommon", type = "Recipe",
			subType = "Enchanting", price = 625, class = "Recipe", bind = "OnEquip" },
		{ id = 2592, name = "Wool Cloth", quality = "Common", type = "Trade Goods", subType = "Cloth", price = 33,
			class = "Tradegoods" },
		{ id = 4865, name = "Ruined Pelt", quality = "Poor", type = "Miscellaneous", subType = "Junk", price = 5,
			class = "Miscellaneous" },
	}) do
		self.tooltipItems["item:" .. item.id] = item
	end
	-- Blizzard's Lua on the tooltip (TooltipDataHandler.lua:590), open to addons.
	self:defineMethod(self.GameTooltip, "SetHyperlink", function(_, itemLink)
		self:showItemTooltip(self.tooltipItems[itemLink])
	end)
	rawset(G, "SELL_PRICE", "Sell Price")
	rawset(G, "ITEMS", "Items")
	rawset(G, "ITEM_QUALITY_COLORS", {}) -- Blizzard_Colors/Mainline/ColorManager.lua:24
	for name, quality in pairs(Enum.ItemQuality) do
		G.ITEM_QUALITY_COLORS[quality] = { r = quality / 10, g = 1, b = 0, hex = ("|cff%02xff00"):format(quality) }
		rawset(G, "ITEM_QUALITY" .. quality .. "_DESC", name)
	end
	rawset(G, "ITEM_BIND_ON_PICKUP", "Binds when picked up")
	rawset(G, "ITEM_BIND_ON_EQUIP", "Binds when equipped")
	rawset(G, "ITEM_BIND_ON_USE", "Binds when used")
	for name, text in pairs({ INVTYPE_CHEST = "Chest", INVTYPE_FINGER = "Finger", INVTYPE_WEAPON = "One-Hand",
		INVTYPE_WEAPONMAINHAND = "Main Hand", INVTYPE_SHIELD = "Off Hand" }) do
		rawset(G, name, text)
	end
	local function link(slot)
		return slot and slot.id and "item:" .. slot.id or nil
	end
	local function byLink(wanted)
		for _, slot in ipairs(self.loot) do
			if link(slot) == wanted then
				return slot
			end
		end
		return self.tooltipItems[wanted]
	end
	rawset(G, "GetLootSlotType", function(index)
		local slot = self.loot[index]
		local kind = not slot and "None" or slot.money and "Money" or slot.currency and "Currency" or "Item"
		return Enum.LootSlotType[kind]
	end)
	rawset(G, "GetLootSlotLink", function(index)
		return link(self.loot[index])
	end)
	rawset(G, "GetLootSlotInfo", function(index)
		local slot = self.loot[index]
		if slot then
			return 134400, slot.name, slot.quantity or 1, nil, Enum.ItemQuality[slot.quality or "Common"]
		end
	end)
	rawset(G, "C_Item", {
		GetItemInfoInstant = function(itemInfo)
			return tonumber(tostring(itemInfo):match("^item:(%d+)$")) or tonumber(itemInfo)
		end,
		GetItemInfo = function(itemLink)
			itemLink = type(itemLink) == "number" and "item:" .. itemLink or itemLink
			self.itemInfoQueries = (self.itemInfoQueries or 0) + 1
			local i = byLink(itemLink)
			if i and i.cached ~= false then
				return i.name, itemLink, Enum.ItemQuality[i.quality], i.level or 1, 1, i.type, i.subType, i.stack or 1,
					i.equipLoc or "", 134400, i.price or 0, Enum.ItemClass[i.class],
					Enum.ItemArmorSubclass[i.subclass] or 0, Enum.ItemBind[i.bind or "None"]
			end
		end,
		GetDetailedItemLevelInfo = function(itemLink)
			itemLink = type(itemLink) == "number" and "item:" .. itemLink or itemLink
			local i = byLink(itemLink)
			return i and (i.actualLevel or i.level)
		end,
		GetItemLinkByGUID = function(guid)
			return guid
		end,
		GetItemLocation = function(guid)
			return self.tooltipItems[guid] and { guid = guid }
		end,
		GetStackCount = function(location)
			return self.tooltipItems[location.guid].quantity or 1
		end,
	})
	local postCalls = {}
	self.tooltipPostCalls = postCalls
	rawset(G, "TooltipDataProcessor", {
		AddTooltipPostCall = function(tooltipType, fn)
			postCalls[#postCalls + 1] = { type = tooltipType, fn = fn }
		end,
	})
	-- C code: the amount with coin icons; written with letters here.
	rawset(G, "C_CurrencyInfo", {
		GetCoinTextureString = function(amount)
			local g, s, c = math.floor(amount / 10000), math.floor(amount / 100) % 100, amount % 100
			return (g > 0 and g .. "g" or "") .. (s > 0 and s .. "s" or "") .. (c > 0 and c .. "c" or "")
		end,
	})
	self:blizzardTable("LootFrameItemElementMixin", {
		Init = function(row) -- LF:474, LF:612
			if self.depth == 0 then
				self:violation("taint: addon called Init on a loot row")
			end
			self:blizzard(function()
				local slot = self.loot[row:GetSlotIndex()]
				row.Text:SetText(slot.name)
				row.QualityText:SetText(slot.quality or "Common")
				local color = self.G.ITEM_QUALITY_COLORS[Enum.ItemQuality[slot.quality or "Common"]]
				row.Text:SetVertexColor(color.r, color.g, color.b) -- LF:493; the rarity stays white
				self.G.SetItemButtonQuality(row.Item, Enum.ItemQuality[slot.quality or "Common"], link(slot), false, false)
			end)
		end,
	})
	local frame = self:newWidget("Frame", "LootFrame", self.UIParent, true)
	self.ws[frame].shown = false
	self.lootFrame = frame
end

function World:lootRow(index)
	local row = self.lootRows[index]
	if not row then
		row = self:newWidget("Frame", nil, self.lootFrame, true)
		row.Text = self:newWidget("FontString", nil, row, true)
		row.QualityText = self:newWidget("FontString", nil, row, true)
		row.QualityStripe = self:newWidget("Texture", nil, row, true)
		row.Item = self:addItemButton(row)
		row:SetSize(202, 46)
		row.Item:SetPoint("TOPLEFT", 5, -4)
		row.Text:SetSize(150, 30)
		row.Text:SetPoint("TOPLEFT", row.Item, "TOPRIGHT", 8, -8)
		row.Text:SetJustifyV("TOP")
		row.QualityText:SetPoint("TOPRIGHT", -4, -2)
		-- The client copies the mixin's functions, hooked or not, when it creates the row.
		self:bset(row, "Init", self.G.LootFrameItemElementMixin and self.G.LootFrameItemElementMixin.Init)
		self:defineMethod(row, "GetSlotIndex", function()
			return assert(self.ws[row].slotIndex, "attempt to index a nil elementData")
		end)
		self.lootRows[index] = row
	end
	return row
end

-- The player opens a corpse with this loot.
function World:openLoot(slots)
	self.loot = slots
	self:blizzard(function()
		for index, slot in ipairs(slots) do
			if not slot.money then
				local row = self:lootRow(index)
				self.ws[row].slotIndex = index
				row:Show()
				row:Init()
			end
		end
		self.lootFrame:Show()
	end)
end

function World:closeLoot()
	self:blizzard(function()
		self.lootFrame:Hide()
		for _, row in pairs(self.lootRows) do
			row:Hide()
			self.ws[row].slotIndex = nil
		end
	end)
	self.loot = {}
end

-- The client receives the data of an item that wasn't cached.
function World:receiveItem(index)
	self.loot[index].cached = nil
	self:fire("GET_ITEM_INFO_RECEIVED", self.loot[index].id, true)
end

-- Blizzard shows an item's tooltip. opts: owned = it is in the player's bags (its data has a guid, and
-- its quantity is the stack's), lines = TooltipDataLineType names of lines the game shows besides the
-- name, secret = the data's values are secret, otherAddon = fn(tooltip) of an addon that loaded before
-- TinyTweaks, so its callback runs first, gamePrice = the game's own price line has this many copper. Returns the lines added after those.
function World:showItemTooltip(item, opts)
	opts = opts or {}
	local types = self.Enum.TooltipDataLineType
	local link = "item:" .. item.id
	self.tooltipItems[link] = item
	local lines = { { type = types.ItemName, leftText = item.name } }
	for _, name in ipairs(opts.lines or {}) do
		lines[#lines + 1] = { type = types[name], leftText = name }
	end
	if opts.gamePrice then
		lines[#lines + 1] = { type = types.SellPrice, price = opts.gamePrice, leftText = "" }
	end
	local data = { type = self.Enum.TooltipDataType.Item, lines = lines }
	data[opts.owned and "guid" or "hyperlink"] = opts.secret and wow.secret(link) or link
	local s = self.ws[self.GameTooltip]
	s.lines, s.rightTexts = {}, {}
	for _, line in ipairs(lines) do
		-- The price line's own text is empty and adds none, so lineIndex is the line before it; Blizzard's
		-- post-call for its type then adds the text (TooltipDataRules.lua:143; seen in recorded tooltips).
		s.lines[#s.lines + 1] = line.leftText ~= "" and line.leftText or nil
		line.lineIndex = #s.lines
		if line.price then
			s.lines[#s.lines + 1] = "Sell Price: " .. self.G.C_CurrencyInfo.GetCoinTextureString(line.price)
		end
	end
	if opts.otherAddon then
		self:addonCall(opts.otherAddon, self.GameTooltip)
	end
	local before = #s.lines
	for _, call in ipairs(self.tooltipPostCalls) do
		if call.type == data.type then
			self:addonCall(call.fn, self.GameTooltip, data)
		end
	end
	local added = {}
	for i = before + 1, #s.lines do
		added[#added + 1] = plainText(s.lines[i])
	end
	return added
end
