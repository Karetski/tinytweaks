--[[
	The client's global functions and tables that belong to no Blizzard UI area. An area's own globals are in its file.
]]

local wow = require("emulator.base")
local World = wow.World

local STDLIB = {
	"math", "string", "table", "pairs", "ipairs", "type", "tostring", "tonumber", "select", "next",
	"unpack", "pcall", "xpcall", "error", "assert", "setmetatable", "getmetatable", "rawget", "rawset",
	"rawequal",
}

-- The client's xpcall passes arguments on to the function, as LuaJIT's does; plain Lua 5.1's doesn't.
-- The function reads its arguments before it runs, so calls may nest. Allocates nothing.
local xpcallWithArguments = xpcall
if not select(2, xpcall(function(a) return a end, print, true)) then
	local fn, a1, a2, a3, a4, a5, a6, a7, a8
	local function call()
		return fn(a1, a2, a3, a4, a5, a6, a7, a8)
	end
	xpcallWithArguments = function(f, handler, ...)
		fn, a1, a2, a3, a4, a5, a6, a7, a8 = f, ...
		return xpcall(call, handler)
	end
end

-- Returns set(name, value), which defines a global of the client.
function World:globalSetter()
	return function(name, value)
		rawset(self.G, name, value)
	end
end

function World:buildGlobals()
	local world = self
	local G = {}
	self.G = G
	for _, name in ipairs(STDLIB) do
		G[name] = _G[name]
	end
	G._G = G
	setmetatable(G, {
		__newindex = function(t, key, value)
			world.globalWrites[key] = true
			rawset(t, key, value)
		end,
	})

	local set = self:globalSetter()

	set("print", function(...)
		local parts = {}
		for i = 1, select("#", ...) do
			parts[#parts + 1] = tostring((select(i, ...)))
		end
		world.printed[#world.printed + 1] = table.concat(parts, " ")
	end)
	set("xpcall", xpcallWithArguments)
	set("Enum", self.Enum)
	set("NUM_RAID_GROUPS", 8)
	set("HUD_EDIT_MODE_REVERT_CHANGES", "Revert Changes")
	set("ERR_NOT_IN_COMBAT", "You can't do that while in combat")
	set("CopyTable", wow.deepcopy)
	set("GetNormalizedRealmName", function()
		return world.realm
	end)
	set("geterrorhandler", function()
		return function(err)
			world:recordError(err)
		end
	end)
	set("InCombatLockdown", function()
		return world.combat
	end)
	set("InputUtil", {
		IsGamepadUIEnabled = function()
			return false
		end,
	})
	set("MinimalSliderWithSteppersMixin", { Event = { OnValueChanged = "OnValueChanged" } })
	set("OTHER", "Other") -- GlobalStrings
	set("SOUNDKIT", { IG_MAINMENU_OPTION_CHECKBOX_ON = 856 })
	set("PlaySound", function() end)
	set("Constants", { QuestLogConsts = { MAXIMUM_NUM_QUESTS_LOG_CAN_ACCEPT = 40 } })
	world.cvars = {}
	set("C_CVar", {
		GetCVar = function(name)
			return world.cvars[name]
		end,
		SetCVar = function(name, value)
			world.cvars[name] = tostring(value)
			return true
		end,
	})
	world.time = 0
	-- Blizzard_SharedXMLBase/PixelUtil.lua: rounds to whole pixels; here a unit is a pixel, and nothing is rounded.
	set("PixelUtil", {
		GetNearestPixelSize = function(size)
			return size
		end,
	})
	-- Bindings that stand in for the player's own while they are set; refused in combat.
	world.overrideBindings = {}
	set("SetOverrideBindingClick", function(owner, _, key, button)
		if world.combat then
			world:violation("blocked: addon called SetOverrideBindingClick in combat")
		end
		world.overrideBindings[key] = { owner = owner, button = button }
	end)
	set("ClearOverrideBindings", function(owner)
		if world.combat then
			world:violation("blocked: addon called ClearOverrideBindings in combat")
		end
		for key, binding in pairs(world.overrideBindings) do
			if binding.owner == owner then
				world.overrideBindings[key] = nil
			end
		end
	end)
	-- Blizzard's question about unsaved changes (EditModeDialogs.lua:434); its wording here is made up.
	set("HUD_EDIT_MODE_UNSAVED_CHANGES_EXIT_DIALOG_TITLE", "Unsaved changes. Exit?")
	set("HUD_EDIT_MODE_SAVE_AND_EXIT", "Save and Exit")
	set("HUD_EDIT_MODE_EXIT", "Exit")
	set("HUD_EDIT_MODE_UNSAVED_CHANGES_LAYOUT_CHANGE_DIALOG_TITLE", "Unsaved changes. Switch?")
	set("HUD_EDIT_MODE_SAVE_AND_SWITCH", "Save and Switch")
	set("HUD_EDIT_MODE_SWITCH", "Switch")
	set("CANCEL", "Cancel")
	set("GetTime", function()
		return world.time
	end)
	world.reloads = 0
	set("ReloadUI", function()
		world.reloads = world.reloads + 1
	end)
	world.cursor = { 0, 0 }
	set("GetCursorPosition", function()
		return world.cursor[1], world.cursor[2]
	end)
	set("issecretvalue", wow.isSecret)
	-- TextureUtilsDocumentation.lua:75-89: an atlas's info, or nothing when the client has no such
	-- atlas. Only the class icons (classicon-<class>, GetClassAtlas in SharedConstants.lua:44) and the
	-- tiny role icons (roleicon-tiny-<role>, PlayerFrame.lua:437-443) are modelled, in world.atlases;
	-- whether this client has them is unverified.
	set("C_Texture", {
		GetAtlasInfo = function(atlas)
			return world.atlases[atlas]
		end,
	})
	set("C_Timer", {
		After = function(delay, fn)
			world.timers[#world.timers + 1] = { addon = fn, delay = delay }
		end,
	})
	set("hooksecurefunc", function(a, b, c)
		local tbl, name, hook
		if type(a) == "string" then
			tbl, name, hook = G, a, b
		else
			tbl, name, hook = a, b, c
		end
		local original = tbl[name]
		if type(original) ~= "function" then
			error("hooksecurefunc: " .. tostring(name) .. " is not a function", 2)
		end
		local wrapper = function(...)
			local result = wow.pack(original(...))
			world:addonCall(hook, ...)
			return unpack(result, 1, result.n)
		end
		rawset(world.backing[tbl] or tbl, name, wrapper)
	end)
	set("CreateFrame", function(kind, name, parent, template)
		if kind ~= "Frame" and kind ~= "Button" and kind ~= "CheckButton" and kind ~= "EditBox"
			and kind ~= "StatusBar" and kind ~= "Cooldown" and kind ~= "AuraContainer" then
			error("emulator: CreateFrame kind " .. tostring(kind) .. " not modelled", 2)
		end
		if kind == "AuraContainer" and rawget(G, "CustomAuraContainerGroupDefaultOptions") == nil then
			error("CreateFrame: Unknown frame type 'AuraContainer'", 2) -- a client without the container
		end
		if parent and world.ws[parent] and world.ws[parent].iteratesChildren and world.depth == 0 then
			world:violation("taint: addon parented a frame to " .. (world.ws[parent].name or "a Blizzard layout frame"))
		end
		local obj = world:newWidget(kind, name, parent, world.depth > 0)
		if name and world.depth == 0 then
			world.namedFrames[name] = true
		end
		world:applyTemplate(obj, template)
		world.created[#world.created + 1] = obj
		return obj
	end)

	local uiParent = self:newWidget("Frame", "UIParent", nil, true)
	self.ws[uiParent].width, self.ws[uiParent].height = 1920, 1080
	self.UIParent = uiParent

	local gameTooltip = self:newWidget("GameTooltip", "GameTooltip", uiParent, true)
	self.ws[gameTooltip].shown = false
	self.GameTooltip = gameTooltip
	set("GameTooltip_Hide", function()
		gameTooltip:Hide()
	end)
	self:newWidget("MessageFrame", "UIErrorsFrame", uiParent, true)

	-- UIParentPanelManager.lua:1106: Escape hides every shown frame named in UISpecialFrames. Addons
	-- append their frames' names; Blizzard reads the list only inside securecall (CloseWindows), so
	-- it is a plain table here, not a guarded one.
	set("UISpecialFrames", {})
	self.worldMap = self:newWidget("Frame", "WorldMapFrame", uiParent, true)
	self.ws[self.worldMap].shown = false
	-- Blizzard_GameMenuEsc.lua:76: stores the handler in a file-local table and bumps a file-local
	-- counter, as the caller; from addon code both would be tainted for every later Escape.
	set("RegisterGameMenuEscHandler", function()
		if world.depth == 0 then
			world:violation("taint: addon called RegisterGameMenuEscHandler")
		end
	end)

	self:createSecureHandlers()
	self:createAddOnList()
	self:createEditModeGlobals()
	self:createQuestLog()
	self:createMaps()
	self:createUnits()
	self:createSettings()
	self:createMinimap()
	self:createTargetFrame()
	self:createPetFrame()
	self:createItemButtons()
	self:createLootFrame()
	self:createFlights()
end

-- A Blizzard global function that addon code must not call (it may be post-hooked), unless mayCall says
-- that these arguments are safe.
function World:guardedGlobal(name, impl, mayCall)
	rawset(self.G, name, function(...)
		if self.depth == 0 and not (mayCall and mayCall(...)) then
			self:violation("taint: addon called " .. name)
		end
		return self:blizzard(impl, ...)
	end)
end

-- A Blizzard-owned plain table: addon code may read it but not write its fields.
function World:blizzardTable(name, fields)
	local world = self
	local backing = fields or {}
	local proxy = setmetatable({}, {
		__index = backing,
		__newindex = function(_, key, value)
			if world.depth == 0 then
				world:violation("taint: addon wrote " .. tostring(key) .. " on " .. name)
			end
			rawset(backing, key, value)
		end,
	})
	rawset(self.G, name, proxy)
	return proxy
end
