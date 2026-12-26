-- Measuring what TinyTweaks costs, for the budgets.

local wow = require("emulator.wow")

local measure = {}

-- KB allocated by fn per call, averaged over `runs`, with the collector stopped.
-- LuaJIT's compiler is off meanwhile: the traces it compiles are counted as memory too, and when it
-- compiles one varies from run to run.
function measure.allocatedKB(fn, runs)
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

-- A disabled feature costs a branch (P6). The emulator allocates for every hook that runs, so what the
-- addon adds is measured against a client whose same functions have hooks that do nothing.
function measure.idleWorlds()
	local bare, loaded = wow.new(), wow.new({ saved = wow.featuresOff() })
	bare:loadBlizzardAddon("Blizzard_CompactRaidFrames")
	bare:loadBlizzardAddon("Blizzard_EditMode")
	loaded:loadAddon()
	return bare, loaded
end

return measure
