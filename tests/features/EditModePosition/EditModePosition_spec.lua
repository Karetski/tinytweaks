-- Edit Mode position offsets: an X/Y offset from where Edit Mode pinned a frame.

local wow = require("emulator.wow")
local A = require("support.assert")

local GRID_LINE = { point = "LEFT", relativeTo = "UIParent", relativePoint = "LEFT", offsetX = 400, offsetY = -120 }

local function setup(spec, opts)
	local world = wow.new(opts)
	world:loadAddon()
	local frame = world:addSystemFrame(spec or wow.frames.target())
	return world, frame
end

local function panel(world)
	return world:findPanel("Position")
end

local function pinText(world)
	local p = panel(world)
	return world:findAnchoredTo(p, world:findText(p, "Pinned to"), "FontString"):GetText()
end

-- Returns the slider and the value box of the "X Offset" / "Y Offset" row.
local function row(world, label)
	local p = panel(world)
	local slider = world:findAnchoredTo(p, world:findText(p, label), "Frame")
	return slider, world:findAnchoredTo(p, slider, "EditBox")
end

local function offset(frame)
	local _, _, _, x, y = frame:GetPoint(1)
	return x, y
end

local function record(world, frame)
	local layout = world:saved().layouts["1:Main"]
	return layout and layout.positions and layout.positions[frame.system .. ":" .. tostring(frame.systemIndex or 0)]
end

test("given_edit_mode_when_a_frame_is_selected_then_the_position_panel_shows_and_hides_with_the_dialog", function()
	-- Given
	local world, frame = setup()
	A.falsy(panel(world):IsShown(), "hidden before selection")
	-- When
	world:selectSystem(frame)
	-- Then
	A.truthy(panel(world):IsShown(), "shown with the dialog")
	world:closeDialog()
	A.falsy(panel(world):IsShown(), "hidden with the dialog")
end)

test("given_the_position_panel_when_created_then_it_is_not_a_child_of_the_settings_dialog", function()
	-- Given / When
	local world = setup()
	-- Then
	A.truthy(panel(world):GetParent() == world.UIParent)
end)

test("given_a_drag_with_snaps_when_the_frame_is_dropped_then_pinned_to_describes_the_snaps", function()
	local cases = {
		{ "screen center", { { frame = "UIParent", point = "CENTER", relativePoint = "CENTER", offset = 0 } }, "Screen center" },
		{ "screen edge", { { frame = "UIParent", point = "TOP", relativePoint = "TOP", offset = 0 } }, "Screen top edge" },
		{ "center line", { { frame = "UIParent", point = "LEFT", relativePoint = "CENTER", offset = 0 } }, "Screen center line" },
		{ "one grid line", { { frame = "UIParent", point = "LEFT", relativePoint = "LEFT", offset = 400 } }, "Grid line" },
		{ "two grid lines", {
			{ frame = "UIParent", point = "LEFT", relativePoint = "LEFT", offset = 400 },
			{ frame = "UIParent", point = "TOP", relativePoint = "TOP", offset = -120 },
		}, "Grid lines" },
		{ "below another frame", { { frame = "PlayerFrame", point = "TOP", relativePoint = "BOTTOM" } }, "Below Player Frame" },
		{ "right of another frame", { { frame = "PlayerFrame", point = "LEFT", relativePoint = "RIGHT" } }, "Right of Player Frame" },
		{ "center and grid", {
			{ frame = "UIParent", point = "CENTER", relativePoint = "CENTER", offset = 0 },
			{ frame = "UIParent", point = "TOP", relativePoint = "TOP", offset = -120 },
		}, "Screen center and Grid line" },
		{ "nothing", {}, "Nothing (placed freely)" },
	}
	for _, case in ipairs(cases) do
		-- Given
		local world, frame = setup()
		world:addSystemFrame(wow.frames.player())
		local snaps = {}
		for i, snap in ipairs(case[2]) do
			snaps[i] = { frame = world.G[snap.frame], point = snap.point, relativePoint = snap.relativePoint, offset = snap.offset }
		end
		-- When
		world:dragSystem(frame, GRID_LINE, snaps)
		world:selectSystem(frame)
		-- Then
		A.eq(pinText(world), case[3], case[1])
	end
end)

test("given_a_pin_made_before_tinytweaks_saw_it_when_selected_then_pinned_to_is_guessed_from_the_anchor", function()
	local cases = {
		{ wow.CENTER, "Screen center" },
		{ GRID_LINE, "Saved position" },
		{ { point = "TOP", relativeTo = "PlayerFrame", relativePoint = "BOTTOM", offsetX = 0, offsetY = 0 }, "Below Player Frame" },
	}
	for _, case in ipairs(cases) do
		-- Given
		local world = setup(wow.frames.player())
		local frame = world:addSystemFrame(wow.frames.target({ anchorInfo = case[1] }))
		-- When
		world:selectSystem(frame)
		-- Then
		A.eq(pinText(world), case[2])
	end
end)

-- A frame that one of Blizzard's containers lines up while it is in its default position.
local function managed()
	return wow.frames.durability({ isInDefaultPosition = true, defaultPoint = wow.CENTER })
end

test("given_frames_that_cannot_take_an_offset_when_selected_then_the_reason_shows_and_the_rows_are_disabled", function()
	local cases = {
		{ managed(), "Default position", "Drag the frame once to use offsets." },
		{ wow.frames.target({ anchorInfo2 = { point = "BOTTOMRIGHT", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 10, offsetY = 10 } }), "Two anchor points",
			"This frame is stretched between two points; it has no single pin." },
		{ wow.frames.target({ locked = true }), "Locked", "This frame can't be moved." },
	}
	for _, case in ipairs(cases) do
		-- Given
		local world, frame = setup(case[1])
		-- When
		world:selectSystem(frame)
		-- Then
		A.eq(pinText(world), case[2])
		local slider, box = row(world, "X Offset")
		A.falsy(box:IsEnabled(), case[2] .. ": box disabled")
		A.falsy(slider:IsEnabled(), case[2] .. ": slider disabled")
		A.eq(box:GetText(), "")
		local note = world:findText(world:findPanel("Position"), case[3])
		A.truthy(note and note:IsVisible(), case[2] .. ": says why below the rows")
	end
end)

test("given_a_frame_in_its_default_position_when_it_is_dragged_then_the_note_goes_and_the_panel_shrinks", function()
	-- Given
	local world, frame = setup(managed())
	world:selectSystem(frame)
	local position = world:findPanel("Position")
	local note, height = world:findText(position, "Drag the frame once to use offsets."), position:GetHeight()
	-- When
	world:dragSystem(frame, { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 40, offsetY = 0 })
	world:selectSystem(frame)
	-- Then
	A.falsy(note:IsVisible())
	A.truthy(position:GetHeight() < height, "smaller without the note")
	local _, box = row(world, "X Offset")
	A.truthy(box:IsEnabled())
end)

test("given_a_pinned_frame_when_typing_offsets_then_it_moves_from_the_pin_and_the_offset_is_saved", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	local _, xBox = row(world, "X Offset")
	local _, yBox = row(world, "Y Offset")
	-- When
	world:typeInto(xBox, "15")
	world:typeInto(yBox, "-220")
	-- Then
	A.eq({ offset(frame) }, { 15, -220 })
	A.eq(frame:GetNumPoints(), 1)
	A.eq(record(world, frame).x, 15)
	A.eq(record(world, frame).y, -220)
	A.eq(yBox:GetText(), "-220")
end)

test("given_a_scaled_frame_when_typing_an_offset_then_the_point_offset_is_in_the_frames_scale", function()
	-- Given
	local spec = wow.frames.target()
	spec.settings[1].value = 200 -- FrameSize 200% -> scale 2
	local world, frame = setup(spec)
	world:selectSystem(frame)
	local _, xBox = row(world, "X Offset")
	-- When
	world:typeInto(xBox, "100")
	-- Then
	A.eq(frame:GetScale(), 2)
	A.eq({ offset(frame) }, { 50, 0 })
end)

test("given_an_offset_box_when_typing_decimals_or_text_then_values_round_to_one_decimal_and_text_is_ignored", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	local _, xBox = row(world, "X Offset")
	-- When
	world:typeInto(xBox, "12,34")
	-- Then
	A.eq(xBox:GetText(), "12.3")
	A.near((offset(frame)), 12.3)
	for _, text in ipairs({ "abc", "inf", "nan" }) do
		world:typeInto(xBox, text)
		A.eq(xBox:GetText(), "12.3", text)
		A.near((offset(frame)), 12.3, nil, text)
	end
end)

test("given_the_offset_slider_when_dragged_then_the_frame_moves_and_the_box_follows", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	local slider, box = row(world, "X Offset")
	-- When
	world:dragSlider(slider, 50)
	-- Then
	A.eq((offset(frame)), 50)
	A.eq(box:GetText(), "50")
	A.eq(slider:GetValue(), 50)
end)

test("given_a_typed_offset_beyond_the_slider_range_when_shown_then_the_range_widens_symmetrically", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	local slider, yBox = row(world, "Y Offset")
	-- When
	world:typeInto(yBox, "-350")
	-- Then
	A.eq(world:state(slider).slider.min, -350)
	A.eq(world:state(slider).slider.max, 350)
	A.eq(slider:GetValue(), -350)
	A.eq({ offset(frame) }, { 0, -350 })
end)

test("given_an_offset_when_the_frame_is_dragged_to_a_new_pin_then_the_offset_resets_to_zero", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	local _, yBox = row(world, "Y Offset")
	world:typeInto(yBox, "-220")
	-- When
	world:dragSystem(frame, GRID_LINE, {})
	-- Then
	A.eq({ offset(frame) }, { 400, -120 })
	A.eq(record(world, frame).y, 0)
	A.eq(yBox:GetText(), "0")
end)

test("given_an_offset_when_blizzard_reapplies_the_same_pin_then_the_offset_is_kept", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	world:typeInto(select(2, row(world, "Y Offset")), "-220")
	-- When
	world:applyLayoutData({})
	-- Then
	A.eq({ offset(frame) }, { 0, -220 })
end)

test("given_an_offset_when_blizzard_changes_the_pin_without_a_drag_then_the_offset_no_longer_applies", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	world:typeInto(select(2, row(world, "Y Offset")), "-220")
	-- When
	world:applyLayoutData({ [frame] = { anchorInfo = GRID_LINE } })
	-- Then
	A.eq({ offset(frame) }, { 400, -120 })
	world:selectSystem(frame)
	A.eq(select(2, row(world, "Y Offset")):GetText(), "0")
end)

test("given_an_offset_in_one_layout_when_switching_layouts_then_it_applies_only_to_its_layout", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	world:typeInto(select(2, row(world, "Y Offset")), "-220")
	-- When
	world:switchLayout("Other")
	-- Then
	A.eq({ offset(frame) }, { 0, 0 })
	world:switchLayout("Main")
	A.eq({ offset(frame) }, { 0, -220 })
end)

test("given_a_saved_offset_when_the_ui_loads_then_the_frame_is_placed_with_it", function()
	-- Given
	local first, frame = setup()
	first:selectSystem(frame)
	first:typeInto(select(2, row(first, "Y Offset")), "-220")
	local world = wow.new({ saved = { TinyTweaksDB = wow.deepcopy(first:saved()) } })
	world:loadBlizzardAddon("Blizzard_EditMode")
	local reloaded = world:addSystemFrame(wow.frames.target())
	-- When
	world:loadAddon()
	-- Then
	A.eq({ offset(reloaded) }, { 0, -220 })
end)

test("given_combat_when_typing_an_offset_for_a_protected_frame_then_it_is_refused", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	world:setCombat(true)
	-- When
	world:typeInto(select(2, row(world, "Y Offset")), "-220")
	-- Then
	A.eq(world.uiErrors, { "You can't do that while in combat" })
	A.eq({ offset(frame) }, { 0, 0 })
	A.isNil(record(world, frame))
end)

test("given_an_offset_when_blizzard_re_anchors_a_protected_frame_in_combat_then_the_offset_returns_after_combat", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	world:typeInto(select(2, row(world, "Y Offset")), "-220")
	world:setCombat(true)
	-- When
	world:applyLayoutData({})
	A.eq({ offset(frame) }, { 0, 0 }, "Blizzard's pin during combat")
	world:setCombat(false)
	-- Then
	A.eq({ offset(frame) }, { 0, -220 })
end)

-- Blizzard works out where a locked cast bar hangs each time, so its saved anchor can be out of date.
test("given_a_locked_cast_bar_without_an_offset_when_blizzard_re_anchors_it_then_it_stays_where_blizzard_put_it", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:addSystemFrame(wow.frames.player())
	local castBar = world:addSystemFrame(wow.frames.castBar(false))
	world:selectSystem(castBar)
	world:setDialogCheckbox("LockToPlayerFrame", true)
	-- When: the managed container below the player frame shows (totems, a pet)
	world.playerContainerHeight = 30
	world:applyLayoutData({})
	-- Then
	local _, _, _, _, y = castBar:GetPoint(1)
	A.near(y, 12 - 30)
end)

test("given_an_offset_when_the_frame_is_nudged_with_the_arrow_keys_then_it_is_pinned_freely_and_the_offset_resets", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	world:typeInto(select(2, row(world, "Y Offset")), "-220")
	-- When
	world:nudgeSystem(frame, 1, 0)
	world:selectSystem(frame)
	-- Then
	A.eq(pinText(world), "Nothing (placed freely)")
	A.eq(frame.systemInfo.anchorInfo.point, "TOPLEFT")
	A.eq(frame.systemInfo.anchorInfo.relativeTo, "UIParent")
	A.eq(record(world, frame).y, 0)
end)

test("given_an_offset_when_typing_a_size_then_the_frame_stays_at_pin_plus_offset_on_screen", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	world:typeInto(select(2, row(world, "Y Offset")), "-220")
	-- When
	world:typeInto(world:fineTuneBox("FrameSize"), "87.5")
	-- Then
	local _, _, _, x, y = frame:GetPoint(1)
	A.near(x * frame:GetScale(), 0)
	A.near(y * frame:GetScale(), -220)
end)

test("given_an_offset_when_blizzard_reapplies_the_layout_at_a_new_size_then_the_frame_stays_at_pin_plus_offset", function()
	-- Given
	local world, frame = setup()
	world:selectSystem(frame)
	world:typeInto(select(2, row(world, "Y Offset")), "-220")
	-- When
	world:applyLayoutData({ [frame] = { settings = { FrameSize = 150 } } })
	-- Then
	A.near(frame:GetScale(), 1.5)
	local _, _, _, x, y = frame:GetPoint(1)
	A.near(x * frame:GetScale(), 0)
	A.near(y * frame:GetScale(), -220)
end)

-- The party frame as Blizzard places it by default, beside the raid frames' manager.
local DEFAULT_ANCHOR = { point = "TOPLEFT", relativeTo = "CompactRaidFrameManager", relativePoint = "TOPRIGHT", offsetX = 0, offsetY = -7 }
local function defaultParty(saved)
	local world = wow.new({ saved = saved })
	world:loadAddon()
	world:newWidget("Frame", "CompactRaidFrameManager", world.UIParent, true)
	local frame = world:addSystemFrame(wow.frames.party({ anchorInfo = DEFAULT_ANCHOR, isInDefaultPosition = true }))
	return world, frame
end

test("given_the_party_frame_in_its_default_position_when_typing_an_offset_then_it_moves_and_stays_there", function()
	-- Given
	local world, frame = defaultParty()
	world:selectSystem(frame)
	A.eq(pinText(world), "Default position")
	-- When
	local _, xBox = row(world, "X Offset")
	local _, yBox = row(world, "Y Offset")
	world:typeInto(xBox, "30")
	world:typeInto(yBox, "-20")
	-- Then: from where Blizzard has it, which Blizzard's layout keeps
	A.eq({ offset(frame) }, { 30, -27 })
	A.truthy(frame.systemInfo.isInDefaultPosition, "still Blizzard's default position")
	A.eq(frame.systemInfo.anchorInfo.offsetY, -7)
	world:applyLayoutData({})
	A.eq({ offset(frame) }, { 30, -27 }, "after Blizzard anchors it again")
	local _, reloaded = defaultParty(world:saved() and { TinyTweaksDB = world:saved() })
	A.eq({ offset(reloaded) }, { 30, -27 }, "after a reload")
	-- And 0 puts it back
	world:typeInto(xBox, "0")
	world:typeInto(yBox, "0")
	A.eq({ offset(frame) }, { 0, -7 })
end)

test("given_an_offset_from_the_default_position_when_the_frame_is_dragged_and_reset_then_the_offset_is_gone", function()
	-- Given
	local world, frame = defaultParty()
	world:selectSystem(frame)
	local _, xBox = row(world, "X Offset")
	world:typeInto(xBox, "30")
	-- When
	world:dragSystem(frame, { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 40, offsetY = 0 })
	-- Then
	A.eq({ offset(frame) }, { 40, 0 })
	A.eq(record(world, frame).x, 0)
	-- And back at Blizzard's default position
	world:state(frame).defaultPoint = DEFAULT_ANCHOR
	world:resetToDefaultPosition(frame)
	A.eq({ offset(frame) }, { 0, -7 })
end)

-- Action bars in their default position, where Blizzard stacks them; returns them in the order of the names.
local function defaultBars(names, saved)
	local world = wow.new({ saved = saved })
	world:loadAddon()
	local bars = {}
	for i, name in ipairs(names) do
		bars[i] = world:addSystemFrame(wow.frames.defaultBar(name))
	end
	return world, unpack(bars)
end

local function typeOffset(world, frame, x, y)
	world:selectSystem(frame)
	local _, xBox = row(world, "X Offset")
	local _, yBox = row(world, "Y Offset")
	world:typeInto(xBox, tostring(x))
	world:typeInto(yBox, tostring(y))
end

test("given_an_action_bar_in_its_default_position_when_typing_an_offset_then_it_moves_and_stays_there", function()
	local cases = {
		{ "MainActionBar", { -38.5, 2 } },
		{ "MultiBarBottomLeft", { 22, 49 } }, -- above Action Bar 1
		{ "MultiBarBottomRight", { 606, 49 } },
		{ "PetActionBar", { 30, 98 } }, -- above Action Bar 2
		{ "MultiBarRight", { -5, -77 } },
		{ "MultiBarLeft", { -55, -77 } }, -- left of Action Bar 4
		{ "MultiBar7", { 0, -100 } }, -- in no stack
	}
	local names = {}
	for i, case in ipairs(cases) do
		names[i] = case[1]
	end
	for _, case in ipairs(cases) do
		-- Given
		local name, default = case[1], case[2]
		local world = defaultBars(names)
		local bar = world.G[name]
		world:setEditMode(true)
		world:selectSystem(bar)
		A.eq(pinText(world), "Default position", name)
		A.eq({ offset(bar) }, default, name .. ": where Blizzard puts it")
		-- When
		typeOffset(world, bar, 10, -20)
		-- Then
		local moved = { default[1] + 10, default[2] - 20 }
		A.eq({ offset(bar) }, moved, name)
		A.truthy(bar.systemInfo.isInDefaultPosition, name .. ": still Blizzard's default position")
		for i, other in ipairs(cases) do
			if other[1] ~= name then
				A.eq({ offset(world.G[other[1]]) }, cases[i][2], other[1] .. " stays when " .. name .. " moves")
			end
		end
		world:blizzard(function()
			world.manager:UpdateActionBarPositions()
			world.manager:UpdateActionBarPositions()
		end)
		A.eq({ offset(bar) }, moved, name .. ": after Blizzard stacks the bars again")
		world:saveEditMode()
		world:applyLayoutData({})
		A.eq({ offset(bar) }, moved, name .. ": after saving and a layout update")
		A.eq(bar:GetNumPoints(), 1, name)
		-- And after a reload
		local reloaded = defaultBars(names, { TinyTweaksDB = world:saved() })
		A.eq({ offset(reloaded.G[name]) }, moved, name .. ": after a reload")
		-- And 0 puts it back
		typeOffset(world, bar, 0, 0)
		A.eq({ offset(bar) }, default, name .. ": back at 0")
	end
end)

test("given_an_offset_action_bar_when_the_bars_below_it_change_then_it_keeps_its_offset_from_its_new_place", function()
	-- Given: an offset as tall as a bar of the stack
	local world, _, bar2, pet = defaultBars({ "MainActionBar", "MultiBarBottomLeft", "PetActionBar" })
	typeOffset(world, pet, 0, 49)
	A.eq({ offset(pet) }, { 30, 147 })
	-- When
	world:setBarShown(bar2, false)
	-- Then
	A.eq({ offset(pet) }, { 30, 98 })
	world:setBarShown(bar2, true)
	A.eq({ offset(pet) }, { 30, 147 })
end)

local BARS = { "MainActionBar", "MultiBarBottomLeft", "PetActionBar", "MultiBarRight", "MultiBarLeft" }

-- Where frames are on screen, whatever they are anchored to: { left, bottom } of each.
local function places(frames)
	local result = {}
	for i, frame in ipairs(frames) do
		local scale = frame:GetScale()
		result[i] = { math.floor(frame:GetLeft() * scale * 100 + 0.5) / 100, math.floor(frame:GetBottom() * scale * 100 + 0.5) / 100 }
	end
	return result
end

local function stackBars(world)
	world:blizzard(function()
		world.manager:UpdateActionBarPositions()
	end)
end

test("given_offset_action_bars_when_blizzard_stacks_the_bars_in_combat_then_they_keep_their_offsets", function()
	local cases = {
		{ MultiBarRight = { 0, 36 }, MultiBarLeft = { 0, 36 } },
		{ MultiBarRight = { -7, 12.5 } },
		{ MultiBarBottomLeft = { 10, 5 } },
		{ PetActionBar = { 0, 20 } },
		{ MainActionBar = { 30, 40 } }, -- the bars above it move with it
		{ MainActionBar = { 30, 40 }, MultiBarBottomLeft = { 10, 5 }, PetActionBar = { -3, 0 } },
	}
	for i, offsets in ipairs(cases) do
		-- Given
		local world = defaultBars(BARS)
		local bars = {}
		for n, name in ipairs(BARS) do
			bars[n] = world.G[name]
			if offsets[name] then
				typeOffset(world, bars[n], unpack(offsets[name]))
			end
		end
		local before = places(bars)
		world:setCombat(true)
		for _ = 1, 3 do
			-- When: the stance changes
			stackBars(world)
			world:updateStateDrivers()
			-- Then
			A.eq(places(bars), before, "case " .. i .. ", in combat")
			world:updateStateDrivers()
			A.eq(places(bars), before, "case " .. i .. ", and later")
		end
		world:setCombat(false)
		A.eq(places(bars), before, "case " .. i .. ", after combat")
		stackBars(world)
		A.eq(places(bars), before, "case " .. i .. ", stacked after combat")
	end
end)

test("given_a_smaller_offset_action_bar_when_blizzard_stacks_the_bars_in_combat_then_it_keeps_its_offset", function()
	-- Given
	local world, right = defaultBars({ "MultiBarRight" })
	world.ws[right].scale = 0.8
	stackBars(world)
	typeOffset(world, right, 0, 36)
	local before = places({ right })
	world:setCombat(true)
	-- When
	stackBars(world)
	world:updateStateDrivers()
	-- Then
	A.eq(places({ right }), before)
end)

test("given_an_offset_action_bar_when_its_place_in_the_stack_changes_in_combat_then_the_offset_counts_from_the_new_place", function()
	-- Given
	local world, _, bar2, pet = defaultBars({ "MainActionBar", "MultiBarBottomLeft", "PetActionBar" })
	local default = places({ pet })[1]
	typeOffset(world, pet, 3, 20)
	world:setCombat(true)
	-- When: the bar below it goes, 45 high and 4 apart
	world:setBarShown(bar2, false)
	world:updateStateDrivers()
	-- Then
	A.eq(places({ pet })[1], { default[1] + 3, default[2] + 20 - 49 })
	world:setBarShown(bar2, true)
	world:updateStateDrivers()
	A.eq(places({ pet })[1], { default[1] + 3, default[2] + 20 })
end)

test("given_an_action_bar_without_its_offset_any_more_when_blizzard_stacks_the_bars_in_combat_then_it_stays_there", function()
	local function reset(world, bar)
		typeOffset(world, bar, 0, 0)
	end
	local function switch(world)
		world:switchLayout("Raid")
	end
	for name, takeAway in pairs({ reset = reset, switch = switch }) do
		-- Given
		local world, right = defaultBars({ "MultiBarRight" })
		local default = places({ right })
		world:setEditMode(true)
		typeOffset(world, right, 10, 5)
		world:saveEditMode()
		takeAway(world, right)
		A.eq(places({ right }), default, name)
		world:setCombat(true)
		-- When
		stackBars(world)
		world:updateStateDrivers()
		-- Then
		A.eq(places({ right }), default, name .. ", in combat")
	end
end)

test("given_an_offset_action_bar_when_dragged_then_it_stays_where_it_is_dropped_in_combat", function()
	local drop = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 40, offsetY = 0 }
	for _, inCombat in ipairs({ false, true }) do
		-- Given
		local world, right = defaultBars({ "MultiBarRight" })
		typeOffset(world, right, 10, 5)
		world:setCombat(inCombat)
		-- When
		world:dragSystem(right, drop)
		world:setCombat(true)
		stackBars(world)
		world:updateStateDrivers()
		-- Then
		A.eq({ offset(right) }, { 40, 0 }, "dragged in combat: " .. tostring(inCombat))
		world:setCombat(false)
		A.eq({ offset(right) }, { 40, 0 }, "after combat")
	end
end)

test("given_a_client_without_secure_handlers_when_blizzard_stacks_the_bars_in_combat_then_the_offset_returns_after_combat", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "RegisterStateDriver", nil)
	world:loadAddon()
	local right = world:addSystemFrame(wow.frames.defaultBar("MultiBarRight"))
	typeOffset(world, right, 10, 5)
	world:setCombat(true)
	-- When
	stackBars(world)
	-- Then: an addon can't move the bar now
	A.eq({ offset(right) }, { -5, -77 })
	world:setCombat(false)
	A.eq({ offset(right) }, { 5, -72 })
end)

test("given_an_offset_action_bar_when_dragged_and_reset_then_the_offset_is_gone", function()
	-- Given
	local world, right, left = defaultBars({ "MultiBarRight", "MultiBarLeft" })
	typeOffset(world, right, 10, 5)
	-- When
	world:dragSystem(right, { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", offsetX = 40, offsetY = 0 })
	-- Then: Blizzard closes the gap
	A.eq({ offset(right) }, { 40, 0 })
	A.eq({ offset(left) }, { -5, -77 })
	world:resetToDefaultPosition(right)
	A.eq({ offset(right) }, { -5, -77 })
	A.eq({ offset(left) }, { -55, -77 })
end)

test("given_an_offset_action_bar_when_switching_to_a_layout_without_one_then_offsets_there_start_at_the_default_position", function()
	-- Given
	local world, right = defaultBars({ "MultiBarRight" })
	world:setEditMode(true)
	typeOffset(world, right, 10, 5)
	world:saveEditMode()
	-- When
	world:switchLayout("Raid")
	-- Then
	A.eq({ offset(right) }, { -5, -77 })
	typeOffset(world, right, 1, 2)
	A.eq({ offset(right) }, { -4, -75 })
	world:switchLayout("Main")
	A.eq({ offset(right) }, { 5, -72 })
end)

test("given_an_unsaved_offset_of_an_action_bar_when_reverted_then_it_is_back_at_its_default_position", function()
	-- Given
	local world, right = defaultBars({ "MultiBarRight" })
	world:setEditMode(true)
	typeOffset(world, right, 10, 5)
	-- When
	world:click(world.manager.RevertAllChangesButton)
	-- Then
	A.eq({ offset(right) }, { -5, -77 })
end)
