-- What the item details may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.LootInfo.helpers")

-- The icon texts' hook runs for every item button a window refreshes (T2).
test("given_an_icon_with_details_when_blizzard_refreshes_the_same_item_then_it_isnt_read_or_drawn_again", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button = world:addItemButton()
	local item = { id = 1, name = "Leather Vest", quality = "Uncommon", level = 20, type = "Armor", subType = "Leather",
		class = "Armor", bind = "OnEquip" }
	world:setItem(button, item)
	A.eq(H.iconDetails(world, button), "BoE / 20")
	local queries, children = world.itemInfoQueries, #world:state(button).children
	-- When
	for _ = 1, 10 do
		world:setItem(button, item)
	end
	-- Then
	A.eq(world.itemInfoQueries, queries)
	A.eq(#world:state(button).children, children)
end)

test("given_icons_off_when_items_refresh_then_no_item_is_read", function()
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	world:setItem(world:addItemButton(), { id = 1, name = "Wool Cloth", quality = "Common", class = "Tradegoods" })
	A.eq(world.itemInfoQueries or 0, 0)
end)

test("given_no_item_waiting_for_data_when_item_data_arrives_then_loot_rows_arent_read_again", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	world:click(world:settingCheckbox("Items", "Show in loot window"))
	world:openLoot({ { id = 1, name = "Wool Cloth", type = "Trade Goods", subType = "Cloth", quality = "Common",
		class = "Tradegoods" } })
	local before = world.itemInfoQueries
	-- When
	world:fire("GET_ITEM_INFO_RECEIVED", 99, true)
	-- Then
	A.eq(world.itemInfoQueries, before)
end)
