--[[
	Events, timers and combat.
]]

local wow = require("emulator.base")
local World = wow.World

function World:fire(event, ...)
	local list = self.events[event]
	if not list then
		return
	end
	local copy = {}
	for i, f in ipairs(list) do
		copy[i] = f
	end
	local unit = ...
	for _, f in ipairs(copy) do
		if self:wantsUnitEvent(f, event, unit) then
			self:runScript(f, "OnEvent", event, ...)
		end
	end
end

-- Whether a frame gets this event for this unit: always, unless it registered the event for
-- specific units with RegisterUnitEvent.
function World:wantsUnitEvent(frame, event, unit)
	local filters = self.ws[frame].unitEvents
	local units = filters and filters[event]
	if not units then
		return true
	end
	for _, u in ipairs(units) do
		if u == unit then
			return true
		end
	end
	return false
end

-- Blizzard's RunNextFrame: a next-frame callback that runs as Blizzard code.
function World:runNextFrame(fn)
	self.timers[#self.timers + 1] = { blizzard = fn }
end

-- Runs the callbacks queued so far: next-frame ones (C_Timer.After(0) and Blizzard's RunNextFrame) and,
-- without waiting, later ones; only the next-frame ones with onlyDue. Returns how many ran.
function World:nextFrame(onlyDue)
	local queue, ran = self.timers, 0
	self.timers = {}
	for _, entry in ipairs(queue) do
		if onlyDue and (entry.delay or 0) > 0 then
			self.timers[#self.timers + 1] = entry
		else
			ran = ran + 1
			if entry.blizzard then
				self:blizzard(entry.blizzard)
			else
				self:addonCall(entry.addon)
			end
		end
	end
	return ran
end

function World:setCombat(inCombat)
	if inCombat == self.combat then
		return
	end
	if inCombat then
		self:stackBarsForCombat()
		self:fire("PLAYER_REGEN_DISABLED")
		self.combat = true
	else
		self.combat = false
		self:stackBarsForCombat()
		self:fire("PLAYER_REGEN_ENABLED")
	end
end
