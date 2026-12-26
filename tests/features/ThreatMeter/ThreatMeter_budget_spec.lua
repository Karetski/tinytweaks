-- What the threat meter may cost: work that must not happen, and allocation budgets (docs/PERFORMANCE.md).

local A = require("support.assert")
local measure = require("support.measure")
local H = require("features.ThreatMeter.helpers")

test("given_the_threat_meter_in_a_raid_when_threat_updates_then_it_allocates_no_more_than_in_a_party", function()
	-- Given: both fill the default 5 rows, so the emulator's own allocations (its SetFormattedText
	-- varargs, the next-frame queue) are the same; the raid has 35 more units to query and sort
	local party, raid = H.threatUpdate(4), H.threatUpdate(39, true)
	-- When
	local partyKB, raidKB = measure.allocatedKB(party, 1000), measure.allocatedKB(raid, 1000)
	-- Then: the meter reuses its entries and sort buffer, so group size adds nothing
	A.truthy(raidKB - partyKB < 0.05, string.format("raid %.3f KB vs party %.3f KB per threat update", raidKB, partyKB))
end)

test("given_the_threat_meter_solo_when_threat_updates_then_it_allocates_under_0_6_kb", function()
	-- Given
	local update = H.threatUpdate(0)
	-- When
	local kb = measure.allocatedKB(update, 1000)
	-- Then: measured 0.39-0.52 KB on LuaJIT, all of it the emulator's (SetFormattedText's varargs, the
	-- timer queue); the meter allocates nothing per update, so a table or closure per update crosses it
	A.truthy(kb < 0.6, string.format("%.3f KB per threat update", kb))
end)
