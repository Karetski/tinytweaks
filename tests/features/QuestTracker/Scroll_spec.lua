-- Scrolling the quests in the tracker while not all of them fit.

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.QuestTracker.helpers")

local LABEL = "Scroll quests"
local HEADERS = 38 + 25 -- what the game counts for "All Objectives" and "Quests"
local QUEST = 32 + 10 -- a quest of one line, with the gap above it
local MORE = 4 + 10 -- a line that says how many more there are, with the gap above it

-- Tracked in this order; the player is in Elwynn Forest.
local function quest(title, zone, height)
	return { title, height or 32, zone = zone }
end
local SIX = { quest("One"), quest("Two"), quest("Three"), quest("Four"), quest("Five"), quest("Six") }
local ZONED = { quest("Wolves", "Westfall"), quest("Kobolds", "Elwynn Forest"), quest("Bandanas", "Westfall"),
	quest("Candles", "Elwynn Forest") }

local function layOutAgain(world)
	world:blizzard(function()
		world.G.QuestObjectiveTracker:MarkDirty()
	end)
	world:nextFrame()
end

-- A tracker with this much room for its quests, with everything but scrolling off unless `settings` says otherwise.
local function trackerWorld(quests, room, settings)
	local saved = { compact = false, completed = false, count = false }
	for key, value in pairs(settings or {}) do
		saved[key] = value
	end
	local world = wow.new({ saved = wow.featuresOff({ questTracker = saved }) })
	world:loadAddon()
	world:enterWorld(quests)
	world.ws[world.tracker].height = HEADERS + room
	layOutAgain(world)
	layOutAgain(world) -- the game's first layout after the login counts the room above the first section too
	return world
end

local function rowsOf(world)
	local list = {}
	for i, row in ipairs(H.trackerRows(world)) do
		list[i] = row[1]
	end
	return list
end

-- The rows below the Quests header are these, each the game's gap below the one before; none is past the tracker's end,
-- and its background ends below the last.
local function assertRows(world, expected)
	local rows, list = H.trackerRows(world), rowsOf(world)
	table.remove(list, 1)
	table.remove(list, 1)
	A.eq(list, expected)
	for i = 3, #rows do
		A.near(rows[i][2] - rows[i - 1][3], 10, 1, "the gap above " .. rows[i][1])
	end
	-- the game's header is 1 taller than what it counts for it
	A.truthy(rows[#rows][3] <= world.ws[world.tracker].height + 1, "the last row is within the tracker")
	A.near(world:trackerBottom(), rows[#rows][3] + 10, 1, "the tracker ends below its last row")
end

local function wheel(world, delta)
	return world:turnWheel(world.tracker, delta)
end

local function clickRow(world, text, last)
	local found
	for _, row in ipairs(H.zoneHeaders(world, world.G.QuestObjectiveTracker)) do
		if world.ws[world:findKind(row, "FontString")].text == text and not (found and not last) then
			found = row
		end
	end
	world:click(found)
end

local function checkbox(world)
	return world:settingCheckbox("Map & Quests", LABEL)
end

local function toggle(world, label)
	world:click(world:settingCheckbox("Map & Quests", label))
	world:closeTinyTweaks()
end

local ROOM = 3 * QUEST + MORE

test("given_quests_that_dont_fit_when_the_wheel_turns_then_the_list_moves_a_quest_at_a_time_and_stops_at_its_ends", function()
	-- Given
	local world = trackerWorld(SIX, ROOM)
	assertRows(world, { "One", "Two", "Three", "3 more" })
	-- When / Then
	A.truthy(wheel(world, -1))
	assertRows(world, { "1 more", "Two", "Three", "3 more" })
	wheel(world, -1)
	assertRows(world, { "2 more", "Three", "Four", "2 more" })
	-- When / Then: past the end
	for _ = 1, 5 do
		wheel(world, -1)
	end
	assertRows(world, { "3 more", "Four", "Five", "Six" })
	wheel(world, 1)
	assertRows(world, { "2 more", "Three", "Four", "2 more" })
	-- When / Then: past the start
	for _ = 1, 5 do
		wheel(world, 1)
	end
	assertRows(world, { "One", "Two", "Three", "3 more" })
end)

test("given_quests_that_dont_fit_when_they_show_then_the_line_with_their_number_has_smaller_text_than_the_quests", function()
	-- Given / When
	local world = trackerWorld(SIX, ROOM)
	-- Then
	local lines = H.zoneHeaders(world, world.G.QuestObjectiveTracker)
	A.eq(#lines, 1)
	local text = world:findKind(lines[1], "FontString")
	A.eq(world.ws[text].text, "3 more")
	A.truthy(text:GetTextScale() < 1, "the text is smaller")
end)

test("given_a_new_install_when_quests_dont_fit_then_they_scroll_and_nothing_is_stored", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:enterWorld(SIX)
	world.ws[world.tracker].height = HEADERS + ROOM
	layOutAgain(world)
	layOutAgain(world)
	-- When
	wheel(world, -10)
	-- Then
	local rows = rowsOf(world)
	A.truthy(rows[3]:find("more", 1, true), "there are quests above")
	A.truthy(checkbox(world):GetChecked())
	A.isNil(world:saved().questTracker)
end)

test("given_quests_that_all_fit_when_shown_then_the_tracker_is_blizzards_and_the_wheel_is_the_cameras", function()
	-- Given
	local reference = wow.new()
	reference:loadBlizzardAddon("Blizzard_ObjectiveTracker")
	reference:enterWorld(SIX)
	reference.ws[reference.tracker].height = HEADERS + 6 * QUEST
	layOutAgain(reference)
	-- When
	local world = trackerWorld(SIX, 6 * QUEST)
	-- Then
	A.eq(H.trackerRows(world), H.trackerRows(reference))
	A.eq(world:trackerBottom(), reference:trackerBottom())
	A.falsy(wheel(world, -1))
end)

test("given_quests_that_dont_fit_when_the_lines_are_clicked_then_the_list_moves_by_what_shows", function()
	-- Given
	local world = trackerWorld(SIX, ROOM)
	-- When / Then
	clickRow(world, "3 more")
	assertRows(world, { "3 more", "Four", "Five", "Six" })
	clickRow(world, "3 more")
	assertRows(world, { "1 more", "Two", "Three", "3 more" })
	clickRow(world, "1 more")
	assertRows(world, { "One", "Two", "Three", "3 more" })
end)

test("given_a_scrolled_list_when_the_game_lays_out_again_then_it_stays_and_when_quests_leave_it_follows", function()
	-- Given
	local world = trackerWorld(SIX, ROOM)
	wheel(world, -1)
	wheel(world, -1)
	-- When / Then
	layOutAgain(world)
	assertRows(world, { "2 more", "Three", "Four", "2 more" })
	-- When / Then: the end of the list comes closer
	world:changeQuest(world.G.QuestObjectiveTracker, "Six", nil)
	world:nextFrame()
	assertRows(world, { "2 more", "Three", "Four", "Five" })
	-- When / Then: everything fits
	world:changeQuest(world.G.QuestObjectiveTracker, "Five", nil)
	world:changeQuest(world.G.QuestObjectiveTracker, "Four", nil)
	world:nextFrame()
	assertRows(world, { "One", "Two", "Three" })
	A.falsy(wheel(world, -1))
end)

test("given_a_scrolled_list_when_the_tracker_gets_taller_and_shorter_then_the_quests_that_fit_show", function()
	-- Given
	local world = trackerWorld(SIX, ROOM)
	for _ = 1, 3 do
		wheel(world, -1)
	end
	-- When / Then
	world:resizeTracker(HEADERS + 6 * QUEST)
	world:nextFrame()
	assertRows(world, { "One", "Two", "Three", "Four", "Five", "Six" })
	-- When / Then
	world:resizeTracker(HEADERS + ROOM)
	world:nextFrame()
	assertRows(world, { "One", "Two", "Three", "3 more" })
end)

test("given_a_quest_too_long_for_the_room_left_when_scrolled_then_it_isnt_skipped_and_has_its_own_height", function()
	-- Given
	local world = trackerWorld({ quest("One"), quest("Long", nil, 90), quest("Three"), quest("Four") }, ROOM)
	assertRows(world, { "One", "3 more" })
	-- When
	wheel(world, -1)
	-- Then
	assertRows(world, { "1 more", "Long", "2 more" })
	local rows = H.trackerRows(world)
	A.near(rows[4][3] - rows[4][2], 90, 0.01)
end)

test("given_room_for_no_quest_when_the_wheel_turns_then_nothing_is_past_the_trackers_end_and_nothing_fails", function()
	-- Given
	local world = trackerWorld({ quest("Long", nil, 300), quest("Two"), quest("Three") }, QUEST + MORE)
	assertRows(world, { "3 more" })
	-- When / Then
	wheel(world, -1)
	assertRows(world, { "1 more", "2 more" })
	wheel(world, -1)
	assertRows(world, { "2 more", "Three" })
end)

-- Grouped by zone ------------------------------------------------------------------------------------

local ZONE = 20 + 10 -- a zone's name, with the gap above it

test("given_grouped_quests_that_dont_fit_when_the_wheel_turns_then_a_zones_name_goes_and_comes_with_its_first_quest", function()
	-- Given
	local world = trackerWorld(ZONED, ZONE + 2 * QUEST + MORE, { zones = true })
	assertRows(world, { "Elwynn Forest", "Kobolds", "Candles", "2 more" })
	-- When / Then
	wheel(world, -1)
	assertRows(world, { "1 more", "Candles", "2 more" })
	wheel(world, -1)
	assertRows(world, { "2 more", "Westfall", "Wolves", "Bandanas" })
	-- When / Then
	wheel(world, 1)
	wheel(world, 1)
	assertRows(world, { "Elwynn Forest", "Kobolds", "Candles", "2 more" })
end)

test("given_a_collapsed_zone_when_it_is_scrolled_out_of_sight_then_its_quests_count_and_when_clicked_it_expands", function()
	-- Given
	local quests = { quest("One", "A"), quest("Two", "B"), quest("Three", "B"), quest("Four", "C"), quest("Five", "C") }
	local world = trackerWorld(quests, 2 * ZONE + QUEST + MORE, { zones = true, collapsed = { B = true } })
	assertRows(world, { "A", "One", "B", "2 more" })
	-- When / Then
	wheel(world, -1)
	assertRows(world, { "1 more", "B", "2 more" })
	-- When / Then
	clickRow(world, "B")
	assertRows(world, { "1 more", "B", "Two", "3 more" })
end)

test("given_a_scrolled_grouped_list_when_grouping_is_turned_off_and_on_then_no_zone_is_left_behind", function()
	-- Given
	local world = trackerWorld(ZONED, 3 * QUEST + MORE, { zones = true })
	-- When / Then
	toggle(world, "Group quests by zone")
	assertRows(world, { "Wolves", "Kobolds", "Bandanas", "1 more" })
	toggle(world, "Group quests by zone")
	assertRows(world, { "Elwynn Forest", "Kobolds", "Candles", "2 more" })
end)

-- With the tracker's other parts ---------------------------------------------------------------------

test("given_a_scrolled_list_when_a_quest_popup_shows_then_it_stays_above_the_list", function()
	-- Given
	local world = trackerWorld(SIX, 78 + ROOM)
	-- When
	world:showQuestPopup("A Threat Within")
	world:nextFrame()
	world:nextFrame()
	world:nextFrame()
	wheel(world, -1)
	-- Then
	assertRows(world, { "A Threat Within", "1 more", "Two", "Three", "3 more" })
end)

test("given_a_full_tracker_when_a_quest_is_turned_in_then_it_stays_in_the_list_during_its_animation", function()
	-- Given
	local world = trackerWorld(SIX, ROOM)
	-- When / Then
	world:turnInQuest("Two")
	world:nextFrame()
	assertRows(world, { "One", "Two", "Three", "3 more" })
	world:endTurnIn("Two")
	world:nextFrame()
	assertRows(world, { "One", "Three", "Four", "2 more" })
end)

test("given_a_scrolled_list_when_the_section_is_collapsed_and_expanded_then_the_wheel_is_the_cameras_meanwhile", function()
	-- Given
	local world = trackerWorld(SIX, ROOM)
	-- When / Then
	world:toggleTrackerSection(world.G.QuestObjectiveTracker)
	world:nextFrame()
	A.eq(rowsOf(world), { "All Objectives", "Quests" })
	A.falsy(wheel(world, -1))
	-- When / Then
	world:toggleTrackerSection(world.G.QuestObjectiveTracker)
	world:nextFrame()
	assertRows(world, { "One", "Two", "Three", "3 more" })
end)

test("given_scrolling_quests_when_compact_is_turned_on_and_off_then_the_list_stays_in_place", function()
	-- Given
	local quests = { quest("One"), { "Two", complete = true, lines = { { "QuestComplete", "Ready for turn-in" } } },
		quest("Three"), quest("Four"), quest("Five"), quest("Six") }
	local world = trackerWorld(quests, 2 * QUEST + 2 * MORE)
	wheel(world, -1)
	for _ = 1, 2 do
		-- When / Then: the shorter completed quest leaves room, but not for another one
		toggle(world, "Compact quest tracker")
		toggle(world, "Compact completed quests")
		assertRows(world, { "1 more", "Two", "Three", "3 more" })
		-- When / Then
		toggle(world, "Compact completed quests")
		toggle(world, "Compact quest tracker")
		assertRows(world, { "1 more", "Two", "Three", "3 more" })
	end
end)

-- The setting ----------------------------------------------------------------------------------------

test("given_scrolling_off_when_it_is_turned_on_then_the_quests_left_out_can_be_scrolled_to_from_the_next_layout", function()
	-- Given
	local world = trackerWorld(SIX, ROOM, { scroll = false })
	assertRows(world, { "One", "Two", "Three" })
	A.falsy(wheel(world, -1))
	-- When
	toggle(world, LABEL)
	layOutAgain(world)
	-- Then
	assertRows(world, { "One", "Two", "Three", "3 more" })
	A.eq(world:saved().questTracker, { compact = false, completed = false, count = false })
end)

test("given_a_scrolled_list_when_scrolling_is_turned_off_then_the_tracker_is_blizzards_from_the_next_layout", function()
	-- Given
	local world, reference = trackerWorld(SIX, ROOM), trackerWorld(SIX, ROOM, { scroll = false })
	wheel(world, -1)
	-- When
	toggle(world, LABEL)
	-- Then
	A.falsy(wheel(world, -1))
	layOutAgain(world)
	A.eq(H.trackerRows(world), H.trackerRows(reference))
	A.eq(world:trackerBottom(), reference:trackerBottom())
end)

test("given_a_scrolled_grouped_list_when_scrolling_is_turned_off_then_the_quests_that_fit_show_at_once", function()
	-- Given
	local world = trackerWorld(ZONED, ZONE + 2 * QUEST + MORE, { zones = true })
	wheel(world, -1)
	-- When
	toggle(world, LABEL)
	-- Then
	assertRows(world, { "Elwynn Forest", "Kobolds", "Candles" })
end)

test("given_the_settings_window_when_hovering_scrolling_then_it_mentions_the_mouse_wheel", function()
	-- Given
	local world = trackerWorld(SIX, ROOM)
	-- When
	local tooltip = world:hover(checkbox(world))
	-- Then
	A.eq(tooltip[1], LABEL)
	A.truthy(tooltip[2]:find("mouse wheel", 1, true))
end)

test("given_a_client_that_does_not_tell_the_tracked_quests_when_loaded_then_there_is_no_setting_and_no_scrolling", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff({ questTracker = { compact = false, completed = false, count = false } }) })
	rawset(world.G.C_QuestLog, "GetNumQuestWatches", nil)
	-- When
	world:loadAddon()
	world:enterWorld(SIX)
	-- Then
	A.isNil(world:findText(world:openTinyTweaks("Map & Quests"), LABEL))
	A.falsy(wheel(world, -1))
end)
