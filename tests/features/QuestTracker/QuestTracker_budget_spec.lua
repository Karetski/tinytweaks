-- What the quest tracker may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local wow = require("emulator.wow")
local A = require("support.assert")
local H = require("features.QuestTracker.helpers")

local CAMPAIGN = { name = "CampaignQuestObjectiveTracker", header = "Campaign", uiOrder = 3,
	quests = { { "The Call", 30 } } }

local function trackerWorld(withAddon, compact)
	local world = wow.new({ saved = wow.featuresOff() })
	if withAddon then
		world:loadAddon()
	else
		world:loadBlizzardAddon("Blizzard_ObjectiveTracker")
	end
	world:enterWorld()
	world:addTrackerModule(CAMPAIGN)
	world:nextFrame()
	if compact then
		world:click(world:settingCheckbox("Map & Quests", "Compact quest tracker"))
		world:closeTinyTweaks()
	end
	return world
end

-- Widget calls on the tracker's headers and sections, by frame and method.
local TRACKER_METHODS = { "SetPoint", "SetHeight", "SetScale", "ClearAllPoints" }
local function trackerCalls(world)
	local out = {}
	local function add(label, frame)
		for _, method in ipairs(TRACKER_METHODS) do
			out[label .. ":" .. method] = world:calls(frame, method)
		end
	end
	add("All Objectives", world.tracker.Header)
	for _, module in ipairs(world.tracker.modules) do
		add(world.ws[module].name, module)
		add(world.ws[module].name .. ".Header", module.Header)
	end
	return out
end

-- Every quest change lays the whole tracker out again: one section dirty, the other clean.
local function questChange(world)
	world:blizzard(function()
		world.G.QuestObjectiveTracker:MarkDirty()
		world.tracker:Update(true)
	end)
end

test("given_compact_off_when_the_tracker_lays_out_then_tinytweaks_makes_no_widget_call_on_it", function()
	-- Given
	local world, reference = trackerWorld(true, false), trackerWorld(false, false)
	-- When
	for _ = 1, 3 do
		questChange(world)
		questChange(reference)
	end
	-- Then
	A.eq(trackerCalls(world), trackerCalls(reference))
end)

-- Allocation isn't pinned here: the emulator's hooksecurefunc wrappers allocate on every hooked call,
-- and that noise is larger than anything TinyTweaks could allocate on this path. The hooks create no
-- tables once a header's anchor has been seen; the widget calls are pinned instead.
test("given_compact_on_when_the_tracker_lays_out_then_tinytweaks_adds_one_call_per_blizzard_call_it_adjusts", function()
	-- Given
	local world, reference = trackerWorld(true, true), trackerWorld(false, false)
	local before, referenceBefore = trackerCalls(world), trackerCalls(reference)
	-- When
	questChange(world)
	questChange(reference)
	-- Then: the first section's place and the re-laid-out section's height, once each
	local added, expected = {}, {}
	for key, n in pairs(trackerCalls(world)) do
		added[key] = n - before[key]
	end
	for key, n in pairs(trackerCalls(reference)) do
		expected[key] = n - referenceBefore[key]
	end
	expected["CampaignQuestObjectiveTracker:SetPoint"] = expected["CampaignQuestObjectiveTracker:SetPoint"] + 1
	expected["QuestObjectiveTracker:SetHeight"] = expected["QuestObjectiveTracker:SetHeight"] + 1
	A.eq(added, expected)
end)

-- Widget calls that one step(world) adds to a completed quest's block, its line and its section, for a
-- tracker with only that quest.
local COMPLETED = { "Lost Letters", complete = true, lines = { { "QuestComplete", "Ready for turn-in" } } }
local function completedQuestCalls(completed, step)
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	world:enterWorld({ COMPLETED })
	world:click(world:settingCheckbox("Map & Quests", "Compact quest tracker"))
	if completed then
		world:click(world:settingCheckbox("Map & Quests", "Compact completed quests"))
	end
	world:closeTinyTweaks()
	local block = world.G.QuestObjectiveTracker.blocks[1]
	local line = block.usedLines.QuestComplete
	local function counts()
		return { height = world:calls(block, "SetHeight"), hide = world:calls(line, "Hide"),
			show = world:calls(line, "Show"), section = world:calls(world.G.QuestObjectiveTracker, "SetHeight") }
	end
	local before = counts()
	step(world)
	local after = counts()
	for key, n in pairs(after) do
		after[key] = n - before[key]
	end
	return after
end

test("given_a_completed_quest_when_the_tracker_lays_out_then_tinytweaks_adds_one_height_and_one_hide_per_line_only_while_on", function()
	-- Given / When
	local off, on = completedQuestCalls(false, questChange), completedQuestCalls(true, questChange)
	-- Then: Blizzard's own SetHeight only, then one more and the line hidden again
	A.eq(off, { height = 1, hide = 0, show = 0, section = 2 })
	A.eq(on, { height = 2, hide = 1, show = 0, section = 2 })
end)

test("given_a_quest_that_was_compact_when_it_is_unfinished_again_then_later_layouts_leave_it_to_blizzard", function()
	-- Given
	completedQuestCalls(true, function(world)
		world:changeQuest(world.G.QuestObjectiveTracker, "Lost Letters",
			{ "Lost Letters", lines = { { 1, "7/8 Letters" } } })
		world:nextFrame()
		local block = world.G.QuestObjectiveTracker.blocks[1]
		local heights, shows = world:calls(block, "SetHeight"), world:calls(block.usedLines[1], "Show")
		-- When
		questChange(world)
		-- Then
		A.eq(world:calls(block, "SetHeight") - heights, 1)
		A.eq(world:calls(block.usedLines[1], "Show") - shows, 0)
	end)
end)

-- While a section slides, Blizzard sets its height every frame without laying out its quests.
test("given_a_completed_quest_when_a_section_only_changes_height_then_tinytweaks_adds_one_height_and_leaves_the_quest_alone", function()
	-- Given / When
	local added = completedQuestCalls(true, function(world)
		world:blizzard(function()
			world.G.QuestObjectiveTracker:UpdateHeight()
		end)
	end)
	-- Then
	A.eq(added, { height = 0, hide = 0, show = 0, section = 2 })
end)

-- Widget calls on the quests' blocks, their titles and lines that one step(world) makes, by method.
local function questCalls(world, step)
	local function counts()
		local out = {}
		for _, method in ipairs({ "SetPoint", "ClearAllPoints", "SetHeight", "Show", "Hide" }) do
			out[method] = 0
			for _, block in ipairs(world.G.QuestObjectiveTracker.blocks) do
				out[method] = out[method] + world:calls(block, method) + world:calls(block.HeaderText, method)
				for _, line in pairs(block.usedLines) do
					out[method] = out[method] + world:calls(line, method) + world:calls(line.Text, method)
				end
			end
		end
		return out
	end
	local before = counts()
	step(world)
	local after = counts()
	for method, n in pairs(after) do
		after[method] = n - before[method]
	end
	return after
end

local ZONED = { { "Wolves", 32, zone = "Westfall" }, { "Kobolds", 32, zone = "Elwynn Forest" }, { "Candles", 32, zone = "Westfall" } }

local function zonedWorld(zones, scroll)
	local world = wow.new({ saved = zones ~= nil and wow.featuresOff({ questTracker = { compact = false, completed = false,
		count = false, scroll = scroll or false, zones = zones } }) or nil })
	if zones ~= nil then
		world:loadAddon()
	else
		world:loadBlizzardAddon("Blizzard_ObjectiveTracker")
	end
	world:enterWorld(ZONED)
	return world
end

test("given_grouping_off_when_the_tracker_lays_out_then_tinytweaks_makes_no_widget_call_on_the_quests", function()
	-- Given
	local world, reference = zonedWorld(false), zonedWorld(nil)
	-- When / Then
	A.eq(questCalls(world, questChange), questCalls(reference, questChange))
end)

test("given_grouping_on_when_the_tracker_lays_out_then_each_quest_is_placed_once_more_and_only_the_zones_first_ones_get_heights", function()
	-- Given
	local world, reference = zonedWorld(true), zonedWorld(nil)
	-- When
	local calls, expected = questCalls(world, questChange), questCalls(reference, questChange)
	-- Then: a place for each of the 3 quests; for each of the 2 zones the title's room, given and taken back,
	-- and the block's height, with its one line shown as Blizzard has it
	expected.SetPoint = expected.SetPoint + 3
	expected.SetHeight = expected.SetHeight + 2 * 3
	expected.Show = expected.Show + 2
	A.eq(calls, expected)
end)

-- Collapsed quests cost the most: their texts are cut before Blizzard measures them and restored after.
test("given_a_collapsed_zone_when_the_tracker_lays_out_then_its_quests_cost_a_few_calls_each", function()
	-- Given
	local world, reference = zonedWorld(true), zonedWorld(nil)
	world:click(H.zoneHeader(world, world.G.QuestObjectiveTracker, "Westfall"))
	questChange(world) -- the first layout follows the lines
	-- When
	local calls, expected = questCalls(world, questChange), questCalls(reference, questChange)
	-- Then: a place for each of the 3 quests; for the 2 collapsed quests the title cut and restored, the line's
	-- text cut and restored, the line's height and the block's; for the expanded zone's first quest its title's
	-- room, given and taken back, and the block's height
	expected.SetPoint = expected.SetPoint + 3
	expected.SetHeight = expected.SetHeight + 2 * 6 + 3
	expected.Show = expected.Show + 3
	A.eq(calls, expected)
end)

-- A full tracker costs the most per quest: texts are cut before Blizzard measures them and restored after.
test("given_a_full_tracker_when_it_lays_out_then_each_quest_costs_a_few_calls_and_no_more_the_next_time", function()
	-- Given
	local world = zonedWorld(true)
	world.ws[world.tracker].height = 170
	questChange(world)
	questChange(world) -- the first layout follows the lines
	-- When
	local calls = questCalls(world, questChange)
	-- Then: at most 8 heights a quest: 2 of Blizzard's texts, a cut and a restored title and text, the line's and block's
	A.truthy(calls.SetHeight <= 3 * (4 + 6), "SetHeight: " .. calls.SetHeight)
	A.truthy(calls.SetPoint <= 3 * 4, "SetPoint: " .. calls.SetPoint)
	A.eq(questCalls(world, questChange), calls)
end)

test("given_grouping_on_when_the_section_only_changes_height_then_the_quests_are_left_alone", function()
	-- Given
	local world = zonedWorld(true)
	-- When
	local calls = questCalls(world, function(w)
		w:blizzard(function()
			w.G.QuestObjectiveTracker:UpdateHeight()
		end)
	end)
	-- Then
	A.eq(calls, { SetPoint = 0, ClearAllPoints = 0, SetHeight = 0, Show = 0, Hide = 0 })
end)

test("given_grouping_on_when_the_tracker_lays_out_again_and_again_then_a_quests_zone_is_looked_up_once_and_rows_are_reused", function()
	-- Given
	local world = zonedWorld(true)
	local lookups, getInfo = 0, world.G.C_QuestLog.GetInfo
	rawset(world.G.C_QuestLog, "GetInfo", function(...)
		lookups = lookups + 1
		return getInfo(...)
	end)
	local contents = world.ws[world.G.QuestObjectiveTracker.ContentsFrame]
	local children = #contents.children
	-- When
	for _ = 1, 5 do
		questChange(world)
	end
	-- Then
	A.eq(lookups, 0)
	A.eq(#contents.children, children)
end)

test("given_scrolling_on_when_all_quests_fit_then_a_layout_only_places_each_quest_once_more", function()
	-- Given
	local world, reference = zonedWorld(false, true), zonedWorld(nil)
	-- When
	local calls, expected = questCalls(world, questChange), questCalls(reference, questChange)
	-- Then
	expected.SetPoint = expected.SetPoint + 3
	A.eq(calls, expected)
end)

test("given_a_full_tracker_when_the_wheel_turns_then_each_quest_is_placed_once_and_blizzard_lays_out_nothing", function()
	-- Given
	local world = zonedWorld(false, true)
	world.ws[world.tracker].height = 170
	questChange(world)
	questChange(world)
	local contents = world.ws[world.G.QuestObjectiveTracker.ContentsFrame]
	local children = #contents.children
	for _, delta in ipairs({ -1, 1, -1 }) do
		-- When
		local calls = questCalls(world, function(w)
			A.truthy(w:turnWheel(w.tracker, delta))
		end)
		-- Then
		A.eq(calls, { SetPoint = 3, ClearAllPoints = 0, SetHeight = 0, Show = 0, Hide = 0 })
		A.eq(#contents.children, children)
	end
end)

test("given_the_quest_count_when_the_quest_log_updates_without_a_new_count_then_its_text_isnt_set_again", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:enterWorld()
	world:setQuestLogCount(12)
	local text = H.addonHeaderRegion(world, world.G.QuestObjectiveTracker.Header)
	local before = world:calls(text, "SetText")
	-- When
	world:setQuestLogCount(12)
	A.eq(world:calls(text, "SetText"), before)
	-- Then
	world:setQuestLogCount(13)
	A.eq(world:calls(text, "SetText"), before + 1)
end)
