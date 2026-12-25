-- LootInfo: bind type, item type and slot, item level and vendor price on the loot window's rows,
-- from settings on the Items tab, and in item tooltips.

local wow = require("support.wow")
local A = require("support.assert")

local LABEL = "Show in loot window"

local function vest(extra)
	local item = { id = 1, name = "Leather Vest", quality = "Uncommon", level = 20, type = "Armor", subType = "Leather",
		equipLoc = "INVTYPE_CHEST", price = 1234, class = "Armor", subclass = "Leather", bind = "OnEquip" }
	for key, value in pairs(extra or {}) do
		item[key] = value
	end
	return item
end

local function cloth(extra)
	local item = { id = 2, name = "Wool Cloth", quality = "Common", level = 15, type = "Trade Goods", subType = "Cloth",
		price = 33, quantity = 3, class = "Tradegoods" }
	for key, value in pairs(extra or {}) do
		item[key] = value
	end
	return item
end

local function click(world, ...)
	for _, label in ipairs({ ... }) do
		world:click(world:settingCheckbox("Items", label))
	end
	world:closeTinyTweaks()
end

local function setup(...)
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	click(world, ...)
	return world
end

local function details(world, item)
	world:openLoot({ item })
	return world:lootDetails(1)
end

test("given_details_off_when_loot_opens_then_rows_are_as_blizzard_draws_them", function()
	-- Given
	local world = setup()
	-- When / Then
	A.isNil(details(world, vest()))
end)

test("given_a_new_install_when_loot_opens_and_a_tooltip_shows_then_every_detail_is_there_and_nothing_is_stored", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	-- When / Then
	A.eq(details(world, vest()), "BoE · Leather, Chest · [INV_Helmet_08] 20 · 12s34c")
	A.eq(world:showItemTooltip(vest(), { lines = { "ItemBinding" } }), { "[INV_Helmet_08] 20", "Sell Price: 12s34c" })
	A.isNil(world:saved().lootInfo)
end)

test("given_details_on_when_loot_opens_then_rows_show_bind_type_and_item_type_and_slot", function()
	-- Given
	local world = setup(LABEL)
	-- When
	world:openLoot({ vest(), cloth() })
	-- Then
	A.eq(world:lootDetails(1), "BoE · Leather, Chest")
	A.eq(world:lootDetails(2), "Trade Goods, Cloth")
	A.eq(world:saved().lootInfo, { tooltip = false, level = false, price = false })
end)

-- A row is 46 tall, its name starts 12 below the top and the line is 8 tall (LootFrame.xml, Fonts.xml).
test("given_details_on_when_a_name_takes_two_lines_then_it_shrinks_and_the_line_fits_under_it", function()
	-- Given
	local world = setup(LABEL)
	world:openLoot({ vest(), cloth() })
	A.eq(world:lootDetailsOffset(1), 14, "one line: 12 of name and a gap of 2")
	local name = world.lootRows[1].Text
	A.eq(name:GetTextScale(), 1)
	-- When
	world:state(name).numLines = 2
	world:openLoot({ vest(), cloth() })
	-- Then
	A.truthy(name:GetTextScale() < 1, "smaller name")
	A.truthy(world:lootDetailsOffset(1) >= name:GetStringHeight() + 1, "below the name's second line")
	A.truthy(12 + world:lootDetailsOffset(1) + 8 <= 46, "inside the row")
	A.eq(world:lootDetailsOffset(2), 14, "the other row is unchanged")
	-- And when details are turned off, or the row is reused for a short name
	click(world, LABEL)
	A.eq(name:GetTextScale(), 1, "own size without details")
	click(world, LABEL)
	world:state(name).numLines = 1
	world:openLoot({ vest() })
	A.eq(name:GetTextScale(), 1, "own size on one line")
end)

test("given_details_on_when_items_bind_in_other_ways_then_each_says_how", function()
	local world = setup(LABEL)
	A.eq(details(world, vest({ bind = "OnAcquire" })), "BoP · Leather, Chest")
	A.eq(details(world, vest({ bind = "OnUse" })), "BoU · Leather, Chest")
	A.eq(details(world, vest({ bind = "None" })), "Leather, Chest")
end)

test("given_details_on_when_a_name_says_enough_then_the_type_isnt_repeated", function()
	local world = setup(LABEL, "Bind type")
	A.eq(details(world, vest({ subType = "Miscellaneous", subclass = "Generic", equipLoc = "INVTYPE_FINGER" })), "Finger",
		"ring")
	A.eq(details(world, vest({ subType = "Shields", subclass = "Shield", equipLoc = "INVTYPE_SHIELD" })), "Shields",
		"shield")
	A.eq(details(world, vest({ class = "Weapon", type = "Weapon", subType = "Daggers", equipLoc = "INVTYPE_WEAPON" })),
		"Daggers", "one-hand weapon")
	A.eq(details(world, vest({ class = "Weapon", type = "Weapon", subType = "Daggers",
		equipLoc = "INVTYPE_WEAPONMAINHAND" })), "Daggers, Main Hand", "main-hand weapon")
	A.eq(details(world, cloth({ type = "Quest", subType = "Quest", class = "Questitem" })), "Quest", "quest item")
end)

test("given_every_detail_on_when_loot_opens_then_level_shows_for_gear_and_price_for_the_whole_stack", function()
	-- Given
	local world = setup(LABEL, "Item level", "Vendor price")
	-- When
	world:openLoot({ vest({ actualLevel = 23 }), cloth(), cloth({ id = 3, price = 0 }) })
	-- Then
	A.eq(world:lootDetails(1), "BoE · Leather, Chest · [INV_Helmet_08] 23 · 12s34c")
	A.eq(world:lootDetails(2), "Trade Goods, Cloth · 99c")
	A.eq(world:lootDetails(3), "Trade Goods, Cloth", "worth nothing")
	A.eq(world:saved().lootInfo, { tooltip = false })
end)

test("given_every_detail_off_when_loot_opens_then_rows_show_no_text", function()
	-- Given
	local world = setup(LABEL, "Bind type", "Item type and slot")
	-- When / Then
	A.isNil(details(world, vest()))
	A.eq(world:saved().lootInfo, { tooltip = false, bind = false, type = false, level = false, price = false })
end)

test("given_the_loot_window_open_when_settings_change_then_its_rows_follow_at_once", function()
	-- Given
	local world = setup()
	world:openLoot({ vest() })
	-- When / Then
	click(world, LABEL)
	A.eq(world:lootDetails(1), "BoE · Leather, Chest")
	click(world, "Bind type")
	A.eq(world:lootDetails(1), "Leather, Chest")
	click(world, "Bind type")
	A.eq(world:saved().lootInfo, { tooltip = false, level = false, price = false }, "picked again")
	click(world, LABEL)
	A.isNil(world:lootDetails(1))
	A.eq(world:saved().lootInfo, { show = false, tooltip = false, level = false, price = false })
end)

test("given_an_item_the_client_hasnt_loaded_when_its_data_arrives_then_the_row_fills_in", function()
	-- Given
	local world = setup(LABEL)
	world:openLoot({ vest({ cached = false }), cloth() })
	A.isNil(world:lootDetails(1), "before")
	A.eq(world:lootDetails(2), "Trade Goods, Cloth")
	-- When
	world:receiveItem(1)
	-- Then
	A.eq(world:lootDetails(1), "BoE · Leather, Chest")
end)

test("given_an_item_still_loading_when_loot_closes_first_then_its_data_is_ignored", function()
	-- Given
	local world = setup(LABEL)
	world:openLoot({ vest({ cached = false }) })
	world:closeLoot()
	-- When: the row has no loot slot any more, so reading one would be an error
	world:fire("GET_ITEM_INFO_RECEIVED", 1, true)
	click(world, "Item level")
	-- Then
	A.isNil(world:lootDetails(1))
end)

test("given_a_row_with_details_when_it_is_reused_for_a_currency_then_the_details_go", function()
	-- Given
	local world = setup(LABEL)
	world:openLoot({ vest() })
	world:closeLoot()
	-- When
	world:openLoot({ { currency = true, name = "Honor" }, { money = true } })
	-- Then
	A.isNil(world:lootDetails(1))
end)

test("given_details_on_when_the_ui_reloads_then_they_still_show", function()
	-- Given
	local world = setup(LABEL, "Item level")
	local after = wow.new({ saved = { TinyTweaksDB = wow.deepcopy(world:saved()) } })
	-- When
	after:loadAddon()
	-- Then
	A.eq(details(after, vest()), "BoE · Leather, Chest · [INV_Helmet_08] 20")
end)

test("given_both_places_off_when_the_settings_open_then_the_details_keep_their_picks_but_are_disabled", function()
	-- Given
	local world = setup()
	-- When / Then
	for label, checked in pairs({ ["Bind type"] = true, ["Item type and slot"] = true, ["Item level"] = false,
		["Vendor price"] = false }) do
		local box = world:settingCheckbox("Items", label)
		A.eq(box:GetChecked(), checked, label)
		A.falsy(box:IsEnabled(), label .. " enabled")
	end
	local tip = world:hover(world:settingCheckbox("Items", "Vendor price"))
	A.eq(tip[1], "Vendor price")
	A.contains(tip[2], "whole stack")
	A.contains(tip[3], LABEL)
	A.contains(tip[3], "Show in tooltips")
end)

test("given_a_client_without_the_loot_rows_when_the_addon_loads_then_there_is_no_setting", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "LootFrameItemElementMixin", nil)
	-- When
	world:loadAddon()
	-- Then
	A.isNil(world:settingRow("Items", LABEL))
end)

-- Tooltips ----------------------------------------------------------------------------------------

local TOOLTIP_LABEL = "Show in tooltips"

test("given_tooltips_off_when_an_item_tooltip_shows_then_nothing_is_added", function()
	-- Given
	local world = setup(LABEL)
	-- When / Then
	A.eq(world:showItemTooltip(vest()), {})
	A.eq(#world.tooltipPostCalls, 0, "callbacks registered")
end)

test("given_tooltips_on_when_the_game_leaves_details_out_then_they_are_added", function()
	-- Given
	local world = setup(TOOLTIP_LABEL, "Item level", "Vendor price")
	-- When / Then
	A.eq(world:showItemTooltip(vest({ actualLevel = 23 }), { lines = { "ItemBinding" } }),
		{ "[INV_Helmet_08] 23", "Sell Price: 12s34c" }, "gear, whose kind and slot the game shows")
	A.eq(world:showItemTooltip(cloth({ price = 0 })), { "Trade Goods, Cloth" }, "worth nothing")
	A.eq(world:saved().lootInfo, { show = false }, "works without the loot window")
end)

test("given_tooltips_on_when_the_game_shows_a_detail_itself_then_it_isnt_repeated", function()
	local world = setup(TOOLTIP_LABEL, "Item level", "Vendor price")
	A.eq(world:showItemTooltip(vest(), { lines = { "ItemBinding", "ItemLevel" } }), { "Sell Price: 12s34c" })
	A.eq(world:showItemTooltip(vest(), { lines = { "ItemBinding", "SellPrice" } }), { "[INV_Helmet_08] 20" })
	A.eq(world:showItemTooltip(cloth({ type = "Quest", subType = "Quest", class = "Questitem", price = 0 }),
		{ lines = { "ItemBinding" } }), {}, "the game says Quest Item")
end)

test("given_tooltips_on_when_an_item_stacks_then_the_price_is_the_stacks_and_each", function()
	local world = setup(TOOLTIP_LABEL, "Item level", "Vendor price")
	A.eq(world:showItemTooltip(cloth({ stack = 20 }), { owned = true })[2], "Sell Price: 99c (33c each)", "a stack of 3")
	A.eq(world:showItemTooltip(cloth({ stack = 20, quantity = 1 }), { owned = true })[2], "Sell Price: 33c", "just one")
	A.eq(world:showItemTooltip(cloth({ stack = 20 }))[2], "Sell Price: 33c each", "a link, with no stack to count")
end)

test("given_tooltips_on_when_the_item_is_secret_or_still_loading_then_nothing_is_added", function()
	local world = setup(TOOLTIP_LABEL, "Item level", "Vendor price")
	A.eq(world:showItemTooltip(vest(), { secret = true }), {}, "secret")
	A.eq(world:showItemTooltip(vest({ cached = false })), {}, "loading")
end)

test("given_tooltips_turned_off_and_on_when_an_item_tooltip_shows_then_it_follows_and_adds_lines_once", function()
	-- Given
	local world = setup(TOOLTIP_LABEL, "Item level", "Vendor price")
	-- When / Then
	click(world, TOOLTIP_LABEL)
	A.eq(world:showItemTooltip(vest()), {}, "off")
	click(world, TOOLTIP_LABEL)
	A.eq(#world:showItemTooltip(vest(), { lines = { "ItemBinding" } }), 2, "on again")
end)

test("given_tooltips_saved_on_when_the_ui_reloads_then_details_are_still_added", function()
	-- Given
	local world = wow.new({ saved = { TinyTweaksDB = { lootInfo = { show = false } } } })
	-- When
	world:loadAddon()
	-- Then
	A.eq(#world:showItemTooltip(vest(), { lines = { "ItemBinding" } }), 2)
	A.contains(world:hover(world:settingCheckbox("Items", TOOLTIP_LABEL))[2], "already shows")
end)

test("given_a_client_without_tooltip_data_when_the_addon_loads_then_only_the_tooltip_setting_is_missing", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "TooltipDataProcessor", nil)
	-- When
	world:loadAddon()
	-- Then
	A.isNil(world:settingRow("Items", TOOLTIP_LABEL))
	A.truthy(world:settingRow("Items", LABEL))
end)

test("given_tooltips_on_when_details_are_picked_then_tooltips_show_only_those", function()
	-- Given
	local world = setup(TOOLTIP_LABEL)
	-- When / Then
	A.eq(world:showItemTooltip(vest(), { lines = { "ItemBinding" } }), {}, "nothing the game leaves out of gear")
	A.eq(world:showItemTooltip(cloth()), { "Trade Goods, Cloth" })
	click(world, "Item type and slot", "Vendor price")
	A.eq(world:showItemTooltip(cloth()), { "Sell Price: 33c" })
end)

test("given_only_tooltips_on_when_the_settings_open_then_the_details_can_be_picked", function()
	local world = setup(TOOLTIP_LABEL)
	A.truthy(world:settingCheckbox("Items", "Bind type"):IsEnabled())
end)

test("given_tooltips_on_when_the_game_doesnt_say_how_an_item_binds_then_it_is_added_in_the_games_words", function()
	-- Given
	local world = setup(TOOLTIP_LABEL)
	-- When / Then
	A.eq(world:showItemTooltip(vest()), { "Binds when equipped" })
	A.eq(world:showItemTooltip(vest({ bind = "OnAcquire" })), { "Binds when picked up" })
	A.eq(world:showItemTooltip(vest({ bind = "None" })), {}, "doesn't bind")
	click(world, "Bind type")
	A.eq(world:showItemTooltip(vest()), {}, "not picked")
end)
