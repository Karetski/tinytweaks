--[[
	The simulated client's core: worlds, whose code is running (Blizzard's or the addon's), recorded errors and
	taint violations, and secret values. Every other file here adds methods to World; wow.lua loads them all.
]]

local wow = { newEnum = require("emulator.enums") }

local live = {}

function wow.pack(...)
	return { n = select("#", ...), ... }
end

-- Secret values: what the client hands addon code in place of a restricted value. A secret is a
-- table, so arithmetic, ordering, concatenation and string.format on it raise like the client's
-- secret-value errors; widget setters that take secrets unwrap it with wow.reveal.
local secrets = setmetatable({}, { __mode = "k" })

function wow.secret(value)
	local s = setmetatable({}, { __tostring = function()
		return "<secret>"
	end })
	secrets[s] = { value = value }
	return s
end

function wow.isSecret(value)
	return secrets[value] ~= nil
end

function wow.reveal(value)
	local s = secrets[value]
	if s then
		return s.value
	end
	return value
end

local function deepcopy(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[deepcopy(k)] = deepcopy(v)
	end
	return copy
end
wow.deepcopy = deepcopy

function wow.readFile(path)
	local f = assert(io.open(path, "r"))
	local text = f:read("*a")
	f:close()
	return text
end

-- World ---------------------------------------------------------------------------------------

local World = {}
World.__index = World
wow.World = World

function wow.new(opts)
	opts = opts or {}
	local world = setmetatable({
		depth = 0,
		combat = false,
		ws = {},
		backing = {},
		events = {},
		timers = {},
		errors = {},
		violations = {},
		printed = {},
		uiErrors = {},
		created = {},
		frames = {}, -- every frame in creation order, for EnumerateFrames
		globalWrites = {},
		namedFrames = {}, -- frame names addon code passed to CreateFrame (each a global)
		loaded = {},
		systemFrames = {},
		player = opts.player or "Tester",
		playerClass = opts.playerClass or "MAGE",
		atlases = {
			["ui-castingbar-frame"] = { width = 212, height = 15 },
			["ui-castingbar-background"] = { width = 210, height = 13 },
			["classicon-warrior"] = { width = 64, height = 64 },
			["classicon-mage"] = { width = 64, height = 64 },
			["classicon-rogue"] = { width = 64, height = 64 },
			["classicon-priest"] = { width = 64, height = 64 },
			["roleicon-tiny-tank"] = { width = 64, height = 64 },
			["roleicon-tiny-healer"] = { width = 64, height = 64 },
			["roleicon-tiny-dps"] = { width = 64, height = 64 },
		},
		realm = opts.realm or "TestRealm",
		savedInit = opts.saved and wow.deepcopy(opts.saved) or nil,
	}, World)
	world.Enum = wow.newEnum()
	world.layout = {
		layoutType = opts.layoutType or world.Enum.EditModeLayoutType.Account,
		layoutName = opts.layoutName or "Main",
	}
	world.layouts = { world.layout } -- every layout the client has; world.layout is the active one
	world:buildMethods()
	world:buildGlobals()
	live[#live + 1] = world
	return world
end

-- Fails if any world created since the last call recorded an error or violation.
function wow.finish()
	local worlds = live
	live = {}
	local problems = {}
	for _, world in ipairs(worlds) do
		for _, v in ipairs(world.violations) do
			problems[#problems + 1] = "violation: " .. tostring(v)
		end
		for _, e in ipairs(world.errors) do
			problems[#problems + 1] = "error: " .. tostring(e)
		end
	end
	if #problems > 0 then
		error("simulated client recorded problems:\n  " .. table.concat(problems, "\n  "), 0)
	end
end

function World:recordError(err)
	self.errors[#self.errors + 1] = tostring(err)
end

function World:violation(message)
	self.violations[#self.violations + 1] = message
	error(message, 3)
end

function World:takeErrors()
	local errors = self.errors
	self.errors = {}
	return errors
end

-- Returns and clears recorded violations, and the errors they raised.
function World:takeViolations()
	local violations = self.violations
	self.violations = {}
	local kept = {}
	for _, e in ipairs(self.errors) do
		if not (e:find("taint:", 1, true) or e:find("blocked:", 1, true)) then
			kept[#kept + 1] = e
		end
	end
	self.errors = kept
	return violations
end

local function leaveBlizzard(world, ok, ...)
	world.depth = world.depth - 1
	if not ok then
		error((...), 0)
	end
	return ...
end

-- Runs fn as Blizzard code: guarded methods and fields are open to it. Allocates nothing itself, so that
-- allocation tests see the addon's own.
function World:blizzard(fn, ...)
	self.depth = self.depth + 1
	return leaveBlizzard(self, pcall(fn, ...))
end

-- Runs addon code (hooks, scripts, timers, event handlers); errors are recorded, not raised.
function World:addonCall(fn, ...)
	local saved = self.depth
	self.depth = 0
	local ok, err = pcall(fn, ...)
	self.depth = saved
	if not ok then
		self:recordError(err)
	end
	return ok
end

function World:isBlizzard()
	return self.depth > 0
end

function World:state(obj)
	return self.ws[obj]
end

function World:calls(obj, method)
	return self.ws[obj].calls[method] or 0
end

-- Writes a field on a Blizzard object with Blizzard's rights.
function World:bset(obj, key, value)
	rawset(self.backing[obj] or obj, key, value)
end

return wow
