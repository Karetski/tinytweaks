-- Changes to the bar in Edit Mode are saved and reverted like those to Blizzard's own frames.

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.FlightTimer.helpers")


local function stored(world, layout)
	local data = world:saved().layouts[layout or "1:Main"]
	return data and data.flightTimer
end

-- The bar's center from the screen's.
local function place(world)
	local x, y = H.bar(world):GetCenter()
	return { math.floor(x - 960 + 0.5), math.floor(y - 540 + 0.5) }
end

-- Edit Mode open with the bar dragged by 100, -50 from where it was: `before`.
local function dragged(opts)
	local world = wow.new(opts)
	world:loadAddon()
	world:setEditMode(true)
	local before = place(world)
	world:dragFrame(H.bar(world), 100, -50)
	return world, before, { before[1] + 100, before[2] - 50 }
end

local function button(world, text)
	for _, frame in ipairs(world.created) do
		if frame:IsVisible() and world:state(frame).parent == world.UIParent then
			local found = world:findButton(frame, text)
			if found and found:IsVisible() then
				return found
			end
		end
	end
end

test("given_nothing_changed_when_edit_mode_opens_then_there_is_nothing_to_save_or_revert", function()
	local world = wow.new()
	world:loadAddon()
	world:setEditMode(true)
	A.falsy(world.manager.SaveChangesButton:IsEnabled())
	A.falsy(world.manager.RevertAllChangesButton:IsEnabled())
end)

test("given_the_bar_dragged_when_save_is_clicked_then_its_place_is_stored_and_not_before", function()
	-- Given
	local world, _, there = dragged()
	A.eq(place(world), there, "moved at once")
	A.isNil(stored(world), "not saved yet")
	A.truthy(world.manager.RevertAllChangesButton:IsEnabled())
	-- When
	world:saveEditMode()
	-- Then
	A.truthy(stored(world))
	A.eq(place(world), there)
	A.falsy(world.manager.SaveChangesButton:IsEnabled(), "nothing left to save")
end)

test("given_the_bar_dragged_when_revert_all_changes_is_clicked_then_it_is_back_as_it_was_saved", function()
	-- Given
	local world, before = dragged()
	-- When
	world:click(world.manager.RevertAllChangesButton)
	-- Then
	A.eq(place(world), before)
	A.isNil(stored(world))
	A.falsy(world.manager.SaveChangesButton:IsEnabled())
	A.falsy(world.manager.RevertAllChangesButton:IsEnabled())
end)

test("given_saved_changes_when_more_are_reverted_from_the_options_then_the_saved_ones_stay_and_the_options_follow", function()
	-- Given
	local world, _, there = dragged()
	world:saveEditMode()
	world:runScript(H.bar(world), "OnMouseDown", "LeftButton")
	local revert = button(world, "Revert Changes")
	A.falsy(revert:IsEnabled(), "nothing to revert")
	world:dragFrame(H.bar(world), 30, 30)
	A.truthy(revert:IsEnabled())
	-- When
	world:click(revert)
	-- Then
	A.eq(place(world), there)
	A.truthy(revert:IsVisible(), "the options stay open")
	A.falsy(revert:IsEnabled())
	A.falsy(world.manager.SaveChangesButton:IsEnabled())
end)

test("given_unsaved_changes_when_edit_mode_closes_then_what_shows_is_kept_without_a_question", function()
	-- Given
	local world, _, there = dragged()
	local frames = #world.created
	-- When
	world:leaveEditMode()
	-- Then
	A.truthy(stored(world))
	A.eq(#world.created, frames, "no popup")
	world:setEditMode(true)
	A.eq(place(world), there)
	A.falsy(world.manager.SaveChangesButton:IsEnabled())
end)

test("given_changes_that_were_undone_when_edit_mode_closes_then_nothing_was_unsaved_or_is_stored", function()
	local undo = {
		["Revert All Changes"] = function(world)
			world:click(world.manager.RevertAllChangesButton)
		end,
		["Revert Changes"] = function(world)
			world:runScript(H.bar(world), "OnMouseDown", "LeftButton")
			world:click(button(world, "Revert Changes"))
		end,
		["Reset To Default Position"] = function(world)
			world:runScript(H.bar(world), "OnMouseDown", "LeftButton")
			world:click(button(world, "Reset To Default Position"))
		end,
	}
	for name, run in pairs(undo) do
		-- Given
		local world, before = dragged()
		-- When
		run(world)
		-- Then
		A.eq(place(world), before, name)
		A.falsy(world.manager.SaveChangesButton:IsEnabled(), name)
		A.falsy(world.manager.RevertAllChangesButton:IsEnabled(), name)
		world:leaveEditMode()
		A.isNil(stored(world), name)
	end
end)

test("given_a_saved_place_when_the_bar_is_dragged_away_and_back_then_there_is_nothing_to_save", function()
	-- Given
	local world = dragged()
	world:saveEditMode()
	-- When
	world:dragFrame(H.bar(world), 40, 0)
	A.truthy(world.manager.SaveChangesButton:IsEnabled())
	world:dragFrame(H.bar(world), -40, 0)
	-- Then
	A.falsy(world.manager.SaveChangesButton:IsEnabled())
end)

test("given_changes_to_blizzards_frames_too_when_edit_mode_closes_then_the_answer_to_blizzards_question_counts_for_both", function()
	for _, case in ipairs({ { "SaveAndProceedButton", true }, { "ProceedButton", false } }) do
		-- Given
		local world, before, there = dragged()
		local frame = world:addSystemFrame(wow.frames.target())
		world:nudgeSystem(frame, 5, 0)
		-- When
		world:leaveEditMode()
		A.truthy(world.unsavedDialog:IsShown())
		world:click(world.unsavedDialog[case[1]])
		-- Then
		A.falsy(world.manager:IsShown())
		A.eq(stored(world) ~= nil, case[2], case[1])
		world:setEditMode(true)
		A.eq(place(world), case[2] and there or before, case[1])
	end
end)

test("given_unsaved_changes_when_another_layout_is_picked_then_they_are_kept_for_their_own_layout", function()
	-- Given
	local world, before, there = dragged()
	-- When
	world:leaveEditMode("Other")
	-- Then
	A.eq(place(world), before, "the other layout's place")
	A.isNil(stored(world, "1:Other"))
	A.falsy(world.manager.SaveChangesButton:IsEnabled())
	world:switchLayout("Main")
	A.eq(place(world), there)
end)

test("given_changes_to_blizzards_frames_too_when_another_layout_is_picked_without_saving_then_the_bars_changes_are_dropped_too", function()
	-- Given
	local world = dragged()
	world:nudgeSystem(world:addSystemFrame(wow.frames.target()), 5, 0)
	world:leaveEditMode("Other")
	-- When
	world:click(world.unsavedDialog.ProceedButton)
	-- Then
	world:switchLayout("Main")
	A.isNil(stored(world))
	A.falsy(world.manager.SaveChangesButton:IsEnabled())
end)

test("given_a_preset_layout_when_changes_are_saved_then_the_new_layout_gets_them_and_the_preset_stays", function()
	-- Given
	local world, before, there = dragged({ layoutType = 0, layoutName = "Modern" })
	-- When
	world:saveEditMode("Mine")
	-- Then
	A.eq(place(world), there, "in the new layout")
	A.truthy(stored(world, "1:Mine"))
	A.isNil(stored(world, "0:Modern"))
	A.falsy(world.manager.SaveChangesButton:IsEnabled())
	world:switchLayout("Modern")
	A.eq(place(world), before)
end)

test("given_unsaved_changes_when_blizzard_reverts_one_of_its_frames_then_they_can_still_be_saved", function()
	-- Given
	local world = dragged()
	-- When: Blizzard counts its own changes again and finds none
	world:blizzard(function()
		world.manager:SetHasActiveChanges(false)
	end)
	-- Then
	A.truthy(world.manager.SaveChangesButton:IsEnabled())
	world:saveEditMode()
	A.truthy(stored(world))
end)

test("given_unsaved_changes_when_the_layout_is_renamed_or_deleted_then_they_go_with_it", function()
	-- Given / When
	local renamed, _, there = dragged()
	renamed:renameLayout("Main", "Renamed")
	-- Then: a rename saves the layout
	A.truthy(stored(renamed, "1:Renamed"))
	A.isNil(stored(renamed))
	A.eq(place(renamed), there)
	-- Given / When
	local deleted = dragged()
	deleted:deleteLayout("Main")
	-- Then
	A.isNil(stored(deleted))
end)

test("given_a_client_that_doesnt_tell_when_it_saves_when_the_bar_is_dragged_then_its_place_is_stored_at_once", function()
	-- Given
	local world = wow.new()
	world:loadBlizzardAddon("Blizzard_EditMode")
	world:bset(world.manager, "SaveChangesButton", nil)
	rawset(world.backing[world.manager], "SetHasActiveChanges", nil)
	world:loadAddon()
	world.manager:Show()
	-- When
	world:dragFrame(H.bar(world), 100, -50)
	-- Then
	A.truthy(stored(world))
end)
