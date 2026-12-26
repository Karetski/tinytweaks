--[[
	The list of modules, events, error isolation, and work that waits for a Blizzard addon to load or for
	combat to end.
]]

local _, ns = ...

-- Each module's Init runs once the addon has loaded, in the order they were added here (see Start.lua).
ns.modules = {}

local function ReportError(err)
	geterrorhandler()(err)
end

-- Runs fn(...). An error in it is reported, with its own stack, but stops nothing else: not the module or
-- handler that runs next, nor Blizzard's code around a hook.
function ns.Try(fn, ...)
	xpcall(fn, ReportError, ...)
end

local eventFrame = CreateFrame("Frame")
local handlers = {}

function ns:On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		eventFrame:RegisterEvent(event)
	end
	table.insert(handlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event]) do
		ns.Try(fn, event, ...)
	end
end)

local function IsLoaded(addon)
	if C_AddOns and C_AddOns.IsAddOnLoaded then
		return C_AddOns.IsAddOnLoaded(addon)
	end
	return IsAddOnLoaded(addon)
end

-- Runs fn once the given (Blizzard) addon is loaded.
function ns:WhenLoaded(addon, fn)
	if IsLoaded(addon) then
		fn()
		return
	end
	local done = false
	self:On("ADDON_LOADED", function(_, name)
		if not done and name == addon then
			done = true
			fn()
		end
	end)
end

-- Work on protected frames waits for combat to end. Each fn/arg pair runs once, however often it
-- was queued, in the order first queued.
local afterCombat, afterCombatQueued = {}, {}

function ns:RunAfterCombat(fn, arg)
	local queued = afterCombatQueued[fn]
	if not queued then
		queued = {}
		afterCombatQueued[fn] = queued
	end
	if queued[arg] then
		return
	end
	queued[arg] = true
	afterCombat[#afterCombat + 1] = { fn, arg }
end

ns:On("PLAYER_REGEN_ENABLED", function()
	local queue = afterCombat
	afterCombat, afterCombatQueued = {}, {}
	for _, item in ipairs(queue) do
		ns.Try(item[1], item[2])
	end
end)
