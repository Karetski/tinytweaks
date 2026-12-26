-- Details on item icons: how the item binds, top left, and its item level, bottom right.

local _, ns = ...

local M = ns.LootInfo
local Get = M.Get

local IsSecret, Try = ns.IsSecret, ns.Try

local ICON_FONT = "GameFontNormalSmallOutline" -- 10 px, outlined so that it reads on any icon
local STOCK_HEIGHT = 15 -- a merchant's number of items left, from the icon's top
local ICON_EDGE = 3 -- the texts on the icon from its corners, inside its border

local bindLabels -- Enum.ItemBind value → short text, for icons
local items = {} -- item button → the link or ID of the item on it
local bound = {} -- item button → true while that item is bound
local iconTexts = {} -- item button → TinyTweaks' font strings on its icon: bind, level
local lootButtons = {} -- the item buttons of loot rows, the preview's included → true
local watched = {} -- item buttons whose border's Hide is hooked → true
local wornButtons = {} -- the item buttons of equipment slots → true
local loading = {} -- ID of an item the client is still loading → a set of the buttons that show it

local function BindLabel(bindType)
	bindLabels = bindLabels or {
		[Enum.ItemBind.OnAcquire] = "|cffff7f7fBoP|r",
		[Enum.ItemBind.OnEquip] = "|cff7fff7fBoE|r",
		[Enum.ItemBind.OnUse] = "|cff7fff7fBoU|r",
	}
	return bindLabels[bindType] or ""
end

-- The chosen texts for an item's icon, "" where one doesn't apply; nil while the client has no data.
local function DescribeIcon(item, isBound)
	local name, _, quality, baseLevel, _, _, _, maxStack, _, _, _, classID, _, bindType = C_Item.GetItemInfo(item)
	if not name then
		return nil
	end
	local bind, level = "", ""
	if Get("bind") and not isBound then
		bind = BindLabel(bindType)
	end
	if Get("level") and M.IsGear(classID) and maxStack == 1 then
		level = M.ColorLevel(C_Item.GetDetailedItemLevelInfo(item) or baseLevel, quality)
	end
	return bind, level
end

local function CreateIconText(button, corner, x, y)
	local text = button:CreateFontString(nil, "OVERLAY", ICON_FONT)
	text:SetDrawLayer("OVERLAY", 3) -- above the icon's border, below what dims it in a search
	text:SetPoint(corner, button.IconBorder, corner, x, y) -- a quest reward's button is wider than its icon
	return text
end

-- A merchant shows how many are left in the same corner; the bind type goes below that.
local function PlaceBind(button)
	local texts = iconTexts[button]
	if texts then
		local hasStock = (tonumber(button.numInStock) or 0) > 0
		texts.bind:SetPoint("TOPLEFT", button.IconBorder, "TOPLEFT", ICON_EDGE, hasStock and -STOCK_HEIGHT or -ICON_EDGE)
	end
end

local function CreateIconTexts(button)
	iconTexts[button] = {
		bind = CreateIconText(button, "TOPLEFT", ICON_EDGE, -ICON_EDGE),
		level = CreateIconText(button, "BOTTOMRIGHT", -ICON_EDGE, ICON_EDGE),
	}
	PlaceBind(button)
end

-- Remembers a button to fill once the client has its item's data; what isn't an item never gets any.
local function AwaitItem(button, item)
	local id = C_Item.GetItemInfoInstant(item)
	if id then
		loading[id] = loading[id] or {}
		loading[id][button] = true
	end
end

local function UpdateIcon(button)
	local item = items[button]
	local bind, level
	if item and (Get("icons") or lootButtons[button] and Get("show")) then
		bind, level = DescribeIcon(item, bound[button])
		if not bind then
			AwaitItem(button, item)
		end
	end
	bind, level = bind or "", level or ""
	local texts = iconTexts[button]
	if not texts then
		if bind .. level == "" then
			return
		end
		CreateIconTexts(button)
		texts = iconTexts[button]
	end
	texts.bind:SetText(bind)
	texts.level:SetText(level)
end

function M.UpdateIcons()
	for button in pairs(items) do
		UpdateIcon(button)
	end
end

-- Fills the icons that were waiting for this item's data.
function M.FillWaitingIcons(id)
	local buttons = loading[id]
	if buttons then
		loading[id] = nil
		for button in pairs(buttons) do
			UpdateIcon(button)
		end
	end
end

local function EmptyIcon(button)
	if items[button] then
		items[button], bound[button] = nil, nil
		UpdateIcon(button)
	end
end

-- Records the item a button shows, nil for none, and fills its texts when that changed.
function M.SetIcon(button, item, isBound)
	if IsSecret(item) or IsSecret(isBound) then
		item, isBound = nil, nil
	end
	isBound = isBound and true or nil
	if item and not watched[button] then
		watched[button] = true
		-- Some windows empty a button by hiding its border, without setting a quality.
		hooksecurefunc(button.IconBorder, "Hide", function()
			Try(EmptyIcon, button)
		end)
	end
	if items[button] ~= item or bound[button] ~= isBound then
		items[button], bound[button] = item, isBound
		UpdateIcon(button)
	end
end

-- Makes a loot row's button show its details with the loot window's setting too.
function M.AddLootButton(button)
	lootButtons[button] = true
	UpdateIcon(button)
end

-- Some callers pass a currency's ID where an item's belongs: quest rewards, the reward in a tooltip and
-- the rewards for queueing, of which only the first say which it is.
local function MayBeCurrency(button, item)
	return type(item) == "number" and (button.objectType == "currency" or button.Tooltip or button.roleIcon1)
end

local function OnQuality(button, _, item, _, isBound)
	if button and button.IconBorder and not wornButtons[button] then
		M.SetIcon(button, not MayBeCurrency(button, item) and item or nil, isBound)
	end
end

local function OnMerchantItem(frame, link, isBound)
	local button = frame.ItemButton
	if isBound == nil and link and items[button] == link then
		isBound = bound[button] -- a refresh of the borders, which doesn't say
	end
	M.SetIcon(button, link, isBound)
	PlaceBind(button)
end

local function UpdateWorn(button, unit)
	wornButtons[button] = true
	M.SetIcon(button, GetInventoryItemLink(unit, button:GetID()), true)
end

function M.HasItemButtons()
	return type(SetItemButtonQuality) == "function" and type(GetInventoryItemLink) == "function"
		and type(C_Item.GetItemInfoInstant) == "function"
end

function M.HookIcons()
	hooksecurefunc("SetItemButtonQuality", function(...)
		Try(OnQuality, ...)
	end)
	if type(MerchantFrameItem_UpdateQuality) == "function" then
		hooksecurefunc("MerchantFrameItem_UpdateQuality", function(...)
			Try(OnMerchantItem, ...)
		end)
	end
	if type(PaperDollItemSlotButton_Update) == "function" then
		hooksecurefunc("PaperDollItemSlotButton_Update", function(button)
			Try(UpdateWorn, button, "player")
		end)
	end
	ns:WhenLoaded("Blizzard_InspectUI", function()
		if type(InspectPaperDollItemSlotButton_Update) == "function" then
			hooksecurefunc("InspectPaperDollItemSlotButton_Update", function(button)
				Try(UpdateWorn, button, InspectFrame.unit)
			end)
		end
	end)
end
