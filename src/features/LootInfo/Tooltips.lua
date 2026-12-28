-- Details in item tooltips, and leaving a single vendor price there.

local _, ns = ...

local M = ns.LootInfo
local Get = M.Get

local IsSecret = ns.IsSecret

-- A helmet stands for "item level": an inline texture, %d its size, cropped to leave out the icon's border.
local LEVEL_ICON = "|TInterface\\Icons\\INV_Helmet_08:%d:%d:0:0:64:64:5:59:5:59|t "
local LEVEL_ICON_SIZE = 14

local bindTexts -- Enum.ItemBind value → the game's own text, for tooltips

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

-- What the details need of the tooltip's item; nil for a secret one, and while the client has no data for it:
-- Blizzard builds the tooltip again once it has.
local function ReadItem(data)
	if IsSecret(data.guid) or IsSecret(data.hyperlink) then
		return nil
	end
	local link = data.guid and C_Item.GetItemLinkByGUID(data.guid) or data.hyperlink
	if not link then
		return nil
	end
	local name, _, quality, level, _, itemType, subType, maxStack, equipLoc, _, price, classID, subclassID, bind = C_Item.GetItemInfo(link)
	return name and { link = link, quality = quality, level = level, type = itemType, subType = subType, maxStack = maxStack,
		equipLoc = equipLoc, price = price, classID = classID, subclassID = subclassID, bind = bind }
end

local function AddBind(tooltip, data, item)
	if bindTexts[item.bind] and not GetLine(data, Enum.TooltipDataLineType.ItemBinding) then
		tooltip:AddLine(bindTexts[item.bind], 1, 1, 1)
	end
end

local function AddLevel(tooltip, data, item)
	if M.IsGear(item.classID) and not GetLine(data, Enum.TooltipDataLineType.ItemLevel) then
		local icon = LEVEL_ICON:format(LEVEL_ICON_SIZE, LEVEL_ICON_SIZE)
		tooltip:AddLine(icon .. M.ColorLevel(C_Item.GetDetailedItemLevelInfo(item.link) or item.level, item.quality), 1, 1, 1)
	end
end

local function AddType(tooltip, data, item)
	local saysQuestItem = item.classID == Enum.ItemClass.Questitem and GetLine(data, Enum.TooltipDataLineType.ItemBinding)
	if not M.IsGear(item.classID) and not saysQuestItem then
		tooltip:AddLine(M.DescribeType(item.type, item.subType, item.equipLoc, nil, item.classID, item.subclassID), 1, 1, 1)
	end
end

local function AddPrice(tooltip, data, item)
	if item.price > 0 and not GetLine(data, Enum.TooltipDataLineType.SellPrice)
		and not HasPriceLine(tooltip, item.price, item.maxStack) then
		tooltip:AddLine(SELL_PRICE .. ": " .. DescribePrice(item.price, item.maxStack, GetStackCount(data.guid)), 1, 1, 1)
	end
end

-- The details in the order they are added, by the key of their setting. Each adds what the game leaves out.
local DETAILS = { { "bind", AddBind }, { "level", AddLevel }, { "type", AddType }, { "price", AddPrice } }

-- Empties every line with a vendor price but the first one an addon added. The game's own, which comes before
-- them all, stays only when it is the only one.
local function KeepOnePrice(tooltip, data, price, maxStack)
	local found = {}
	for i = 2, tooltip:NumLines() do
		if IsPriceLine(tooltip, i, price, maxStack) then
			found[#found + 1] = i
		end
	end
	local kept = found[2] and GetLine(data, Enum.TooltipDataLineType.SellPrice) and 2 or 1
	for n, i in ipairs(found) do
		if n ~= kept then
			for _, text in ipairs({ tooltip:GetLeftLine(i), tooltip:GetRightLine(i) }) do
				text:SetText("") -- the tooltip leaves no room for a line without text
				text:Hide()
			end
		end
	end
end

local function AddDetails(tooltip, data)
	local item = ReadItem(data)
	if not item then
		return
	end
	if Get("tooltip") then
		for _, detail in ipairs(DETAILS) do
			if Get(detail[1]) then
				detail[2](tooltip, data, item)
			end
		end
	end
	if Get("onePrice") and item.price > 0 then
		KeepOnePrice(tooltip, data, item.price, item.maxStack)
	end
end

function M.HasTooltipData()
	return TooltipDataProcessor ~= nil and type(TooltipDataProcessor.AddTooltipPostCall) == "function"
		and type(C_Item.GetItemLinkByGUID) == "function" and type(C_Item.GetItemLocation) == "function"
		and type(C_Item.GetStackCount) == "function"
		and Enum.TooltipDataType ~= nil and Enum.TooltipDataLineType ~= nil
		and type(GameTooltip.GetLeftLine) == "function" and type(GameTooltip.GetRightLine) == "function"
		and SELL_PRICE ~= nil
end

local inTooltips = false

function M.StartTooltips()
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
