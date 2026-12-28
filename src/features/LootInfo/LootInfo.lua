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
	  * One price: of the lines that show a vendor price, the first one an addon added stays and the others
	    are emptied, the game's own "Sell Price" included. The game's stays where no addon shows one. A
	    line counts when its amount is the price of one or of up to a full stack, and its words say so (or it
	    has none): an auction price can be the same amount.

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
	setting is on. The price lines it empties, Blizzard's included, are text that Blizzard
	writes again each time it builds the tooltip and never reads back.

	Performance: the hook runs once per row as loot opens (T1): a table write and a branch while off; one
	GetItemInfo, a table and a few short strings while on. GET_ITEM_INFO_RECEIVED costs a few branches unless
	a row or an icon is waiting for data. The tooltip callback runs once each time an item tooltip is built (T1).
	The preview is built the first time it shows. The icon hooks run for each button a window refreshes
	(T2, a full set of bags at once): two table writes while off or while the button keeps its item;
	otherwise one GetItemInfo and up to two SetText. The font strings and the border's hook are created once per button.

	Files: this one has the settings, what is stored, and the words for an item; Icons.lua, LootRows.lua and
	Tooltips.lua are the three places the details show, and Preview.lua is the sample loot window.
]]

local _, ns = ...

local M = {}
ns.LootInfo = M -- shared by this folder's files only
table.insert(ns.modules, M)

local DEFAULTS = { show = true, icons = true, bind = true, type = true, level = true, price = true, tooltip = true, onePrice = true }

local Get, Set = ns.AccountSettings("lootInfo", DEFAULTS)
M.Get = Get

-- An item in words ------------------------------------------------------------------------------

function M.IsGear(classID)
	return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

-- An item level in the color of the item's quality.
function M.ColorLevel(level, quality)
	return ITEM_QUALITY_COLORS[quality].hex .. level .. "|r"
end

-- What an item is, in the client's language; slot is the name of its equipment slot, if any.
function M.DescribeType(itemType, subType, equipLoc, slot, classID, subclassID)
	if not M.IsGear(classID) then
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

-- The client has the data of an item that was still loading, or won't get it.
local function OnItemData(_, id, success)
	if not success then
		return -- asking again would only fail again
	end
	M.FillWaitingIcons(id)
	M.FillWaitingRows()
	M.FillWaitingPreview()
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
				M.StartTooltips()
			end
			M.UpdateIcons()
			M.UpdateRows()
			M.UpdatePreview()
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
	if M.HasTooltipData() then
		controls[#controls + 1] = Toggle("onePrice", "One price in tooltips", "Shows a single vendor price when other addons add theirs too: the first addon's instead of the game's.")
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

function M:Init()
	if not HasItemData() then
		return
	end
	ns:On("GET_ITEM_INFO_RECEIVED", OnItemData)
	local places = {}
	if M.HasLootRows() then
		M.HookRows()
		table.insert(places, Toggle("show", LOOT_LABEL, "Adds the details picked below to each item in the loot window. A sample shows next to this window; hover its items to see their tooltips."))
	end
	if M.HasItemButtons() then
		M.HookIcons() -- even while off: the loot window needs it, and turning it on needs every button's item
		table.insert(places, Toggle("icons", ICONS_LABEL, "Adds how an item binds and its item level to its icon in your bags, bank and character window, and in most other windows that show items."))
	end
	if M.HasTooltipData() then
		if Get("tooltip") or Get("onePrice") then
			M.StartTooltips()
		end
		table.insert(places, Toggle("tooltip", TOOLTIP_LABEL, "Adds the details picked below to item tooltips, except the ones the game already shows there."))
	end
	if #places > 0 then
		AddSettings(places, M.HasLootRows() and M.OnSettingsShow or nil)
	end
end
