-- QuestTracker: a compact quest tracker, with smaller headers and the room they free taken back.

local wow = require("support.wow")
local A = require("support.assert")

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
	local rows, blizzardRows = world:trackerRows(), reference:trackerRows()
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
	local rows, blizzardRows = world:trackerRows(), reference:trackerRows()
	A.near(world:trackerBottom(), reference:trackerBottom() - headerSavings(rows, blizzardRows), 0.01,
		"the tracker ends higher by what the headers saved")
end

local function assertBlizzards(world, reference)
	A.eq(world:trackerRows(), reference:trackerRows())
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
	A.eq(world:saved().questTracker, { completed = false, count = false })
end)

test("given_compact_on_when_it_is_turned_off_then_the_tracker_is_blizzards_again_at_once_and_after_a_layout", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	setCompact(world, true)
	-- When
	setCompact(world, false)
	-- Then
	assertBlizzards(world, reference)
	A.eq(world:saved().questTracker, { compact = false, completed = false, count = false })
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
	A.eq(shape(world:trackerRows()).texts, { "All Objectives", "Campaign", "The Call", "Quests", "A Fine Mess",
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
	A.eq(world:trackerRows()[1][2], 20)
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
	for _, row in ipairs(world:trackerRows()) do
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
	A.eq(shape(world:trackerRows()).gaps, shape(reference:trackerRows()).gaps)
	A.near(world:trackerBottom(), reference:trackerBottom() - saved, 0.01, "the tracker ends higher")
end

test("given_compact_on_when_completed_quests_is_not_turned_on_then_a_completed_quest_keeps_its_line", function()
	-- Given / When
	local world = headersOnly({ READY })
	-- Then
	A.eq(world:questLines("Lost Letters"), { "Ready for turn-in" })
	A.eq(questHeight(world, "Lost Letters"), 32)
	A.falsy(completedCheckbox(world):GetChecked())
	A.eq(world:saved().questTracker, { completed = false, count = false })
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
	A.eq(world:saved().questTracker, { count = false })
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
	A.eq(world:saved().questTracker, { completed = false, count = false })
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
	A.near(world.G.QuestObjectiveTracker.blocks[1].height, 18, 0.01, "counted as compact")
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
	local shown = world:addonHeaderText(world.G.QuestObjectiveTracker.Header)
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
	A.isNil(world:addonHeaderText(campaign.Header), "only the Quests header has it")
	assertBlizzards(world, reference)
	A.eq(world:saved().questTracker, { compact = false, completed = false })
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
		return world:addonHeaderText(world.G.QuestObjectiveTracker.Header).color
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
	A.eq(world:saved().questTracker, { compact = false, completed = false, count = false })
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
	A.eq(world:saved().questTracker, { compact = false, completed = false })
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
