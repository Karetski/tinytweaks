-- QuestTracker: a compact quest tracker, with smaller headers and the room they free taken back.

local wow = require("support.wow")
local A = require("support.assert")

local LABEL = "Compact quest tracker"

local function setup(opts)
	opts = opts or {}
	local world = wow.new({ saved = opts.saved })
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
	return world:findCheckbox(world:openSettings("TinyTweaks"), LABEL)
end

local function setCompact(world, on)
	local box = checkbox(world)
	if box:GetChecked() ~= on then
		world:click(box)
	end
	world:closeSettings()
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

-- Off by default -------------------------------------------------------------------------------

test("given_a_new_install_when_the_tracker_lays_out_then_it_is_blizzards_and_untouched", function()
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
	A.isNil(world:saved().questTracker)
	for _, module in ipairs(world.tracker.modules) do
		A.eq(world:calls(module.Header, "SetScale"), 0)
	end
	A.eq(world:calls(world.tracker.Header, "SetScale"), 0)
end)

-- Turning it on and off -------------------------------------------------------------------------

test("given_the_tracker_shown_when_compact_is_turned_on_then_it_is_compact_at_once", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	-- When
	setCompact(world, true)
	-- Then
	assertCompact(world, reference)
	A.eq(world:saved().questTracker, { compact = true })
end)

test("given_compact_on_when_it_is_turned_off_then_the_tracker_is_blizzards_again_at_once_and_after_a_layout", function()
	-- Given
	local world, reference = setup(), blizzardOnly()
	setCompact(world, true)
	-- When
	setCompact(world, false)
	-- Then
	assertBlizzards(world, reference)
	A.isNil(world:saved().questTracker)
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

-- Settings page ------------------------------------------------------------------------------------

test("given_the_settings_page_when_opened_then_compact_sits_between_the_threat_meter_and_debug", function()
	-- Given
	local world = wow.new()
	world:installAddon("!TinyTweaksDev", { enabled = true, loaded = true })
	world:loadAddon()
	world:enterWorld()
	-- When
	local page = world:openSettings("TinyTweaks")
	-- Then: each is anchored below the one before it
	local threat = world:findCheckbox(page, "Show threat meter"):GetParent()
	local compact = world:findCheckbox(page, LABEL):GetParent()
	local debug = world:findText(page, "Debug"):GetParent()
	local function anchorOf(frame)
		local _, relativeTo = frame:GetPoint(1)
		return relativeTo
	end
	A.eq(anchorOf(compact), threat)
	A.eq(anchorOf(debug), compact)
end)

test("given_the_settings_page_when_hovering_the_checkbox_then_it_says_what_compact_does", function()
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
	A.isNil(world:findCheckbox(world:openSettings("TinyTweaks"), LABEL))
end)
