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
	A.eq(details(world, vest()), "BoE / 20 / Leather, Chest / 12s34c")
	A.eq(world:showItemTooltip(vest(), { lines = { "ItemBinding" } }), { "[INV_Helmet_08] 20", "Sell Price: 12s34c" })
	A.isNil(world:saved().lootInfo)
end)

test("given_details_on_when_loot_opens_then_rows_show_bind_type_and_item_type_and_slot", function()
	-- Given
	local world = setup(LABEL)
	-- When
	world:openLoot({ vest(), cloth() })
	-- Then
	A.eq(world:lootDetails(1), "BoE / Leather, Chest")
	A.eq(world:lootDetails(2), "Trade Goods, Cloth")
	A.eq(world:saved().lootInfo, { tooltip = false, level = false, price = false })
end)

-- Where the row's name is, and how visible its rarity and the strip behind it are.
local function rowLook(row)
	local point, relativeTo, relativePoint, x, y = row.Text:GetPoint()
	return { point, relativeTo, relativePoint, x, y, row.QualityText:GetAlpha(), row.QualityStripe:GetAlpha() }
end

-- From the top of the row: where the name starts and ends, and where the line under it does.
local function rowLines(world, row)
	local price
	for _, child in ipairs(world:state(row).children) do
		if not world:state(child).blizzard and child:GetPoint() == "TOPRIGHT" then
			price = child
		end
	end
	local nameTop = -select(5, row.Text:GetPoint())
	local lineTop = -select(5, price:GetPoint())
	return nameTop, nameTop + row.Text:GetStringHeight(), lineTop, lineTop + 10
end

test("given_details_on_when_loot_opens_then_name_and_line_are_centered_whether_the_name_takes_one_line_or_two", function()
	local world = setup(LABEL)
	world:openLoot({ vest(), cloth() })
	world:state(world.lootRows[2].Text).numLines = 2
	world:openLoot({ vest(), cloth() })
	for index = 1, 2 do
		local nameTop, nameBottom, lineTop, lineBottom = rowLines(world, world.lootRows[index])
		A.truthy(nameTop >= 3 and lineBottom <= 43, "room above and below, row " .. index)
		A.truthy(lineTop - nameBottom >= 3, "a gap under the name, row " .. index)
		A.truthy(math.abs(nameTop - (46 - lineBottom)) <= 1, "centered, row " .. index)
		A.eq(world.lootRows[index].Text:GetTextScale(), 1, "full size, row " .. index)
	end
end)

test("given_details_on_when_loot_opens_then_the_rarity_word_makes_room", function()
	local world = setup(LABEL)
	world:openLoot({ vest() })
	local row = world.lootRows[1]
	A.eq({ row.QualityText:GetAlpha(), row.QualityStripe:GetAlpha() }, { 0, 0 })
end)

test("given_details_showing_when_they_go_then_the_row_is_as_blizzard_drew_it", function()
	-- Given
	local world = setup()
	world:openLoot({ vest() })
	local row = world.lootRows[1]
	local before = rowLook(row)
	click(world, LABEL)
	A.eq(row.QualityText:GetAlpha(), 0)
	-- When / Then: turned off
	click(world, LABEL)
	A.eq(rowLook(row), before, "turned off")
	-- When / Then: the row is reused for a currency
	click(world, LABEL)
	world:openLoot({ { currency = true, name = "Honor" } })
	A.eq(rowLook(row), before, "currency")
end)

test("given_item_level_on_when_a_weapon_stacks_then_its_count_has_the_corner_to_itself", function()
	local world = setup(LABEL, "Item level")
	A.eq(details(world, vest({ class = "Weapon", type = "Weapon", subType = "Thrown", equipLoc = "INVTYPE_THROWN",
		quantity = 50 })), "BoE / Thrown")
end)

test("given_details_on_when_items_bind_in_other_ways_then_each_says_how", function()
	local world = setup(LABEL)
	A.eq(details(world, vest({ bind = "OnAcquire" })), "BoP / Leather, Chest")
	A.eq(details(world, vest({ bind = "OnUse" })), "BoU / Leather, Chest")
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
	A.eq(world:lootDetails(1), "BoE / 23 / Leather, Chest / 12s34c")
	A.eq(world:lootDetails(2), "Trade Goods, Cloth / 99c")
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
	A.eq(world:lootDetails(1), "BoE / Leather, Chest")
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
	A.eq(world:lootDetails(1), "BoE / Leather, Chest")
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
	A.eq(details(after, vest()), "BoE / 20 / Leather, Chest")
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

-- Preview -----------------------------------------------------------------------------------------

-- The preview's rows, top to bottom, as the player sees them; empty while it isn't on screen.
local function previewRows(world)
	local rows = {}
	for _, frame in ipairs(world.created) do
		if not world:state(frame).blizzard and frame.QualityText and frame:IsVisible() then
			rows[#rows + 1] = frame
		end
	end
	return rows
end

test("given_details_on_when_the_items_tab_is_open_then_a_preview_shows_until_it_isnt", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	A.eq(#previewRows(world), 0, "before the window opens")
	-- When / Then
	world:settingRow("Items", LABEL)
	local rows = previewRows(world)
	A.eq(#rows, 6, "sample items")
	A.eq(world:rowDetails(rows[1]), "BoE / 20 / Leather, Chest / 12s34c")
	world:settingRow("General", "Show minimap button")
	A.eq(#previewRows(world), 0, "another tab")
	world:settingRow("Items", LABEL)
	A.eq(#previewRows(world), #rows, "back on the tab, with the same rows")
	world:closeTinyTweaks()
	A.eq(#previewRows(world), 0, "window closed")
end)

test("given_the_preview_showing_when_settings_change_then_it_follows_at_once", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	-- When / Then
	world:click(world:settingCheckbox("Items", "Item level"))
	A.eq(world:rowDetails(previewRows(world)[1]), "BoE / Leather, Chest / 12s34c")
	world:click(world:settingCheckbox("Items", LABEL))
	A.eq(#previewRows(world), 0, "off")
	world:click(world:settingCheckbox("Items", LABEL))
	A.eq(world:rowDetails(previewRows(world)[1]), "BoE / Leather, Chest / 12s34c", "on again")
end)

test("given_details_off_when_the_items_tab_is_open_then_there_is_no_preview_until_they_are_turned_on", function()
	-- Given
	local world = setup()
	world:settingRow("Items", LABEL)
	A.eq(#previewRows(world), 0)
	-- When
	world:click(world:settingCheckbox("Items", LABEL))
	-- Then
	A.truthy(#previewRows(world) > 0)
end)

test("given_the_preview_showing_when_an_item_is_hovered_then_its_tooltip_shows_with_the_details", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:settingRow("Items", LABEL)
	-- When
	local tip = world:hover(previewRows(world)[1])
	-- Then
	A.eq(tip[1], "Dark Leather Tunic")
	A.eq(tip[#tip], "Sell Price: 12s34c")
	A.falsy(world.GameTooltip:IsShown(), "gone when the mouse leaves")
	-- And only Blizzard's lines when tooltip details are off
	world:click(world:settingCheckbox("Items", "Show in tooltips"))
	A.eq(world:hover(previewRows(world)[1]), { "Dark Leather Tunic" })
end)

test("given_a_sample_the_client_hasnt_loaded_when_its_data_arrives_then_its_row_appears", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local wool = world.tooltipItems["item:2592"]
	wool.cached = false
	world:settingRow("Items", LABEL)
	A.eq(#previewRows(world), 5, "without the one still loading")
	-- When
	wool.cached = nil
	world:fire("GET_ITEM_INFO_RECEIVED", 2592, true)
	-- Then
	A.eq(#previewRows(world), 6)
	A.eq(world:rowDetails(previewRows(world)[5]), "Trade Goods, Cloth / 99c")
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
