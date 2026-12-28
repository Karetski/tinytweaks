--[[
	Blizzard's secure handlers: snippets of an addon that Blizzard runs, also in combat, in an environment with little
	else than handles of frames. All in Blizzard_RestrictedAddOnEnvironment.

	  * SecureHandlerStateTemplate (SecureHandlerTemplates.xml): a protected frame. Setting its attribute "state-<id>"
	    runs its attribute "_onstate-<id>" as the body of (self, stateid, newstate).
	  * SecureHandlerSetFrameRef (SecureHandlers.lua:702) gives such a frame a handle of another frame; not in combat.
	  * RegisterStateDriver (SecureStateDriver.lua): Blizzard sets the attribute to what the macro conditions say, at once
	    and every 0.2 s, unless it has that value already; on a change of stance or action bar page without waiting.
	    world:updateStateDrivers() is one such look. Only "[combat] a; b" is modelled.
	  * A snippet can't contain the word for a Lua closure or braces, not even in a comment (RestrictedExecution.lua). It reaches
	    frames through handles only. In combat a handle works only for a protected frame, and GetPoint never gives the
	    frame that it is anchored to (RestrictedFrames.lua:375 scrubs it).
	  * A frame a handle is anchored to must be explicitly protected (RestrictedFrames.lua:474), which action bars, protected
	    only by their buttons, aren't. "$screen" is always possible.
]]

local wow = require("emulator.base")
local World = wow.World

-- The environment's functions that snippets here use (RestrictedEnvironment.lua).
local ENVIRONMENT = { abs = math.abs, max = math.max, min = math.min, tonumber = tonumber, tostring = tostring }

-- Handle → its frame, and back.
local function newHandles(world)
	local frames, handles = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
	local methods = {}
	local function frameOf(handle)
		local frame = assert(frames[handle], "Invalid frame handle")
		assert(not world.combat or world.ws[frame].protected, "Invalid frame handle")
		return frame
	end
	for _, name in ipairs({ "GetScale", "GetNumPoints", "IsShown", "ClearAllPoints" }) do
		methods[name] = function(handle)
			local frame = frameOf(handle)
			return world.methods.Frame[name](frame)
		end
	end
	function methods.GetPoint(handle, index)
		local point, _, relativePoint, x, y = world.methods.Frame.GetPoint(frameOf(handle), index)
		return point, nil, relativePoint, x, y
	end
	function methods.GetRect(handle)
		local frame = frameOf(handle)
		return frame:GetLeft(), frame:GetBottom(), frame:GetWidth(), frame:GetHeight()
	end
	function methods.SetPoint(handle, point, relativeTo, relativePoint, x, y)
		assert(relativeTo == "$screen", "emulator: SetPoint of a handle is modelled for the screen only")
		world.methods.Frame.SetPoint(frameOf(handle), point, world.UIParent, relativePoint, x, y)
	end
	function methods.GetAttribute(handle, name)
		assert(not name:find("^_"), "emulator: a snippet can't read " .. name)
		return world.ws[frameOf(handle)].attributes[name]
	end
	function methods.SetAttribute(handle, name, value)
		assert(not name:find("^_"), "Invalid attribute name")
		world:setSecureAttribute(frameOf(handle), name, value)
	end
	function methods.GetFrameRef(handle, label)
		return world.ws[frameOf(handle)].attributes["frameref-" .. label]
	end
	return function(frame)
		if not handles[frame] then
			local handle = newproxy(true)
			getmetatable(handle).__index = methods
			handles[frame], frames[handle] = handle, frame
		end
		return handles[frame]
	end
end

local function compile(body)
	assert(not body:find("function"), "The function keyword is not permitted")
	assert(not body:find("[{}]"), "Direct table creation is not permitted")
	return setfenv(assert(loadstring("local self, stateid, newstate = ...\n" .. body)), setmetatable({}, {
		__index = ENVIRONMENT,
		__newindex = function(_, name)
			error("emulator: snippet wrote the global " .. name, 2)
		end,
	}))
end

function World:setSecureAttribute(frame, name, value)
	local attributes = self.ws[frame].attributes
	attributes[name] = value
	local state = name:match("^state%-(.+)")
	local body = state and attributes["_onstate-" .. state]
	if body then
		self:blizzard(compile(body), self.frameHandle(frame), state, value)
	end
end

-- SecureHandlerStateTemplate on a frame of the addon's.
function World:makeSecureHandler(frame)
	local world, s = self, self.ws[frame]
	s.protected, s.attributes = true, {}
	function frame.SetAttribute(_, name, value)
		if world.combat and world.depth == 0 then
			world:violation("blocked: addon called SetAttribute on a protected frame in combat")
		end
		world:setSecureAttribute(frame, name, value)
	end
	function frame.GetAttribute(_, name)
		return s.attributes[name]
	end
end

local function conditionValue(world, values)
	local yes, no = values:match("^%[combat%] (%S+); (%S+)$")
	assert(yes, "emulator: state driver conditions not modelled: " .. values)
	local value = world.combat and yes or no
	return tonumber(value) or value
end

local function resolveDriver(world, driver)
	local value = conditionValue(world, driver.values)
	if world.ws[driver.frame].attributes[driver.attribute] ~= value then
		world:setSecureAttribute(driver.frame, driver.attribute, value)
	end
end

-- What Blizzard does every 0.2 s, and as the stance or the action bar page changes.
function World:updateStateDrivers()
	for _, driver in ipairs(self.stateDrivers) do
		resolveDriver(self, driver)
	end
end

function World:createSecureHandlers()
	local world, G = self, self.G
	self.frameHandle = newHandles(self)
	self.stateDrivers = {}
	local function refuseInCombat(name)
		if world.combat then
			world:violation("blocked: addon called " .. name .. " in combat")
		end
	end
	local function unregister(frame, state)
		for i, driver in ipairs(world.stateDrivers) do
			if driver.frame == frame and driver.attribute == "state-" .. state then
				table.remove(world.stateDrivers, i)
				return
			end
		end
	end
	rawset(G, "SecureHandlerSetFrameRef", function(frame, label, other)
		refuseInCombat("SecureHandlerSetFrameRef")
		world.ws[frame].attributes["frameref-" .. label] = world.frameHandle(other)
	end)
	rawset(G, "RegisterStateDriver", function(frame, state, values)
		refuseInCombat("RegisterStateDriver")
		unregister(frame, state)
		local driver = { frame = frame, attribute = "state-" .. state, values = values }
		table.insert(world.stateDrivers, driver)
		resolveDriver(world, driver)
	end)
	rawset(G, "UnregisterStateDriver", function(frame, state)
		refuseInCombat("UnregisterStateDriver")
		unregister(frame, state)
	end)
end
