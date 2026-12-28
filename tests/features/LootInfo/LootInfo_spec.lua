-- LootInfo: bind type, item type and slot, item level and vendor price on the loot window's rows,
-- from settings on the Items tab, and in item tooltips.

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.LootInfo.helpers")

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
	return H.lootDetails(world, 1)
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
	A.eq(H.lootDetails(world, 1), "BoE / Leather, Chest")
	A.eq(H.lootDetails(world, 2), "Trade Goods, Cloth")
	A.eq(world:saved().lootInfo, { icons = false, onePrice = false, tooltip = false, level = false, price = false })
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
		stack = 200, quantity = 50 })), "BoE / Thrown")
end)

test("given_details_on_when_items_bind_in_other_ways_then_each_says_how", function()
	local world = setup(LABEL)
	A.eq(details(world, vest({ id = 11, bind = "OnAcquire" })), "BoP / Leather, Chest")
	A.eq(details(world, vest({ id = 12, bind = "OnUse" })), "BoU / Leather, Chest")
	A.eq(details(world, vest({ id = 13, bind = "None" })), "Leather, Chest")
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
	A.eq(H.lootDetails(world, 1), "BoE / 23 / Leather, Chest / 12s34c")
	A.eq(H.lootDetails(world, 2), "Trade Goods, Cloth / 99c")
	A.eq(H.lootDetails(world, 3), "Trade Goods, Cloth", "worth nothing")
	A.eq(world:saved().lootInfo, { icons = false, onePrice = false, tooltip = false })
end)

test("given_every_detail_off_when_loot_opens_then_rows_show_no_text", function()
	-- Given
	local world = setup(LABEL, "Bind type", "Item type and slot")
	-- When / Then
	A.isNil(details(world, vest()))
	A.eq(world:saved().lootInfo, { icons = false, onePrice = false, tooltip = false, bind = false, type = false, level = false, price = false })
end)

test("given_the_loot_window_open_when_settings_change_then_its_rows_follow_at_once", function()
	-- Given
	local world = setup()
	world:openLoot({ vest() })
	-- When / Then
	click(world, LABEL)
	A.eq(H.lootDetails(world, 1), "BoE / Leather, Chest")
	click(world, "Bind type")
	A.eq(H.lootDetails(world, 1), "Leather, Chest")
	click(world, "Bind type")
	A.eq(world:saved().lootInfo, { icons = false, onePrice = false, tooltip = false, level = false, price = false }, "picked again")
	click(world, LABEL)
	A.isNil(H.lootDetails(world, 1))
	A.eq(world:saved().lootInfo, { show = false, icons = false, onePrice = false, tooltip = false, level = false, price = false })
end)

test("given_an_item_the_client_hasnt_loaded_when_its_data_arrives_then_the_row_fills_in", function()
	-- Given
	local world = setup(LABEL)
	world:openLoot({ vest({ cached = false }), cloth() })
	A.isNil(H.lootDetails(world, 1), "before")
	A.eq(H.lootDetails(world, 2), "Trade Goods, Cloth")
	-- When
	world:receiveItem(1)
	-- Then
	A.eq(H.lootDetails(world, 1), "BoE / Leather, Chest")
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
	A.isNil(H.lootDetails(world, 1))
end)

test("given_a_row_with_details_when_it_is_reused_for_a_currency_then_the_details_go", function()
	-- Given
	local world = setup(LABEL)
	world:openLoot({ vest() })
	world:closeLoot()
	-- When
	world:openLoot({ { currency = true, name = "Honor" }, { money = true } })
	-- Then
	A.isNil(H.lootDetails(world, 1))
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

-- Item icons ----------------------------------------------------------------------------------------

local ICONS_LABEL = "Show on item icons"

test("given_a_new_install_when_items_show_then_icons_say_how_they_bind_and_their_level", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button = world:addItemButton()
	-- When / Then
	world:setItem(button, vest({ actualLevel = 23 }))
	A.eq(H.iconDetails(world, button), "BoE / 23")
	world:setItem(button, vest({ id = 5 }), { bound = true })
	A.eq(H.iconDetails(world, button), "20", "bound: how it binds no longer matters")
	world:setItem(button, cloth())
	A.isNil(H.iconDetails(world, button), "neither binds nor has a level")
	world:setItem(button, vest({ id = 6, class = "Weapon", stack = 200 }))
	A.eq(H.iconDetails(world, button), "BoE", "its count is where the level would be")
	world:setItem(button, nil)
	A.isNil(H.iconDetails(world, button), "empty")
	A.isNil(world:saved().lootInfo)
end)

-- A text TinyTweaks shows, color codes included, picked by what it says without them.
local function rawText(world, owner, plain)
	for _, child in ipairs(world:state(owner).children) do
		local text = world:state(child).text
		if text and text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == plain then
			return text
		end
	end
end

test("given_gear_of_any_quality_when_it_shows_then_its_level_is_in_the_quality_color", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button = world:addItemButton()
	for i, quality in ipairs({ "Poor", "Common", "Uncommon", "Rare", "Epic" }) do
		local gear = vest({ id = 20 + i, quality = quality })
		local expected = world.G.ITEM_QUALITY_COLORS[world.Enum.ItemQuality[quality]].hex .. "20|r"
		-- When / Then
		world:setItem(button, gear)
		A.eq(rawText(world, button, "20"), expected, "icon, " .. quality)
		world:openLoot({ gear })
		A.eq(rawText(world, world.lootRows[1].Item, "20"), expected, "loot window, " .. quality)
		world:showItemTooltip(gear, { lines = { "ItemBinding" } })
		A.contains(table.concat(world:state(world.GameTooltip).lines, "\n"), "|t " .. expected, "tooltip, " .. quality)
	end
end)

test("given_icons_off_when_items_show_then_nothing_is_added_until_they_are_turned_on", function()
	-- Given
	local world = setup(ICONS_LABEL, "Item level", ICONS_LABEL)
	local button = world:addItemButton()
	world:setItem(button, vest())
	A.isNil(H.iconDetails(world, button))
	-- When / Then
	click(world, ICONS_LABEL)
	A.eq(H.iconDetails(world, button), "BoE / 20", "the item already on screen")
	click(world, "Bind type")
	A.eq(H.iconDetails(world, button), "20")
	click(world, ICONS_LABEL)
	A.isNil(H.iconDetails(world, button), "off again")
end)

test("given_an_item_worn_when_its_slot_updates_then_only_its_level_shows", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local slot, inspectSlot = world:addItemButton(), world:addItemButton()
	-- When / Then
	for _ = 1, 2 do
		world:updateWornSlot(slot, vest())
		A.eq(H.iconDetails(world, slot), "20", "Blizzard doesn't say that it is bound")
	end
	world:updateWornSlot(slot, nil)
	A.isNil(H.iconDetails(world, slot), "taken off")
	-- When / Then: inspecting, whose code loads later
	world:loadBlizzardAddon("Blizzard_InspectUI")
	world:updateWornSlot(inspectSlot, vest(), true)
	A.eq(H.iconDetails(world, inspectSlot), "20")
	world:updateWornSlot(inspectSlot, nil, true)
	A.isNil(H.iconDetails(world, inspectSlot), "the next player wears nothing there")
end)

test("given_a_merchant_when_it_shows_an_item_then_its_icon_has_the_details", function()
	local world = wow.new()
	world:loadAddon()
	local button = world:addItemButton()
	world:setMerchantItem(button, vest())
	A.eq(H.iconDetails(world, button), "BoE / 20")
end)

test("given_a_bound_buyback_item_when_the_merchant_window_refreshes_its_borders_then_it_still_counts_as_bound", function()
	local world = wow.new()
	world:loadAddon()
	local button = world:addItemButton()
	world:setMerchantItem(button, vest(), { bound = true })
	A.eq(H.iconDetails(world, button), "20")
	world:setMerchantItem(button, vest())
	A.eq(H.iconDetails(world, button), "20", "refreshed")
end)

test("given_limited_stock_when_a_merchant_shows_an_item_then_how_it_binds_is_below_the_stock", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button = world:addItemButton()
	local function bindOffset()
		for _, child in ipairs(world:state(button).children) do
			local s = world:state(child)
			if s.kind == "FontString" and s.points[1][1] == "TOPLEFT" then
				return s.points[1][5]
			end
		end
	end
	-- When / Then
	world:setMerchantItem(button, vest(), { stock = 1 })
	A.truthy(bindOffset() <= -14, "under the number")
	world:setMerchantItem(button, vest())
	A.eq(bindOffset(), -3, "unlimited")
end)

-- The inbox empties a row by hiding its border, without setting a quality.
test("given_a_button_emptied_by_hiding_its_border_when_texts_could_appear_then_they_dont", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local loadingButton, button = world:addItemButton(), world:addItemButton()
	local item = vest({ cached = false })
	-- When / Then: its item's data arrives late
	world:setItem(loadingButton, item)
	world:blizzard(function()
		loadingButton.IconBorder:Hide()
	end)
	item.cached = nil
	world:fire("GET_ITEM_INFO_RECEIVED", item.id, true)
	A.isNil(H.iconDetails(world, loadingButton), "data arrived")
	-- When / Then: icons are turned on later
	click(world, ICONS_LABEL)
	world:setItem(button, vest())
	world:blizzard(function()
		button.IconBorder:Hide()
	end)
	click(world, ICONS_LABEL)
	A.isNil(H.iconDetails(world, button), "turned on")
end)

test("given_an_error_while_reading_an_item_when_blizzard_fills_a_button_then_blizzard_carries_on", function()
	local world = wow.new()
	world:loadAddon()
	local reported = 0
	rawset(world.G, "geterrorhandler", function()
		return function()
			reported = reported + 1
		end
	end)
	world.G.C_Item.GetItemInfo = function()
		error("no")
	end
	world:setItem(world:addItemButton(), vest())
	A.eq(reported, 1)
end)

test("given_a_currency_reward_with_an_items_id_when_it_shows_then_its_icon_has_no_details", function()
	local world = wow.new()
	world:loadAddon()
	local button = world:addItemButton()
	world:setItem(button, vest(), { byID = true })
	A.eq(H.iconDetails(world, button), "BoE / 20", "an item by its ID")
	world:bset(button, "objectType", "currency")
	world:setItem(button, vest(), { byID = true })
	A.isNil(H.iconDetails(world, button))
end)

test("given_an_icon_whose_item_is_loading_when_its_data_arrives_then_the_details_show", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button, reused = world:addItemButton(), world:addItemButton()
	local item = vest({ cached = false })
	world:setItem(button, item)
	world:setItem(reused, item)
	A.isNil(H.iconDetails(world, button), "before")
	world:setItem(reused, nil)
	-- When
	item.cached = nil
	world:fire("GET_ITEM_INFO_RECEIVED", item.id, true)
	-- Then
	A.eq(H.iconDetails(world, button), "BoE / 20")
	A.isNil(H.iconDetails(world, reused), "emptied meanwhile")
end)

test("given_an_item_the_client_cant_load_when_it_says_so_then_it_isnt_asked_again", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:setItem(world:addItemButton(), vest({ cached = false }))
	local before = world.itemInfoQueries
	-- When
	world:fire("GET_ITEM_INFO_RECEIVED", 1, false)
	-- Then
	A.eq(world.itemInfoQueries, before)
end)

test("given_only_one_of_loot_and_icons_on_when_loot_opens_then_its_icons_have_the_details_once", function()
	-- Given
	local world = setup(ICONS_LABEL, "Item level")
	-- When / Then
	A.eq(details(world, vest()), "BoE / 20", "no line under the name")
	A.eq(world.lootRows[1].QualityText:GetAlpha(), 1, "the rarity stays")
	click(world, LABEL, ICONS_LABEL)
	A.eq(details(world, vest()), "BoE / 20 / Leather, Chest")
	click(world, ICONS_LABEL)
	A.eq(details(world, vest()), "BoE / 20 / Leather, Chest", "both")
	click(world, LABEL)
	A.eq(H.lootDetails(world, 1), "BoE / 20", "loot off with the window open")
end)

test("given_only_icons_on_when_the_settings_open_then_only_what_icons_show_can_be_picked", function()
	local world = setup(ICONS_LABEL)
	A.truthy(world:settingCheckbox("Items", "Bind type"):IsEnabled())
	A.truthy(world:settingCheckbox("Items", "Item level"):IsEnabled())
	A.falsy(world:settingCheckbox("Items", "Vendor price"):IsEnabled())
	local tip = world:hover(world:settingCheckbox("Items", "Item type and slot"))
	A.contains(tip[3], LABEL)
	A.falsy(tip[3]:find(ICONS_LABEL, 1, true), "icons don't show it")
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
	A.eq(H.rowDetails(world, rows[1]), "BoE / 20 / Leather, Chest / 12s34c")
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
	A.eq(H.rowDetails(world, previewRows(world)[1]), "BoE / Leather, Chest / 12s34c")
	world:click(world:settingCheckbox("Items", LABEL))
	A.eq(#previewRows(world), 0, "off")
	world:click(world:settingCheckbox("Items", LABEL))
	A.eq(H.rowDetails(world, previewRows(world)[1]), "BoE / Leather, Chest / 12s34c", "on again")
end)

-- LootFrame.xml, ItemButtonTemplate.xml: what Blizzard's rows show for each quality, and under the mouse.
test("given_the_preview_showing_when_compared_with_blizzards_rows_then_borders_and_hover_are_the_same", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:settingRow("Items", LABEL)
	local rows = previewRows(world)
	-- Then
	for index, quality in pairs({ [1] = "Uncommon", [3] = "Epic", [5] = "Common", [6] = "Poor" }) do
		local real = world:addItemButton()
		world:setItemQuality(real, quality)
		local border = rows[index].Item.IconBorder
		A.eq(border:IsShown(), real.IconBorder:IsShown(), quality)
		if border:IsShown() then
			A.eq({ border:GetVertexColor() }, { real.IconBorder:GetVertexColor() }, quality)
		end
	end
	-- When / Then
	local function edges()
		local shown = 0
		for _, child in ipairs(world:state(rows[1]).children) do
			if world:state(child).atlas == "looting_itemcard_stroke_clickstate" and child:IsShown() then
				shown = shown + 1
			end
		end
		return shown
	end
	local seen = { edges() }
	for _, script in ipairs({ "OnEnter", "OnMouseDown", "OnMouseUp", "OnLeave" }) do
		world:runScript(rows[1].Item, script)
		seen[#seen + 1] = edges()
	end
	A.eq(seen, { 0, 1, 2, 1, 0 }, "hovered, pressed, released, left")
end)

test("given_a_client_without_item_quality_functions_when_the_items_tab_is_open_then_the_preview_still_has_details", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "SetItemButtonQuality", nil)
	world:loadAddon()
	-- When
	world:openTinyTweaks("Items")
	-- Then
	A.isNil(world:settingRow("Items", "Show on item icons"))
	A.eq(H.rowDetails(world, previewRows(world)[1]), "BoE / 20 / Leather, Chest / 12s34c")
end)

test("given_the_preview_showing_when_its_x_is_clicked_then_it_goes_until_the_tab_is_opened_again", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:settingRow("Items", LABEL)
	local window = previewRows(world)[1]:GetParent()
	-- When
	for _, child in ipairs(world:state(window).children) do
		if world:state(child).kind == "Button" then
			world:click(child)
		end
	end
	-- Then
	A.eq(#previewRows(world), 0)
	world:settingRow("General", "Show minimap button")
	world:settingRow("Items", LABEL)
	A.eq(#previewRows(world), 6)
end)

test("given_the_preview_showing_when_the_quality_glow_is_turned_on_and_off_then_its_items_follow", function()
	for name, saved in pairs({ on = {}, off = { TinyTweaksDB = { itemGlow = { show = false } } } }) do
		-- Given
		local world = wow.new({ saved = saved })
		world:loadAddon()
		world:settingRow("Items", LABEL)
		local button = previewRows(world)[1].Item
		local function glows()
			for _, child in ipairs(world:state(button).children) do
				if world:state(child).blendMode == "ADD" then
					return child:IsShown()
				end
			end
			return false
		end
		A.eq(glows(), name == "on", "to begin with, " .. name)
		-- When / Then
		for _ = 1, 2 do
			local before = glows()
			world:click(world:settingCheckbox("Items", "Show quality glow"))
			A.eq(glows(), not before, "switched, from " .. name)
		end
	end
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
	local tip = world:hover(previewRows(world)[1].Item)
	-- Then
	A.eq(tip[1], "Dark Leather Tunic")
	A.eq(tip[#tip], "Sell Price: 12s34c")
	A.falsy(world.GameTooltip:IsShown(), "gone when the mouse leaves")
	-- And only Blizzard's lines when tooltip details are off
	world:click(world:settingCheckbox("Items", "Show in tooltips"))
	A.eq(world:hover(previewRows(world)[1].Item), { "Dark Leather Tunic" })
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
	A.eq(H.rowDetails(world, previewRows(world)[5]), "Trade Goods, Cloth / 99c")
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
	A.eq(world:saved().lootInfo, { show = false, icons = false, onePrice = false }, "works without the loot window")
end)

test("given_tooltips_on_when_the_game_shows_a_detail_itself_then_it_isnt_repeated", function()
	local world = setup(TOOLTIP_LABEL, "Item level", "Vendor price")
	A.eq(world:showItemTooltip(vest(), { lines = { "ItemBinding", "ItemLevel" } }), { "Sell Price: 12s34c" })
	A.eq(world:showItemTooltip(vest(), { lines = { "ItemBinding", "SellPrice" } }), { "[INV_Helmet_08] 20" })
	A.eq(world:showItemTooltip(cloth({ type = "Quest", subType = "Quest", class = "Questitem", price = 0 }),
		{ lines = { "ItemBinding" } }), {}, "the game says Quest Item")
end)

test("given_another_addon_that_shows_the_vendor_price_when_a_tooltip_shows_then_ours_isnt_added", function()
	-- Given
	local world = setup(TOOLTIP_LABEL, "Vendor price")
	local function added(item, left, right)
		return world:showItemTooltip(item, { owned = true, lines = { "ItemBinding" }, otherAddon = function(tooltip)
			tooltip:AddDoubleLine(left, right)
		end })
	end
	local gold, silver, copper = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t",
		"|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t", "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t"
	local ours = { "Sell Price: 12s34c" }
	local wool = cloth({ stack = 20 })
	-- When / Then: the same price, as Auctionator writes it and in other ways
	A.eq(added(vest(), "Vendor", "|cffffffff12 " .. silver .. " 34 " .. copper .. "|r"), {}, "icons, on the right")
	A.eq(added(vest({ id = 21, price = 12003405 }), "Vendor",
		"1,200 " .. gold .. " 34 " .. silver .. " 05 " .. copper), {}, "thousands")
	A.eq(added(vest(), "Vendor: 12|A:coin-silver:14:14:2:0|a 34|A:coin-copper:14:14:2:0|a"), {}, "atlas icons, on the left")
	A.eq(added(vest(), "Sells for 12s 34c"), {}, "letters")
	A.eq(#added(wool, "Vendor", "99 " .. copper), 1, "a stack: only the type is added")
	A.eq(#added(wool, "Vendor", "33 " .. copper), 1, "one of a stack")
	-- When / Then: something else
	A.eq(added(vest(), "Auction", "12 " .. silver .. " 34 " .. copper), ours, "an auction price of the same amount")
	A.eq(added(vest(), "Auction", "15 " .. silver .. " 00 " .. copper), ours, "another amount")
	A.eq(added(vest(), "Auction", "24 " .. silver .. " 68 " .. copper), ours, "twice the price of what doesn't stack")
	A.eq(added(vest(), "Cooldown: 1234 sec"), ours, "not money")
	A.eq(added(vest({ id = 22, price = 500 }), "Lasts 5 sec, 5 charges"), { "Sell Price: 5s" }, "not silver")
end)

local ONE_LABEL = "One price in tooltips"

-- The lines a player sees in a tooltip where the game shows a price (unless nil) and other addons add
-- these, each { left, right? }. An emptied line takes no room.
local function pricedTooltip(world, item, gamePrice, ...)
	local others = { ... }
	world:showItemTooltip(item, { gamePrice = gamePrice, otherAddon = function(tooltip)
		for _, line in ipairs(others) do
			tooltip:AddDoubleLine(line[1], line[2])
		end
	end })
	local seen = {}
	local s = world:state(world.GameTooltip)
	for i, left in ipairs(s.lines) do
		local text = left .. (s.rightTexts[i] and " " .. s.rightTexts[i] or "")
		if text:find("%S") then
			seen[#seen + 1] = text
		end
	end
	return seen
end

test("given_other_addons_that_add_a_vendor_price_when_the_game_has_one_then_only_the_first_addons_is_left", function()
	-- Given
	local world = setup(ONE_LABEL)
	local wool = cloth({ stack = 20 })
	-- When / Then
	A.eq(pricedTooltip(world, vest(), 1234, { "Vendor x1", "12s34c" }, { "Auction", "50s" }, { "Merchant: 12s34c" }),
		{ "Leather Vest", "Vendor x1 12s34c", "Auction 50s" }, "however many there are")
	A.eq(pricedTooltip(world, vest(), 1234, { "Vendor", "12|TInterface\\MoneyFrame\\UI-SilverIcon:12|t 34"
		.. "|TInterface\\MoneyFrame\\UI-CopperIcon:12|t" }), { "Leather Vest", "Vendor 12|TInterface\\MoneyFrame\\UI-SilverIcon:12|t 34"
		.. "|TInterface\\MoneyFrame\\UI-CopperIcon:12|t" }, "coin icons")
	A.eq(pricedTooltip(world, wool, 99, { "Vendor", "33c" }), { "Wool Cloth", "Vendor 33c" }, "one of a stack")
	A.eq(pricedTooltip(world, vest(), 1234, { "12s34c" }), { "Leather Vest", "12s34c" }, "without words")
	A.eq(pricedTooltip(world, vest(), 1234, { "Sell Price:", "12s 34c" }), { "Leather Vest", "Sell Price: 12s 34c" },
		"in the game's words")
end)

test("given_one_price_on_when_no_addon_adds_a_vendor_price_then_the_games_stays", function()
	-- Given
	local world = setup(ONE_LABEL)
	-- When / Then
	A.eq(pricedTooltip(world, vest(), 1234), { "Leather Vest", "Sell Price: 12s34c" }, "no other line")
	A.eq(pricedTooltip(world, vest(), 1234, { "Auction", "12s34c" }),
		{ "Leather Vest", "Sell Price: 12s34c", "Auction 12s34c" }, "an auction price of the same amount")
	A.eq(pricedTooltip(world, vest(), 1234, { "Vendor", "5s" }), { "Leather Vest", "Sell Price: 12s34c", "Vendor 5s" },
		"another amount")
end)

test("given_two_addons_that_add_a_vendor_price_when_the_game_has_none_then_the_first_is_left", function()
	local world = setup(ONE_LABEL)
	A.eq(pricedTooltip(world, vest(), nil, { "Vendor", "12s34c" }, { "Merchant", "12s34c" }),
		{ "Leather Vest", "Vendor 12s34c" })
end)

test("given_one_price_off_when_another_addon_adds_a_vendor_price_then_both_stay", function()
	local world = setup(TOOLTIP_LABEL)
	A.eq(pricedTooltip(world, vest(), 1234, { "Vendor", "12s34c" }),
		{ "Leather Vest", "Sell Price: 12s34c", "Vendor 12s34c", "Binds when equipped" })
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
