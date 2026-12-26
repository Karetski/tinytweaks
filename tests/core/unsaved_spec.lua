-- What TinyTweaks changes in Edit Mode is saved, reverted and asked about like changes to Blizzard's own frames, whatever the
-- mix of offsets, typed sizes, the raid grid, the flight timer and Blizzard's changes.

local wow = require("emulator.wow")
local A = require("support.assert")

local EXIT, SWITCH = "Unsaved changes. Exit?", "Unsaved changes. Switch?"

local function editBox(world, panel, label)
	return world:findAnchoredTo(panel, world:findAnchoredTo(panel, world:findText(panel, label), "Frame"), "EditBox")
end

local function flightBar(world)
	for _, frame in ipairs(world.created) do
		if world:state(frame).kind == "StatusBar" and world:state(frame).parent == world.UIParent then
			return frame
		end
	end
end

local function flightX(world)
	return math.floor(flightBar(world):GetCenter() - 960 + 0.5)
end

-- Edit Mode open, with a Target frame. saved: a saved offset of -70 and size of 87.5 % on it.
local function open(opts)
	opts = opts or {}
	local world = wow.new(opts)
	world:loadAddon()
	local target = world:addSystemFrame(wow.frames.target())
	world:setRaidRoster({ 5, 5, 5, 5, 5, 5, 5, 5 })
	if opts.tweaked then
		world:selectSystem(target)
		world:typeInto(world:fineTuneBox("FrameSize"), "87.5")
		world:typeInto(editBox(world, world:findPanel("Position"), "Y Offset"), "-70")
		world:closeDialog()
	end
	world:setEditMode(true)
	return world, target
end

-- What the player sees of everything TinyTweaks changes.
local function look(world, target)
	local _, _, _, x, y = target:GetPoint(1)
	return { x = x * target:GetScale(), y = y * target:GetScale(), scale = target:GetScale(), grid = world:raidGrid(), flight = flightX(world) }
end

-- One change of every kind.
local function changeAll(world, target)
	world:selectSystem(target)
	world:typeInto(world:fineTuneBox("FrameSize"), "110")
	world:typeInto(editBox(world, world:findPanel("Position"), "X Offset"), "40")
	world:selectSystem(world.container)
	world:click(world:findKind(world:findPanel("Group Layout"), "CheckButton"))
	world:closeDialog()
	world:dragFrame(flightBar(world), 100, 0)
	world:nextFrame()
end

local function layoutData(world, layout)
	return world:saved().layouts[layout or "1:Main"]
end

-- The question's frame and title while it shows.
local function question(world)
	for _, frame in ipairs(world.created) do
		if frame:IsVisible() and world:state(frame).parent == world.UIParent then
			for _, title in ipairs({ EXIT, SWITCH }) do
				if world:findText(frame, title) then
					return frame, title
				end
			end
		end
	end
end

local function answer(world, text)
	world:click(world:findButton(question(world), text))
	world:nextFrame()
	world:nextFrame() -- the grid follows a layout a frame later
end

local function hasUnsaved(world)
	A.eq(world.manager.SaveChangesButton:IsEnabled(), world.manager.RevertAllChangesButton:IsEnabled())
	return world.manager.SaveChangesButton:IsEnabled()
end

test("given_edit_mode_when_nothing_changed_then_there_is_nothing_to_save_and_it_closes_without_a_question", function()
	local world = open({ tweaked = true })
	A.falsy(hasUnsaved(world))
	world:closeEditMode()
	A.falsy(world.manager:IsShown())
	A.isNil(question(world))
end)

test("given_every_kind_of_change_when_save_is_clicked_then_all_are_stored_and_none_before", function()
	-- Given
	local world, target = open()
	changeAll(world, target)
	local shown = look(world, target)
	A.isNil(layoutData(world), "shown, but not stored")
	A.truthy(hasUnsaved(world))
	-- When
	world:saveEditMode()
	-- Then
	local data = layoutData(world)
	A.truthy(data.overrides and data.positions and data.groupGrid and data.flightTimer)
	A.falsy(hasUnsaved(world))
	world:closeEditMode()
	A.isNil(question(world))
	world:setEditMode(true)
	world:nextFrame()
	A.eq(look(world, target), shown)
end)

test("given_every_kind_of_change_when_all_are_reverted_then_everything_is_as_it_was_saved", function()
	-- Given
	local world, target = open({ tweaked = true })
	local before, stored = look(world, target), wow.deepcopy(layoutData(world))
	changeAll(world, target)
	-- When
	world:click(world.manager.RevertAllChangesButton)
	world:nextFrame()
	-- Then
	A.eq(look(world, target), before)
	A.eq(layoutData(world), stored)
	A.falsy(hasUnsaved(world))
end)

test("given_an_offset_and_a_typed_size_when_a_drag_and_a_slider_cleared_them_then_a_revert_brings_them_back", function()
	-- Given
	local world, target = open({ tweaked = true })
	local before = look(world, target)
	world:selectSystem(target)
	world:moveSlider("FrameSize", 150)
	world:dragSystem(target, { point = "TOP", relativeTo = "UIParent", relativePoint = "TOP", offsetX = 0, offsetY = -30 })
	A.near(target:GetScale(), 1.5)
	-- When
	world:click(world.manager.RevertAllChangesButton)
	world:nextFrame()
	-- Then
	A.eq(look(world, target), before)
	world:selectSystem(target)
	A.eq(editBox(world, world:findPanel("Position"), "Y Offset"):GetText(), "-70")
	A.eq(world:fineTuneBox("FrameSize"):GetText(), "87.5")
end)

test("given_changes_that_were_undone_by_hand_when_edit_mode_closes_then_nothing_is_asked", function()
	-- Given
	local world, target = open({ tweaked = true })
	world:selectSystem(target)
	local box = editBox(world, world:findPanel("Position"), "Y Offset")
	world:typeInto(box, "-20")
	A.truthy(hasUnsaved(world))
	-- When
	world:typeInto(box, "-70")
	-- Then
	A.falsy(hasUnsaved(world))
	world:closeEditMode()
	A.isNil(question(world))
	A.falsy(world.manager:IsShown())
end)

test("given_only_tinytweaks_changes_when_closing_then_it_asks_first_and_each_answer_does_what_blizzards_does", function()
	local ways = {
		X = function(world)
			world:closeEditMode()
		end,
		Escape = function(world)
			world:pressEscape()
		end,
	}
	for way, close in pairs(ways) do
		-- Given
		local world, target = open()
		local before = look(world, target)
		changeAll(world, target)
		local changed = look(world, target)
		-- When / Then: Cancel leaves everything as it is
		close(world)
		A.eq(select(2, question(world)), EXIT, way)
		A.truthy(world.manager:IsShown(), way .. ": still open")
		answer(world, "Cancel")
		A.isNil(question(world))
		A.eq(look(world, target), changed)
		A.truthy(hasUnsaved(world))
		-- Exit drops the changes
		close(world)
		answer(world, "Exit")
		A.falsy(world.manager:IsShown())
		A.isNil(question(world))
		A.isNil(layoutData(world))
		world:setEditMode(true)
		world:nextFrame()
		A.eq(look(world, target), before, way)
		-- Save and Exit keeps them
		changeAll(world, target)
		close(world)
		answer(world, "Save and Exit")
		A.falsy(world.manager:IsShown())
		A.truthy(layoutData(world).flightTimer)
		world:setEditMode(true)
		world:nextFrame()
		A.eq(look(world, target), changed, way)
		A.falsy(hasUnsaved(world))
	end
end)

test("given_the_question_open_when_escape_is_pressed_then_it_is_cancelled", function()
	local world, target = open()
	changeAll(world, target)
	world:pressEscape()
	A.truthy(question(world))
	world:pressEscape()
	A.isNil(question(world))
	A.truthy(world.manager:IsShown())
	A.truthy(hasUnsaved(world))
end)

test("given_changes_to_blizzards_frames_too_when_closing_then_only_blizzard_asks_and_its_answer_counts_for_all", function()
	for _, case in ipairs({ { "SaveAndProceedButton", true }, { "ProceedButton", false } }) do
		-- Given
		local world, target = open()
		local before = look(world, target)
		changeAll(world, target)
		world:nudgeSystem(target, 5, 0)
		-- When
		world:closeEditMode()
		-- Then
		A.truthy(world.unsavedDialog:IsShown())
		A.isNil(question(world), "one question")
		world:click(world.unsavedDialog[case[1]])
		A.falsy(world.manager:IsShown())
		A.isNil(question(world))
		A.eq(layoutData(world) ~= nil and layoutData(world).groupGrid ~= nil, case[2], case[1])
		if not case[2] then
			world:setEditMode(true)
			world:nextFrame()
			A.eq(look(world, target), before)
		end
	end
end)

test("given_only_tinytweaks_changes_when_another_layout_is_picked_then_it_asks_and_cancel_goes_back", function()
	-- Given
	local world, target = open()
	world:switchLayout("Other")
	world:switchLayout("Main")
	local before = look(world, target)
	changeAll(world, target)
	local changed = look(world, target)
	-- When
	world:pickLayout("Other")
	world:nextFrame()
	-- Then
	A.eq(select(2, question(world)), SWITCH)
	A.eq(look(world, target), before, "the other layout's look")
	answer(world, "Cancel")
	A.eq(world.layout.layoutName, "Main")
	A.eq(look(world, target), changed)
	A.truthy(hasUnsaved(world))
	A.isNil(layoutData(world))
	-- Without saving
	world:pickLayout("Other")
	answer(world, "Switch")
	A.eq(world.layout.layoutName, "Other")
	world:switchLayout("Main")
	world:nextFrame()
	A.eq(look(world, target), before)
	-- With saving
	changeAll(world, target)
	world:pickLayout("Other")
	answer(world, "Save and Switch")
	A.isNil(layoutData(world, "1:Other"))
	A.falsy(hasUnsaved(world))
	world:switchLayout("Main")
	world:nextFrame()
	A.eq(look(world, target), changed)
end)

test("given_changes_to_blizzards_frames_too_when_another_layout_is_picked_then_only_blizzard_asks", function()
	local world, target = open()
	changeAll(world, target)
	world:nudgeSystem(target, 5, 0)
	world:pickLayout("Other")
	A.isNil(question(world))
	world:click(world.unsavedDialog.ProceedButton)
	world:nextFrame()
	A.isNil(question(world))
	A.eq(world:saved().layouts, {})
end)

test("given_a_preset_layout_when_saving_then_a_new_layout_gets_the_changes_and_the_preset_stays", function()
	for _, way in ipairs({ "Save", "Save and Exit" }) do
		-- Given
		local world, target = open({ layoutType = 0, layoutName = "Modern" })
		local before = look(world, target)
		changeAll(world, target)
		local changed = look(world, target)
		-- When
		if way == "Save" then
			world:saveEditMode("Mine")
		else
			world:closeEditMode()
			answer(world, "Save and Exit")
			A.truthy(world.dialogLayout, "Blizzard asks for a name")
			world:blizzard(function()
				world.manager:MakeNewLayout(wow.deepcopy(world.dialogLayout), 1, "Mine")
			end)
		end
		world:nextFrame()
		-- Then
		A.truthy(layoutData(world, "1:Mine").groupGrid, way)
		A.isNil(layoutData(world, "0:Modern"))
		A.eq(look(world, target), changed, way)
		A.falsy(hasUnsaved(world))
		world:switchLayout("Modern")
		world:nextFrame()
		A.eq(look(world, target), before, way)
	end
end)

test("given_a_frame_with_changes_when_its_own_revert_is_clicked_then_only_that_frame_goes_back", function()
	-- Given
	local world, target = open({ tweaked = true })
	local before = look(world, target)
	changeAll(world, target)
	local changed = look(world, target)
	world:selectSystem(target)
	local revert = world.dialog.Buttons.RevertChangesButton
	A.truthy(revert:IsEnabled())
	-- When
	world:click(revert)
	-- Then
	A.eq(look(world, target), { x = before.x, y = before.y, scale = before.scale, grid = changed.grid, flight = changed.flight })
	A.falsy(revert:IsEnabled())
	A.eq(editBox(world, world:findPanel("Position"), "X Offset"):GetText(), "0")
	A.truthy(hasUnsaved(world), "the others' changes")
	-- And the raid frames' own covers the grid
	world:selectSystem(world.container)
	A.truthy(revert:IsEnabled())
	world:click(revert)
	A.eq(world:raidGrid(), before.grid)
	A.falsy(revert:IsEnabled())
end)

test("given_changes_elsewhere_when_a_frame_gets_an_offset_then_its_own_revert_becomes_available", function()
	-- Given
	local world, target = open()
	world:dragFrame(flightBar(world), 100, 0)
	world:selectSystem(target)
	local revert = world.dialog.Buttons.RevertChangesButton
	A.falsy(revert:IsEnabled())
	-- When / Then
	local box = editBox(world, world:findPanel("Position"), "X Offset")
	world:typeInto(box, "40")
	A.truthy(revert:IsEnabled())
	world:typeInto(box, "0")
	A.falsy(revert:IsEnabled())
	-- And Blizzard's own changes count as before
	world:nudgeSystem(target, 5, 0)
	A.truthy(revert:IsEnabled())
end)

test("given_unsaved_changes_when_blizzard_finds_none_of_its_own_then_they_can_still_be_saved", function()
	local world, target = open()
	changeAll(world, target)
	world:blizzard(function()
		world.manager:SetHasActiveChanges(false)
	end)
	A.truthy(hasUnsaved(world))
end)

test("given_unsaved_changes_when_the_layout_is_renamed_copied_or_deleted_then_they_go_with_it", function()
	-- A rename saves the layout
	local renamed, target = open()
	changeAll(renamed, target)
	renamed:renameLayout("Main", "Renamed")
	A.truthy(layoutData(renamed, "1:Renamed").groupGrid)
	A.isNil(layoutData(renamed))
	-- Also with the raid frames moved, which Blizzard pins again during the save, under the new name
	for _, unsaved in ipairs({ true, false }) do
		renamed, target = open()
		renamed:dragSystem(renamed.container, { point = "TOPLEFT", relativeTo = "UIParent", relativePoint = "TOPLEFT", offsetX = 20, offsetY = -150 })
		changeAll(renamed, target)
		if not unsaved then
			renamed:saveEditMode()
		end
		renamed:renameLayout("Main", "Renamed")
		local data = layoutData(renamed, "1:Renamed")
		A.truthy(data.groupGrid and data.overrides and data.flightTimer and data.positions["3:5"])
		A.isNil(layoutData(renamed))
	end
	-- A copy gets them, and the original goes back
	local copied
	copied, target = open()
	changeAll(copied, target)
	copied:copyLayout(nil, "Copy")
	A.truthy(layoutData(copied, "1:Copy").groupGrid)
	A.isNil(layoutData(copied))
	-- A delete drops them
	local deleted
	deleted, target = open()
	changeAll(deleted, target)
	deleted:deleteLayout("Main")
	A.eq(deleted:saved().layouts, {})
	A.isNil(question(deleted))
end)

test("given_combat_when_edit_mode_closes_with_changes_then_they_are_kept_and_nothing_is_blocked", function()
	-- Given
	local world = open()
	world:dragFrame(flightBar(world), 100, 0)
	local x = flightX(world)
	world:setCombat(true)
	-- When
	world:closeEditMode()
	-- Then
	A.falsy(world.manager:IsShown())
	A.isNil(question(world))
	world:setCombat(false)
	world:setEditMode(true)
	A.eq(flightX(world), x)
	A.falsy(hasUnsaved(world))
end)

test("given_the_question_open_when_combat_starts_then_it_goes_and_comes_back_after_combat", function()
	local world = open()
	world:dragFrame(flightBar(world), 100, 0)
	world:closeEditMode()
	A.truthy(question(world))
	world:setCombat(true)
	A.isNil(question(world))
	A.truthy(world.manager:IsShown())
	world:setCombat(false)
	A.truthy(hasUnsaved(world))
	world:pressEscape()
	A.truthy(question(world), "asks again")
end)

test("given_blizzards_dialog_about_a_layout_open_when_escape_is_pressed_then_it_is_blizzards", function()
	local world, target = open()
	changeAll(world, target)
	A.truthy(world.overrideBindings.ESCAPE)
	world:blizzard(function()
		world.G.EditModeLayoutDialog:Show()
	end)
	A.isNil(world.overrideBindings.ESCAPE)
	world:blizzard(function()
		world.G.EditModeLayoutDialog:Hide()
	end)
	A.truthy(world.overrideBindings.ESCAPE)
	world:click(world.manager.RevertAllChangesButton)
	A.isNil(world.overrideBindings.ESCAPE, "nothing to ask about")
end)

test("given_the_party_frame_away_from_its_default_when_an_offset_is_saved_then_it_stays_and_is_part_of_the_pin", function()
	-- Given
	local world = open()
	local party = world:addSystemFrame(wow.frames.party())
	world:selectSystem(party)
	world:typeInto(editBox(world, world:findPanel("Position"), "X Offset"), "40")
	local left = party:GetLeft()
	-- When: Blizzard pins it to where it is as it saves
	world:saveEditMode()
	-- Then
	A.near(party:GetLeft(), left)
	world:selectSystem(party)
	A.eq(editBox(world, world:findPanel("Position"), "X Offset"):GetText(), "0")
	A.falsy(hasUnsaved(world))
end)

test("given_a_client_that_doesnt_tell_when_it_saves_when_something_changes_then_it_is_stored_at_once", function()
	-- Given
	local world = wow.new()
	world:loadBlizzardAddon("Blizzard_EditMode")
	rawset(world.backing[world.manager], "InitSystemAnchors", nil)
	world:loadAddon()
	world:blizzard(function()
		world.manager:Show()
	end)
	-- When
	world:dragFrame(flightBar(world), 100, 0)
	-- Then
	A.truthy(layoutData(world).flightTimer)
end)
