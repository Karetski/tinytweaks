-- QuestTracker: a compact quest tracker, with smaller headers and the room they free taken back.

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.QuestTracker.helpers")

local LABEL = "Compact quest tracker"

local function setup(opts)
	opts = opts or {}
	local world = wow.new({ saved = opts.saved or wow.featuresOff() })
	world:loadAddon()
	world:enterWorld()
	return world
end

local function reload(world)
	return setup({ saved = { TinyTweaksDB = wow.deepcopy(world:saved()) } })
end

-- The same client without TinyTweaks: Blizzard's own layout, to compare against.
local function blizzardOnly()
	local world = wow.new()
	world:loadBlizzardAddon("Blizzard_ObjectiveTracker")
	world:enterWorld()
	return world
end

local function checkbox(world)
	return world:findKind(world:settingRow("Map & Quests", LABEL), "CheckButton")
end

local function setCompact(world, on)
	local box = checkbox(world)
	if box:GetChecked() ~= on then
		world:click(box)
	end
	world:closeTinyTweaks()
end

local CAMPAIGN = { name = "CampaignQuestObjectiveTracker", header = "Campaign", uiOrder = 3,
	quests = { { "The Call", 30 } } }
local ACHIEVEMENTS = { name = "AchievementObjectiveTracker", header = "Achievements", uiOrder = 9,
	quests = { { "Explore Elwynn", 30 }, { "Fishing", 44 } } }

-- Runs the same Blizzard-side steps in each world.
local function both(worlds, fn)
	for _, world in ipairs(worlds) do
		fn(world)
	end
end

local function isHeader(text)
	return text == "All Objectives" or text == "Quests" or text == "Campaign" or text == "Achievements"
		or text == "Scenario"
end

local function round(v)
	return math.floor(v * 100 + 0.5) / 100
end

-- What a compact layout keeps from Blizzard's: the texts in order, the height of each quest, and the
-- gap above each row (the space Blizzard keeps between them).
local function shape(rows)
	local texts, quests, gaps = {}, {}, {}
	for i, row in ipairs(rows) do
		texts[i] = row[1]
		if not isHeader(row[1]) then
			quests[#quests + 1] = round(row[3] - row[2])
		end
		gaps[i] = i == 1 and row[2] or round(row[2] - rows[i - 1][3])
	end
	return { texts = texts, quests = quests, gaps = gaps }
end

-- How much shorter the headers are than Blizzard's, in total.
local function headerSavings(rows, blizzardRows)
	local saved = 0
	for i, row in ipairs(rows) do
		local blizzard = blizzardRows[i]
		if isHeader(row[1]) then
			saved = saved + (blizzard[3] - blizzard[2]) - (row[3] - row[2])
		end
	end
	return saved
end

-- Compact rows: the same rows with the same quests and the same gaps between them, every header
-- clearly smaller.
local function assertCompactRows(world, reference)
	local rows, blizzardRows = H.trackerRows(world), H.trackerRows(reference)
	A.eq(shape(rows), shape(blizzardRows))
	for i, row in ipairs(rows) do
		if isHeader(row[1]) then
			local blizzard = blizzardRows[i]
			A.truthy(row[3] - row[2] <= 0.75 * (blizzard[3] - blizzard[2]), row[1] .. " header is smaller")
		end
	end
end

-- Compact: compact rows, and the tracker shorter by exactly what the headers gave up.
local function assertCompact(world, reference)
	assertCompactRows(world, reference)
	local rows, blizzardRows = H.trackerRows(world), H.trackerRows(reference)
	A.near(world:trackerBottom(), reference:trackerBottom() - headerSavings(rows, blizzardRows), 0.01,
		"the tracker ends higher by what the headers saved")
end

local function assertBlizzards(world, reference)
	A.eq(H.trackerRows(world), H.trackerRows(reference))
	A.eq(world:trackerBottom(), reference:trackerBottom())
end

-- Off and on by default -------------------------------------------------------------------------------

test("given_everything_off_when_the_tracker_lays_out_then_it_is_blizzards_and_untouched", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	-- When
	both({ world, reference }, function(w)
		w:addTrackerModule(CAMPAIGN)
		w:trackQuest(w.tracker.modules[1], "Lost Letters", 30)
		w:nextFrame()
	end)
	-- Then
	assertBlizzards(world, reference)
	A.falsy(checkbox(world):GetChecked())
	for _, module in ipairs(world.tracker.modules) do
		A.eq(world:calls(module.Header, "SetScale"), 0)
	end
	A.eq(world:calls(world.tracker.Header, "SetScale"), 0)
end)

test("given_a_new_install_when_the_tracker_lays_out_then_it_is_compact_and_nothing_is_stored", function()
	-- Given / When
	local world, reference = setup({ saved = {} }), blizzardOnly()
	-- Then
	assertCompact(world, reference)
	A.truthy(checkbox(world):GetChecked())
	A.isNil(world:saved().questTracker)
end)

-- Turning it on and off -------------------------------------------------------------------------

test("given_the_tracker_shown_when_compact_is_turned_on_then_it_is_compact_at_once", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	-- When
	setCompact(world, true)
	-- Then
	assertCompact(world, reference)
	A.eq(world:saved().questTracker, { completed = false, count = false, scroll = false })
end)

test("given_compact_on_when_it_is_turned_off_then_the_tracker_is_blizzards_again_at_once_and_after_a_layout", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	setCompact(world, true)
	-- When
	setCompact(world, false)
	-- Then
	assertBlizzards(world, reference)
	A.eq(world:saved().questTracker, { compact = false, completed = false, count = false, scroll = false })
	both({ world, reference }, function(w)
		w:trackQuest(w.tracker.modules[1], "Lost Letters", 30)
		w:nextFrame()
	end)
	assertBlizzards(world, reference)
end)

test("given_compact_on_when_the_game_reloads_and_the_player_enters_the_world_then_the_tracker_is_compact_from_the_start", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	setCompact(world, true)
	-- When
	world = reload(world)
	-- Then
	assertCompact(world, reference)
	A.truthy(checkbox(world):GetChecked())
end)

-- Blizzard laying out again ----------------------------------------------------------------------

test("given_compact_on_when_quests_change_in_one_section_of_several_then_the_tracker_stays_compact", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	both({ world, reference }, function(w)
		w:addTrackerModule(CAMPAIGN)
		w:nextFrame()
	end)
	setCompact(world, true)
	-- When: only the Quests section lays out again; Campaign is clean and keeps its height
	both({ world, reference }, function(w)
		w:trackQuest(w.G.QuestObjectiveTracker, "Lost Letters", 30)
		w:nextFrame()
	end)
	-- Then
	assertCompact(world, reference)
end)

test("given_compact_on_when_a_section_is_added_above_the_first_then_both_headers_are_compact", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	setCompact(world, true)
	-- When
	both({ world, reference }, function(w)
		w:addTrackerModule(CAMPAIGN)
		w:addTrackerModule(ACHIEVEMENTS)
		w:nextFrame()
	end)
	-- Then
	assertCompact(world, reference)
	A.eq(shape(H.trackerRows(world)).texts, { "All Objectives", "Campaign", "The Call", "Quests", "A Fine Mess",
		"Into the Woods", "Achievements", "Explore Elwynn", "Fishing" })
end)

test("given_compact_on_when_a_section_is_collapsed_and_expanded_then_the_tracker_stays_compact", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	both({ world, reference }, function(w)
		w:addTrackerModule(ACHIEVEMENTS)
		w:nextFrame()
	end)
	setCompact(world, true)
	-- When
	both({ world, reference }, function(w)
		w:toggleTrackerSection(w.G.QuestObjectiveTracker)
		w:nextFrame()
	end)
	-- Then
	assertCompact(world, reference)
	both({ world, reference }, function(w)
		w:toggleTrackerSection(w.G.QuestObjectiveTracker)
		w:nextFrame()
	end)
	assertCompact(world, reference)
end)

test("given_compact_on_when_the_whole_tracker_is_collapsed_and_expanded_then_it_stays_compact", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	setCompact(world, true)
	-- When
	both({ world, reference }, function(w)
		w:toggleTracker()
	end)
	-- Then: only the header shows; Blizzard still ends the background at its hidden sections
	assertCompactRows(world, reference)
	both({ world, reference }, function(w)
		w:toggleTracker()
	end)
	assertCompact(world, reference)
end)

test("given_compact_on_when_something_needs_room_above_the_tracker_then_its_header_stays_where_blizzard_puts_it", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	setCompact(world, true)
	-- When
	both({ world, reference }, function(w)
		w:setTrackerTopPadding(20)
		w:nextFrame()
	end)
	-- Then
	A.eq(H.trackerRows(world)[1][2], 20)
	assertCompact(world, reference)
end)

test("given_compact_on_when_a_section_places_its_header_in_from_the_left_then_it_keeps_that_offset", function()
	-- Given
	local world = setup()
	setCompact(world, true)
	-- When
	local scenario = world:addTrackerModule({ name = "ScenarioObjectiveTracker", header = "Scenario", uiOrder = 1,
		headerAnchor = { 20, 0 }, quests = { { "Stage 1", 60 } } })
	world:nextFrame()
	-- Then
	local header = scenario.Header
	local _, _, _, x = header:GetPoint(1)
	A.near(x * header:GetScale(), 20, 0.001, "the header's left offset, as the player sees it")
end)

-- Completed quests ---------------------------------------------------------------------------------

local COMPLETED_LABEL = "Compact completed quests"
local READY = { "Lost Letters", complete = true, lines = { { "QuestComplete", "Ready for turn-in" } } }
local UNFINISHED = { "Lost Letters", 32 }
local TITLE = 14 -- the height of a one-line title

local function completedCheckbox(world)
	return world:settingCheckbox("Map & Quests", COMPLETED_LABEL)
end

-- A world with these quests, compact on, and compact completed quests on unless told otherwise.
local function completedWorld(quests, completedOff)
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	world:enterWorld(quests)
	setCompact(world, true)
	if not completedOff then
		world:click(completedCheckbox(world))
		world:closeTinyTweaks()
	end
	return world
end

-- Where the tracker ends without TinyTweaks, with these quests.
local function blizzardOnlyBottom(quests)
	local world = wow.new()
	world:loadBlizzardAddon("Blizzard_ObjectiveTracker")
	world:enterWorld(quests)
	return world:trackerBottom()
end

-- The same quests with only the headers compact, to compare against.
local function headersOnly(quests)
	return completedWorld(quests, true)
end

local function rowOf(world, title)
	for _, row in ipairs(H.trackerRows(world)) do
		if row[1] == title then
			return row
		end
	end
	return nil
end

local function questHeight(world, title)
	local row = rowOf(world, title)
	return round(row[3] - row[2])
end

-- Every gap between rows is Blizzard's, and the tracker ends higher by `saved`.
local function assertShorterBy(world, reference, saved)
	A.eq(shape(H.trackerRows(world)).gaps, shape(H.trackerRows(reference)).gaps)
	A.near(world:trackerBottom(), reference:trackerBottom() - saved, 0.01, "the tracker ends higher")
end

test("given_compact_on_when_completed_quests_is_not_turned_on_then_a_completed_quest_keeps_its_line", function()
	-- Given / When
	local world = headersOnly({ READY })
	-- Then
	A.eq(world:questLines("Lost Letters"), { "Ready for turn-in" })
	A.eq(questHeight(world, "Lost Letters"), 32)
	A.falsy(completedCheckbox(world):GetChecked())
	A.eq(world:saved().questTracker, { completed = false, count = false, scroll = false })
end)

test("given_a_completed_quest_between_others_when_completed_quests_is_turned_on_then_only_its_title_is_left_and_the_rest_moves_up", function()
	-- Given
	local quests = { { "A Fine Mess", 30 }, READY, { "Into the Woods", 44 } }
	-- When
	local world, reference = completedWorld(quests), headersOnly(quests)
	-- Then
	A.eq(world:questLines("Lost Letters"), {})
	A.eq(questHeight(world, "Lost Letters"), TITLE)
	A.eq(questHeight(world, "A Fine Mess"), 30)
	A.eq(questHeight(world, "Into the Woods"), 44)
	assertShorterBy(world, reference, 18)
	A.eq(world:saved().questTracker, { count = false, scroll = false })
end)

test("given_completed_quests_compact_when_the_game_reloads_then_they_are_compact_from_the_start", function()
	-- Given
	local world, reference = completedWorld({ READY }), headersOnly({ READY })
	local saved = wow.deepcopy(world:saved())
	-- When
	world = wow.new({ saved = { TinyTweaksDB = saved } })
	world:loadAddon()
	world:enterWorld({ READY })
	-- Then
	A.eq(world:questLines("Lost Letters"), {})
	assertShorterBy(world, reference, 18)
end)

test("given_completed_quests_compact_when_it_is_turned_off_then_their_lines_and_heights_are_blizzards_at_once", function()
	-- Given
	local world, reference = completedWorld({ READY, { "A Fine Mess", 30 } }), headersOnly({ READY, { "A Fine Mess", 30 } })
	-- When
	world:click(completedCheckbox(world))
	-- Then
	A.eq(world:questLines("Lost Letters"), { "Ready for turn-in" })
	assertBlizzards(world, reference)
	A.eq(world:saved().questTracker, { completed = false, count = false, scroll = false })
end)

test("given_completed_quests_compact_when_the_whole_feature_is_turned_off_and_on_then_blizzards_tracker_returns_and_the_choice_is_kept", function()
	-- Given
	local world = completedWorld({ READY })
	local blizzard = wow.new()
	blizzard:loadBlizzardAddon("Blizzard_ObjectiveTracker")
	blizzard:enterWorld({ READY })
	-- When
	setCompact(world, false)
	-- Then
	assertBlizzards(world, blizzard)
	A.eq(world:questLines("Lost Letters"), { "Ready for turn-in" })
	-- When
	setCompact(world, true)
	-- Then
	A.eq(world:questLines("Lost Letters"), {})
	assertShorterBy(world, headersOnly({ READY }), 18)
end)

test("given_completed_quests_compact_when_a_quest_is_completed_then_its_finished_objectives_fade_before_it_is_compact", function()
	-- Given
	local world = completedWorld({ UNFINISHED })
	-- When: complete, with the objective still playing its animation
	world:changeQuest(world.G.QuestObjectiveTracker, "Lost Letters", { "Lost Letters", complete = true,
		lines = { { 1, "8/8 Letters" }, { "QuestComplete", "Ready for turn-in" } } })
	world:nextFrame()
	-- Then
	A.eq(world:questLines("Lost Letters"), { "8/8 Letters", "Ready for turn-in" })
	-- When: the animation is over
	world:changeQuest(world.G.QuestObjectiveTracker, "Lost Letters", READY)
	world:nextFrame()
	-- Then
	A.eq(world:questLines("Lost Letters"), {})
	A.eq(questHeight(world, "Lost Letters"), TITLE)
end)

test("given_a_compact_completed_quest_with_directions_when_it_becomes_unfinished_then_its_lines_show_again", function()
	-- Given
	local world = completedWorld({ { "Lost Letters", complete = true, lines = { { "Waypoint", "Go to Goldshire" } } } })
	A.eq(world:questLines("Lost Letters"), {})
	-- When: the same directions line stays in use, now above an objective
	world:changeQuest(world.G.QuestObjectiveTracker, "Lost Letters",
		{ "Lost Letters", lines = { { "Waypoint", "Go to Goldshire" }, { 1, "7/8 Letters" } } })
	world:nextFrame()
	-- Then
	A.eq(world:questLines("Lost Letters"), { "7/8 Letters", "Go to Goldshire" })
	A.eq(questHeight(world, "Lost Letters"), 50)
end)

test("given_a_compact_completed_quest_when_it_is_turned_in_and_another_takes_its_place_then_the_new_one_shows_its_lines", function()
	-- Given
	local world, reference = completedWorld({ READY }), headersOnly({ READY })
	-- When
	both({ world, reference }, function(w)
		w:changeQuest(w.G.QuestObjectiveTracker, "Lost Letters", nil)
		w:nextFrame()
		w:trackQuest(w.G.QuestObjectiveTracker, "A Fine Mess", 30)
		w:nextFrame()
	end)
	-- Then
	A.eq(world:questLines("A Fine Mess"), { "0/1 objective" })
	assertShorterBy(world, reference, 0)
end)

test("given_a_completed_quest_that_a_click_completes_when_compact_then_it_keeps_the_lines_that_say_so", function()
	-- Given / When
	local world = completedWorld({ { "Lost Letters", complete = true,
		lines = { { "QuestComplete", "Quest complete!" }, { "ClickComplete", "Click to complete" } } } })
	-- Then
	A.eq(world:questLines("Lost Letters"), { "Click to complete", "Quest complete!" })
end)

test("given_quest_icons_are_off_when_completed_quests_is_on_then_the_line_stays_since_nothing_else_says_it_is_complete", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	world.cvars.questPOI = "0"
	-- When
	world:enterWorld({ READY })
	setCompact(world, true)
	world:click(completedCheckbox(world))
	-- Then
	A.eq(world:questLines("Lost Letters"), { "Ready for turn-in" })
end)

test("given_a_completed_quest_with_an_item_button_when_compact_then_it_stays_as_tall_as_the_button", function()
	-- Given / When
	local world = completedWorld({ { "Lost Letters", complete = true, itemButton = 26, lines = READY.lines } })
	-- Then
	A.eq(world:questLines("Lost Letters"), {})
	A.eq(questHeight(world, "Lost Letters"), 26)
end)

test("given_completed_quests_compact_when_the_section_is_collapsed_and_expanded_then_it_keeps_blizzards_gaps", function()
	-- Given
	local world, reference = completedWorld({ READY, { "A Fine Mess", 30 } }), headersOnly({ READY, { "A Fine Mess", 30 } })
	for _, saved in ipairs({ 0, 18 }) do
		-- When: collapsed, then expanded
		both({ world, reference }, function(w)
			w:toggleTrackerSection(w.G.QuestObjectiveTracker)
			w:nextFrame()
		end)
		-- Then
		assertShorterBy(world, reference, saved)
	end
end)

-- Fitting more quests -------------------------------------------------------------------------------

local function readyQuest(title)
	return { title, complete = true, lines = { { "QuestComplete", "Ready for turn-in" } } }
end

-- Three completed quests and an unfinished one, in a tracker with room for all of them only once the
-- game counts the completed ones as compact.
local CROWDED = { readyQuest("Lost Letters"), readyQuest("Red Bandanas"), readyQuest("Wolf Pelts"), { "A Fine Mess", 32 } }
local CROWDED_HEIGHT = 200

local function layOutAgain(world)
	world:changeQuest(world.G.QuestObjectiveTracker, "none", nil)
	world:nextFrame()
end

local function crowd(world)
	world.ws[world.tracker].height = CROWDED_HEIGHT
	layOutAgain(world)
	layOutAgain(world)
end

test("given_a_crowded_tracker_when_completed_quests_are_compact_then_the_game_lists_the_quest_it_left_out", function()
	-- Given
	local world, reference = completedWorld(CROWDED), headersOnly(CROWDED)
	-- When
	both({ world, reference }, crowd)
	-- Then
	A.isNil(rowOf(reference, "A Fine Mess"))
	A.truthy(rowOf(world, "A Fine Mess"), "the last quest fits now")
	A.eq(questHeight(world, "Lost Letters"), TITLE)
	A.eq(questHeight(world, "A Fine Mess"), 32)
	A.truthy(world:trackerBottom() <= CROWDED_HEIGHT + 10, "the quests stay within the tracker")
end)

test("given_a_crowded_tracker_when_compact_is_turned_off_and_on_between_layouts_then_every_height_is_right", function()
	-- Given
	local world, reference = completedWorld({ READY, { "A Fine Mess", 32 } }), headersOnly({ READY, { "A Fine Mess", 32 } })
	both({ world, reference }, layOutAgain)
	for _ = 1, 2 do
		-- When / Then: completed quests off, then on
		world:click(completedCheckbox(world))
		assertBlizzards(world, reference)
		world:click(completedCheckbox(world))
		assertShorterBy(world, reference, 18)
		-- When / Then: everything off, then on
		setCompact(world, false)
		A.eq(questHeight(world, "Lost Letters"), 32)
		A.near(world:trackerBottom(), blizzardOnlyBottom({ READY, { "A Fine Mess", 32 } }), 0.01)
		setCompact(world, true)
		assertShorterBy(world, reference, 18)
	end
end)

test("given_everything_was_turned_off_when_the_game_lays_out_before_it_is_turned_on_again_then_the_heights_are_right", function()
	-- Given
	local world, reference = completedWorld({ READY }), headersOnly({ READY })
	both({ world, reference }, layOutAgain)
	setCompact(world, false)
	-- When
	layOutAgain(world)
	setCompact(world, true)
	-- Then
	assertShorterBy(world, reference, 18)
end)

test("given_a_quest_with_an_item_button_when_the_game_counts_its_height_then_the_button_has_its_room", function()
	-- Given
	local world = completedWorld({ { "Lost Letters", complete = true, itemButton = 26, lines = READY.lines } })
	-- When
	layOutAgain(world)
	-- Then
	A.eq(questHeight(world, "Lost Letters"), 26)
	A.near(world.G.QuestObjectiveTracker.blocks[1].height, 26, 0.01, "the height the game counts")
end)

test("given_directions_on_a_completed_quest_when_it_becomes_unfinished_after_several_layouts_then_the_line_has_its_height", function()
	-- Given
	local world = completedWorld({ { "Lost Letters", complete = true, lines = { { "Waypoint", "Go to Goldshire" } } } })
	layOutAgain(world)
	layOutAgain(world)
	A.near(world.G.QuestObjectiveTracker.blocks[1].height, TITLE + 4 + 1, 0.01, "counted as compact, with a pixel for its line")
	-- When
	world:changeQuest(world.G.QuestObjectiveTracker, "Lost Letters",
		{ "Lost Letters", lines = { { "Waypoint", "Go to Goldshire" }, { 1, "7/8 Letters" } } })
	world:nextFrame()
	-- Then
	A.eq(world:questLines("Lost Letters"), { "7/8 Letters", "Go to Goldshire" })
	A.near(questHeight(world, "Lost Letters"), 50, 0.01)
end)

-- Blizzard reuses the blocks of quests it no longer shows, so what one gave up mustn't outlive it.
test("given_a_collapsed_section_when_completed_quests_is_turned_off_and_it_expands_then_the_section_is_full_height", function()
	-- Given
	local world, reference = completedWorld({ READY }), headersOnly({ READY })
	local function toggleSection(w)
		w:toggleTrackerSection(w.G.QuestObjectiveTracker)
		w:nextFrame()
	end
	both({ world, reference }, toggleSection)
	-- When
	world:click(completedCheckbox(world))
	both({ world, reference }, toggleSection)
	-- Then
	assertBlizzards(world, reference)
end)

test("given_a_turned_in_quest_when_completed_quests_is_turned_off_and_another_is_tracked_then_the_section_is_full_height", function()
	-- Given
	local world, reference = completedWorld({ READY }), headersOnly({ READY })
	both({ world, reference }, function(w)
		w:changeQuest(w.G.QuestObjectiveTracker, "Lost Letters", nil)
		w:nextFrame()
	end)
	-- When
	world:click(completedCheckbox(world))
	both({ world, reference }, function(w)
		w:trackQuest(w.G.QuestObjectiveTracker, "A Fine Mess", 30)
		w:nextFrame()
	end)
	-- Then
	assertBlizzards(world, reference)
end)

test("given_compact_off_when_hovering_completed_quests_then_it_is_disabled_and_says_why", function()
	-- Given
	local world = setup()
	-- When
	local box = completedCheckbox(world)
	local tooltip = world:hover(box)
	-- Then
	A.falsy(box:IsEnabled())
	A.eq(tooltip[1], COMPLETED_LABEL)
	A.truthy(tooltip[2]:find("title", 1, true), "says only the title is left")
	A.truthy(tooltip[3]:find(LABEL, 1, true), "names the setting to turn on first")
end)

-- Quest count ----------------------------------------------------------------------------------------

local COUNT_LABEL = "Show quest count"

local function countOn(world)
	world:click(world:settingCheckbox("Map & Quests", COUNT_LABEL))
	world:closeTinyTweaks()
end

local function countText(world)
	local shown = H.addonHeaderText(world, world.G.QuestObjectiveTracker.Header)
	return shown and shown.text
end

test("given_the_count_off_when_quests_change_then_no_count_is_shown", function()
	-- Given
	local world = setup()
	-- When
	world:setQuestLogCount(12)
	-- Then
	A.isNil(countText(world))
	A.falsy(world:settingCheckbox("Map & Quests", COUNT_LABEL):GetChecked())
end)

test("given_a_new_install_when_quests_change_then_the_count_shows", function()
	-- Given
	local world = setup({ saved = {} })
	-- When
	world:setQuestLogCount(12)
	-- Then
	A.eq(countText(world), "12/40")
end)

test("given_quests_in_the_log_when_the_count_is_turned_on_then_the_quests_header_shows_it_at_once_and_follows_changes", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	world:setQuestLogCount(12)
	local campaign = world:addTrackerModule(CAMPAIGN)
	reference:addTrackerModule(CAMPAIGN)
	both({ world, reference }, world.nextFrame)
	-- When
	countOn(world)
	-- Then
	A.eq(countText(world), "12/40")
	A.isNil(H.addonHeaderText(world, campaign.Header), "only the Quests header has it")
	assertBlizzards(world, reference)
	A.eq(world:saved().questTracker, { compact = false, completed = false, scroll = false })
	-- When
	world:setQuestLogCount(13)
	-- Then
	A.eq(countText(world), "13/40")
end)

test("given_the_count_on_when_the_log_fills_up_and_empties_then_it_is_red_only_while_full", function()
	-- Given
	local world = setup()
	countOn(world)
	local function color()
		return H.addonHeaderText(world, world.G.QuestObjectiveTracker.Header).color
	end
	for _, case in ipairs({ { 39, { 1, 1, 1 } }, { 40, { 1, 0.1, 0.1 } }, { 38, { 1, 1, 1 } } }) do
		-- When
		world:setQuestLogCount(case[1])
		-- Then
		local c = color()
		A.eq({ c[1], c[2], c[3] }, case[2])
	end
end)

test("given_the_count_on_when_the_game_reloads_then_it_shows_from_the_start_and_turning_it_off_removes_it", function()
	-- Given
	local world = setup()
	countOn(world)
	-- When
	world = reload(world)
	world:setQuestLogCount(5)
	-- Then
	A.eq(countText(world), "5/40")
	-- When
	world:click(world:settingCheckbox("Map & Quests", COUNT_LABEL))
	-- Then
	A.isNil(countText(world))
	A.eq(world:saved().questTracker, { compact = false, completed = false, count = false, scroll = false })
end)

test("given_the_count_on_when_compact_is_turned_on_and_off_then_the_count_stays", function()
	-- Given
	local world = setup()
	countOn(world)
	world:setQuestLogCount(7)
	for _, on in ipairs({ true, false }) do
		-- When
		setCompact(world, on)
		-- Then
		A.eq(countText(world), "7/40")
	end
	A.eq(world:saved().questTracker, { compact = false, completed = false, scroll = false })
end)

test("given_the_settings_window_when_hovering_the_quest_count_then_it_says_what_it_counts", function()
	-- Given
	local world = setup()
	-- When
	local tooltip = world:hover(world:settingCheckbox("Map & Quests", COUNT_LABEL))
	-- Then
	A.eq(tooltip[1], COUNT_LABEL)
	A.truthy(tooltip[2]:find("quest log", 1, true), "mentions the quest log")
end)

test("given_a_client_that_does_not_tell_the_quest_limit_when_loaded_then_there_is_no_count_setting", function()
	-- Given
	local world = wow.new()
	rawset(world.G, "Constants", {})
	-- When
	world:loadAddon()
	world:enterWorld()
	-- Then
	local window = world:openTinyTweaks("Map & Quests")
	A.truthy(world:findText(window, LABEL), "the other tracker settings are there")
	A.isNil(world:findText(window, COUNT_LABEL))
end)

-- Quests grouped by zone -----------------------------------------------------------------------------

local ZONES_LABEL = "Group quests by zone"
local CURRENT_LABEL = "Current zone first"
local BLIZZARD_GAP = 10 -- between quests, and above the first
-- Tracked in the order the game lists them; the player is in Elwynn Forest.
local WOLVES = { "Wolves", 32, zone = "Westfall" }
local KOBOLDS = { "Kobolds", 46, zone = "Elwynn Forest" }
local BANDANAS = { "Red Bandanas", 32, zone = "Westfall" }
local CANDLES = { "Candles", 32, zone = "Elwynn Forest" }
local FISHING = { "Fishing", 32 } -- under no header in the quest log
local ZONED = { WOLVES, KOBOLDS, BANDANAS, CANDLES }

local function zonesCheckbox(world)
	return world:settingCheckbox("Map & Quests", ZONES_LABEL)
end

local function toggleZones(world)
	world:click(zonesCheckbox(world))
	world:closeTinyTweaks()
end

local function currentCheckbox(world)
	return world:settingCheckbox("Map & Quests", CURRENT_LABEL)
end

local function toggleCurrentFirst(world)
	world:click(currentCheckbox(world))
	world:closeTinyTweaks()
end

-- A world with these quests that a player left with this saved data (default: only grouping is on).
local function zonedWorld(quests, saved, atlases)
	local world = wow.new({ saved = saved
		or wow.featuresOff({ questTracker = { compact = false, completed = false, count = false, scroll = false, zones = true } }) })
	for atlas, info in pairs(atlases or {}) do
		world.atlases[atlas] = info
	end
	world:loadAddon()
	world:enterWorld(quests)
	return world
end

-- The same quests without TinyTweaks.
local function blizzardQuests(quests)
	local world = wow.new()
	world:loadBlizzardAddon("Blizzard_ObjectiveTracker")
	world:enterWorld(quests)
	return world
end

local function texts(world)
	local list = {}
	for i, row in ipairs(H.trackerRows(world)) do
		list[i] = row[1]
	end
	return list
end

-- The rows are these, each Blizzard's gap below the one before, and the tracker ends below the last.
local function assertRows(world, expected)
	local rows = H.trackerRows(world)
	A.eq(texts(world), expected)
	for i = 3, #rows do
		if rows[i][1] ~= "Campaign" and rows[i][1] ~= "Achievements" then
			A.near(rows[i][2] - rows[i - 1][3], BLIZZARD_GAP, 1, "the gap above " .. rows[i][1])
		end
	end
	A.near(world:trackerBottom(), rows[#rows][3] + 10, 1, "the tracker ends below its last row")
end

local function clickZone(world, zone)
	world:click(H.zoneHeader(world, world.G.QuestObjectiveTracker, zone))
end

local GROUPED = { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Candles", "Westfall", "Wolves", "Red Bandanas" }
local WESTFALL_FIRST = { "All Objectives", "Quests", "Westfall", "Wolves", "Red Bandanas", "Elwynn Forest", "Kobolds", "Candles" }

test("given_a_new_install_when_quests_are_tracked_then_they_arent_grouped", function()
	-- Given / When
	local world = zonedWorld(ZONED, {})
	-- Then
	A.eq(texts(world), { "All Objectives", "Quests", "Wolves", "Kobolds", "Red Bandanas", "Candles" })
	A.falsy(zonesCheckbox(world):GetChecked())
	A.isNil(world:saved().questTracker)
end)

test("given_quests_in_two_zones_when_grouping_is_turned_on_then_they_are_under_their_zones_at_once", function()
	-- Given
	local world = zonedWorld(ZONED, wow.featuresOff())
	-- When
	toggleZones(world)
	-- Then
	assertRows(world, GROUPED)
	A.eq(questHeight(world, "Kobolds"), 46)
	A.eq(world:saved().questTracker, { compact = false, completed = false, count = false, scroll = false, zones = true })
end)

test("given_grouping_on_when_the_game_lays_out_again_and_reloads_then_the_quests_stay_grouped", function()
	-- Given
	local world = zonedWorld(ZONED)
	assertRows(world, GROUPED)
	-- When / Then
	layOutAgain(world)
	layOutAgain(world)
	assertRows(world, GROUPED)
	-- When / Then
	assertRows(zonedWorld(ZONED, { TinyTweaksDB = wow.deepcopy(world:saved()) }), GROUPED)
end)

test("given_grouping_on_when_it_is_turned_off_then_the_tracker_is_blizzards_at_once_and_after_a_layout", function()
	-- Given
	local world, reference = zonedWorld(ZONED), blizzardQuests(ZONED)
	layOutAgain(world)
	-- When
	toggleZones(world)
	-- Then
	assertBlizzards(world, reference)
	layOutAgain(world)
	assertBlizzards(world, reference)
	-- When / Then: on again
	toggleZones(world)
	assertRows(world, GROUPED)
end)

test("given_grouping_on_when_the_player_changes_zone_then_the_zones_stay_where_they_are", function()
	-- Given
	local world = zonedWorld(ZONED)
	-- When
	world:enterZone("Westfall")
	-- Then: also once the game has listed Westfall's quests first
	assertRows(world, GROUPED)
	world:nextFrame()
	assertRows(world, GROUPED)
end)

test("given_current_zone_first_when_the_player_changes_zone_then_that_zone_comes_first_and_the_others_stay_alphabetical", function()
	-- Given
	local world = zonedWorld({ WOLVES, KOBOLDS, { "Worgen", 32, zone = "Duskwood" } })
	toggleCurrentFirst(world)
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Duskwood", "Worgen", "Westfall", "Wolves" })
	-- When
	world:enterZone("Westfall")
	-- Then
	local westfallFirst = { "All Objectives", "Quests", "Westfall", "Wolves", "Duskwood", "Worgen", "Elwynn Forest", "Kobolds" }
	assertRows(world, westfallFirst)
	world:nextFrame()
	assertRows(world, westfallFirst)
	-- When / Then: a zone without quests moves nothing up
	world:enterZone("Redridge Mountains")
	assertRows(world, { "All Objectives", "Quests", "Duskwood", "Worgen", "Elwynn Forest", "Kobolds", "Westfall", "Wolves" })
end)

test("given_the_player_in_the_last_zone_when_current_zone_first_is_turned_on_and_off_then_the_zone_moves_at_once", function()
	-- Given
	local world = zonedWorld(ZONED)
	world:enterZone("Westfall")
	world:nextFrame()
	A.falsy(currentCheckbox(world):GetChecked())
	-- When
	toggleCurrentFirst(world)
	-- Then
	assertRows(world, WESTFALL_FIRST)
	A.eq(world:saved().questTracker,
		{ compact = false, completed = false, count = false, scroll = false, zones = true, currentZoneFirst = true })
	-- When / Then: after a reload
	local reloaded = wow.new({ saved = { TinyTweaksDB = wow.deepcopy(world:saved()) } })
	reloaded.zone = "Westfall"
	reloaded:loadAddon()
	reloaded:enterWorld(ZONED)
	assertRows(reloaded, WESTFALL_FIRST)
	-- When / Then: off again
	toggleCurrentFirst(world)
	assertRows(world, GROUPED)
	A.eq(world:saved().questTracker, { compact = false, completed = false, count = false, scroll = false, zones = true })
end)

test("given_grouping_off_when_hovering_current_zone_first_then_it_is_disabled_and_says_why", function()
	-- Given
	local world = setup()
	-- When
	local control = currentCheckbox(world)
	local tooltip = world:hover(control)
	-- Then
	A.falsy(control:IsEnabled())
	A.eq(tooltip[1], CURRENT_LABEL)
	A.truthy(tooltip[2]:find("alphabetical", 1, true), "says the order of the others")
	A.truthy(tooltip[3]:find(ZONES_LABEL, 1, true), "says what to turn on")
end)

test("given_grouping_on_when_a_zones_last_quest_leaves_and_one_without_a_zone_comes_then_the_groups_follow", function()
	-- Given
	local world = zonedWorld({ WOLVES, KOBOLDS })
	local module = world.G.QuestObjectiveTracker
	-- When
	world:changeQuest(module, "Wolves", nil)
	world:nextFrame()
	-- Then
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds" })
	-- When
	world:changeQuest(module, "Kobolds", FISHING)
	world:nextFrame()
	-- Then
	assertRows(world, { "All Objectives", "Quests", "Other", "Fishing" })
end)

test("given_grouping_on_when_a_quest_popup_shows_then_it_stays_above_the_zones", function()
	-- Given
	local world = zonedWorld(ZONED)
	-- When
	world:showQuestPopup("A Threat Within")
	world:nextFrame()
	-- Then: while it slides in, the section grows with it, and the quests are already in place
	A.truthy(rowOf(world, "Elwynn Forest")[2] < rowOf(world, "Kobolds")[2])
	A.truthy(rowOf(world, "Candles")[2] < rowOf(world, "Westfall")[2])
	-- When / Then
	world:nextFrame()
	local rows = { "All Objectives", "Quests", "A Threat Within", "Elwynn Forest", "Kobolds", "Candles", "Westfall",
		"Wolves", "Red Bandanas" }
	assertRows(world, rows)
	world:nextFrame()
	assertRows(world, rows)
end)

-- The look of a header: what a player compares between a zone's name and the "Quests" header above it.
test("given_grouping_on_when_compact_or_not_then_a_zones_name_looks_like_a_quieter_quests_header_with_its_button_on_the_same_side", function()
	-- Given
	local world = zonedWorld(ZONED, nil, { ["UI-QuestTracker-Secondary-Objective-Header"] = { file = 42, width = 280,
		height = 30, leftTexCoord = 0.1, rightTexCoord = 0.9, topTexCoord = 0.2, bottomTexCoord = 0.5 } })
	local module = world.G.QuestObjectiveTracker
	for _, compact in ipairs({ false, true }) do
		-- When
		setCompact(world, compact)
		-- Then
		local header = H.zoneHeader(world, module, "Westfall")
		A.near(questHeight(world, "Westfall"), questHeight(world, "Quests") * 20 / 26, 0.01, "less tall")
		A.eq(header:GetScale(), module.Header:GetScale(), "as large a text")
		A.eq(header.Text:GetFontObject(), "ObjectiveTrackerHeaderFont")
		-- The band is Blizzard's at its own size, less 6 of its 30 at the top: cut off, not squeezed.
		A.eq(header.Background:GetTexture(), 42)
		A.eq({ header.Background:GetSize() }, { 280, 24 })
		local left, right, top, bottom = unpack(world:state(header.Background).texCoord)
		A.eq({ left, right, bottom }, { 0.1, 0.9, 0.5 })
		A.near(top, 0.26, 0.0001, "what the row lacks of a header's 26 is cut")
		A.truthy(header.Background:GetAlpha() < module.Header:GetAlpha(), "a fainter band")
		A.isNil(world:state(header.Text).textColor, "the font's own color, as the sections' headers have")
		A.eq(header.Icon:GetAtlas(), "ui-questtrackerbutton-secondary-collapse")
		A.eq(header.Icon:GetAlpha(), 1, "the button is as strong as the sections'")
		local _, relativeTo, relativePoint, _, iconY = header.Icon:GetPoint(1)
		A.truthy(relativeTo == header and relativePoint == "RIGHT", "the button is at the right end")
		local _, _, _, _, textY = header.Text:GetPoint(1)
		A.truthy(textY > 0 and textY == iconY, "the name and the button are clear of the line below, level with each other")
	end
	-- When / Then
	clickZone(world, "Westfall")
	A.eq(H.zoneHeader(world, module, "Westfall").Icon:GetAtlas(), "ui-questtrackerbutton-secondary-expand")
end)

-- Another addon that rewrites a text, twice, each time Blizzard sets it, as ForeverQuestTint does to mark a title.
local function rewriteText(world, text)
	local rewriting = false
	world.G.hooksecurefunc(text, "SetText", function(self, value)
		if rewriting or value == "" then
			return
		end
		rewriting = true
		self:SetText(value)
		self:SetText(value)
		rewriting = false
	end)
end

test("given_another_addon_that_rewrites_titles_and_lines_when_grouped_and_compact_then_no_gaps_are_left", function()
	-- Given
	local ready = { "Lost Letters", complete = true, zone = "Westfall",
		lines = { { "QuestComplete", "Bring the letters to the innkeeper", 60 } } }
	local rows = { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Westfall", "Lost Letters", "Wolves" }
	local world = completedWorld({ ready, KOBOLDS, WOLVES })
	toggleZones(world)
	local module = world.G.QuestObjectiveTracker
	for _, title in ipairs({ "Lost Letters", "Kobolds" }) do
		local block = module:GetExistingBlock(title)
		rewriteText(world, block.HeaderText)
		for _, line in pairs(block.usedLines) do
			rewriteText(world, line.Text)
		end
	end
	for _ = 1, 2 do
		-- When
		layOutAgain(world)
		-- Then
		assertRows(world, rows)
		A.eq(questHeight(world, "Lost Letters"), TITLE)
		A.eq(questHeight(world, "Kobolds"), 46)
	end
	-- When / Then: the line comes back at its own height
	world:click(completedCheckbox(world))
	A.eq(questHeight(world, "Lost Letters"), TITLE + 4 + 60)
	assertRows(world, rows)
end)

test("given_grouping_on_when_another_addon_rewrites_a_title_after_the_layout_then_later_changes_keep_its_height", function()
	-- Given
	local world = zonedWorld(ZONED)
	layOutAgain(world)
	-- When
	local title = world.G.QuestObjectiveTracker:GetExistingBlock("Wolves").HeaderText
	title:SetText("Wolves")
	setCompact(world, true)
	-- Then
	assertRows(world, GROUPED)
	A.eq(questHeight(world, "Wolves"), 32)
end)

test("given_grouping_on_when_other_sections_show_and_the_section_collapses_then_only_the_quests_section_is_grouped", function()
	-- Given
	local world = zonedWorld(ZONED)
	world:addTrackerModule(CAMPAIGN)
	world:addTrackerModule(ACHIEVEMENTS)
	world:nextFrame()
	local expanded = { "All Objectives", "Campaign", "The Call", "Quests", "Elwynn Forest", "Kobolds", "Candles", "Westfall",
		"Wolves", "Red Bandanas", "Achievements", "Explore Elwynn", "Fishing" }
	A.eq(texts(world), expanded)
	local bottom = world:trackerBottom()
	-- When
	world:toggleTrackerSection(world.G.QuestObjectiveTracker)
	world:nextFrame()
	-- Then
	A.eq(texts(world), { "All Objectives", "Campaign", "The Call", "Quests", "Achievements", "Explore Elwynn", "Fishing" })
	-- When / Then
	world:toggleTrackerSection(world.G.QuestObjectiveTracker)
	world:nextFrame()
	A.eq(texts(world), expanded)
	A.near(world:trackerBottom(), bottom, 0.01)
end)

test("given_grouping_on_when_another_section_takes_over_a_quests_block_then_that_section_is_blizzards", function()
	-- Given
	local world, reference = zonedWorld({ WOLVES, KOBOLDS }), blizzardQuests({ WOLVES, KOBOLDS })
	local campaign
	both({ world, reference }, function(w)
		campaign = w:addTrackerModule(CAMPAIGN)
		w:nextFrame()
		-- When: the game puts a block away, and uses it for the next campaign quest
		w:changeQuest(w.G.QuestObjectiveTracker, "Wolves", nil)
		w:nextFrame()
		w:trackQuest(campaign, "The Next Call", 30)
		w:nextFrame()
	end)
	-- Then
	A.eq(questHeight(world, "The Next Call"), questHeight(reference, "The Next Call"))
	local block = campaign and world.G.CampaignQuestObjectiveTracker:GetExistingBlock("The Next Call")
	A.eq(block.HeaderText:GetHeight(), TITLE)
end)

test("given_grouping_and_compact_on_when_the_last_quests_block_goes_to_another_section_then_that_section_has_its_height", function()
	-- Given
	local world, reference = completedWorld({ WOLVES }), completedWorld({ WOLVES })
	toggleZones(world)
	-- When
	both({ world, reference }, function(w)
		local campaign = w:addTrackerModule(CAMPAIGN)
		w:nextFrame()
		w:changeQuest(w.G.QuestObjectiveTracker, "Wolves", nil)
		w:nextFrame()
		w:trackQuest(campaign, "The Next Call", 30)
		w:nextFrame()
	end)
	-- Then
	A.eq(H.trackerRows(world), H.trackerRows(reference))
	A.near(world:trackerBottom(), reference:trackerBottom(), 0.01)
end)

test("given_grouping_on_when_a_zones_name_is_clicked_then_its_quests_collapse_and_a_second_click_brings_them_back", function()
	-- Given
	local world = zonedWorld(ZONED)
	local bottom = world:trackerBottom()
	local collapsed = { "All Objectives", "Quests", "Elwynn Forest", "Westfall", "Wolves", "Red Bandanas" }
	-- When
	clickZone(world, "Elwynn Forest")
	-- Then
	assertRows(world, collapsed)
	A.near(world:trackerBottom(), bottom - 46 - 32 - 2 * BLIZZARD_GAP, 0.01, "the room of the two quests is gone")
	-- When / Then: the game lays out, and the player reloads
	layOutAgain(world)
	assertRows(world, collapsed)
	assertRows(zonedWorld(ZONED, { TinyTweaksDB = wow.deepcopy(world:saved()) }), collapsed)
	-- When
	clickZone(world, "Elwynn Forest")
	-- Then
	assertRows(world, GROUPED)
	A.eq(questHeight(world, "Kobolds"), 46)
	A.eq(world:questLines("Kobolds"), { "0/1 objective" })
	A.near(world:trackerBottom(), bottom, 0.01)
	A.eq(world:saved().questTracker, { compact = false, completed = false, count = false, scroll = false, zones = true })
end)

test("given_a_collapsed_zone_when_a_quest_there_makes_progress_then_the_game_can_still_animate_it", function()
	-- Given
	local world = zonedWorld(ZONED)
	clickZone(world, "Elwynn Forest")
	layOutAgain(world)
	-- When
	local block = world.G.QuestObjectiveTracker:GetExistingBlock("Kobolds")
	-- Then: hidden lines would keep Blizzard waiting for their animations to finish
	A.truthy(block:IsVisible())
	A.truthy(block.usedLines[1]:IsVisible())
end)

test("given_every_zone_collapsed_when_grouping_is_turned_off_then_every_quest_is_back", function()
	-- Given
	local world, reference = zonedWorld(ZONED), blizzardQuests(ZONED)
	clickZone(world, "Elwynn Forest")
	clickZone(world, "Westfall")
	layOutAgain(world)
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Westfall" })
	-- When
	toggleZones(world)
	-- Then
	assertBlizzards(world, reference)
end)

test("given_a_tracker_with_just_enough_room_when_grouped_then_the_last_zone_makes_room_for_the_zone_names", function()
	-- Given: Blizzard's own rows for the four quests end at the tracker's end
	local world, reference = zonedWorld(ZONED), blizzardQuests(ZONED)
	local height = reference:trackerBottom() - 10
	-- When
	both({ world, reference }, function(w)
		w.ws[w.tracker].height = height
		layOutAgain(w)
		layOutAgain(w)
	end)
	-- Then
	A.eq(#texts(reference), 2 + #ZONED)
	local rows = H.trackerRows(world)
	A.truthy(rows[#rows][3] <= height, "the last quest ends within the tracker")
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Candles" })
end)

-- A grouped tracker with only this much room.
local function crowdedWorld(quests, height)
	local world = zonedWorld(quests)
	world.ws[world.tracker].height = height
	layOutAgain(world)
	layOutAgain(world) -- the game's first layout after the login counts the room above the first section too
	return world
end

test("given_a_crowded_tracker_when_grouped_then_the_quests_that_dont_fit_are_the_last_ones_shown_in_the_tracker", function()
	-- Given: the game lists Westfall's quests first, but its zone is the last one
	for _, quests in ipairs({ { WOLVES, BANDANAS, KOBOLDS, CANDLES }, { WOLVES, KOBOLDS, BANDANAS, CANDLES } }) do
		-- When / Then: room for all but one, then without the last zone's name, then for a single quest
		local world = crowdedWorld(quests, 285)
		assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Candles", "Westfall", "Wolves" })
		A.eq(questHeight(world, "Kobolds"), 46)
		A.eq(questHeight(world, "Wolves"), 32)
		A.truthy(world:trackerBottom() <= 285 + 10, "the quests stay within the tracker")
		assertRows(crowdedWorld(quests, 250), { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Candles" })
		assertRows(crowdedWorld(quests, 180), { "All Objectives", "Quests", "Elwynn Forest", "Kobolds" })
	end
end)

test("given_a_quest_too_long_for_the_room_left_when_shorter_ones_below_it_fit_then_they_show", function()
	-- Given
	local long = { "Long List", 120, zone = "Elwynn Forest" }
	-- When / Then: below it in its own zone, and in the next one
	assertRows(crowdedWorld({ long, WOLVES, CANDLES }, 215),
		{ "All Objectives", "Quests", "Elwynn Forest", "Candles", "Westfall", "Wolves" })
	-- When / Then: a zone none of whose quests fit has no name
	assertRows(crowdedWorld({ long, WOLVES }, 180), { "All Objectives", "Quests", "Westfall", "Wolves" })
end)

test("given_a_full_tracker_when_the_game_lists_the_first_zones_long_quest_last_then_it_shows", function()
	-- Given
	local long = { "Long List", zone = "Elwynn Forest", lines = {} }
	for i = 1, 7 do
		long.lines[i] = { i, "0/1 Item " .. i }
	end
	-- When
	local world = crowdedWorld({ WOLVES, BANDANAS, KOBOLDS, long }, 305)
	-- Then
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Long List" })
	A.eq(questHeight(world, "Long List"), TITLE + 7 * 18)
end)

test("given_a_full_tracker_when_a_quest_in_the_first_zone_is_tracked_then_it_shows_and_the_last_quest_makes_room", function()
	-- Given
	local world = crowdedWorld({ WOLVES, BANDANAS, KOBOLDS }, 290)
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Westfall", "Wolves", "Red Bandanas" })
	-- When: the game puts it after the others
	world:blizzard(function()
		table.insert(world.G.QuestObjectiveTracker.quests, world:trackerQuest(CANDLES))
		world.G.QuestObjectiveTracker:MarkDirty()
	end)
	world:nextFrame()
	-- Then
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Candles", "Westfall", "Wolves" })
	-- When / Then: untracked again
	world:changeQuest(world.G.QuestObjectiveTracker, "Candles", nil)
	world:nextFrame()
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Westfall", "Wolves", "Red Bandanas" })
end)

test("given_a_crowded_tracker_when_current_zone_first_and_the_player_changes_zone_then_that_zones_quests_show_at_once", function()
	-- Given
	local world = crowdedWorld({ KOBOLDS, CANDLES, WOLVES, BANDANAS }, 250)
	toggleCurrentFirst(world)
	-- When
	world:enterZone("Westfall")
	-- Then: with the room left, only the shorter quest of the other zone
	local westfallFirst = { "All Objectives", "Quests", "Westfall", "Wolves", "Red Bandanas", "Elwynn Forest", "Candles" }
	assertRows(world, westfallFirst)
	world:nextFrame()
	assertRows(world, westfallFirst)
end)

test("given_a_crowded_tracker_when_a_zone_is_collapsed_and_expanded_then_the_quests_that_fit_show_at_once", function()
	-- Given: room for every row but the last quest's
	local height = 285
	local world = crowdedWorld({ WOLVES, BANDANAS, KOBOLDS, CANDLES }, height)
	local crowded = { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Candles", "Westfall", "Wolves" }
	assertRows(world, crowded)
	-- When
	clickZone(world, "Elwynn Forest")
	-- Then
	local collapsed = { "All Objectives", "Quests", "Elwynn Forest", "Westfall", "Wolves", "Red Bandanas" }
	assertRows(world, collapsed)
	layOutAgain(world)
	assertRows(world, collapsed)
	-- When / Then
	clickZone(world, "Elwynn Forest")
	assertRows(world, crowded)
	A.eq(questHeight(world, "Candles"), 32)
	A.truthy(world:trackerBottom() <= height + 10, "the quests stay within the tracker")
end)

test("given_a_full_tracker_when_texts_are_measured_at_a_pixel_at_least_then_the_quests_have_their_own_heights", function()
	-- Given / When
	local lines = { { 1, "0/1 Claw" }, { 2, "0/1 Fang" }, { 3, "0/1 Pelt" } }
	local world = crowdedWorld({ WOLVES, BANDANAS, KOBOLDS, { "Trophies", zone = "Elwynn Forest", lines = lines } }, 235)
	-- Then
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Trophies" })
	A.near(questHeight(world, "Trophies"), TITLE + 3 * 18, 0.01)
	A.near(questHeight(world, "Kobolds"), 46, 0.01)
end)

-- Blizzard skips the layout of a section whose quests all fitted when only the tracker or another section changes.
test("given_a_crowded_tracker_when_it_gets_taller_and_shorter_then_the_quests_that_fit_show_without_a_quest_changing", function()
	-- Given
	local world = crowdedWorld({ WOLVES, BANDANAS, KOBOLDS, CANDLES }, 180)
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds" })
	for _, compact in ipairs({ false, true }) do
		setCompact(world, compact)
		-- When / Then
		world:resizeTracker(400)
		world:nextFrame()
		assertRows(world, GROUPED)
		-- When / Then
		world:resizeTracker(180)
		world:nextFrame()
		assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds" })
	end
end)

test("given_a_crowded_tracker_when_a_section_above_takes_room_and_gives_it_back_then_the_quests_that_fit_show", function()
	-- Given
	local world = crowdedWorld({ WOLVES, BANDANAS, KOBOLDS, CANDLES }, 400)
	world:addTrackerModule(CAMPAIGN)
	world:nextFrame()
	local campaign = world.G.CampaignQuestObjectiveTracker
	-- When
	world:changeQuest(campaign, "The Call", { "The Call", 150 })
	world:nextFrame()
	-- Then
	A.isNil(rowOf(world, "Wolves"))
	A.truthy(rowOf(world, "Candles"))
	-- When / Then
	world:changeQuest(campaign, "The Call", { "The Call", 30 })
	world:nextFrame()
	A.truthy(rowOf(world, "Wolves"))
end)

test("given_a_full_tracker_when_a_quest_with_many_objectives_is_completed_then_no_other_quest_disappears_while_they_fade", function()
	-- Given
	local lines = {}
	for i = 1, 6 do
		lines[i] = { i, "1/1 Item " .. i }
	end
	local rows = { "All Objectives", "Quests", "Elwynn Forest", "Long List", "Candles" }
	local world = crowdedWorld({ WOLVES, { "Long List", zone = "Elwynn Forest", lines = lines }, BANDANAS, CANDLES }, 270)
	assertRows(world, rows)
	-- When
	world:changeQuest(world.G.QuestObjectiveTracker, "Long List",
		{ "Long List", zone = "Elwynn Forest", complete = true, lines = lines })
	world:nextFrame()
	-- Then
	assertRows(world, rows)
end)

test("given_a_full_tracker_when_a_quest_is_turned_in_then_no_other_quest_disappears_during_its_animation", function()
	-- Given
	local world = crowdedWorld({ WOLVES, BANDANAS, KOBOLDS, CANDLES }, 285)
	-- When
	world:turnInQuest("Kobolds")
	world:nextFrame()
	-- Then: its block is still there
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Candles", "Westfall", "Wolves" })
	-- When / Then
	world:endTurnIn("Kobolds")
	world:nextFrame()
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Candles", "Westfall", "Wolves", "Red Bandanas" })
end)

test("given_a_crowded_tracker_with_another_section_below_when_grouped_then_that_section_only_shows_if_it_fits", function()
	-- Given
	local world = zonedWorld(ZONED)
	world:addTrackerModule(ACHIEVEMENTS)
	world:nextFrame()
	A.truthy(rowOf(world, "Achievements"))
	-- When: the quests alone need more than this
	world.ws[world.tracker].height = 285
	layOutAgain(world)
	layOutAgain(world)
	-- Then
	assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Candles", "Westfall", "Wolves" })
	-- When / Then: room for everything again
	world.ws[world.tracker].height = 800
	layOutAgain(world)
	A.truthy(rowOf(world, "Red Bandanas") and rowOf(world, "Achievements"))
end)

test("given_grouping_on_when_compact_and_completed_quests_are_turned_on_and_off_then_both_apply_and_leave", function()
	-- Given
	local quests = { WOLVES, KOBOLDS, { "Lost Letters", complete = true, zone = "Westfall",
		lines = { { "QuestComplete", "Ready for turn-in" } } } }
	local rows = { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Westfall", "Wolves", "Lost Letters" }
	local world = zonedWorld(quests)
	layOutAgain(world)
	local bottom = world:trackerBottom()
	for _ = 1, 2 do
		-- When / Then: headers
		setCompact(world, true)
		assertRows(world, rows)
		A.near(world:trackerBottom(), bottom - 0.3 * (32 + 25 + 2 * 20), 0.5, "shorter by what the headers gave up")
		-- When / Then: completed quests
		world:click(completedCheckbox(world))
		assertRows(world, rows)
		A.eq(questHeight(world, "Lost Letters"), TITLE)
		layOutAgain(world)
		assertRows(world, rows)
		A.eq(questHeight(world, "Lost Letters"), TITLE)
		A.eq(questHeight(world, "Wolves"), 32)
		-- When / Then: a collapsed zone's completed quest
		clickZone(world, "Westfall")
		layOutAgain(world)
		assertRows(world, { "All Objectives", "Quests", "Elwynn Forest", "Kobolds", "Westfall" })
		clickZone(world, "Westfall")
		-- When / Then: off again
		world:click(completedCheckbox(world))
		setCompact(world, false)
		assertRows(world, rows)
		A.near(world:trackerBottom(), bottom, 0.01)
	end
end)

test("given_compact_on_when_grouping_is_turned_on_and_off_then_the_tracker_is_compact_as_before", function()
	-- Given
	local world = completedWorld(ZONED)
	local rows, bottom = H.trackerRows(world), world:trackerBottom()
	-- When
	toggleZones(world)
	layOutAgain(world)
	assertRows(world, GROUPED)
	toggleZones(world)
	-- Then
	A.eq(H.trackerRows(world), rows)
	A.near(world:trackerBottom(), bottom, 0.01)
end)

test("given_a_collapsed_zone_when_the_quest_tracker_section_is_reset_then_nothing_is_stored_and_nothing_collapsed", function()
	-- Given
	local world = zonedWorld(ZONED)
	clickZone(world, "Westfall")
	-- When
	local section = world:settingRow("Map & Quests", "Quest Tracker")
	local reset = world:findButton(section, "Reset")
	world:click(reset)
	world:click(reset)
	world:closeTinyTweaks()
	-- Then
	A.isNil(world:saved().questTracker)
	toggleZones(world)
	A.eq(texts(world), GROUPED)
end)

test("given_the_settings_window_when_hovering_grouping_then_it_says_what_it_does_and_how_to_collapse", function()
	-- Given
	local world = setup()
	-- When
	local tooltip = world:hover(zonesCheckbox(world))
	-- Then
	A.eq(tooltip[1], ZONES_LABEL)
	A.truthy(tooltip[2]:find("zone", 1, true), "mentions zones")
	A.truthy(tooltip[2]:find("Click", 1, true), "says a zone's name can be clicked")
end)

test("given_a_client_that_does_not_tell_a_quests_header_when_grouping_was_on_then_there_is_no_setting_and_the_tracker_is_blizzards", function()
	-- Given
	local world, reference = wow.new({ saved = wow.featuresOff({
		questTracker = { compact = false, completed = false, count = false, scroll = false, zones = true } }) }), blizzardQuests(ZONED)
	rawset(world.G.C_QuestLog, "GetHeaderIndexForQuest", nil)
	-- When
	world:loadAddon()
	world:enterWorld(ZONED)
	-- Then
	assertBlizzards(world, reference)
	local window = world:openTinyTweaks("Map & Quests")
	A.truthy(world:findText(window, LABEL), "the other tracker settings are there")
	A.isNil(world:findText(window, ZONES_LABEL))
	A.isNil(world:findText(window, CURRENT_LABEL))
end)

-- Settings -----------------------------------------------------------------------------------------

test("given_the_settings_window_when_opened_on_map_and_quests_then_the_quest_tracker_comes_before_the_waypoint_marker", function()
	-- Given
	local world = setup()
	-- When
	local window = world:openTinyTweaks("Map & Quests")
	-- Then: each section under its title, in the order the modules load
	local tracker = world:findText(window, "Quest Tracker"):GetParent()
	local marker = world:findText(window, "Waypoint Marker"):GetParent()
	local _, _, _, _, trackerY = tracker:GetPoint(1)
	local _, _, _, _, markerY = marker:GetPoint(1)
	A.truthy(markerY < trackerY, "the waypoint marker is below the quest tracker")
	A.truthy(world:findText(tracker, LABEL), "compact is in the quest tracker's section")
end)

test("given_the_settings_window_when_hovering_the_checkbox_then_it_says_what_compact_does", function()
	-- Given
	local world = setup()
	-- When
	local tooltip = world:hover(checkbox(world))
	-- Then
	A.eq(tooltip[1], LABEL)
	A.truthy(tooltip[2] and tooltip[2]:find("headers", 1, true), "mentions the headers")
end)

test("given_a_client_without_the_objective_tracker_when_loaded_then_there_is_no_compact_setting_and_no_error", function()
	-- Given
	local world = wow.new()
	world:loadBlizzardAddon("Blizzard_ObjectiveTracker")
	rawset(world.G, "ObjectiveTrackerFrame", nil)
	-- When
	world:loadAddon()
	world:enterWorld()
	-- Then
	A.isNil(world:findText(world:openTinyTweaks("Map & Quests"), LABEL))
end)
