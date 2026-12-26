--[[
	Item buttons: bags, equipment, the merchant window, quest rewards and mail.

	  * Item buttons (Blizzard_ItemButton, not load-on-demand; IB = Mainline/ItemButtonTemplate.lua). An
	    ItemButton is a 37x37 button whose IconBorder texture shows the item's quality. Every quality
	    change ends in the globals SetItemButtonBorder(button, asset), which shows the border or, without
	    an asset, hides it, then SetItemButtonBorderVertexColor(button, r, g, b) (IB:126-244), also when
	    Blizzard calls the button's own SetItemButtonQuality method (the merchant window). Common items
	    get a gray border, poor ones none (Blizzard_Colors/Mainline/ColorConstants.lua:21). Some
	    windows then set the border's color or hide it directly: read mail turns gray
	    (MailFrame.lua:383), an empty inspect slot hides it (InspectPaperDollFrame.lua:263).
	    SetItemButtonQuality(button, quality, itemIDOrLink, suppressOverlays, isBound) is told the
	    item; bags and the bank also say whether it is bound (ContainerFrame.lua:1222,
	    BankFrameTemplates.lua:571), equipment slots don't (Camelot/PaperDollFrame.lua:2221). Quest rewards
	    pass a currency's ID as the item, with objectType = "currency" (QuestInfo.lua:591). The merchant
	    window calls the button's method, from MerchantFrameItem_UpdateQuality (MerchantFrame.lua:219).
	    Quest rewards aren't ItemButtons: their border has no size, only two anchors that stretch it over
	    the 39 px icon (IB.xml:165-200, Blizzard_UIPanels_Game/Vanilla/QuestInfo.xml:50). Blizzard colors
	    a new one before positioning it (QuestInfo.lua:549-582). Inferred from a screenshot: until then
	    the border's GetSize is that of its texture, 64 px.
	    An ItemButton's icon is in BORDER and its stack count in ARTWORK (Shared/ItemButtonTemplate.xml:18-23),
	    a quest reward's icon in BACKGROUND (IB.xml:171). Mail draws its icons in ARTWORK: the inbox as a
	    texture (MailFrame.xml:88), a new mail's attachments as the button's normal texture (MailFrame.lua:1298).
]]

local wow = require("emulator.base")
local World = wow.World

-- BAG_ITEM_QUALITY_COLORS; poor items have none.
local QUALITY_COLORS = { { 0.66, 0.66, 0.66 }, { 0.12, 1, 0 }, { 0, 0.44, 0.87 }, { 0.64, 0.21, 0.93 } }

function World:createItemButtons()
	local G = self.G
	rawset(G, "EnumerateFrames", function(after)
		return self.frames[after and self.ws[after].frameIndex + 1 or 1]
	end)
	-- The border functions only make widget calls on the button's border, so an addon may pass its own button.
	local function isAddonButton(button)
		return not self.ws[button].blizzard
	end
	self:guardedGlobal("SetItemButtonBorder", function(button, asset) -- IB:194-213
		button.IconBorder:SetShown(asset ~= nil)
	end, isAddonButton)
	self:guardedGlobal("SetItemButtonBorderVertexColor", function(button, r, g, b) -- IB:126-140
		button.IconBorder:SetVertexColor(r, g, b)
	end, isAddonButton)
	rawset(G, "ColorManager", { -- Blizzard_Colors/Mainline/ColorManager.lua:92
		GetColorDataForBagItemQuality = function(quality)
			local color = QUALITY_COLORS[quality]
			return color and { r = color[1], g = color[2], b = color[3] }
		end,
	})
	self:guardedGlobal("SetItemButtonQuality", function(button, quality) -- IB:246
		button:SetItemButtonQuality(quality)
	end)
	rawset(G, "GetInventoryItemLink", function()
		return self.worn
	end)
	local function wornQuality()
		local item = self.tooltipItems[self.worn]
		return item and self.Enum.ItemQuality[item.quality], item and item.id
	end
	self:guardedGlobal("PaperDollItemSlotButton_Update", function(button)
		G.SetItemButtonQuality(button, wornQuality())
	end)
	self:guardedGlobal("MerchantFrameItem_UpdateQuality", function(frame, itemLink)
		frame.ItemButton:SetItemButtonQuality(self.Enum.ItemQuality[self.tooltipItems[itemLink].quality])
	end)
end

-- An ItemButton; size is its IconBorder's (37 unless given).
function World:addItemButton(parent, size)
	return self:blizzard(function()
		local button = self:newWidget("Button", nil, parent or self.UIParent, true)
		button.icon = self:newWidget("Texture", nil, button, true)
		self.ws[button.icon].layer = "BORDER"
		local border = self:newWidget("Texture", nil, button, true)
		border:SetSize(size or 37, size or 37)
		border:Hide()
		button.IconBorder = border
		self:defineMethod(button, "SetItemButtonQuality", function(this, quality) -- IB:215-244
			local color = QUALITY_COLORS[quality]
			self.G.SetItemButtonBorder(this, color and "WhiteIconFrame")
			if color then
				self.G.SetItemButtonBorderVertexColor(this, color[1], color[2], color[3])
			end
		end, true)
		return button
	end)
end

-- A quest reward's button as Blizzard has just created it: not positioned yet, its border stretched over
-- a 39 px icon and still the size of its texture.
function World:addRewardButton()
	local button = self:addItemButton(nil, 64)
	return self:blizzard(function()
		local icon = button.icon
		icon:SetSize(39, 39)
		self.ws[icon].layer = "BACKGROUND"
		button.icon, button.Icon = nil, icon
		button.IconBorder:SetPoint("TOPLEFT", icon)
		button.IconBorder:SetPoint("BOTTOMRIGHT", icon)
		return button
	end)
end

-- A mail's button: in the inbox its icon is a texture in ARTWORK, where a new mail's attachment shows
-- its icon as the button's normal texture and has no icon field.
function World:addMailButton(isNew)
	local button = self:addItemButton()
	return self:blizzard(function()
		local icon = button.icon
		self.ws[icon].layer = "ARTWORK"
		button.icon, button.Icon = nil, not isNew and icon or nil
		return button
	end)
end

-- Blizzard shows an item of this Enum.ItemQuality name on the button; nil empties it.
function World:setItemQuality(button, quality)
	self:blizzard(self.G.SetItemButtonQuality, button, quality and self.Enum.ItemQuality[quality])
end

-- Blizzard shows an item (see createLootFrame) on the button, as bags do; nil empties it. bound = it is
-- bound to the player; byID = Blizzard hands over its ID instead of its link.
function World:setItem(button, item, opts)
	opts = opts or {}
	local link = item and self:knowItem(item)
	self:blizzard(self.G.SetItemButtonQuality, button, item and self.Enum.ItemQuality[item.quality],
		opts.byID and item.id or link, false, opts.bound)
end

-- The client knows this item from now on. Returns its link.
function World:knowItem(item)
	local itemLink = "item:" .. item.id
	self.tooltipItems[itemLink] = item
	return itemLink
end

-- The character window's slot (or, with inspect, the inspect window's) shows what is worn there.
function World:updateWornSlot(button, item, inspect)
	self.worn = item and self:knowItem(item)
	self:bset(button, "GetID", function()
		return 5
	end)
	self:blizzard(self.G[inspect and "InspectPaperDollItemSlotButton_Update" or "PaperDollItemSlotButton_Update"], button)
end

-- The merchant window shows this item in the slot the button belongs to. opts: stock = how many are left,
-- bound = Blizzard says whether it is bound: for a buyback item, but not when it only refreshes the borders
-- (MerchantFrame.lua:250-273, 564).
function World:setMerchantItem(button, item, opts)
	self:bset(button, "numInStock", opts and opts.stock or -1) -- SetItemButtonStock, called first
	self:blizzard(self.G.MerchantFrameItem_UpdateQuality, { ItemButton = button }, self:knowItem(item), opts and opts.bound)
end
