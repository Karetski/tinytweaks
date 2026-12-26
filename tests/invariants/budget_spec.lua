-- Physical properties the design depends on: work that must not happen, and allocation budgets.
-- A failing invariant means the change broke a performance property, not that the number is wrong;
-- re-measure and raise a budget only with a stated reason.

local wow = require("support.wow")
local A = require("support.assert")

local FULL = { 5, 5, 5, 5, 5, 5, 5, 5 }

local function raidWorld(gridEnabled)
	local world = wow.new()
	world:loadAddon()
	world:setRaidRoster(FULL)
	world:selectSystem(world.container)
	if gridEnabled then
		world:click(world:findKind(world:findPanel("Group Layout"), "CheckButton"))
	end
	world:closeDialog()
	world:nextFrame()
	return world
end

local function groupMoves(world)
	local n = 0
	for i = 1, 8 do
		n = n + world:calls(world.groups[i], "SetPoint")
	end
	return n
end

-- KB allocated by fn per call, averaged over `runs`, with the collector stopped.
-- LuaJIT's compiler is off meanwhile: the traces it compiles are counted as memory too, and when it
-- compiles one varies from run to run.
local function allocatedKB(fn, runs)
	local jit = _G.jit
	if jit then
		jit.off()
		jit.flush()
	end
	for _ = 1, 5 do
		fn()
	end
	collectgarbage("collect")
	collectgarbage("stop")
	local before = collectgarbage("count")
	for _ = 1, runs do
		fn()
	end
	local kb = (collectgarbage("count") - before) / runs
	collectgarbage("restart")
	if jit then
		jit.on()
	end
	return kb
end

test("given_a_grid_when_group_layouts_update_without_a_size_change_then_nothing_is_re_flowed", function()
	-- Given
	local world = raidWorld(true)
	local moves, resizes = groupMoves(world), world:calls(world.container, "SetSize")
	-- When
	world:blizzard(function()
		for i = 1, 8 do
			world.groups[i]:updateLayoutFunc()
		end
	end)
	world:nextFrame()
	-- Then
	A.eq(groupMoves(world), moves, "group SetPoint calls")
	A.eq(world:calls(world.container, "SetSize"), resizes, "container SetSize calls")
end)

test("given_the_grid_is_off_when_blizzard_re_flows_then_tinytweaks_moves_no_group", function()
	-- Given
	local world = raidWorld(false)
	local moves = groupMoves(world)
	-- When
	world:raidLayout()
	-- Then: exactly Blizzard's one SetPoint per group
	A.eq(groupMoves(world) - moves, 8)
end)

test("given_a_grid_when_blizzard_re_flows_then_each_group_is_placed_once_more_by_tinytweaks", function()
	-- Given
	local world = raidWorld(true)
	local moves = groupMoves(world)
	-- When
	world:raidLayout()
	-- Then: Blizzard's 8 plus the grid's 8, and nothing re-placed next frame
	A.eq(groupMoves(world) - moves, 16)
	local placed = groupMoves(world)
	A.eq(world:nextFrame(), 1, "only Blizzard's container size refresh")
	A.eq(groupMoves(world), placed)
end)

test("given_frames_and_layouts_when_only_viewed_then_nothing_is_written_to_saved_variables", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local frames = {
		world:addSystemFrame(wow.frames.target()),
		world:addSystemFrame(wow.frames.bags()),
		world:addSystemFrame(wow.frames.auras()),
	}
	world:setRaidRoster(FULL)
	-- When
	for _, frame in ipairs(frames) do
		world:selectSystem(frame)
	end
	world:selectSystem(world.container)
	world:switchLayout("Other")
	world:nextFrame()
	world:closeDialog()
	-- Then
	A.eq(world:saved(), { layouts = {} })
end)

-- Budget: measured 4.5 KB/reflow for the grid (8 groups) on top of the emulator's own 2.6 KB
-- (LuaJIT 2.1, the grid rebuilds its cell table, group index and block closures every reflow).
-- 8 KB gives ~1.8x headroom; a regression to per-member or per-frame work would exceed it.
test("given_a_grid_when_blizzard_re_flows_then_tinytweaks_allocates_under_8_kb", function()
	-- Given
	local off, on = raidWorld(false), raidWorld(true)
	-- When
	local baseline = allocatedKB(function()
		off:raidLayout()
	end, 200)
	local withGrid = allocatedKB(function()
		on:raidLayout()
	end, 200)
	-- Then
	A.truthy(withGrid - baseline < 8, string.format("grid reflow allocated %.2f KB over Blizzard's", withGrid - baseline))
end)

-- A disabled feature costs a branch (P6). The emulator allocates for every hook that runs, so what the
-- addon adds is measured against a client whose same functions have hooks that do nothing.
local function idleWorlds()
	local bare, loaded = wow.new(), wow.new({ saved = wow.featuresOff() })
	bare:loadBlizzardAddon("Blizzard_CompactRaidFrames")
	bare:loadBlizzardAddon("Blizzard_EditMode")
	loaded:loadAddon()
	return bare, loaded
end

test("given_nothing_stored_when_blizzard_anchors_a_frame_then_tinytweaks_allocates_nothing", function()
	-- Given: typed values and offsets each hook it
	local bare, loaded = idleWorlds()
	local cost = {}
	for i, world in ipairs({ bare, loaded }) do
		local frame = world:addSystemFrame(wow.frames.target())
		if world == bare then
			world.G.hooksecurefunc(frame, "ApplySystemAnchor", function() end)
			world.G.hooksecurefunc(frame, "ApplySystemAnchor", function() end)
		end
		-- When
		cost[i] = allocatedKB(function()
			world:blizzard(function()
				frame:ApplySystemAnchor()
			end)
		end, 200)
	end
	-- Then
	A.near(cost[2], cost[1], 0.01, "KB per anchoring")
end)

test("given_the_grid_is_off_when_blizzard_re_flows_then_tinytweaks_allocates_nothing", function()
	-- Given
	local bare, loaded = idleWorlds()
	local cost = {}
	for i, world in ipairs({ bare, loaded }) do
		world:setRaidRoster(FULL)
		if world == bare then
			world.G.hooksecurefunc(world.container, "LayoutFrames", function() end)
			world.G.hooksecurefunc("CompactRaidGroup_GenerateForGroup", function() end)
		end
		-- When
		cost[i] = allocatedKB(function()
			world:raidLayout()
		end, 200)
	end
	-- Then
	A.near(cost[2], cost[1], 0.01, "KB per re-flow")
end)

test("given_tweaks_in_a_layout_when_they_are_looked_up_then_no_key_is_built_again", function()
	-- Given
	local world = wow.new()
	local ns = world:loadAddon()
	local frame = world:addSystemFrame(wow.frames.target())
	ns:GetLayoutDB(true)
	-- When
	local cost = allocatedKB(function()
		ns:GetLayoutDB(false)
		ns.SystemKey(frame)
	end, 200)
	-- Then
	A.near(cost, 0, 0.001, "KB per lookup")
end)

test("given_a_frame_without_an_offset_when_blizzard_re_anchors_it_then_tinytweaks_doesnt_move_it", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local frame = world:addSystemFrame(wow.frames.target())
	local before = world:calls(frame, "SetPoint")
	-- When
	world:blizzard(function()
		frame:ApplySystemAnchor()
	end)
	-- Then: Blizzard's one call
	A.eq(world:calls(frame, "SetPoint") - before, 1)
end)

test("given_a_typed_size_when_blizzard_re_anchors_the_frame_then_it_is_scaled_only_if_blizzard_changed_it_and_never_once_it_is_gone", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local frame = world:addSystemFrame(wow.frames.target())
	world:selectSystem(frame)
	world:typeInto(world:fineTuneBox("FrameSize"), "87.5")
	local function scalesPerAnchor()
		local before = world:calls(frame, "SetScale")
		world:blizzard(function()
			frame:ApplySystemAnchor()
		end)
		return world:calls(frame, "SetScale") - before
	end
	-- When / Then
	A.eq(scalesPerAnchor(), 0, "typed size already on the frame")
	world:moveSlider("FrameSize", 150)
	A.eq(scalesPerAnchor(), 0, "no typed size left")
	A.near(frame:GetScale(), 1.5)
end)

-- The minimap button follows the cursor with an OnUpdate (T3, decision D9). It exists only during a
-- drag and moves the button only when the cursor's angle changes.
test("given_the_minimap_button_when_at_rest_after_a_drop_or_hidden_mid_drag_then_it_has_no_on_update", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button = world:minimapButton()
	A.isNil(button:GetScript("OnUpdate"), "at rest")
	-- When
	world:dragAroundMinimap(button, 90)
	-- Then
	A.isNil(button:GetScript("OnUpdate"), "after a drop")
	-- And when hidden mid-drag
	world:runScript(button, "OnDragStart", "LeftButton")
	A.truthy(button:GetScript("OnUpdate"), "while dragging")
	button:Hide()
	A.isNil(button:GetScript("OnUpdate"), "after hiding mid-drag")
end)

test("given_a_drag_when_the_cursor_holds_still_then_the_button_is_not_moved_again", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button = world:minimapButton()
	world:runScript(button, "OnDragStart", "LeftButton")
	world:runScript(button, "OnUpdate", 0.016)
	local moves = world:calls(button, "SetPoint")
	-- When
	for _ = 1, 100 do
		world:runScript(button, "OnUpdate", 0.016)
	end
	-- Then
	A.eq(world:calls(button, "SetPoint"), moves)
	world:runScript(button, "OnDragStop")
end)

-- A threat meter in combat with a group of `size` (a raid of size + 1 when `raid`), and a function
-- that runs one threat update the way the client does: the event, then the next frame.
local function threatWorld(size, raid)
	local world = wow.new()
	world:loadAddon()
	world:click(world:settingCheckbox("Combat", "Show threat meter"))
	world:closeTinyTweaks()
	local members = {}
	for i = 1, size do
		members[i] = { name = "Member" .. i, class = "WARRIOR", threat = { false, 0, i, i, i * 100 } }
	end
	world:setGroup(members, raid)
	world:setTarget({ hostile = true })
	world:setCombat(true)
	world:setThreat({ false, 1, 50, 40, 4000 })
	world:nextFrame()
	local meter = world:findAnchoredTo(world.UIParent, world.targetParts.name, "Frame")
	return function()
		world:runScript(meter, "OnEvent", "UNIT_THREAT_LIST_UPDATE", "target")
		world:nextFrame()
	end
end

test("given_the_threat_meter_in_a_raid_when_threat_updates_then_it_allocates_no_more_than_in_a_party", function()
	-- Given: both fill the default 5 rows, so the emulator's own allocations (its SetFormattedText
	-- varargs, the next-frame queue) are the same; the raid has 35 more units to query and sort
	local party, raid = threatWorld(4), threatWorld(39, true)
	-- When
	local partyKB, raidKB = allocatedKB(party, 1000), allocatedKB(raid, 1000)
	-- Then: the meter reuses its entries and sort buffer, so group size adds nothing
	A.truthy(raidKB - partyKB < 0.05, string.format("raid %.3f KB vs party %.3f KB per threat update", raidKB, partyKB))
end)

test("given_the_threat_meter_solo_when_threat_updates_then_it_allocates_under_0_6_kb", function()
	-- Given
	local update = threatWorld(0)
	-- When
	local kb = allocatedKB(update, 1000)
	-- Then: measured 0.39-0.52 KB on LuaJIT, all of it the emulator's (SetFormattedText's varargs, the
	-- timer queue); the meter allocates nothing per update, so a table or closure per update crosses it
	A.truthy(kb < 0.6, string.format("%.3f KB per threat update", kb))
end)

-- Pet frame --------------------------------------------------------------------------------------

test("given_everything_on_for_the_pet_when_loaded_then_aura_events_are_left_to_blizzards_container", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	-- When
	world:click(world:settingCheckbox("Combat", "Show pet buffs/debuffs"))
	world:click(world:settingCheckbox("Combat", "Show pet cast bar"))
	-- Then
	A.eq(#(world.events.UNIT_AURA or {}), 0)
end)

test("given_the_pet_settings_off_when_loaded_then_no_pet_event_is_registered", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff() })
	-- When
	world:loadAddon()
	-- Then
	A.eq(#(world.events.UNIT_SPELLCAST_START or {}), 0)
end)

-- Objective tracker ------------------------------------------------------------------------------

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

local function zonedWorld(zones)
	local world = wow.new({ saved = zones ~= nil
		and wow.featuresOff({ questTracker = { compact = false, completed = false, count = false, zones = zones } }) or nil })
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
	world:click(world:zoneHeader(world.G.QuestObjectiveTracker, "Westfall"))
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

test("given_the_quest_count_when_the_quest_log_updates_without_a_new_count_then_its_text_isnt_set_again", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:enterWorld()
	world:setQuestLogCount(12)
	local text = world:addonHeaderRegion(world.G.QuestObjectiveTracker.Header)
	local before = world:calls(text, "SetText")
	-- When
	world:setQuestLogCount(12)
	A.eq(world:calls(text, "SetText"), before)
	-- Then
	world:setQuestLogCount(13)
	A.eq(world:calls(text, "SetText"), before + 1)
end)

test("given_a_tracked_quest_when_a_burst_of_quest_updates_comes_then_its_place_is_looked_up_once", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:superTrack("UserWaypoint")
	world:nextFrame()
	local lookups, getMapInfo = 0, world.G.C_Map.GetMapInfo
	rawset(world.G.C_Map, "GetMapInfo", function(...)
		lookups = lookups + 1
		return getMapInfo(...)
	end)
	-- When
	for _ = 1, 5 do
		world:fire("QUEST_LOG_UPDATE")
		world:fire("QUEST_POI_UPDATE")
	end
	world:nextFrame()
	-- Then
	A.eq(lookups, 1)
end)

-- The waypoint marker's hook runs on Blizzard's every-frame alpha update (T3, decision D13).
-- kind is what is tracked: a map pin by default, or "Quest", whose marker also compares the hide range.
local function markerWorld(withAddon, on, kind)
	local world = wow.new({ saved = wow.featuresOff() })
	if withAddon then
		world:loadAddon()
	else
		world:loadBlizzardAddon("Blizzard_QuestNavigation")
	end
	if on ~= nil then
		local box = world:settingCheckbox("Map & Quests", "Show waypoint marker")
		world:click(box) -- on, which adds the hook
		if not on then
			world:click(box)
		end
		world:closeTinyTweaks()
	end
	world.nav.distance = 400 -- beyond the hide range and not at the pin: the hook does all its work
	world:superTrack(kind or "UserWaypoint")
	world:renderFrames(20)
	return world
end

test("given_the_waypoint_marker_never_on_when_frames_render_then_tinytweaks_makes_no_call_on_the_marker", function()
	-- Given
	local world, reference = markerWorld(true), markerWorld(false)
	-- When
	world:renderFrames(60)
	reference:renderFrames(60)
	-- Then
	A.eq(world:calls(world.superTrackedFrame, "SetAlpha"), reference:calls(reference.superTrackedFrame, "SetAlpha"))
end)

test("given_the_waypoint_marker_on_when_frames_render_then_tinytweaks_adds_one_set_alpha_per_frame", function()
	for _, kind in ipairs({ "UserWaypoint", "Quest" }) do
		-- Given
		local world = markerWorld(true, true, kind)
		local before = world:calls(world.superTrackedFrame, "SetAlpha")
		-- When
		world:renderFrames(60)
		-- Then: Blizzard's own call and TinyTweaks' each frame
		A.eq(world:calls(world.superTrackedFrame, "SetAlpha") - before, 120, kind)
	end
end)

-- Against a world where the hook is installed but the setting is off, so the emulator's
-- hooksecurefunc wrapper allocates the same in both and only TinyTweaks' work differs.
test("given_the_waypoint_marker_on_when_frames_render_then_tinytweaks_allocates_nothing", function()
	for _, kind in ipairs({ "UserWaypoint", "Quest" }) do
		-- Given
		local on, off = markerWorld(true, true, kind), markerWorld(true, false, kind)
		-- When
		local onKB = allocatedKB(function()
			on:renderFrames(1)
		end, 200)
		local offKB = allocatedKB(function()
			off:renderFrames(1)
		end, 200)
		-- Then
		A.truthy(onKB - offKB < 0.01, string.format("%s: on %.3f KB, off %.3f KB per frame", kind, onKB, offKB))
	end
end)

test("given_a_tracked_pin_when_the_player_stays_at_it_then_it_is_removed_once", function()
	-- Given
	local world = markerWorld(true, true)
	local clears, clear = 0, world.G.C_Map.ClearUserWaypoint
	rawset(world.G.C_Map, "ClearUserWaypoint", function()
		clears = clears + 1
		clear()
	end)
	local timers, after = 0, world.G.C_Timer.After
	rawset(world.G.C_Timer, "After", function(...)
		timers = timers + 1
		after(...)
	end)
	-- When
	world.nav.distance = 5
	world:renderFrames(60)
	-- Then
	A.eq(clears, 1, "pins removed")
	A.eq(timers, 1, "timers started")
end)

test("given_the_waypoint_marker_turned_on_off_and_on_when_frames_render_then_its_hook_runs_once_per_frame", function()
	-- Given
	local world = markerWorld(true, false) -- on, then off
	world:click(world:settingCheckbox("Map & Quests", "Show waypoint marker"))
	world:closeTinyTweaks()
	local before = world:calls(world.superTrackedFrame, "SetAlpha")
	-- When
	world:renderFrames(60)
	-- Then: Blizzard's own call and one from TinyTweaks each frame
	A.eq(world:calls(world.superTrackedFrame, "SetAlpha") - before, 120)
end)

-- The glow's hooks run for every item button a window refreshes (T2).
local function glowWorld(on)
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	local box = world:settingCheckbox("Items", "Show quality glow")
	world:click(box) -- on, which adds the hooks
	local button = world:addItemButton()
	world:setItemQuality(button, "Rare")
	if not on then
		world:click(box)
	end
	world:closeTinyTweaks()
	return world, button
end

test("given_a_glowing_item_when_blizzard_refreshes_it_then_its_glow_is_colored_once_and_no_texture_is_added", function()
	-- Given
	local world, button = glowWorld(true)
	local glow, regions = world:addonTexture(button), #world:descendants(button)
	local before = world:calls(glow, "SetShown")
	-- When
	for _ = 1, 10 do
		world:setItemQuality(button, "Rare")
	end
	-- Then
	A.eq(world:calls(glow, "SetShown") - before, 10)
	A.eq(#world:descendants(button), regions)
end)

test("given_the_glow_turned_off_when_items_refresh_then_no_glow_is_touched", function()
	-- Given
	local world, button = glowWorld(false)
	local glow = world:addonTexture(button)
	local before = world:calls(glow, "SetShown")
	-- When
	world:setItemQuality(button, "Epic")
	world:setItemQuality(button, nil)
	-- Then
	A.eq(world:calls(glow, "SetShown"), before)
end)

-- The icon texts' hook runs for every item button a window refreshes (T2).
test("given_an_icon_with_details_when_blizzard_refreshes_the_same_item_then_it_isnt_read_or_drawn_again", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	local button = world:addItemButton()
	local item = { id = 1, name = "Leather Vest", quality = "Uncommon", level = 20, type = "Armor", subType = "Leather",
		class = "Armor", bind = "OnEquip" }
	world:setItem(button, item)
	A.eq(world:iconDetails(button), "BoE / 20")
	local queries, children = world.itemInfoQueries, #world:state(button).children
	-- When
	for _ = 1, 10 do
		world:setItem(button, item)
	end
	-- Then
	A.eq(world.itemInfoQueries, queries)
	A.eq(#world:state(button).children, children)
end)

test("given_icons_off_when_items_refresh_then_no_item_is_read", function()
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	world:setItem(world:addItemButton(), { id = 1, name = "Wool Cloth", quality = "Common", class = "Tradegoods" })
	A.eq(world.itemInfoQueries or 0, 0)
end)

test("given_no_item_waiting_for_data_when_item_data_arrives_then_loot_rows_arent_read_again", function()
	-- Given
	local world = wow.new({ saved = wow.featuresOff() })
	world:loadAddon()
	world:click(world:settingCheckbox("Items", "Show in loot window"))
	world:openLoot({ { id = 1, name = "Wool Cloth", type = "Trade Goods", subType = "Cloth", quality = "Common",
		class = "Tradegoods" } })
	local before = world.itemInfoQueries
	-- When
	world:fire("GET_ITEM_INFO_RECEIVED", 99, true)
	-- Then
	A.eq(world.itemInfoQueries, before)
end)

-- The flight timer's OnUpdate runs while the player is on a flight path (T3).
local function flightBar(world)
	for _, frame in ipairs(world.created) do
		if world:state(frame).kind == "StatusBar" and world:state(frame).parent == world.UIParent then
			return frame
		end
	end
end

test("given_a_flight_when_frames_render_then_the_bar_updates_at_most_5_times_a_second_and_stops_on_landing", function()
	-- Given
	local world = wow.new()
	world:loadAddon()
	world:openTaxiMap({ { 23, "Orgrimmar", state = "Current" }, { 25, "Crossroads" } })
	world:clickFlight(2)
	world:setOnTaxi(true)
	world:renderFrames(60)
	local bar = flightBar(world)
	local updates = 0
	local setValue = bar.SetValue
	bar.SetValue = function(...)
		updates = updates + 1
		return setValue(...)
	end
	-- When
	world:renderFrames(600)
	-- Then
	A.truthy(updates > 0 and updates <= 50, "updates in 10 seconds: " .. updates)
	world:setOnTaxi(false)
	world:renderFrames(60)
	for _, frame in ipairs(world.created) do
		local s = world:state(frame)
		A.falsy(not s.blizzard and s.scripts.OnUpdate and frame:IsVisible(), "an OnUpdate still running")
	end
end)
