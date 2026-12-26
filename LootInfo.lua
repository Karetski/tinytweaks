--[[
	LootInfo: details about items: how one binds, what it is and where it is worn, its item level and
	what a vendor pays for it. They show in three places, each with its own checkbox under Item
	Details on the Items tab of the TinyTweaks settings window, all on by default: in the loot window, on
	item icons everywhere else, and in item tooltips. A checkbox per detail picks what they show (all
	of them to begin with).

	  * Loot window: under the name, what the item is and, on the right, its price; on the icon, how it
	    binds (top left) and its item level (bottom right). Name and line are centered in the row
	    together, whether the name takes one line or two. They are font strings TinyTweaks adds to
	    Blizzard's row and its icon, filled after Blizzard fills the row. Blizzard's name of the rarity
	    is hidden while there is a line: there is no room for it above a name on two lines, and the name
	    and the icon's border have its color. Rows without a line (money, currency) stay as Blizzard
	    draws them.
	  * Item icons: the same two texts on any item button Blizzard sets the quality of: bags, bank,
	    character, inspect, merchant, mail, trade, quest rewards and more. An item that is already bound
	    doesn't say how it binds; worn items always are.
	  * Preview: while the settings are on screen and the loot window's details are on, a sample
	    loot window with a few of the game's items shows next to them, laid out by the same code.
	    Hovering one shows its tooltip, details included.
	  * Bind type: BoP, BoE or BoU. Item type: the armor kind and slot ("Leather, Chest"), the weapon
	    kind (its slot only when it fits one hand but not the other), otherwise type and subtype
	    ("Trade Goods, Cloth"). Item level: weapons and armor only, in the color of the item's quality; after a helmet icon in
	    tooltips, and not on the icon of something that stacks, whose count is there. Vendor price: for the whole
	    stack; none when a vendor doesn't buy it.
	  * The client may not have an item's data yet. Its row fills in when the data arrives.
	  * Tooltips: every item tooltip gets the picked details among how it binds, the type of
	    anything but gear, the item level of gear and the vendor price, each only when no line Blizzard
	    added says it already (its lines carry a type). A piece of gear's kind and slot are left to
	    Blizzard, whose tooltip shows them. The price is for the
	    stack when the item is the player's own; otherwise the count isn't known and it is "each". It is
	    left out too when another addon's line already shows a vendor price.
	  * One price: of the lines that show a vendor price, the first stays and the others are emptied. The
	    game's own "Sell Price" comes before anything an addon adds, so it wins wherever the game shows
	    one. A line counts when its amount is the price of one or of up to a full stack, and its words
	    say so (or it has none): an auction price can be the same amount.

	Limitations: buttons that take an item through their own methods only (ItemButtonMixin:SetItem, in
	the profession windows), the item picked in the auction house, rewards for queueing and items shown
	inside another tooltip get no texts on their icon. The line in the loot window doesn't wrap; an item
	type too long for the room beside the price is cut off. An item level that another addon adds to a
	tooltip isn't recognized, so both show. Neither is a vendor price it adds after TinyTweaks has looked
	(addons add theirs in the order they load, by name), or one it labels in words TinyTweaks doesn't know.
	A currency attached to mail is passed as an item's ID, so its icon could show that item's texts.

	Stored (account-wide, not per layout): TinyTweaksDB.lootInfo = { show = false?, icons = false?,
	bind = false?, type = false?, level = false?, price = false?, tooltip = false?, onePrice = false? }, each
	key absent while on and the table absent while all are.

	Taint notes: a post-hook on LootFrameItemElementMixin's Init, which the client copies to each row
	it creates, hook included; the first row is created when loot first opens, after TinyTweaks has
	loaded. TinyTweaks reads the row's slot with Blizzard's getter, adds font strings to the row and
	its item button, keeps them in a local table, never in a field, and moves the row's own name and
	hides its rarity with widget calls (SetPoint, SetAlpha). Blizzard sets those only in the template,
	so they are put back when the details go. It never calls Init or the loot window's functions. The
	preview is an addon frame; its samples' borders are colored with Blizzard's SetItemButtonBorder and
	SetItemButtonBorderVertexColor, which only make widget calls on the button they are given.
	Icons: post-hooks on the globals SetItemButtonQuality, MerchantFrameItem_UpdateQuality (merchant
	buttons skip the first), PaperDollItemSlotButton_Update and InspectPaperDollItemSlotButton_Update
	(which know the exact item worn), and on Hide of the border of an icon with texts. They read their
	arguments and a few fields that tell a currency from an item, and keep everything in local tables.
	Nothing in the loot window is protected, so this applies in combat too. Tooltips go through
	TooltipDataProcessor.AddTooltipPostCall, Blizzard's entry point for addons, which keeps addon
	callbacks apart from its own (decision D17); the callback reads the tooltip's data, skips secret
	values and calls the widget's AddLine. It is registered the first time a tooltip
	setting is on. Only lines after the first price are emptied, never one of Blizzard's.

	Performance: the hook runs once per row as loot opens (T1): a table write and a branch while off; one
	GetItemInfo, a table and a few short strings while on. GET_ITEM_INFO_RECEIVED costs a few branches unless
	a row or an icon is waiting for data. The tooltip callback runs once each time an item tooltip is built (T1).
	The preview is built the first time it shows. The icon hooks run for each button a window refreshes
	(T2, a full set of bags at once): two table writes while off or while the button keeps its item;
	otherwise one GetItemInfo and up to two SetText. The font strings and the border's hook are created once per button.
]]

local _, ns = ...

local M = {}
table.insert(ns.modules, M)

local FONT = "GameFontHighlightSmall" -- 10 px, white
local ICON_FONT = "GameFontNormalSmallOutline" -- 10 px, outlined so that it reads on any icon
local COIN_SIZE = 10
-- A helmet stands for "item level": an inline texture, %d its size, cropped to leave out the icon's border.
local LEVEL_ICON = "|TInterface\\Icons\\INV_Helmet_08:%d:%d:0:0:64:64:5:59:5:59|t "
local LEVEL_ICON_SIZE = 14
-- Blizzard's row, in pixels: its height, and the box of its name, whose text starts at the top.
local ROW_HEIGHT = 46
local NAME_X, NAME_HEIGHT = 50, 30
local LINE_HEIGHT, LINE_GAP = 10, 3 -- the line under the name and the gap above it
local EDGE = 4 -- between the price and the row's right edge, and between the type and the price
local STOCK_HEIGHT = 15 -- a merchant's number of items left, from the icon's top
local ICON_EDGE = 3 -- the texts on the icon from its corners, inside its border
local DEFAULTS = { show = true, icons = true, bind = true, type = true, level = true, price = true, tooltip = true, onePrice = true }

local rows = {} -- each loot row Blizzard has filled → true
local lines = {} -- row → TinyTweaks' font strings on it: what, price; and where Blizzard has its name
local waiting = {} -- rows whose item data the client is still loading → true
local bindLabels -- Enum.ItemBind value → short text, for icons
local items = {} -- item button → the link or ID of the item on it
local bound = {} -- item button → true while that item is bound
local iconTexts = {} -- item button → TinyTweaks' font strings on its icon: bind, level
local lootButtons = {} -- the item buttons of loot rows, the preview's included → true
local watched = {} -- item buttons whose border's Hide is hooked → true
local wornButtons = {} -- the item buttons of equipment slots → true
local loading = {} -- ID of an item the client is still loading → a set of the buttons that show it
local bindTexts -- Enum.ItemBind value → the game's own text, for tooltips

local IsSecret, Try = ns.IsSecret, ns.Try

-- Storage ---------------------------------------------------------------------------------------

local Get, Set = ns.AccountSettings("lootInfo", DEFAULTS)

-- Compute ---------------------------------------------------------------------------------------

local function IsGear(classID)
	return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

-- An item level in the color of the item's quality.
local function ColorLevel(level, quality)
	return ITEM_QUALITY_COLORS[quality].hex .. level .. "|r"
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

-- The line under an item's name: what it is and its price, as far as chosen. One that doesn't apply is
-- ""; nil when neither does.
local function DescribeLine(item)
	local what, price = "", ""
	if Get("type") then
		what = DescribeType(item.type, item.subType, item.equipLoc, _G[item.equipLoc], item.classID, item.subclassID)
	end
	if Get("price") and item.price > 0 then
		price = C_CurrencyInfo.GetCoinTextureString(item.price * item.quantity, COIN_SIZE)
	end
	if what .. price ~= "" then
		return what, price
	end
end

-- Icons -----------------------------------------------------------------------------------------

-- The chosen texts for an item's icon, "" where one doesn't apply; nil while the client has no data.
local function DescribeIcon(item, isBound)
	local name, _, quality, baseLevel, _, _, _, maxStack, _, _, _, classID, _, bindType = C_Item.GetItemInfo(item)
	if not name then
		return nil
	end
	local bind, level = "", ""
	if Get("bind") and not isBound then
		bind = bindLabels[bindType] or ""
	end
	if Get("level") and IsGear(classID) and maxStack == 1 then
		level = ColorLevel(C_Item.GetDetailedItemLevelInfo(item) or baseLevel, quality)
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

local function UpdateIcons()
	for button in pairs(items) do
		UpdateIcon(button)
	end
end

local function EmptyIcon(button)
	if items[button] then
		items[button], bound[button] = nil, nil
		UpdateIcon(button)
	end
end

-- Records the item a button shows, nil for none, and fills its texts when that changed.
local function SetIcon(button, item, isBound)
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

-- Some callers pass a currency's ID where an item's belongs: quest rewards, the reward in a tooltip and
-- the rewards for queueing, of which only the first say which it is.
local function MayBeCurrency(button, item)
	return type(item) == "number" and (button.objectType == "currency" or button.Tooltip or button.roleIcon1)
end

local function OnQuality(button, _, item, _, isBound)
	if button and button.IconBorder and not wornButtons[button] then
		SetIcon(button, not MayBeCurrency(button, item) and item or nil, isBound)
	end
end

local function OnMerchantItem(frame, link, isBound)
	local button = frame.ItemButton
	if isBound == nil and link and items[button] == link then
		isBound = bound[button] -- a refresh of the borders, which doesn't say
	end
	SetIcon(button, link, isBound)
	PlaceBind(button)
end

local function UpdateWorn(button, unit)
	wornButtons[button] = true
	SetIcon(button, GetInventoryItemLink(unit, button:GetID()), true)
end

local function HookIcons()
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

-- Rows ------------------------------------------------------------------------------------------

-- An item as DescribeLine takes it, and how the preview draws it; nil while the client has no data for it.
local function ReadItem(link, quantity)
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
	local nameHeight = math.min(row.Text:GetStringHeight(), NAME_HEIGHT)
	local top = math.floor((ROW_HEIGHT - nameHeight - LINE_GAP - LINE_HEIGHT) / 2)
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
local function ShowLine(row, item)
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
			item = ReadItem(link, quantity or 1)
			isWaiting = item == nil
		end
	end
	waiting[row] = isWaiting or nil
	ShowLine(row, item)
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
	if not rows[row] then
		rows[row] = true
		lootButtons[row.Item] = true -- its item is known by now: Blizzard set the quality while filling the row
		Try(UpdateIcon, row.Item)
	end
	if Get("show") or lines[row] then
		Try(UpdateRow, row)
	end
end

-- Preview -----------------------------------------------------------------------------------------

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
	row:SetSize(ROW_WIDTH, ROW_HEIGHT)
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
	lootButtons[row.Item] = true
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
	local close = CreateFrame("Button", nil, preview, "UIPanelCloseButtonNoScripts")
	close:SetSize(28, 28)
	close:SetPoint("TOPRIGHT", 0, 3)
	close:SetScript("OnClick", function()
		preview:Hide() -- until the settings show again or one of these changes
	end)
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
	for _, region in ipairs({ row.Card, row.Text }) do
		region:SetVertexColor(color.r, color.g, color.b)
	end
	row.Item:SetItemButtonQuality(item.quality)
	row.Item.icon:SetTexture(item.icon)
	row.QualityText:SetText(_G["ITEM_QUALITY" .. item.quality .. "_DESC"])
	row.Text:SetText(item.name)
	SetIcon(row.Item, row.link)
	ShowLine(row, item)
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

local function OnItemData(_, id, success)
	if not success then
		return -- asking again would only fail again
	end
	local buttons = loading[id]
	if buttons then
		loading[id] = nil
		for button in pairs(buttons) do
			UpdateIcon(button)
		end
	end
	if next(waiting) then
		UpdateVisible(waiting)
	end
	if isPreviewWaiting and preview:IsVisible() then
		UpdatePreview()
	end
end

-- Tooltips ----------------------------------------------------------------------------------------

local function GetLine(data, lineType)
	for _, line in ipairs(data.lines) do
		if not IsSecret(line.type) and line.type == lineType then
			return line
		end
	end
end

-- The amounts of money in a line of text, in copper, whether written with coin icons or with letters,
-- and the rest of the text in lower case.
local function ParseMoney(text)
	text = text:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	text = text:gsub("|[at]([^|]*)|[at]", function(icon)
		return icon:find("gold") and "g" or icon:find("silver") and "s" or icon:find("copper") and "c" or " "
	end)
	text = text:gsub("(%d)%s+([gsc])%f[%W]", "%1%2"):gsub("([gsc])%s+(%d)", "%1%2")
	local amounts = {}
	local words = text:gsub("%f[%w]%d[%d,gsc]*%f[^%w,]", function(run)
		if not run:find("[gsc]$") then
			return nil -- a plain number
		end
		local digits = run:gsub(",", "")
		local function count(unit)
			return tonumber(digits:match("(%d+)" .. unit)) or 0
		end
		amounts[#amounts + 1] = count("g") * 10000 + count("s") * 100 + count("c")
		return ""
	end)
	return amounts, words
end

local function SaysVendorPrice(words)
	return words:find("vendor") or words:find("sell") or words:find("merchant")
		or words:find(SELL_PRICE:lower(), 1, true) or not words:find("%a")
end

-- Whether a line of the tooltip shows what a vendor pays for one item or for a stack: an amount on either
-- side, and words that say so.
local function IsPriceLine(tooltip, i, price, maxStack)
	local left, right = tooltip:GetLeftLine(i):GetText(), tooltip:GetRightLine(i):GetText()
	if IsSecret(left) or IsSecret(right) then
		return false
	end
	local amounts, words = ParseMoney((left or "") .. " \n " .. (right or ""))
	if #amounts == 0 or not SaysVendorPrice(words) then
		return false
	end
	for _, amount in ipairs(amounts) do
		if amount > 0 and amount % price == 0 and amount / price <= maxStack then
			return true
		end
	end
	return false
end

local function HasPriceLine(tooltip, price, maxStack)
	for i = 2, tooltip:NumLines() do -- the first is the item's name
		if IsPriceLine(tooltip, i, price, maxStack) then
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

-- Adds the details the game leaves out. Returns the item's vendor price and stack size, nil while unknown.
local function AddMissingLines(tooltip, data)
	if IsSecret(data.guid) or IsSecret(data.hyperlink) then
		return
	end
	local link = data.guid and C_Item.GetItemLinkByGUID(data.guid) or data.hyperlink
	if not link then
		return
	end
	local name, _, quality, level, _, itemType, subType, maxStack, equipLoc, _, price, classID, subclassID, bind = C_Item.GetItemInfo(link)
	if not name then
		return -- Blizzard builds the tooltip again once the client has the data
	end
	if not Get("tooltip") then
		return price, maxStack
	end
	local lineTypes = Enum.TooltipDataLineType
	if Get("bind") and bindTexts[bind] and not GetLine(data, lineTypes.ItemBinding) then
		tooltip:AddLine(bindTexts[bind], 1, 1, 1)
	end
	if IsGear(classID) then
		if Get("level") and not GetLine(data, lineTypes.ItemLevel) then
			local icon = LEVEL_ICON:format(LEVEL_ICON_SIZE, LEVEL_ICON_SIZE)
			tooltip:AddLine(icon .. ColorLevel(C_Item.GetDetailedItemLevelInfo(link) or level, quality), 1, 1, 1)
		end
	elseif Get("type") and not (classID == Enum.ItemClass.Questitem and GetLine(data, lineTypes.ItemBinding)) then -- "Quest Item"
		tooltip:AddLine(DescribeType(itemType, subType, equipLoc, nil, classID, subclassID), 1, 1, 1)
	end
	if Get("price") and price > 0 and not GetLine(data, lineTypes.SellPrice)
		and not HasPriceLine(tooltip, price, maxStack) then
		tooltip:AddLine(SELL_PRICE .. ": " .. DescribePrice(price, maxStack, GetStackCount(data.guid)), 1, 1, 1)
	end
	return price, maxStack
end

-- Empties every line with a vendor price but the first, which is the game's own where it has one.
local function KeepOnePrice(tooltip, price, maxStack)
	local isFirst = true
	for i = 2, tooltip:NumLines() do
		if IsPriceLine(tooltip, i, price, maxStack) then
			if not isFirst then
				for _, text in ipairs({ tooltip:GetLeftLine(i), tooltip:GetRightLine(i) }) do
					text:SetText("") -- the tooltip leaves no room for a line without text
					text:Hide()
				end
			end
			isFirst = false
		end
	end
end

local function AddDetails(tooltip, data)
	local price, maxStack = AddMissingLines(tooltip, data)
	if Get("onePrice") and price and price > 0 then
		KeepOnePrice(tooltip, price, maxStack)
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

local LOOT_LABEL, ICONS_LABEL, TOOLTIP_LABEL = "Show in loot window", "Show on item icons", "Show in tooltips"

local function Toggle(key, label, tooltip, disabled)
	return {
		key = key,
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
			if on and (key == "tooltip" or key == "onePrice") then
				StartTooltips()
			end
			UpdateIcons()
			UpdateVisible(rows)
			UpdatePreview()
		end,
	}
end

-- What disables a detail: every place that shows it is off. skipped is the key of a place that never does.
local function Needs(places, skipped)
	local labels, keys = {}, {}
	for _, place in ipairs(places) do
		if place.key ~= skipped then
			labels[#labels + 1] = '"' .. place.label .. '"'
			keys[#keys + 1] = place.key
		end
	end
	local reason = "Turn on " .. table.concat(labels, " or ") .. " first."
	return function()
		for _, key in ipairs(keys) do
			if Get(key) then
				return nil
			end
		end
		return reason
	end
end

local function HasTooltipData()
	return TooltipDataProcessor ~= nil and type(TooltipDataProcessor.AddTooltipPostCall) == "function"
		and type(C_Item.GetItemLinkByGUID) == "function" and type(C_Item.GetItemLocation) == "function"
		and type(C_Item.GetStackCount) == "function"
		and Enum.TooltipDataType ~= nil and Enum.TooltipDataLineType ~= nil
		and type(GameTooltip.GetLeftLine) == "function" and type(GameTooltip.GetRightLine) == "function"
		and SELL_PRICE ~= nil
end

-- One section: where the details show, then which ones. places holds the toggles this client supports.
local function AddSettings(places, onShow)
	local anywhere, notOnIcons = Needs(places), Needs(places, "icons")
	local controls = {}
	for _, place in ipairs(places) do
		controls[#controls + 1] = place
	end
	controls[#controls + 1] = Toggle("bind", "Bind type", "BoP binds when you pick it up, BoE when you equip it, BoU when you use it. Icons show it until the item is bound to you, tooltips when the game doesn't say it.", anywhere)
	controls[#controls + 1] = Toggle("type", "Item type and slot", "What the item is and where you wear it, such as Leather, Chest. Tooltips already say this for gear.", notOnIcons)
	controls[#controls + 1] = Toggle("level", "Item level", "The item level of weapons and armor, in their quality color. In tooltips it's next to a helmet icon.", anywhere)
	controls[#controls + 1] = Toggle("price", "Vendor price", "What a vendor pays for the whole stack.", notOnIcons)
	if HasTooltipData() then
		controls[#controls + 1] = Toggle("onePrice", "One price in tooltips", "Shows a single vendor price when other addons add theirs too: the game's if it has one, otherwise the first.")
	end
	ns:AddSettings({ tab = "Items", title = "Item Details", controls = controls, onShow = onShow })
end

-- Init ------------------------------------------------------------------------------------------

local function HasItemData()
	return C_Item ~= nil and type(C_Item.GetItemInfo) == "function"
		and type(C_Item.GetDetailedItemLevelInfo) == "function"
		and C_CurrencyInfo ~= nil and type(C_CurrencyInfo.GetCoinTextureString) == "function"
		and Enum.ItemBind ~= nil and Enum.ItemClass ~= nil and Enum.ItemArmorSubclass ~= nil
		and ITEM_QUALITY_COLORS ~= nil
end

local function HasLootRows()
	return LootFrameItemElementMixin ~= nil and type(LootFrameItemElementMixin.Init) == "function"
		and type(GetLootSlotType) == "function" and type(GetLootSlotLink) == "function"
		and type(GetLootSlotInfo) == "function"
		and Enum.LootSlotType ~= nil
		and ColorManager ~= nil and type(ColorManager.GetColorDataForBagItemQuality) == "function"
		and type(SetItemButtonBorder) == "function" and type(SetItemButtonBorderVertexColor) == "function"
end

local function HasItemButtons()
	return type(SetItemButtonQuality) == "function" and type(GetInventoryItemLink) == "function"
		and type(C_Item.GetItemInfoInstant) == "function"
end

-- Blizzard_UIPanels_Game isn't load-on-demand, so it has loaded before TinyTweaks. The hook has to be
-- on the mixin before the client creates the first row, so it is added even while the setting is off.
local function InitLootRows()
	hooksecurefunc(LootFrameItemElementMixin, "Init", OnRowInit)
end

function M:Init()
	if not HasItemData() then
		return
	end
	bindLabels = {
		[Enum.ItemBind.OnAcquire] = "|cffff7f7fBoP|r",
		[Enum.ItemBind.OnEquip] = "|cff7fff7fBoE|r",
		[Enum.ItemBind.OnUse] = "|cff7fff7fBoU|r",
	}
	ns:On("GET_ITEM_INFO_RECEIVED", OnItemData)
	local places = {}
	if HasLootRows() then
		InitLootRows()
		table.insert(places, Toggle("show", LOOT_LABEL, "Adds the details picked below to each item in the loot window. A sample shows next to this window; hover its items to see their tooltips."))
	end
	if HasItemButtons() then
		HookIcons() -- even while off: the loot window needs it, and turning it on needs every button's item
		table.insert(places, Toggle("icons", ICONS_LABEL, "Adds how an item binds and its item level to its icon in your bags, bank and character window, and in most other windows that show items."))
	end
	if HasTooltipData() then
		if Get("tooltip") or Get("onePrice") then
			StartTooltips()
		end
		table.insert(places, Toggle("tooltip", TOOLTIP_LABEL, "Adds the details picked below to item tooltips, except the ones the game already shows there."))
	end
	if #places > 0 then
		AddSettings(places, HasLootRows() and OnSettingsShow or nil)
	end
end
